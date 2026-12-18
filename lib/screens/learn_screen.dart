import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models/user_data_models.dart';
import '../models/vocab_models.dart';
import '../services/audio_manager.dart';
import '../services/study_engine.dart';
import '../services/study_session_persistence.dart';
import '../services/study_stats_service.dart';
import '../services/vocab_repository.dart';
import '../theme/app_theme.dart';
import '../utils/app_haptics.dart';
import '../widgets/session_summary_view.dart';
import '../widgets/sleeping_cat_widget.dart';
import '../widgets/study_session_components.dart';
import '../widgets/word_detail_content.dart';
import 'review_screen.dart';
import 'spelling_practice_screen.dart';
import 'word_detail_screen.dart';

/// Distraction-free v0.4.1 3-stage new-word learning screen powered by
/// [LearnSessionEngine]:
/// - Stage 1: EN word + vertical 3-dot progress + single preferred phonetic ->
///   4 spacious two-line dark CN option cards + bottom `看答案`
/// - Stage 2: EN word + blurred meaning bars + clean English-only context card
///   (target word bolded, CN hidden) + circular `提示一下` TTS button + `认识` / `不认识`
/// - Stage 3: Bare EN word + blurred meaning bars + final prompt + `认识` / `不认识`
///
/// Every interaction enters minimalist [WordDetailContent] with a pinned bottom
/// `下一词` action bar and an optional lightweight `记错了` undo button whenever
/// `engine.canUndoAsWrong` is `true`.
class LearnScreen extends StatefulWidget {
  const LearnScreen({
    super.key,
    required this.repository,
    this.onDataMutated,
    this.onSpeak,
    this.random,
    this.now,
    this.choiceFeedbackDuration = const Duration(milliseconds: 220),
    this.wrongFeedbackDuration = const Duration(milliseconds: 300),
  });

  final VocabRepository repository;
  final VoidCallback? onDataMutated;
  final WordSpeakCallback? onSpeak;
  final math.Random? random;
  final DateTime? now;
  final Duration choiceFeedbackDuration;
  final Duration wrongFeedbackDuration;

  @override
  State<LearnScreen> createState() => _LearnScreenState();
}

class _LearnScreenState extends State<LearnScreen> with WidgetsBindingObserver {
  bool _loading = true;
  String? _errorMessage;

  LearnSessionEngine? _engine;
  List<WordEntry> _distractorPool = const [];
  List<QuizOption> _currentOptions = const [];

  String _bookId = '';
  int _learnedTodayInBook = 0;
  int _dailyNewGoal = UserPreferences.defaultDailyNewGoal;
  int _unlearnedInBook = 0;
  int _dueReviewCount = 0;
  int _streakDays = 0;

  PronunciationAccent _accent = UserPreferences.defaultPronunciationAccent;
  bool _showCatTree = UserPreferences.defaultShowCatTree;
  final Set<int> _starredWordIds = <int>{};
  final Set<int> _persistedCompletedWordIds = <int>{};
  bool _togglingStar = false;
  bool _persistingStep = false;
  bool _navigatingChild = false;
  bool _hasSessionProgress = false;

  int? _selectedOptionIndex;
  bool? _selectedOptionCorrect;
  Timer? _choiceTimer;

  WordEntry? _lastCompletedWord;
  final ForegroundStudyTimer _studyTimer = ForegroundStudyTimer();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _studyTimer.start();
    _loadSession();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _choiceTimer?.cancel();
    _stopWordAudio();
    _flushStudyDuration(pauseAfterFlush: true, notifyParent: false);
    _persistSessionSnapshot();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _studyTimer.onAppLifecycleStateChanged(state);
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _flushStudyDuration(pauseAfterFlush: true);
      _persistSessionSnapshot();
    }
  }

  void _flushStudyDuration({
    bool pauseAfterFlush = false,
    bool notifyParent = true,
  }) {
    final seconds = _studyTimer.flushSeconds(pauseAfterFlush: pauseAfterFlush);
    if (seconds <= 0) return;
    final analytics = widget.repository.analytics;
    if (analytics == null) return;
    unawaited(
      analytics.addStudyDurationSeconds(seconds, now: widget.now).then((_) {
        if (notifyParent && mounted) {
          widget.onDataMutated?.call();
        }
      }).catchError((_) {}),
    );
  }

  void _recordWrongAttempt(WordEntry word) {
    final analytics = widget.repository.analytics;
    if (analytics == null) return;
    unawaited(
      analytics
          .recordWordWrongAttempt(word.id, now: widget.now)
          .catchError((_) {}),
    );
  }

  Future<void> _loadSession({int? overrideGoal}) async {
    _choiceTimer?.cancel();
    _stopWordAudio();
    _studyTimer.start();
    if (overrideGoal != null) {
      await StudySessionPersistence.clearLearnSnapshot();
    }
    if (!mounted) return;
    setState(() {
      _loading = true;
      _errorMessage = null;
      _selectedOptionIndex = null;
      _selectedOptionCorrect = null;
      _lastCompletedWord = null;
      _hasSessionProgress = false;
      _persistedCompletedWordIds.clear();
    });

    try {
      final results = await Future.wait<Object?>([
        widget.repository.loadHomeDashboard(),
        widget.repository.getPronunciationAccent(),
        widget.repository.getShowCatTree(),
      ]);
      var dashboard = results[0] as HomeDashboardData;
      final accent = results[1] as PronunciationAccent;
      final showCatTree = results[2] as bool;

      final targetGoal = overrideGoal ?? dashboard.dailyNewGoal;
      var batch = await widget.repository.fetchTodayLearnQueue(
        dashboard.currentBook.id,
        targetGoal,
        now: widget.now,
      );

      LearnSessionEngine? restoredEngine;
      var restoredLastWord = _lastCompletedWord;
      final restoredPersistedIds = <int>{};

      if (overrideGoal == null) {
        final preloadedWords = <int, WordEntry>{
          for (final w in batch.fallbackDistractorPool) w.id: w,
          for (final w in batch.words) w.id: w,
        };
        final restored = await StudySessionPersistence.loadLearnSession(
          repository: widget.repository,
          bookId: dashboard.currentBook.id,
          now: widget.now,
          preloadedWords: preloadedWords,
          random: widget.random,
        );

        if (restored != null) {
          var committedPending = false;
          for (final wordId in restored.pendingCommitWordIds) {
            final existing = await widget.repository.getWordProgress(wordId);
            if (existing == null ||
                existing.status == WordLearningStatus.unlearned) {
              await widget.repository.completeNewWordLearn(
                wordId,
                now: widget.now,
              );
              committedPending = true;
            }
            restoredPersistedIds.add(wordId);
          }

          if (committedPending) {
            widget.onDataMutated?.call();
            dashboard = await widget.repository.loadHomeDashboard();
            batch = await widget.repository.fetchTodayLearnQueue(
              dashboard.currentBook.id,
              targetGoal,
              now: widget.now,
            );
          }

          if (restored.engine != null) {
            restoredEngine = restored.engine;
            for (final w in restoredEngine!.completedWords) {
              restoredPersistedIds.add(w.id);
            }
            if (restoredEngine.completedWords.isNotEmpty) {
              restoredLastWord = restoredEngine.completedWords.last;
            } else if (restoredEngine.masteredWords.isNotEmpty) {
              restoredLastWord = restoredEngine.masteredWords.last;
            }
            if (restored.pendingCommitWordIds.isNotEmpty) {
              await StudySessionPersistence.saveLearnSession(
                engine: restoredEngine,
                bookId: dashboard.currentBook.id,
                now: widget.now,
              );
            }
          } else {
            await StudySessionPersistence.clearLearnSnapshot();
          }
        }
      }

      final engine = restoredEngine ??
          LearnSessionEngine(
            words: batch.words,
            random: widget.random,
          );

      final mergedDistractorPool = <WordEntry>[
        ...batch.fallbackDistractorPool,
        if (restoredEngine != null) ...[
          for (final item in restoredEngine.pendingQueue) item.word,
          ...restoredEngine.completedWords,
          ...restoredEngine.masteredWords,
        ],
      ];

      final wordIds = engine.pendingQueue
          .map((item) => item.word.id)
          .toSet()
          .toList(growable: false);
      final starred = wordIds.isEmpty
          ? <int>{}
          : await widget.repository.getNotebookWordIds(wordIds);

      if (!mounted) return;

      setState(() {
        _bookId = dashboard.currentBook.id;
        _dailyNewGoal = dashboard.dailyNewGoal;
        _learnedTodayInBook = batch.learnedTodayInBook;
        _unlearnedInBook = dashboard.bookProgress.unlearnedCount;
        _dueReviewCount = dashboard.effectiveDueReviewCount;
        _streakDays = dashboard.checkedInStreak;
        _accent = accent;
        _showCatTree = showCatTree;
        _starredWordIds
          ..clear()
          ..addAll(starred);
        _persistedCompletedWordIds
          ..clear()
          ..addAll(restoredPersistedIds);
        _lastCompletedWord = restoredLastWord;
        _hasSessionProgress = restoredEngine != null;
        _distractorPool = mergedDistractorPool;
        _engine = engine;
        _loading = false;
      });
      _prepareOptionsForCurrentItem();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorMessage = '学习队列加载失败，请重试';
      });
    }
  }

  Future<void> _refreshSummaryStats() async {
    try {
      final dashboard = await widget.repository.loadHomeDashboard();
      if (!mounted) return;
      setState(() {
        _unlearnedInBook = dashboard.bookProgress.unlearnedCount;
        _dueReviewCount = dashboard.effectiveDueReviewCount;
        _streakDays = dashboard.checkedInStreak;
        _dailyNewGoal = dashboard.dailyNewGoal;
      });
    } catch (_) {
      // Keep last known metrics on transient error.
    }
  }

  Future<void> _startExtraBatch() async {
    final nextGoal = math.max(_dailyNewGoal, _learnedTodayInBook) + 10;
    await _loadSession(overrideGoal: nextGoal);
  }

  void _prepareOptionsForCurrentItem() {
    final engine = _engine;
    final item = engine?.currentItem;
    if (engine == null ||
        engine.showingDetail ||
        item == null ||
        item.stage != LearnStage.stage1) {
      setState(() {
        _currentOptions = const [];
        _selectedOptionIndex = null;
        _selectedOptionCorrect = null;
      });
      return;
    }

    final options = QuizOptionBuilder.buildOptions(
      target: item.word,
      fallbackPool: _distractorPool,
      random: widget.random,
    );
    setState(() {
      _currentOptions = options;
      _selectedOptionIndex = null;
      _selectedOptionCorrect = null;
    });
  }

  Future<void> _handleSpeak(String text, {String language = 'en-US'}) async {
    if (widget.onSpeak != null) {
      await widget.onSpeak!(text, language: language);
    } else {
      await AudioManager.instance.playWordAudio(
        text,
        isUs: AudioManager.isUsFromLanguage(language),
      );
    }
  }

  void _autoPlayDetailWord(WordEntry word) {
    final trimmed = word.word.trim();
    if (trimmed.isEmpty) return;
    if (widget.onSpeak != null) {
      unawaited(widget.onSpeak!(trimmed, language: _accent.ttsLanguage));
    } else {
      unawaited(
        AudioManager.instance.playWordAudio(
          trimmed,
          isUs: _accent == PronunciationAccent.us,
        ),
      );
    }
  }

  void _stopWordAudio() {
    if (widget.onSpeak == null) {
      unawaited(AudioManager.instance.stopWordAudio());
    }
  }

  void _persistSessionSnapshot() {
    final engine = _engine;
    if (_loading || engine == null || _bookId.isEmpty) return;
    if (engine.isFinished) {
      unawaited(StudySessionPersistence.clearLearnSnapshot());
      return;
    }
    if (!_hasSessionProgress) return;
    final detail = engine.activeDetail;
    final pendingCommitWordIds = <int>[
      if (detail != null &&
          detail.wordCompleted &&
          !_persistedCompletedWordIds.contains(detail.word.id))
        detail.word.id,
    ];
    unawaited(
      StudySessionPersistence.saveLearnSession(
        engine: engine,
        bookId: _bookId,
        now: widget.now,
        pendingCommitWordIds: pendingCommitWordIds,
      ),
    );
  }

  Future<void> _handleAccentChanged(PronunciationAccent nextAccent) async {
    if (_accent == nextAccent) return;
    AppHaptics.selectionClick();
    setState(() {
      _accent = nextAccent;
    });
    try {
      await widget.repository.updatePronunciationAccent(nextAccent);
    } catch (_) {
      // Ignore transient write errors.
    }
  }

  Future<void> _handleToggleAccentAndSpeak(WordEntry word) async {
    final nextAccent = _accent.toggled;
    await _handleAccentChanged(nextAccent);
    await _handleSpeak(
      word.word,
      language: nextAccent.ttsLanguage,
    );
  }

  Future<void> _handleToggleStar(WordEntry word) async {
    if (_togglingStar) return;
    _togglingStar = true;
    AppHaptics.selectionClick();
    try {
      final nextStarred = await widget.repository.toggleStar(word);
      if (!mounted) return;
      setState(() {
        if (nextStarred) {
          _starredWordIds.add(word.id);
        } else {
          _starredWordIds.remove(word.id);
        }
      });
      widget.onDataMutated?.call();
    } finally {
      _togglingStar = false;
    }
  }

  Future<void> _commitPendingCompletionIfNeeded() async {
    final detail = _engine?.activeDetail;
    if (detail == null || !detail.wordCompleted) return;
    if (!_persistedCompletedWordIds.add(detail.word.id)) return;
    await widget.repository.completeNewWordLearn(
      detail.word.id,
      now: widget.now,
    );
    _learnedTodayInBook++;
    _lastCompletedWord = detail.word;
    widget.onDataMutated?.call();
  }

  Future<void> _handleBackPressed() async {
    if (_persistingStep) return;
    _stopWordAudio();
    _persistingStep = true;
    try {
      await _commitPendingCompletionIfNeeded();
      _flushStudyDuration(pauseAfterFlush: true);
      _persistSessionSnapshot();
    } finally {
      _persistingStep = false;
    }
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  Future<void> _handleOpenPrevWord() async {
    final prev = _lastCompletedWord;
    if (prev == null || _navigatingChild) return;
    _navigatingChild = true;
    AppHaptics.selectionClick();
    try {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => WordDetailScreen(
            entry: prev,
            repository: widget.repository,
            initialAccent: _accent,
            onSpeak: _handleSpeak,
            onStarChanged: widget.onDataMutated,
          ),
        ),
      );
    } finally {
      _navigatingChild = false;
    }
  }

  Future<void> _handleSlashCurrent() async {
    final engine = _engine;
    final current = engine?.currentItem;
    if (engine == null ||
        current == null ||
        engine.showingDetail ||
        _persistingStep ||
        _selectedOptionIndex != null) {
      return;
    }

    _choiceTimer?.cancel();
    _stopWordAudio();
    _persistingStep = true;
    AppHaptics.lightImpact();

    try {
      final outcome = engine.skipCurrentAsMastered();
      _hasSessionProgress = true;
      await widget.repository.markWordMastered(
        outcome.word.id,
        now: widget.now,
      );
      _learnedTodayInBook++;
      _lastCompletedWord = outcome.word;
      widget.onDataMutated?.call();
      if (!mounted) return;

      if (engine.isFinished) {
        _flushStudyDuration(pauseAfterFlush: true);
        unawaited(StudySessionPersistence.clearLearnSnapshot());
        setState(() {
          _currentOptions = const [];
          _selectedOptionIndex = null;
          _selectedOptionCorrect = null;
        });
        await _refreshSummaryStats();
      } else {
        _persistSessionSnapshot();
        _prepareOptionsForCurrentItem();
      }
    } finally {
      _persistingStep = false;
    }
  }

  void _handleOptionTap(int index) {
    final engine = _engine;
    if (engine == null ||
        engine.showingDetail ||
        _selectedOptionIndex != null ||
        _persistingStep ||
        index < 0 ||
        index >= _currentOptions.length) {
      return;
    }

    final selected = _currentOptions[index];
    AppHaptics.selectionClick();
    setState(() {
      _selectedOptionIndex = index;
      _selectedOptionCorrect = selected.isCorrect;
    });

    final delay = selected.isCorrect
        ? widget.choiceFeedbackDuration
        : widget.wrongFeedbackDuration;

    _choiceTimer?.cancel();
    _choiceTimer = Timer(delay, () {
      if (!mounted) return;
      final outcome = engine.submitChoiceAnswer(selected);
      if (!outcome.passed) {
        _recordWrongAttempt(outcome.word);
      }
      _hasSessionProgress = true;
      setState(() {
        _selectedOptionIndex = null;
        _selectedOptionCorrect = null;
      });
      _persistSessionSnapshot();
      _autoPlayDetailWord(outcome.word);
    });
  }

  void _handleRevealAnswer() {
    final engine = _engine;
    if (engine == null ||
        engine.showingDetail ||
        _selectedOptionIndex != null ||
        _persistingStep) {
      return;
    }
    AppHaptics.selectionClick();
    _choiceTimer?.cancel();
    final outcome = engine.submitRevealAnswer();
    _recordWrongAttempt(outcome.word);
    _hasSessionProgress = true;
    setState(() {
      _selectedOptionIndex = null;
      _selectedOptionCorrect = null;
    });
    _persistSessionSnapshot();
    _autoPlayDetailWord(outcome.word);
  }

  void _handleRecallJudgment({required bool recognized}) {
    final engine = _engine;
    if (engine == null || engine.showingDetail || _persistingStep) return;
    AppHaptics.selectionClick();
    final outcome = engine.submitRecallJudgment(recognized: recognized);
    if (!recognized) {
      _recordWrongAttempt(outcome.word);
    }
    _hasSessionProgress = true;
    setState(() {});
    _persistSessionSnapshot();
    _autoPlayDetailWord(outcome.word);
  }

  void _handleUndoLastPassAsWrong() {
    final engine = _engine;
    if (engine == null || !engine.canUndoAsWrong || _persistingStep) return;
    AppHaptics.selectionClick();
    final detailWord = engine.activeDetail?.word;
    engine.undoLastPassAsWrong();
    if (detailWord != null) {
      _recordWrongAttempt(detailWord);
    }
    _hasSessionProgress = true;
    setState(() {});
    _persistSessionSnapshot();
  }

  Future<void> _handleAdvanceFromDetail() async {
    final engine = _engine;
    if (engine == null || !engine.showingDetail || _persistingStep) return;

    _stopWordAudio();
    _persistingStep = true;
    AppHaptics.selectionClick();
    try {
      await _commitPendingCompletionIfNeeded();
      engine.advanceFromDetail();
      _hasSessionProgress = true;
      if (!mounted) return;

      if (engine.isFinished) {
        _flushStudyDuration(pauseAfterFlush: true);
        unawaited(StudySessionPersistence.clearLearnSnapshot());
        setState(() {
          _currentOptions = const [];
          _selectedOptionIndex = null;
          _selectedOptionCorrect = null;
        });
        await _refreshSummaryStats();
      } else {
        _persistSessionSnapshot();
        _prepareOptionsForCurrentItem();
      }
    } finally {
      _persistingStep = false;
    }
  }

  Future<void> _handleRelatedWordTap(String rawWord) async {
    final query = rawWord.trim();
    if (query.isEmpty || _navigatingChild) return;
    _navigatingChild = true;
    try {
      final target = await widget.repository.getWordByText(query);
      if (!mounted || target == null) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => WordDetailScreen(
            entry: target,
            repository: widget.repository,
            initialAccent: _accent,
            onSpeak: _handleSpeak,
            onStarChanged: widget.onDataMutated,
          ),
        ),
      );
    } finally {
      _navigatingChild = false;
    }
  }

  void _goToReview() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => ReviewScreen(
          repository: widget.repository,
          onDataMutated: widget.onDataMutated,
          onSpeak: widget.onSpeak,
        ),
      ),
    );
  }

  Future<void> _openSpellingPractice() async {
    final engine = _engine;
    if (engine == null || engine.completedWords.isEmpty || _navigatingChild) {
      return;
    }
    _navigatingChild = true;
    try {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => SpellingPracticeScreen(
            words: engine.completedWords,
            repository: widget.repository,
            initialAccent: _accent,
            onDataMutated: widget.onDataMutated,
            onSpeak: widget.onSpeak,
            random: widget.random,
          ),
        ),
      );
    } finally {
      _navigatingChild = false;
    }
  }

  /// Resolves the best English-only context text (Chinese stripped) for Stage 2:
  /// 1. Curated highest-quality English sentence
  /// 2. Curated English collocation/phrase (fallback to raw engine phrase)
  /// 3. First line of English definition snippet
  String _resolveStage2ContextEnglish(WordEntry word) {
    final sentences = selectOrderedSentences(word);
    if (sentences.isNotEmpty && sentences.first.en.trim().isNotEmpty) {
      return sentences.first.en.trim();
    }
    final curatedPhrases = curateWordPhrases(word.phrases, word.word);
    if (curatedPhrases.isNotEmpty && curatedPhrases.first.en.trim().isNotEmpty) {
      return curatedPhrases.first.en.trim();
    }
    final engineContext = LearnContextPrompt.resolve(word);
    if (engineContext.hasContext) {
      return engineContext.englishText;
    }
    final def = word.normalizedDefinition;
    if (def.isNotEmpty) {
      final firstLine = def
          .split('\n')
          .map((line) => line.trim())
          .firstWhere((line) => line.isNotEmpty, orElse: () => '');
      if (firstLine.isNotEmpty) return firstLine;
    }
    return '';
  }

  StudyOptionVisualState _optionVisualState(int index) {
    if (_selectedOptionIndex == null) return StudyOptionVisualState.idle;
    final option = _currentOptions[index];
    if (index == _selectedOptionIndex) {
      return _selectedOptionCorrect == true
          ? StudyOptionVisualState.correct
          : StudyOptionVisualState.wrong;
    }
    if (_selectedOptionCorrect == false && option.isCorrect) {
      return StudyOptionVisualState.correct;
    }
    return StudyOptionVisualState.dimmed;
  }

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    final engine = _engine;
    final hasSession = engine != null && engine.totalInitialWords > 0;
    final isShowingSummary = hasSession && engine.isFinished;
    final activeWord = engine?.activeDetail?.word ?? engine?.currentItem?.word;
    final isStarred =
        activeWord != null && _starredWordIds.contains(activeWord.id);
    final showSlash = !_loading &&
        engine != null &&
        !engine.showingDetail &&
        engine.currentItem != null &&
        !isShowingSummary;

    return Scaffold(
      key: const Key('learn_screen'),
      backgroundColor: theme.bgVoid,
      body: StarryNightBackground(
        isCheckedIn: true,
        child: SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  StudyTopBar(
                    backButtonKey: const Key('learn_back_btn'),
                    onBack: _handleBackPressed,
                    progressTextKey: const Key('learn_progress_text'),
                    progressText: (!_loading && hasSession && !isShowingSummary)
                        ? '${engine.finishedWordCount}/${engine.totalInitialWords}'
                        : null,
                    prevWordButtonKey: const Key('learn_prev_word_btn'),
                    showPrevWordButton:
                        !_loading && hasSession && !isShowingSummary,
                    canOpenPrevWord: _lastCompletedWord != null,
                    onOpenPrevWord: _handleOpenPrevWord,
                    starButtonKey: const Key('learn_star_btn'),
                    showStarButton:
                        !_loading && activeWord != null && !isShowingSummary,
                    isStarred: isStarred,
                    onToggleStar: activeWord != null
                        ? () => _handleToggleStar(activeWord)
                        : null,
                    slashButtonKey: const Key('learn_slash_btn'),
                    showSlashButton: showSlash,
                    onSlash: _handleSlashCurrent,
                  ),
                  Expanded(child: _buildBody(theme)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(AppThemePack theme) {
    if (_loading) {
      return Center(
        child: CircularProgressIndicator(
          strokeWidth: 2.2,
          color: theme.accentPrimary,
        ),
      );
    }

    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _errorMessage!,
                style: TextStyle(
                  color: theme.textSecondary,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: _loadSession,
                child: const Text('重新加载'),
              ),
            ],
          ),
        ),
      );
    }

    final engine = _engine;
    if (engine == null || engine.totalInitialWords == 0) {
      return _buildEmptyQueueView(theme);
    }

    if (engine.showingDetail && engine.activeDetail != null) {
      return _buildDetailState(engine.activeDetail!, theme);
    }

    if (engine.isFinished) {
      return SessionSummaryView(
        kind: StudySummaryKind.learn,
        completedCount: engine.finishedWordCount,
        slashedCount: engine.masteredWords.length,
        streakDays: _streakDays,
        dueReviewCount: _dueReviewCount,
        spellingWordCount: engine.completedWords.length,
        onStartSpelling:
            engine.completedWords.isNotEmpty ? _openSpellingPractice : null,
        onGoToReview: _dueReviewCount > 0 ? _goToReview : null,
        onLearnMore: _unlearnedInBook > 0 ? _startExtraBatch : null,
        onReturnHome: () => Navigator.of(context).pop(),
      );
    }

    final currentItem = engine.currentItem!;
    return switch (currentItem.stage) {
      LearnStage.stage1 => _buildStage1(currentItem, theme),
      LearnStage.stage2 => _buildStage2(currentItem, theme),
      LearnStage.stage3 => _buildStage3(currentItem, theme),
    };
  }

  /// Shared top-left aligned headword + right-side 3 vertical dots + single
  /// switchable preferred phonetic row across all 3 Learn stages.
  Widget _buildWordHeader(
    LearnQueueItem item,
    AppThemePack theme, {
    required Key wordKey,
    bool compactForCatTree = false,
  }) {
    final word = item.word;
    final resolved = resolveWordPhonetic(word, _accent);
    final headwordFontSize = resolveStudyHeadwordFontSize(
      word.word,
      compact: compactForCatTree,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                word.word,
                key: wordKey,
                softWrap: true,
                maxLines: compactForCatTree ? 2 : null,
                overflow: compactForCatTree
                    ? TextOverflow.ellipsis
                    : TextOverflow.visible,
                style: TextStyle(
                  color: theme.textPrimary,
                  fontSize: headwordFontSize,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.25,
                  height: 1.15,
                ),
              ),
            ),
            const SizedBox(width: 12),
            _VerticalStageDots(
              key: const Key('learn_stage_dots'),
              currentStep: item.stage.stepNumber,
            ),
          ],
        ),
        const SizedBox(height: 10),
        StudyPhoneticRow(
          displayAccent: resolved.displayAccent,
          phonetic: resolved.phonetic,
          accentToggleKey: const Key('learn_accent_toggle'),
          speakKey: const Key('learn_phonetic_speak'),
          onToggleAccentAndSpeak: () => _handleToggleAccentAndSpeak(word),
          onSpeak: () => _handleSpeak(
            word.word,
            language: _accent.ttsLanguage,
          ),
        ),
      ],
    );
  }

  static const double _catTreeSafeRightInset = 88.0;
  static const double _catTreeTopOffset = -14.0;

  /// Mounts [SleepingCatWidget] in the upper-right whitespace as a zero-height
  /// overlay so quiz options and recall buttons never shift downward.
  Widget _wrapStageWithCatTree({
    required Key catKey,
    required Widget child,
  }) {
    if (!_showCatTree) return child;
    return Stack(
      clipBehavior: Clip.none,
      fit: StackFit.passthrough,
      children: [
        child,
        Positioned(
          top: _catTreeTopOffset,
          right: 0,
          child: SleepingCatWidget(key: catKey),
        ),
      ],
    );
  }

  /// Stage 1: EN word -> 4 spacious two-line dark CN option cards + bottom `看答案`.
  Widget _buildStage1(LearnQueueItem item, AppThemePack theme) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final headerColumn = Padding(
      padding: EdgeInsets.only(right: _showCatTree ? _catTreeSafeRightInset : 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildWordHeader(
            item,
            theme,
            wordKey: const Key('learn_stage1_word'),
            compactForCatTree: _showCatTree,
          ),
          const SizedBox(height: 18),
          Text(
            '先回想词义再选择，想不起来『看答案』',
            key: const Key('learn_stage1_hint'),
            style: TextStyle(
              color: theme.textMuted.withValues(alpha: 0.92),
              fontSize: 13.5,
              height: 1.45,
            ),
          ),
        ],
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(22, 16, 22, 18 + bottomInset),
          child: _wrapStageWithCatTree(
            catKey: const Key('learn_stage1_sleeping_cat'),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: math.max(0, constraints.maxHeight - 34 - bottomInset),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  headerColumn,
                  Padding(
                    padding: const EdgeInsets.only(top: 28),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < _currentOptions.length; i++) ...[
                          if (i > 0) const SizedBox(height: 12),
                          StudyChoiceOptionCard(
                            key: Key('learn_option_$i'),
                            translation: _currentOptions[i].translation,
                            visualState: _optionVisualState(i),
                            onTap: _selectedOptionIndex == null
                                ? () => _handleOptionTap(i)
                                : null,
                          ),
                        ],
                        const SizedBox(height: 18),
                        Center(
                          child: StudyUnderlineActionButton(
                            key: const Key('learn_reveal_answer_btn'),
                            label: '看答案',
                            indicatorColor: studyErrorCoral,
                            filledSurface: false,
                            onTap: _selectedOptionIndex == null
                                ? _handleRevealAnswer
                                : null,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// Stage 2: English-only context sentence recall + circular `提示一下` TTS button
  /// + bottom `认识` / `不认识`.
  Widget _buildStage2(LearnQueueItem item, AppThemePack theme) {
    final word = item.word;
    final contextEn = _resolveStage2ContextEnglish(word);
    final highlightRegex = buildWordHighlightRegExp(
      word.word,
      exchangeItems: word.exchangeItems,
    );
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(22, 16, 22, 22 + bottomInset),
          child: _wrapStageWithCatTree(
            catKey: const Key('learn_stage2_sleeping_cat'),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: math.max(0, constraints.maxHeight - 38 - bottomInset),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.only(
                      right: _showCatTree ? _catTreeSafeRightInset : 0,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildWordHeader(
                          item,
                          theme,
                          wordKey: const Key('learn_stage2_word'),
                          compactForCatTree: _showCatTree,
                        ),
                        const SizedBox(height: 20),
                        const StudyBlurredBars(
                          key: Key('learn_stage2_blurred_bars'),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 28),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (contextEn.isNotEmpty)
                          Container(
                            key: const Key('learn_stage2_context_card'),
                            padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
                            decoration: BoxDecoration(
                              color: theme.surfaceCard.withValues(alpha: 0.72),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.06),
                                width: 0.8,
                              ),
                            ),
                            child: StudyHighlightedEnglishText(
                              text: contextEn,
                              highlightRegex: highlightRegex,
                              fontSize: 16,
                            ),
                          ),
                        const SizedBox(height: 24),
                        Center(
                          child: _Stage2HintBulbButton(
                            key: const Key('learn_stage2_hint_btn'),
                            onTap: () {
                              AppHaptics.selectionClick();
                              _handleSpeak(
                                word.word,
                                language: _accent.ttsLanguage,
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: StudyUnderlineActionButton(
                          key: const Key('learn_btn_know'),
                          label: '认识',
                          indicatorColor: theme.successColor,
                          onTap: () => _handleRecallJudgment(recognized: true),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: StudyUnderlineActionButton(
                          key: const Key('learn_btn_forgot'),
                          label: '不认识',
                          indicatorColor: studyErrorCoral,
                          onTap: () => _handleRecallJudgment(recognized: false),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// Stage 3: Bare-word final recognition judgment with generous focus space
  /// and bottom `认识` / `不认识`.
  Widget _buildStage3(LearnQueueItem item, AppThemePack theme) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(22, 16, 22, 22 + bottomInset),
          child: _wrapStageWithCatTree(
            catKey: const Key('learn_stage3_sleeping_cat'),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: math.max(0, constraints.maxHeight - 38 - bottomInset),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.only(
                      right: _showCatTree ? _catTreeSafeRightInset : 0,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildWordHeader(
                          item,
                          theme,
                          wordKey: const Key('learn_stage3_word'),
                          compactForCatTree: _showCatTree,
                        ),
                        const SizedBox(height: 20),
                        const StudyBlurredBars(
                          key: Key('learn_stage3_blurred_bars'),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(height: 36),
                      Text(
                        '本词最后一关 😊：请在无提示的情况下判断',
                        key: const Key('learn_stage3_hint'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: theme.textMuted.withValues(alpha: 0.92),
                          fontSize: 13.5,
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: StudyUnderlineActionButton(
                              key: const Key('learn_btn_know'),
                              label: '认识',
                              indicatorColor: theme.successColor,
                              onTap: () =>
                                  _handleRecallJudgment(recognized: true),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: StudyUnderlineActionButton(
                              key: const Key('learn_btn_forgot'),
                              label: '不认识',
                              indicatorColor: studyErrorCoral,
                              onTap: () =>
                                  _handleRecallJudgment(recognized: false),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildDetailState(LearnDetailState detail, AppThemePack theme) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final canUndo = _engine?.canUndoAsWrong ?? false;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            key: const Key('learn_detail_scroll_view'),
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
            child: WordDetailContent(
              entry: detail.word,
              accent: _accent,
              onAccentChanged: _handleAccentChanged,
              onSpeak: _handleSpeak,
              onWordTap: _handleRelatedWordTap,
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(22, 10, 22, 20 + bottomInset),
          child: Row(
            children: [
              if (canUndo) ...[
                OutlinedButton(
                  key: const Key('learn_detail_undo_btn'),
                  onPressed: _handleUndoLastPassAsWrong,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: studyErrorCoral.withValues(alpha: 0.92),
                    side: BorderSide(
                      color: studyErrorCoral.withValues(alpha: 0.35),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 15,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: const Text(
                    '记错了',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: FilledButton(
                  key: const Key('learn_detail_next_btn'),
                  onPressed: _handleAdvanceFromDetail,
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.accentPrimary,
                    foregroundColor: theme.onAccentPrimary,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: const Text(
                    '下一词',
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyQueueView(AppThemePack theme) {
    final hasMoreInBook = _unlearnedInBook > 0 && _bookId.isNotEmpty;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Center(
                child: GeminiStarEmblem(size: 38, glowIntensity: 1.0),
              ),
              const SizedBox(height: 18),
              Text(
                hasMoreInBook ? '今日新词目标已完成' : '当前词书新词已学完',
                key: const Key('learn_empty_title'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: theme.textPrimary,
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                hasMoreInBook
                    ? '当前词书还有 $_unlearnedInBook 个未学词，状态不错的话可以再加练一组。'
                    : '太棒了！可以前往复习巩固记忆，或到词书页切换下一本词书。',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: theme.textSecondary,
                  fontSize: 13.5,
                  height: 1.55,
                ),
              ),
              const SizedBox(height: 28),
              if (hasMoreInBook) ...[
                FilledButton(
                  key: const Key('learn_extra_batch_btn'),
                  onPressed: _startExtraBatch,
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.accentPrimary,
                    foregroundColor: theme.onAccentPrimary,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: const Text(
                    '加练 10 词',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              OutlinedButton(
                key: const Key('learn_empty_home_btn'),
                onPressed: () => Navigator.of(context).pop(),
                style: OutlinedButton.styleFrom(
                  foregroundColor: theme.textPrimary,
                  side: BorderSide(
                    color: theme.accentSoft.withValues(alpha: 0.35),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: const Text(
                  '返回主页',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 3 vertical progress dots positioned right next to the English headword:
/// - Stage 1: 0 green, 3 gray
/// - Stage 2: 1 green, 2 gray
/// - Stage 3: 2 green, 1 gray
class _VerticalStageDots extends StatelessWidget {
  const _VerticalStageDots({
    super.key,
    required this.currentStep,
  });

  final int currentStep;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    final passedCount = (currentStep - 1).clamp(0, 3);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: List<Widget>.generate(3, (index) {
        final isGreen = index < passedCount;
        return Container(
          key: Key('learn_stage_dot_$index'),
          width: 6.5,
          height: 6.5,
          margin: EdgeInsets.only(bottom: index < 2 ? 4.5 : 0),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isGreen
                ? theme.successColor
                : Colors.white.withValues(alpha: 0.22),
          ),
        );
      }),
    );
  }
}

/// Circular lightbulb TTS prompt button for Learn Stage 2 (`提示一下`).
class _Stage2HintBulbButton extends StatelessWidget {
  const _Stage2HintBulbButton({
    super.key,
    required this.onTap,
  });

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        splashColor: theme.accentTertiary.withValues(alpha: 0.18),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: theme.surfaceElevated.withValues(alpha: 0.85),
                  border: Border.all(
                    color: theme.accentTertiary.withValues(alpha: 0.28),
                    width: 1.0,
                  ),
                ),
                child: Icon(
                  Icons.lightbulb_outline_rounded,
                  size: 22,
                  color: theme.accentTertiary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '提示一下',
                style: TextStyle(
                  color: theme.textSecondary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
