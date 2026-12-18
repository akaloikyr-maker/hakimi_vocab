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
import 'spelling_practice_screen.dart';
import 'word_detail_screen.dart';

/// Distraction-free v0.4.1 spaced-repetition review screen powered by
/// [ReviewSessionEngine]:
/// - 图一 (`initialRecognize` & `rescueStage1`): Top-left word + single
///   preferred phonetic + blurred meaning bars + 3-column `认识 / 模糊 / 不认识`.
/// - 图二 (`rescueStage2`): Top-left word + single preferred phonetic +
///   4 spacious two-line dark CN option cards + bottom `看答案`.
/// - 图三 (`rescueStage3`): Top-left blurred word mask + dashed-underline
///   core POS & CN meaning + 3-column `认识 / 模糊 / 不认识`.
///
/// Every interaction enters minimalist [WordDetailContent] with a lightweight
/// scheduling caption and a pinned bottom `下一词` button.
class ReviewScreen extends StatefulWidget {
  const ReviewScreen({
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
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen>
    with WidgetsBindingObserver {
  bool _loading = true;
  String? _errorMessage;

  ReviewSessionEngine? _engine;
  List<WordEntry> _distractorPool = const [];
  List<QuizOption> _currentOptions = const [];

  String _bookId = '';
  int _deferredCount = 0;
  int _reviewedTodayCount = 0;
  int _streakDays = 0;

  PronunciationAccent _accent = UserPreferences.defaultPronunciationAccent;
  bool _showCatTree = UserPreferences.defaultShowCatTree;
  final Set<int> _starredWordIds = <int>{};
  bool _togglingStar = false;
  bool _persistingStep = false;
  bool _navigatingChild = false;
  bool _hasSessionProgress = false;

  int? _selectedOptionIndex;
  bool? _selectedOptionCorrect;
  Timer? _choiceTimer;

  String? _detailStatusText;
  Color _detailStatusColor = HakimiColors.starCyan;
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

  Future<void> _loadSession() async {
    _choiceTimer?.cancel();
    _stopWordAudio();
    _studyTimer.start();
    setState(() {
      _loading = true;
      _errorMessage = null;
      _detailStatusText = null;
      _selectedOptionIndex = null;
      _selectedOptionCorrect = null;
      _lastCompletedWord = null;
      _hasSessionProgress = false;
    });

    try {
      final results = await Future.wait<Object?>([
        widget.repository.loadHomeDashboard(),
        widget.repository.getPronunciationAccent(),
        widget.repository.getShowCatTree(),
      ]);
      final dashboard = results[0] as HomeDashboardData;
      final accent = results[1] as PronunciationAccent;
      final showCatTree = results[2] as bool;

      final batch = await widget.repository.fetchTodayReviewQueue(
        dashboard.currentBook.id,
        dashboard.dailyReviewCap,
        now: widget.now,
      );

      final preloadedWords = <int, WordEntry>{
        for (final w in batch.fallbackDistractorPool) w.id: w,
        for (final item in batch.items) item.word.id: item.word,
      };
      final preloadedProgress = <int, WordProgress>{
        for (final item in batch.items) item.word.id: item.progress,
      };

      final restoredEngine = await StudySessionPersistence.loadReviewSession(
        repository: widget.repository,
        bookId: dashboard.currentBook.id,
        now: widget.now,
        preloadedWords: preloadedWords,
        preloadedProgress: preloadedProgress,
        random: widget.random,
      );

      final engine = restoredEngine ??
          ReviewSessionEngine(
            items: batch.items,
            random: widget.random,
          );

      final wordIds = engine.pendingQueue
          .map((item) => item.word.id)
          .toSet()
          .toList(growable: false);
      final starred = wordIds.isEmpty
          ? <int>{}
          : await widget.repository.getNotebookWordIds(wordIds);

      if (!mounted) return;

      final mergedPool = <WordEntry>[
        ...batch.fallbackDistractorPool,
        ...batch.items.map((e) => e.word),
        if (restoredEngine != null) ...[
          for (final item in restoredEngine.pendingQueue) item.word,
          ...restoredEngine.completedWords,
        ],
      ];

      WordEntry? restoredLastWord;
      if (restoredEngine != null) {
        if (restoredEngine.completedWords.isNotEmpty) {
          restoredLastWord = restoredEngine.completedWords.last;
        } else if (restoredEngine.slashedWords.isNotEmpty) {
          restoredLastWord = restoredEngine.slashedWords.last;
        }
      }

      setState(() {
        _bookId = dashboard.currentBook.id;
        _deferredCount = batch.deferredCount;
        _reviewedTodayCount = batch.reviewedTodayCount;
        _streakDays = dashboard.checkedInStreak;
        _accent = accent;
        _showCatTree = showCatTree;
        _starredWordIds
          ..clear()
          ..addAll(starred);
        _lastCompletedWord = restoredLastWord;
        _hasSessionProgress = restoredEngine != null;
        _distractorPool = mergedPool;
        _engine = engine;
        _loading = false;
      });
      _prepareOptionsForCurrentItem();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorMessage = '复习队列加载失败，请重试';
      });
    }
  }

  Future<void> _refreshSummaryStats() async {
    try {
      final dashboard = await widget.repository.loadHomeDashboard();
      if (!mounted) return;
      setState(() {
        _streakDays = dashboard.checkedInStreak;
      });
    } catch (_) {
      // Keep last known streak on transient error.
    }
  }

  void _prepareOptionsForCurrentItem() {
    final engine = _engine;
    final item = engine?.currentItem;
    if (engine == null ||
        engine.showingDetail ||
        item == null ||
        item.stage != ReviewCardStage.rescueStage2) {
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
    if (_loading || engine == null) return;
    if (engine.isFinished || engine.pendingQueue.isEmpty) {
      unawaited(StudySessionPersistence.clearReviewSnapshot());
      return;
    }
    if (!_hasSessionProgress) return;
    unawaited(
      StudySessionPersistence.saveReviewSession(
        engine: engine,
        bookId: _bookId.isNotEmpty ? _bookId : null,
        now: widget.now,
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
      // Ignore transient preference write failure.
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
        _selectedOptionIndex != null ||
        current.progress.status.isMastered) {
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
      _lastCompletedWord = outcome.word;
      widget.onDataMutated?.call();
      if (!mounted) return;

      if (engine.isFinished) {
        _flushStudyDuration(pauseAfterFlush: true);
        unawaited(StudySessionPersistence.clearReviewSnapshot());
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

  Future<void> _handleRecallRating(ReviewRating rating) async {
    final engine = _engine;
    final current = engine?.currentItem;
    if (engine == null ||
        current == null ||
        engine.showingDetail ||
        current.stage == ReviewCardStage.rescueStage2 ||
        _persistingStep) {
      return;
    }

    _persistingStep = true;
    AppHaptics.selectionClick();

    try {
      final stepOutcome = engine.submitRecallRating(rating, now: widget.now);
      late final String statusText;
      late final Color statusColor;

      if (stepOutcome.stage == ReviewCardStage.initialRecognize) {
        final dbOutcome = await widget.repository.submitWordReview(
          stepOutcome.word.id,
          rating,
          now: widget.now,
        );
        widget.onDataMutated?.call();
        (statusText, statusColor) = _formatInitialScheduleStatus(
          rating: rating,
          outcome: dbOutcome,
        );
      } else {
        if (rating == ReviewRating.vague || rating == ReviewRating.forgot) {
          _recordWrongAttempt(stepOutcome.word);
        }
        (statusText, statusColor) = _formatRescueStatus(stepOutcome);
      }

      if (stepOutcome.completedInSession) {
        _lastCompletedWord = stepOutcome.word;
      }

      _hasSessionProgress = true;
      _persistSessionSnapshot();

      if (!mounted) return;
      setState(() {
        _detailStatusText = statusText;
        _detailStatusColor = statusColor;
      });
      _autoPlayDetailWord(stepOutcome.word);
    } finally {
      _persistingStep = false;
    }
  }

  (String, Color) _formatInitialScheduleStatus({
    required ReviewRating rating,
    required ReviewScheduleOutcome outcome,
  }) {
    final theme = AppThemeScope.of(context);
    switch (rating) {
      case ReviewRating.know:
        if (outcome.promotedToMastered) {
          return (
            '已计入掌握 · ${outcome.intervalDays} 天后复查',
            theme.successColor,
          );
        }
        if (outcome.progress.status.isMastered) {
          return (
            '长期巩固中 · ${outcome.intervalDays} 天后复查',
            theme.successColor,
          );
        }
        return (
          '升至 ${outcome.intervalDays} 天后复查',
          theme.accentSecondary,
        );
      case ReviewRating.vague:
        return ('已打回巩固 · 稍后进入词义强化', theme.warningColor);
      case ReviewRating.forgot:
        return ('已打回巩固 · 稍后进入重学流程', studyErrorCoral);
    }
  }

  (String, Color) _formatRescueStatus(ReviewStepOutcome outcome) {
    final theme = AppThemeScope.of(context);
    if (outcome.completedInSession) {
      return ('本轮巩固已完成', theme.successColor);
    }
    if (outcome.passedStage) {
      return ('巩固推进 · 稍后继续检验', theme.accentSecondary);
    }
    return ('已打回巩固 · 稍后再次强化', theme.warningColor);
  }

  void _handleRescueOptionTap(int index) {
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
      final outcome = engine.submitRescueChoiceAnswer(selected);
      if (!outcome.passedStage) {
        _recordWrongAttempt(outcome.word);
      }
      _hasSessionProgress = true;
      final (statusText, statusColor) = _formatRescueStatus(outcome);
      setState(() {
        _selectedOptionIndex = null;
        _selectedOptionCorrect = null;
        _detailStatusText = statusText;
        _detailStatusColor = statusColor;
      });
      _persistSessionSnapshot();
      _autoPlayDetailWord(outcome.word);
    });
  }

  void _handleRescueRevealAnswer() {
    final engine = _engine;
    if (engine == null ||
        engine.showingDetail ||
        _selectedOptionIndex != null ||
        _persistingStep) {
      return;
    }
    AppHaptics.selectionClick();
    _choiceTimer?.cancel();
    final outcome = engine.submitRescueRevealAnswer();
    _recordWrongAttempt(outcome.word);
    _hasSessionProgress = true;
    final (statusText, statusColor) = _formatRescueStatus(outcome);
    setState(() {
      _selectedOptionIndex = null;
      _selectedOptionCorrect = null;
      _detailStatusText = statusText;
      _detailStatusColor = statusColor;
    });
    _persistSessionSnapshot();
    _autoPlayDetailWord(outcome.word);
  }

  Future<void> _handleAdvanceFromDetail() async {
    final engine = _engine;
    if (engine == null || !engine.showingDetail || _persistingStep) return;

    _stopWordAudio();
    AppHaptics.selectionClick();
    engine.advanceFromDetail();
    _hasSessionProgress = true;
    setState(() {
      _detailStatusText = null;
    });

    if (engine.isFinished) {
      _flushStudyDuration(pauseAfterFlush: true);
      unawaited(StudySessionPersistence.clearReviewSnapshot());
      setState(() {
        _currentOptions = const [];
      });
      await _refreshSummaryStats();
    } else {
      _persistSessionSnapshot();
      _prepareOptionsForCurrentItem();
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
    final currentItem = engine?.currentItem;
    final hasSession = engine != null && engine.totalInitialWords > 0;
    final isShowingSummary = hasSession && engine.isFinished;
    final activeWord = engine?.activeDetail?.word ?? currentItem?.word;
    final isStarred =
        activeWord != null && _starredWordIds.contains(activeWord.id);
    final showSlash = !_loading &&
        engine != null &&
        !engine.showingDetail &&
        currentItem != null &&
        !currentItem.progress.status.isMastered &&
        !isShowingSummary;

    return Scaffold(
      key: const Key('review_screen'),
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
                    backButtonKey: const Key('review_back_btn'),
                    onBack: () {
                      _stopWordAudio();
                      _flushStudyDuration(pauseAfterFlush: true);
                      _persistSessionSnapshot();
                      Navigator.of(context).pop();
                    },
                    progressTextKey: const Key('review_progress_text'),
                    progressText: (!_loading && hasSession && !isShowingSummary)
                        ? '${engine.completedWordCount}/${engine.totalInitialWords}'
                        : null,
                    prevWordButtonKey: const Key('review_prev_word_btn'),
                    showPrevWordButton:
                        !_loading && hasSession && !isShowingSummary,
                    canOpenPrevWord: _lastCompletedWord != null,
                    onOpenPrevWord: _handleOpenPrevWord,
                    starButtonKey: const Key('review_star_btn'),
                    showStarButton:
                        !_loading && activeWord != null && !isShowingSummary,
                    isStarred: isStarred,
                    onToggleStar: activeWord != null
                        ? () => _handleToggleStar(activeWord)
                        : null,
                    slashButtonKey: const Key('review_slash_btn'),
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
        kind: StudySummaryKind.review,
        completedCount: engine.completedWordCount,
        slashedCount: engine.slashedWordCount,
        streakDays: _streakDays,
        deferredReviewCount: _deferredCount,
        spellingWordCount: engine.completedWords.length,
        onStartSpelling:
            engine.completedWords.isNotEmpty ? _openSpellingPractice : null,
        onReturnHome: () => Navigator.of(context).pop(),
      );
    }

    final currentItem = engine.currentItem!;
    return switch (currentItem.stage) {
      ReviewCardStage.initialRecognize ||
      ReviewCardStage.rescueStage1 =>
        _buildStage1Card(currentItem, theme),
      ReviewCardStage.rescueStage2 => _buildRescueStage2Card(currentItem, theme),
      ReviewCardStage.rescueStage3 => _buildRescueStage3Card(currentItem, theme),
    };
  }

  static const double _catTreeSafeRightInset = 88.0;
  static const double _catTreeTopOffset = -14.0;

  /// Mounts [SleepingCatWidget] in the upper-right whitespace as a zero-height
  /// overlay so review prompts and action buttons never shift downward.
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

  /// 图一 (`initialRecognize` & `rescueStage1`): Top-left word + single
  /// preferred phonetic + blurred meaning bars + 2-line recall guide +
  /// 3-column `认识 / 模糊 / 不认识`.
  Widget _buildStage1Card(ReviewSessionItem item, AppThemePack theme) {
    final word = item.word;
    final resolved = resolveWordPhonetic(word, _accent);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final headwordFontSize = resolveStudyHeadwordFontSize(
      word.word,
      compact: _showCatTree,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(22, 16, 22, 22 + bottomInset),
          child: _wrapStageWithCatTree(
            catKey: const Key('review_stage1_sleeping_cat'),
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
                        Text(
                          word.word,
                          key: const Key('review_recall_word'),
                          softWrap: true,
                          maxLines: _showCatTree ? 2 : null,
                          overflow: _showCatTree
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
                        const SizedBox(height: 10),
                        StudyPhoneticRow(
                          displayAccent: resolved.displayAccent,
                          phonetic: resolved.phonetic,
                          accentToggleKey: const Key('review_accent_toggle'),
                          speakKey: const Key('review_phonetic_speak'),
                          onToggleAccentAndSpeak: () =>
                              _handleToggleAccentAndSpeak(word),
                          onSpeak: () => _handleSpeak(
                            word.word,
                            language: _accent.ttsLanguage,
                          ),
                        ),
                        const SizedBox(height: 22),
                        const StudyBlurredBars(
                          key: Key('review_stage1_blurred_bars'),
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
                        '瞬间想起词义，选「认识」\n思考后想起词义，选「模糊」',
                        key: const Key('review_stage1_guide'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: theme.textMuted.withValues(alpha: 0.92),
                          fontSize: 13,
                          height: 1.65,
                        ),
                      ),
                      const SizedBox(height: 16),
                      _buildThreeColumnRatingBar(theme),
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

  /// 图二 (`rescueStage2`): Consistent with Learn Stage 1 — top-left word +
  /// single preferred phonetic + 4 spacious two-line CN option cards + bottom `看答案`.
  Widget _buildRescueStage2Card(ReviewSessionItem item, AppThemePack theme) {
    final word = item.word;
    final resolved = resolveWordPhonetic(word, _accent);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final headwordFontSize = resolveStudyHeadwordFontSize(
      word.word,
      compact: _showCatTree,
    );
    final headerColumn = Padding(
      padding: EdgeInsets.only(right: _showCatTree ? _catTreeSafeRightInset : 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            word.word,
            key: const Key('review_rescue2_word'),
            softWrap: true,
            maxLines: _showCatTree ? 2 : null,
            overflow:
                _showCatTree ? TextOverflow.ellipsis : TextOverflow.visible,
            style: TextStyle(
              color: theme.textPrimary,
              fontSize: headwordFontSize,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.25,
              height: 1.15,
            ),
          ),
          const SizedBox(height: 10),
          StudyPhoneticRow(
            displayAccent: resolved.displayAccent,
            phonetic: resolved.phonetic,
            accentToggleKey: const Key('review_accent_toggle'),
            speakKey: const Key('review_phonetic_speak'),
            onToggleAccentAndSpeak: () => _handleToggleAccentAndSpeak(word),
            onSpeak: () => _handleSpeak(
              word.word,
              language: _accent.ttsLanguage,
            ),
          ),
          const SizedBox(height: 18),
          Text(
            '先回想词义再选择，想不起来『看答案』',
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
            catKey: const Key('review_stage2_sleeping_cat'),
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
                            key: Key('review_option_$i'),
                            translation: _currentOptions[i].translation,
                            visualState: _optionVisualState(i),
                            onTap: _selectedOptionIndex == null
                                ? () => _handleRescueOptionTap(i)
                                : null,
                          ),
                        ],
                        const SizedBox(height: 18),
                        Center(
                          child: StudyUnderlineActionButton(
                            key: const Key('review_reveal_answer_btn'),
                            label: '看答案',
                            indicatorColor: studyErrorCoral,
                            filledSurface: false,
                            onTap: _selectedOptionIndex == null
                                ? _handleRescueRevealAnswer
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

  /// 图三 (`rescueStage3` · 看中想英): Top-left masked English word bars +
  /// core POS & CN meaning with dashed underline + 2-line recall guide +
  /// 3-column `认识 / 模糊 / 不认识`.
  Widget _buildRescueStage3Card(ReviewSessionItem item, AppThemePack theme) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(22, 20, 22, 22 + bottomInset),
          child: _wrapStageWithCatTree(
            catKey: const Key('review_stage3_sleeping_cat'),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: math.max(0, constraints.maxHeight - 42 - bottomInset),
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
                        const StudyBlurredBars(
                          key: Key('review_rescue3_word_mask'),
                          firstWidthFactor: 0.54,
                          secondWidthFactor: 0.36,
                          firstHeight: 24,
                          secondHeight: 14,
                          spacing: 12,
                        ),
                        const SizedBox(height: 26),
                        StudyDashedMeaningBlock(
                          key: const Key('review_rescue3_meaning'),
                          entry: item.word,
                          maxLines: 3,
                          fontSize: 20,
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
                        '瞬间想起单词，选「认识」\n思考后想起单词，选「模糊」',
                        key: const Key('review_stage3_guide'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: theme.textMuted.withValues(alpha: 0.92),
                          fontSize: 13,
                          height: 1.65,
                        ),
                      ),
                      const SizedBox(height: 16),
                      _buildThreeColumnRatingBar(theme),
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

  Widget _buildThreeColumnRatingBar(AppThemePack theme) {
    return Row(
      children: [
        Expanded(
          child: StudyUnderlineActionButton(
            key: const Key('review_btn_know'),
            label: ReviewRating.know.label,
            indicatorColor: theme.successColor,
            onTap: _persistingStep
                ? null
                : () => _handleRecallRating(ReviewRating.know),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: StudyUnderlineActionButton(
            key: const Key('review_btn_vague'),
            label: ReviewRating.vague.label,
            indicatorColor: theme.warningColor,
            onTap: _persistingStep
                ? null
                : () => _handleRecallRating(ReviewRating.vague),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: StudyUnderlineActionButton(
            key: const Key('review_btn_forgot'),
            label: ReviewRating.forgot.label,
            indicatorColor: studyErrorCoral,
            onTap: _persistingStep
                ? null
                : () => _handleRecallRating(ReviewRating.forgot),
          ),
        ),
      ],
    );
  }

  Widget _buildDetailState(ReviewDetailState detail, AppThemePack theme) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            key: const Key('review_detail_scroll_view'),
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_detailStatusText != null) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                    child: Text(
                      _detailStatusText!,
                      key: const Key('review_schedule_hint'),
                      style: TextStyle(
                        color: _detailStatusColor,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
                WordDetailContent(
                  entry: detail.word,
                  accent: _accent,
                  onAccentChanged: _handleAccentChanged,
                  onSpeak: _handleSpeak,
                  onWordTap: _handleRelatedWordTap,
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(22, 10, 22, 20 + bottomInset),
          child: FilledButton(
            key: const Key('review_detail_next_btn'),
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
    );
  }

  Widget _buildEmptyQueueView(AppThemePack theme) {
    final capReached = _deferredCount > 0;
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
                capReached ? '今日复习上限已达成' : '今日暂无到期复习词',
                key: const Key('review_empty_title'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: theme.textPrimary,
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                capReached
                    ? '今日已复习 $_reviewedTodayCount 词，剩余 $_deferredCount 词已自动顺延至明日。'
                    : '今日新学单词会在明天进入复习队列，按记忆曲线为你自动安排复查。',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: theme.textSecondary,
                  fontSize: 13.5,
                  height: 1.55,
                ),
              ),
              const SizedBox(height: 28),
              OutlinedButton(
                key: const Key('review_empty_home_btn'),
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
