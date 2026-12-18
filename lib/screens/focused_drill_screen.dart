import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models/user_data_models.dart';
import '../models/vocab_models.dart';
import '../services/audio_manager.dart';
import '../services/focused_drill_engine.dart';
import '../services/study_engine.dart';
import '../services/study_stats_service.dart';
import '../services/vocab_repository.dart';
import '../theme/app_theme.dart';
import '../utils/app_haptics.dart';
import '../widgets/hakimi_mascot.dart';
import '../widgets/sleeping_cat_widget.dart';
import '../widgets/study_session_components.dart';
import '../widgets/word_detail_content.dart';
import 'word_detail_screen.dart';

/// Independent focused quick-drill screen for Starred or Stubborn wordbooks.
///
/// Key invariants:
/// - Draws at most 20 words per round via [FocusedDrillEngine].
/// - Correct answers remove the word from the queue; wrong / reveal-answer
///   re-inserts the word at the tail for reinforcement.
/// - Reuses minimalist dark quiz cards, auto-pronouncing [WordDetailContent],
///   and [SleepingCatWidget].
/// - Strictly isolated from daily Learn/Review session snapshots and daily
///   new-word / review quotas, while recording real foreground study duration
///   into `daily_study_logs`.
class FocusedDrillScreen extends StatefulWidget {
  const FocusedDrillScreen({
    super.key,
    required this.title,
    required this.words,
    required this.repository,
    this.onDataMutated,
    this.onSpeak,
    this.random,
    this.now,
    this.choiceFeedbackDuration = const Duration(milliseconds: 220),
    this.wrongFeedbackDuration = const Duration(milliseconds: 300),
  });

  final String title;
  final List<WordEntry> words;
  final VocabRepository repository;
  final VoidCallback? onDataMutated;
  final WordSpeakCallback? onSpeak;
  final math.Random? random;
  final DateTime? now;
  final Duration choiceFeedbackDuration;
  final Duration wrongFeedbackDuration;

  @override
  State<FocusedDrillScreen> createState() => _FocusedDrillScreenState();
}

class _FocusedDrillScreenState extends State<FocusedDrillScreen>
    with WidgetsBindingObserver {
  bool _loading = true;

  FocusedDrillEngine? _engine;
  List<WordEntry> _distractorPool = const [];
  List<QuizOption> _currentOptions = const [];

  PronunciationAccent _accent = UserPreferences.defaultPronunciationAccent;
  bool _showCatTree = UserPreferences.defaultShowCatTree;
  final Set<int> _starredWordIds = <int>{};
  bool _togglingStar = false;
  bool _navigatingChild = false;

  int? _selectedOptionIndex;
  bool? _selectedOptionCorrect;
  Timer? _choiceTimer;

  WordEntry? _lastClearedWord;
  int _sessionDurationSeconds = 0;
  final ForegroundStudyTimer _studyTimer = ForegroundStudyTimer();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _studyTimer.start();
    _initDrillSession();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _choiceTimer?.cancel();
    _stopWordAudio();
    _flushStudyDuration(pauseAfterFlush: true, notifyParent: false);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _studyTimer.onAppLifecycleStateChanged(state);
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _flushStudyDuration(pauseAfterFlush: true);
    }
  }

  void _flushStudyDuration({
    bool pauseAfterFlush = false,
    bool notifyParent = true,
  }) {
    final seconds = _studyTimer.flushSeconds(pauseAfterFlush: pauseAfterFlush);
    if (seconds <= 0) return;
    _sessionDurationSeconds += seconds;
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

  Future<void> _initDrillSession() async {
    _choiceTimer?.cancel();
    _stopWordAudio();
    _studyTimer.start();
    setState(() {
      _loading = true;
      _selectedOptionIndex = null;
      _selectedOptionCorrect = null;
      _lastClearedWord = null;
    });

    final engine = FocusedDrillEngine(words: widget.words);
    final wordIds =
        engine.pendingQueue.map((w) => w.id).toList(growable: false);

    PronunciationAccent accent = UserPreferences.defaultPronunciationAccent;
    bool showCatTree = UserPreferences.defaultShowCatTree;
    Set<int> starred = <int>{};
    List<WordEntry> fallbackPool = const [];

    try {
      final results = await Future.wait<Object?>([
        widget.repository.getPronunciationAccent(),
        widget.repository.getShowCatTree(),
        wordIds.isEmpty
            ? Future<Set<int>>.value(<int>{})
            : widget.repository.getNotebookWordIds(wordIds),
        widget.repository.analytics?.getRandomFallbackWords(limit: 32) ??
            Future<List<WordEntry>>.value(const []),
      ]);
      accent = results[0] as PronunciationAccent;
      showCatTree = results[1] as bool;
      starred = results[2] as Set<int>;
      fallbackPool = results[3] as List<WordEntry>;
    } catch (_) {
      // Fall back gracefully with defaults.
    }

    if (!mounted) return;
    setState(() {
      _accent = accent;
      _showCatTree = showCatTree;
      _starredWordIds
        ..clear()
        ..addAll(starred);
      _distractorPool = <WordEntry>[
        ...widget.words,
        ...fallbackPool,
      ];
      _engine = engine;
      _loading = false;
    });
    _prepareOptionsForCurrentWord();
  }

  void _prepareOptionsForCurrentWord() {
    final engine = _engine;
    final current = engine?.currentWord;
    if (engine == null || engine.showingDetail || current == null) {
      setState(() {
        _currentOptions = const [];
        _selectedOptionIndex = null;
        _selectedOptionCorrect = null;
      });
      return;
    }

    final options = QuizOptionBuilder.buildOptions(
      target: current,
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

  Future<void> _handleAccentChanged(PronunciationAccent nextAccent) async {
    if (_accent == nextAccent) return;
    AppHaptics.selectionClick();
    setState(() => _accent = nextAccent);
    try {
      await widget.repository.updatePronunciationAccent(nextAccent);
    } catch (_) {}
  }

  Future<void> _handleToggleAccentAndSpeak(WordEntry word) async {
    final nextAccent = _accent.toggled;
    await _handleAccentChanged(nextAccent);
    await _handleSpeak(word.word, language: nextAccent.ttsLanguage);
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
    final prev = _lastClearedWord;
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

  void _handleOptionTap(int index) {
    final engine = _engine;
    if (engine == null ||
        engine.showingDetail ||
        _selectedOptionIndex != null ||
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
      final detail = engine.submitAnswer(isCorrect: selected.isCorrect);
      if (detail.passed) {
        _lastClearedWord = detail.word;
      }
      setState(() {
        _selectedOptionIndex = null;
        _selectedOptionCorrect = null;
      });
      _autoPlayDetailWord(detail.word);
    });
  }

  void _handleRevealAnswer() {
    final engine = _engine;
    if (engine == null ||
        engine.showingDetail ||
        _selectedOptionIndex != null) {
      return;
    }
    AppHaptics.selectionClick();
    _choiceTimer?.cancel();
    final detail = engine.submitAnswer(isCorrect: false);
    setState(() {
      _selectedOptionIndex = null;
      _selectedOptionCorrect = null;
    });
    _autoPlayDetailWord(detail.word);
  }

  void _handleRecallFallback({required bool recognized}) {
    final engine = _engine;
    if (engine == null || engine.showingDetail) return;
    AppHaptics.selectionClick();
    final detail = engine.submitAnswer(isCorrect: recognized);
    if (detail.passed) {
      _lastClearedWord = detail.word;
    }
    setState(() {});
    _autoPlayDetailWord(detail.word);
  }

  void _handleAdvanceFromDetail() {
    final engine = _engine;
    if (engine == null || !engine.showingDetail) return;
    _stopWordAudio();
    AppHaptics.selectionClick();
    engine.advanceFromDetail();

    if (engine.isFinished) {
      _flushStudyDuration(pauseAfterFlush: true);
      setState(() {
        _currentOptions = const [];
      });
    } else {
      _prepareOptionsForCurrentWord();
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

  static const double _catTreeSafeRightInset = 88.0;
  static const double _catTreeTopOffset = -14.0;

  Widget _wrapCardWithCatTree({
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
          right: 12,
          child: SleepingCatWidget(key: catKey),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    final engine = _engine;
    final hasSession = engine != null && engine.totalInitialWords > 0;
    final isShowingSummary = hasSession && engine.isFinished;
    final activeWord = engine?.activeDetail?.word ?? engine?.currentWord;
    final isStarred =
        activeWord != null && _starredWordIds.contains(activeWord.id);

    return Scaffold(
      key: const Key('focused_drill_screen'),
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
                    backButtonKey: const Key('focused_drill_back_btn'),
                    onBack: () {
                      _stopWordAudio();
                      _flushStudyDuration(pauseAfterFlush: true);
                      Navigator.of(context).pop();
                    },
                    progressTextKey: const Key('focused_drill_progress_text'),
                    progressText: (!_loading && hasSession && !isShowingSummary)
                        ? '${engine.clearedCount}/${engine.totalInitialWords}'
                        : null,
                    prevWordButtonKey: const Key('focused_drill_prev_word_btn'),
                    showPrevWordButton:
                        !_loading && hasSession && !isShowingSummary,
                    canOpenPrevWord: _lastClearedWord != null,
                    onOpenPrevWord: _handleOpenPrevWord,
                    starButtonKey: const Key('focused_drill_star_btn'),
                    showStarButton:
                        !_loading && activeWord != null && !isShowingSummary,
                    isStarred: isStarred,
                    onToggleStar: activeWord != null
                        ? () => _handleToggleStar(activeWord)
                        : null,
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

    final engine = _engine;
    if (engine == null || engine.totalInitialWords == 0) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const GeminiStarEmblem(size: 36, glowIntensity: 0.9),
              const SizedBox(height: 14),
              Text(
                '暂无可突击的词条',
                style: TextStyle(
                  color: theme.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 20),
              OutlinedButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('返回'),
              ),
            ],
          ),
        ),
      );
    }

    if (engine.showingDetail && engine.activeDetail != null) {
      return _buildDetailState(engine.activeDetail!, theme);
    }

    if (engine.isFinished) {
      return _buildSummaryState(engine, theme);
    }

    return _buildQuizCard(engine.currentWord!, theme);
  }

  Widget _buildQuizCard(WordEntry word, AppThemePack theme) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final resolved = resolveWordPhonetic(word, _accent);
    final hasChoices = _currentOptions.length >= 2;

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(22, 14, 22, 24 + bottomInset),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: math.max(0.0, constraints.maxHeight - 38 - bottomInset),
            ),
            child: _wrapCardWithCatTree(
              catKey: const Key('focused_drill_sleeping_cat'),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: theme.accentPrimary.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(
                            color: theme.accentSoft.withValues(alpha: 0.3),
                            width: 0.8,
                          ),
                        ),
                        child: Text(
                          widget.title,
                          style: TextStyle(
                            color: theme.accentSoft,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Padding(
                        padding: EdgeInsets.only(
                          right: _showCatTree ? _catTreeSafeRightInset : 0,
                        ),
                        child: Text(
                          word.word,
                          key: const Key('focused_drill_headword'),
                          style: TextStyle(
                            color: theme.textPrimary,
                            fontSize: resolveStudyHeadwordFontSize(
                              word.word,
                              compact: _showCatTree,
                            ),
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.2,
                            height: 1.15,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      StudyPhoneticRow(
                        displayAccent: resolved.displayAccent,
                        phonetic: resolved.phonetic,
                        onToggleAccentAndSpeak: () =>
                            _handleToggleAccentAndSpeak(word),
                        onSpeak: () => _handleSpeak(
                          word.word,
                          language: resolved.displayAccent.ttsLanguage,
                        ),
                      ),
                      if (!hasChoices) ...[
                        const SizedBox(height: 28),
                        const StudyBlurredBars(),
                      ],
                    ],
                  ),
                  const SizedBox(height: 24),
                  if (hasChoices)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < _currentOptions.length; i++) ...[
                          if (i > 0) const SizedBox(height: 12),
                          StudyChoiceOptionCard(
                            key: Key('focused_drill_option_$i'),
                            translation: _currentOptions[i].translation,
                            visualState: _optionVisualState(i),
                            onTap: _selectedOptionIndex == null
                                ? () => _handleOptionTap(i)
                                : null,
                          ),
                        ],
                        const SizedBox(height: 14),
                        StudyUnderlineActionButton(
                          key: const Key('focused_drill_reveal_btn'),
                          label: '看答案',
                          indicatorColor: studyErrorCoral,
                          filledSurface: false,
                          onTap: _selectedOptionIndex == null
                              ? _handleRevealAnswer
                              : null,
                        ),
                      ],
                    )
                  else
                    Row(
                      children: [
                        Expanded(
                          child: StudyUnderlineActionButton(
                            key: const Key('focused_drill_know_btn'),
                            label: '认识',
                            indicatorColor: theme.successColor,
                            onTap: () =>
                                _handleRecallFallback(recognized: true),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: StudyUnderlineActionButton(
                            key: const Key('focused_drill_forgot_btn'),
                            label: '不认识',
                            indicatorColor: studyErrorCoral,
                            onTap: () =>
                                _handleRecallFallback(recognized: false),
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

  Widget _buildDetailState(
    FocusedDrillDetailState detail,
    AppThemePack theme,
  ) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final statusText = detail.passed
        ? '本词已攻克，移出本轮突击队列'
        : '已放回队尾巩固，稍后再次检验';
    final statusColor = detail.passed ? theme.successColor : theme.warningColor;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            key: const Key('focused_drill_detail_scroll_view'),
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                  child: Text(
                    statusText,
                    key: const Key('focused_drill_detail_status'),
                    style: TextStyle(
                      color: statusColor,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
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
            key: const Key('focused_drill_next_btn'),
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

  Widget _buildSummaryState(FocusedDrillEngine engine, AppThemePack theme) {
    final durationMinutes =
        StudyStatsAggregator.secondsToMinutes(_sessionDurationSeconds);

    return Center(
      child: SingleChildScrollView(
        key: const Key('focused_drill_summary_view'),
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Center(
                child: HakimiAvatarSlot(
                  variant: HakimiSpriteVariant.boxCheer,
                  width: 132,
                  height: 148,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                '专项突击完成',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: theme.textPrimary,
                  fontSize: 23,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '本轮突击已全部攻克，且未占用每日新学与复习计划额度',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: theme.textSecondary,
                  fontSize: 13.5,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 24),
              StarryGlassCard(
                borderRadius: 20,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
                child: Row(
                  children: [
                    Expanded(
                      child: _DrillSummaryMetric(
                        label: '本轮攻克',
                        value: '${engine.clearedCount}',
                        unit: '词',
                        accent: theme.accentSoft,
                      ),
                    ),
                    Container(
                      width: 1,
                      height: 30,
                      color: theme.borderSubtle,
                    ),
                    Expanded(
                      child: _DrillSummaryMetric(
                        label: '回炉巩固',
                        value: '${engine.totalWrongAttempts}',
                        unit: '次',
                        accent: theme.warningColor,
                      ),
                    ),
                    Container(
                      width: 1,
                      height: 30,
                      color: theme.borderSubtle,
                    ),
                    Expanded(
                      child: _DrillSummaryMetric(
                        label: '专注时长',
                        value: '$durationMinutes',
                        unit: '分',
                        accent: theme.accentSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 26),
              FilledButton(
                key: const Key('focused_drill_restart_btn'),
                onPressed: _initDrillSession,
                style: FilledButton.styleFrom(
                  backgroundColor: theme.accentPrimary,
                  foregroundColor: theme.onAccentPrimary,
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: const Text(
                  '再刷一轮',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                key: const Key('focused_drill_done_btn'),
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
                  '返回词表',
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

class _DrillSummaryMetric extends StatelessWidget {
  const _DrillSummaryMetric({
    required this.label,
    required this.value,
    required this.unit,
    required this.accent,
  });

  final String label;
  final String value;
  final String unit;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              value,
              style: TextStyle(
                color: accent,
                fontSize: 22,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(width: 2),
            Text(
              unit,
              style: TextStyle(
                color: theme.textSecondary,
                fontSize: 12,
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Text(
          label,
          style: TextStyle(
            color: theme.textMuted,
            fontSize: 11.5,
          ),
        ),
      ],
    );
  }
}
