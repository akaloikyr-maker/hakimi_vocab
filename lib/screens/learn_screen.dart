import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/user_data_models.dart';
import '../models/vocab_models.dart';
import '../services/study_engine.dart';
import '../services/tts_service.dart';
import '../services/vocab_repository.dart';
import '../theme/app_theme.dart';
import '../widgets/scrambled_spelling_view.dart';
import '../widgets/session_summary_view.dart';
import '../widgets/word_detail_content.dart';
import 'review_screen.dart';
import 'word_detail_screen.dart';

/// Distraction-free 3-stage new-word learning screen powered by
/// [LearnSessionEngine]:
/// - Stage 1: EN word + single preferred phonetic -> 4 flat CN options
/// - Stage 2: Core CN meaning -> 4 flat EN options
/// - Stage 3: Tolerant scrambled-letter spelling ([ScrambledSpellingView])
///
/// Wrong answers immediately show [WordDetailContent] with a bottom `下一词`
/// action bar; Stage 3 pass persists immediately via `completeNewWordLearn` so
/// mid-session exit never loses progress.
class LearnScreen extends StatefulWidget {
  const LearnScreen({
    super.key,
    required this.repository,
    this.onDataMutated,
    this.onSpeak,
    this.random,
    this.now,
    this.choiceFeedbackDuration = const Duration(milliseconds: 260),
    this.wrongFeedbackDuration = const Duration(milliseconds: 360),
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

class _LearnScreenState extends State<LearnScreen> {
  static const Color _errorCoral = Color(0xFFF87171);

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
  final Set<int> _starredWordIds = <int>{};
  bool _togglingStar = false;
  bool _persistingStep = false;

  int? _selectedOptionIndex;
  bool? _selectedOptionCorrect;
  Timer? _choiceTimer;

  WordEntry? _detailWord;
  String? _detailCaption;
  bool _navigatingRelated = false;

  @override
  void initState() {
    super.initState();
    _loadSession();
  }

  @override
  void dispose() {
    _choiceTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadSession({int? overrideGoal}) async {
    _choiceTimer?.cancel();
    setState(() {
      _loading = true;
      _errorMessage = null;
      _detailWord = null;
      _detailCaption = null;
      _selectedOptionIndex = null;
      _selectedOptionCorrect = null;
    });

    try {
      final results = await Future.wait<Object?>([
        widget.repository.loadHomeDashboard(),
        widget.repository.getPronunciationAccent(),
      ]);
      final dashboard = results[0] as HomeDashboardData;
      final accent = results[1] as PronunciationAccent;

      final targetGoal = overrideGoal ?? dashboard.dailyNewGoal;
      final batch = await widget.repository.fetchTodayLearnQueue(
        dashboard.currentBook.id,
        targetGoal,
        now: widget.now,
      );

      final wordIds = batch.words.map((w) => w.id).toList(growable: false);
      final starred = wordIds.isEmpty
          ? <int>{}
          : await widget.repository.getNotebookWordIds(wordIds);

      if (!mounted) return;

      final engine = LearnSessionEngine(
        words: batch.words,
        random: widget.random,
      );

      setState(() {
        _bookId = dashboard.currentBook.id;
        _dailyNewGoal = dashboard.dailyNewGoal;
        _learnedTodayInBook = batch.learnedTodayInBook;
        _unlearnedInBook = dashboard.bookProgress.unlearnedCount;
        _dueReviewCount = dashboard.effectiveDueReviewCount;
        _streakDays = dashboard.checkedInStreak;
        _accent = accent;
        _starredWordIds
          ..clear()
          ..addAll(starred);
        _distractorPool = batch.fallbackDistractorPool;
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
    final item = _engine?.currentItem;
    if (item == null || item.stage == LearnStage.spelling) {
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
      await TtsService.instance.speak(text, language: language);
    }
  }

  Future<void> _handleAccentChanged(PronunciationAccent nextAccent) async {
    if (_accent == nextAccent) return;
    HapticFeedback.selectionClick();
    setState(() {
      _accent = nextAccent;
    });
    try {
      await widget.repository.updatePronunciationAccent(nextAccent);
    } catch (_) {
      // Ignore transient write errors.
    }
  }

  Future<void> _handleToggleStar(WordEntry word) async {
    if (_togglingStar) return;
    _togglingStar = true;
    HapticFeedback.selectionClick();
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

  Future<void> _handleSlashCurrent() async {
    final engine = _engine;
    final current = engine?.currentItem;
    if (engine == null ||
        current == null ||
        _detailWord != null ||
        _persistingStep ||
        _selectedOptionIndex != null) {
      return;
    }

    _choiceTimer?.cancel();
    _persistingStep = true;
    HapticFeedback.lightImpact();

    try {
      final outcome = engine.skipCurrentAsMastered();
      await widget.repository.markWordMastered(
        outcome.word.id,
        now: widget.now,
      );
      _learnedTodayInBook++;
      widget.onDataMutated?.call();
      if (!mounted) return;

      if (engine.isFinished) {
        setState(() {
          _currentOptions = const [];
          _selectedOptionIndex = null;
          _selectedOptionCorrect = null;
        });
        await _refreshSummaryStats();
      } else {
        _prepareOptionsForCurrentItem();
      }
    } finally {
      _persistingStep = false;
    }
  }

  void _handleOptionTap(int index) {
    final engine = _engine;
    if (engine == null ||
        _selectedOptionIndex != null ||
        _persistingStep ||
        index < 0 ||
        index >= _currentOptions.length) {
      return;
    }

    final selected = _currentOptions[index];
    HapticFeedback.selectionClick();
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
      if (outcome.shouldShowDetailCard) {
        setState(() {
          _detailWord = outcome.word;
          _detailCaption = '记一下释义，稍后将再次巩固';
          _selectedOptionIndex = null;
          _selectedOptionCorrect = null;
        });
      } else {
        _prepareOptionsForCurrentItem();
      }
    });
  }

  Future<void> _handleSpellingCompleted(
    String userInput,
    SpellingEvaluation evaluation,
  ) async {
    final engine = _engine;
    if (engine == null || _persistingStep) return;
    _persistingStep = true;

    try {
      final outcome = engine.submitSpelling(userInput);
      if (outcome.wordCompleted) {
        await widget.repository.completeNewWordLearn(
          outcome.word.id,
          now: widget.now,
        );
        _learnedTodayInBook++;
        widget.onDataMutated?.call();
        if (!mounted) return;

        if (engine.isFinished) {
          setState(() {
            _currentOptions = const [];
          });
          await _refreshSummaryStats();
        } else {
          _prepareOptionsForCurrentItem();
        }
      } else if (outcome.shouldShowDetailCard) {
        if (!mounted) return;
        setState(() {
          _detailWord = outcome.word;
          _detailCaption = '拼写未通过，稍后将重新测验';
        });
      } else {
        if (!mounted) return;
        _prepareOptionsForCurrentItem();
      }
    } finally {
      _persistingStep = false;
    }
  }

  void _handleDismissDetailCard() {
    HapticFeedback.selectionClick();
    setState(() {
      _detailWord = null;
      _detailCaption = null;
    });
    _prepareOptionsForCurrentItem();
  }

  Future<void> _handleRelatedWordTap(String rawWord) async {
    final query = rawWord.trim();
    if (query.isEmpty || _navigatingRelated) return;
    _navigatingRelated = true;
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
      _navigatingRelated = false;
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

  static String _stripPhoneticDelimiters(String raw) {
    var cleaned = raw.trim();
    while (cleaned.startsWith('/') || cleaned.startsWith('[')) {
      cleaned = cleaned.substring(1).trim();
    }
    while (cleaned.endsWith('/') || cleaned.endsWith(']')) {
      cleaned = cleaned.substring(0, cleaned.length - 1).trim();
    }
    return cleaned;
  }

  ({PronunciationAccent displayAccent, String phonetic}) _resolvePhonetic(
    WordEntry entry,
  ) {
    final us = _stripPhoneticDelimiters(entry.phoneticUs);
    final uk = _stripPhoneticDelimiters(entry.phoneticUk);

    if (_accent == PronunciationAccent.us) {
      if (us.isNotEmpty) {
        return (displayAccent: PronunciationAccent.us, phonetic: us);
      }
      if (uk.isNotEmpty) {
        return (displayAccent: PronunciationAccent.uk, phonetic: uk);
      }
      return (displayAccent: PronunciationAccent.us, phonetic: '');
    }

    if (uk.isNotEmpty) {
      return (displayAccent: PronunciationAccent.uk, phonetic: uk);
    }
    if (us.isNotEmpty) {
      return (displayAccent: PronunciationAccent.us, phonetic: us);
    }
    return (displayAccent: PronunciationAccent.uk, phonetic: '');
  }

  String _coreMeaningForStage2(WordEntry word) {
    final raw = word.normalizedTranslation;
    if (raw.isEmpty) return word.briefTranslation;
    final lines = raw
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .take(2)
        .toList(growable: false);
    return lines.isEmpty ? word.briefTranslation : lines.join('\n');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const Key('learn_screen'),
      backgroundColor: HakimiColors.bgVoid,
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
                  _buildTopBar(),
                  Expanded(child: _buildBody()),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    final engine = _engine;
    final currentItem = engine?.currentItem;
    final hasSession = engine != null && engine.totalInitialWords > 0;
    final isShowingSummary = hasSession && engine.isFinished && _detailWord == null;
    final activeWord = _detailWord ?? currentItem?.word;
    final isStarred =
        activeWord != null && _starredWordIds.contains(activeWord.id);
    final showSlash = !_loading &&
        _detailWord == null &&
        currentItem != null &&
        !isShowingSummary;

    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 6, 10, 4),
      child: Row(
        children: [
          IconButton(
            key: const Key('learn_back_btn'),
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(
              Icons.arrow_back_ios_new_rounded,
              size: 19,
              color: HakimiColors.textPrimary,
            ),
            tooltip: '返回',
          ),
          if (!_loading && hasSession && !isShowingSummary) ...[
            Text(
              '${engine.finishedWordCount}/${engine.totalInitialWords}',
              key: const Key('learn_progress_text'),
              style: const TextStyle(
                color: HakimiColors.textSecondary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            if (_detailWord == null && currentItem != null) ...[
              const SizedBox(width: 14),
              _StageProgressDots(
                key: const Key('learn_stage_dots'),
                currentStep: currentItem.stage.stepNumber,
              ),
            ],
          ],
          const Spacer(),
          if (!_loading && activeWord != null && !isShowingSummary)
            IconButton(
              key: const Key('learn_star_btn'),
              onPressed: () => _handleToggleStar(activeWord),
              tooltip: isStarred ? '移出生词本' : '加入生词本',
              icon: Icon(
                isStarred ? Icons.star_rounded : Icons.star_outline_rounded,
                size: 22,
                color: isStarred
                    ? HakimiColors.starGold
                    : HakimiColors.textSecondary,
              ),
            ),
          if (showSlash)
            TextButton(
              key: const Key('learn_slash_btn'),
              onPressed: _handleSlashCurrent,
              style: TextButton.styleFrom(
                foregroundColor: HakimiColors.starCyan,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                minimumSize: const Size(36, 36),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text(
                '熟',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(
          strokeWidth: 2.2,
          color: HakimiColors.primaryPurple,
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
                style: const TextStyle(
                  color: HakimiColors.textSecondary,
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

    if (_detailWord != null) {
      return _buildDetailState(_detailWord!);
    }

    final engine = _engine;
    if (engine == null || engine.totalInitialWords == 0) {
      return _buildEmptyQueueView();
    }

    if (engine.isFinished) {
      return SessionSummaryView(
        kind: StudySummaryKind.learn,
        completedCount: engine.finishedWordCount,
        slashedCount: engine.masteredWords.length,
        streakDays: _streakDays,
        dueReviewCount: _dueReviewCount,
        onGoToReview: _dueReviewCount > 0 ? _goToReview : null,
        onLearnMore: _unlearnedInBook > 0 ? _startExtraBatch : null,
        onReturnHome: () => Navigator.of(context).pop(),
      );
    }

    final currentItem = engine.currentItem!;
    return switch (currentItem.stage) {
      LearnStage.enToCnChoice => _buildStage1(currentItem),
      LearnStage.cnToEnChoice => _buildStage2(currentItem),
      LearnStage.spelling => ScrambledSpellingView(
          key: ValueKey<String>(
            'learn_spelling_${currentItem.word.id}_${currentItem.mistakeCount}',
          ),
          entry: currentItem.word,
          accent: _accent,
          onSpeak: _handleSpeak,
          random: widget.random,
          onCompleted: _handleSpellingCompleted,
        ),
    };
  }

  Widget _buildStage1(LearnQueueItem item) {
    final word = item.word;
    final resolved = _resolvePhonetic(word);
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(22, 18, 22, 24 + bottomInset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Spacer(flex: 2),
          Text(
            word.word,
            key: const Key('learn_stage1_word'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: HakimiColors.textPrimary,
              fontSize: 34,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.3,
              height: 1.15,
            ),
          ),
          const SizedBox(height: 12),
          Center(
            child: _SinglePhoneticLine(
              displayAccent: resolved.displayAccent,
              phonetic: resolved.phonetic,
              onToggleAccent: () => _handleAccentChanged(_accent.toggled),
              onSpeak: () => _handleSpeak(
                word.word,
                language: resolved.displayAccent.ttsLanguage,
              ),
            ),
          ),
          const Spacer(flex: 3),
          _buildChoiceOptionsList(QuizDirection.enToCn),
        ],
      ),
    );
  }

  Widget _buildStage2(LearnQueueItem item) {
    final meaning = _coreMeaningForStage2(item.word);
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(22, 18, 22, 24 + bottomInset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Spacer(flex: 2),
          Text(
            meaning,
            key: const Key('learn_stage2_meaning'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: HakimiColors.textPrimary,
              fontSize: 22,
              fontWeight: FontWeight.w600,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            '选出对应的英文单词',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: HakimiColors.textMuted,
              fontSize: 12.5,
            ),
          ),
          const Spacer(flex: 3),
          _buildChoiceOptionsList(QuizDirection.cnToEn),
        ],
      ),
    );
  }

  Widget _buildChoiceOptionsList(QuizDirection direction) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < _currentOptions.length; i++) ...[
          if (i > 0) const SizedBox(height: 11),
          _FlatChoiceOptionTile(
            key: Key('learn_option_$i'),
            label: _currentOptions[i].labelFor(direction),
            isEnglish: direction == QuizDirection.cnToEn,
            visualState: _optionVisualState(i),
            onTap: _selectedOptionIndex == null ? () => _handleOptionTap(i) : null,
          ),
        ],
      ],
    );
  }

  _OptionVisualState _optionVisualState(int index) {
    if (_selectedOptionIndex == null) return _OptionVisualState.idle;
    final option = _currentOptions[index];
    if (index == _selectedOptionIndex) {
      return _selectedOptionCorrect == true
          ? _OptionVisualState.correct
          : _OptionVisualState.wrong;
    }
    if (_selectedOptionCorrect == false && option.isCorrect) {
      return _OptionVisualState.correct;
    }
    return _OptionVisualState.dimmed;
  }

  Widget _buildDetailState(WordEntry word) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return SingleChildScrollView(
      key: const Key('learn_detail_scroll_view'),
      padding: EdgeInsets.fromLTRB(18, 4, 18, 28 + bottomInset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_detailCaption != null) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Text(
                _detailCaption!,
                key: const Key('learn_detail_caption'),
                style: TextStyle(
                  color: _errorCoral.withValues(alpha: 0.92),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
          WordDetailContent(
            entry: word,
            accent: _accent,
            onAccentChanged: _handleAccentChanged,
            onSpeak: _handleSpeak,
            onWordTap: _handleRelatedWordTap,
            bottomActionBar: FilledButton(
              key: const Key('learn_detail_next_btn'),
              onPressed: _handleDismissDetailCard,
              style: FilledButton.styleFrom(
                backgroundColor: HakimiColors.primaryPurple,
                foregroundColor: const Color(0xFF120C29),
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
    );
  }

  Widget _buildEmptyQueueView() {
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
                style: const TextStyle(
                  color: HakimiColors.textPrimary,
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
                style: const TextStyle(
                  color: HakimiColors.textSecondary,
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
                    backgroundColor: HakimiColors.primaryPurple,
                    foregroundColor: const Color(0xFF120C29),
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
                  foregroundColor: HakimiColors.textPrimary,
                  side: BorderSide(
                    color: HakimiColors.softLavender.withValues(alpha: 0.35),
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

class _StageProgressDots extends StatelessWidget {
  const _StageProgressDots({
    super.key,
    required this.currentStep,
  });

  final int currentStep;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(3, (index) {
        final step = index + 1;
        final isActive = step == currentStep;
        final isPassed = step < currentStep;
        return Container(
          width: isActive ? 14 : 6,
          height: 6,
          margin: EdgeInsets.only(right: index < 2 ? 5 : 0),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(99),
            color: isActive
                ? HakimiColors.primaryPurple
                : (isPassed
                    ? HakimiColors.successMint.withValues(alpha: 0.85)
                    : Colors.white.withValues(alpha: 0.16)),
          ),
        );
      }),
    );
  }
}

class _SinglePhoneticLine extends StatelessWidget {
  const _SinglePhoneticLine({
    required this.displayAccent,
    required this.phonetic,
    required this.onToggleAccent,
    required this.onSpeak,
  });

  final PronunciationAccent displayAccent;
  final String phonetic;
  final VoidCallback onToggleAccent;
  final VoidCallback onSpeak;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: Colors.transparent,
          child: InkWell(
            key: const Key('learn_accent_toggle'),
            onTap: onToggleAccent,
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Text(
                displayAccent.shortLabel,
                style: const TextStyle(
                  color: HakimiColors.starCyan,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
        Material(
          color: Colors.transparent,
          child: InkWell(
            key: const Key('learn_phonetic_speak'),
            onTap: onSpeak,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.volume_up_rounded,
                    size: 16.5,
                    color: HakimiColors.softLavender.withValues(alpha: 0.88),
                  ),
                  if (phonetic.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Text(
                      '/$phonetic/',
                      style: const TextStyle(
                        color: HakimiColors.textSecondary,
                        fontSize: 14.5,
                        letterSpacing: 0.15,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

enum _OptionVisualState {
  idle,
  correct,
  wrong,
  dimmed,
}

class _FlatChoiceOptionTile extends StatelessWidget {
  const _FlatChoiceOptionTile({
    super.key,
    required this.label,
    required this.isEnglish,
    required this.visualState,
    required this.onTap,
  });

  final String label;
  final bool isEnglish;
  final _OptionVisualState visualState;
  final VoidCallback? onTap;

  static const Color _errorCoral = Color(0xFFF87171);

  @override
  Widget build(BuildContext context) {
    final (bgColor, borderColor, textColor) = switch (visualState) {
      _OptionVisualState.idle => (
          HakimiColors.surfaceCard.withValues(alpha: 0.72),
          Colors.white.withValues(alpha: 0.06),
          HakimiColors.textPrimary,
        ),
      _OptionVisualState.correct => (
          HakimiColors.successMint.withValues(alpha: 0.16),
          HakimiColors.successMint.withValues(alpha: 0.7),
          HakimiColors.successMint,
        ),
      _OptionVisualState.wrong => (
          _errorCoral.withValues(alpha: 0.16),
          _errorCoral.withValues(alpha: 0.72),
          _errorCoral,
        ),
      _OptionVisualState.dimmed => (
          HakimiColors.surfaceCard.withValues(alpha: 0.42),
          Colors.white.withValues(alpha: 0.04),
          HakimiColors.textMuted,
        ),
    };

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        splashColor: HakimiColors.primaryPurple.withValues(alpha: 0.14),
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderColor, width: 1.0),
          ),
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: isEnglish ? TextAlign.center : TextAlign.start,
            style: TextStyle(
              color: textColor,
              fontSize: isEnglish ? 17.5 : 15.5,
              fontWeight: isEnglish ? FontWeight.w600 : FontWeight.w500,
              height: 1.4,
            ),
          ),
        ),
      ),
    );
  }
}
