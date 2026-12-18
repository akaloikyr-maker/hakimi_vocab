import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models/user_data_models.dart';
import '../models/vocab_models.dart';
import '../services/audio_manager.dart';
import '../services/study_engine.dart';
import '../services/vocab_repository.dart';
import '../theme/app_theme.dart';
import '../utils/app_haptics.dart';
import '../widgets/hakimi_mascot.dart';
import '../widgets/native_spelling_view.dart';
import '../widgets/study_session_components.dart';
import '../widgets/word_detail_content.dart';
import 'word_detail_screen.dart';

/// Optional post-session native-keyboard spelling practice screen powered by
/// [OptionalSpellingEngine].
///
/// Reuses the batch of words completed in a Learn or Review session:
/// - `exactMatch` flashes green, plays pronunciation, and advances.
/// - `tolerantMatch` highlights the single typo in amber alongside the correct
///   spelling and waits for "记住了，继续".
/// - `mismatch` or "看答案" flashes red and opens minimalist [WordDetailContent];
///   tapping "下一词" resumes while the engine re-inserts the missed word 6..7
///   slots later until every word passes.
class SpellingPracticeScreen extends StatefulWidget {
  const SpellingPracticeScreen({
    super.key,
    required this.words,
    required this.repository,
    this.initialAccent = UserPreferences.defaultPronunciationAccent,
    this.onDataMutated,
    this.onSpeak,
    this.random,
    this.exactAdvanceDelay = const Duration(milliseconds: 520),
    this.mismatchDelay = const Duration(milliseconds: 280),
  });

  final List<WordEntry> words;
  final VocabRepository repository;
  final PronunciationAccent initialAccent;
  final VoidCallback? onDataMutated;
  final WordSpeakCallback? onSpeak;
  final math.Random? random;
  final Duration exactAdvanceDelay;
  final Duration mismatchDelay;

  @override
  State<SpellingPracticeScreen> createState() => _SpellingPracticeScreenState();
}

class _SpellingPracticeScreenState extends State<SpellingPracticeScreen> {
  late OptionalSpellingEngine _engine;
  late PronunciationAccent _accent;
  final Set<int> _starredWordIds = <int>{};
  bool _togglingStar = false;
  bool _navigatingRelated = false;

  // Holds the item currently rendered in NativeSpellingView so exact/tolerant
  // inline feedback stays pinned to the just-submitted word even after the
  // engine pops it from its queue.
  OptionalSpellingItem? _displayedItem;
  int _attemptSerial = 0;

  WordEntry? _detailWord;

  @override
  void initState() {
    super.initState();
    _accent = widget.initialAccent;
    _engine = OptionalSpellingEngine(
      words: widget.words,
      random: widget.random,
    );
    _displayedItem = _engine.currentItem;
    _loadStarredStates();
  }

  Future<void> _loadStarredStates() async {
    final ids = widget.words.map((w) => w.id).toList(growable: false);
    if (ids.isEmpty) return;
    try {
      final starred = await widget.repository.getNotebookWordIds(ids);
      if (!mounted) return;
      setState(() {
        _starredWordIds
          ..clear()
          ..addAll(starred);
      });
    } catch (_) {
      // Non-critical metadata lookup failure.
    }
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

  Future<void> _handleAccentChanged(PronunciationAccent nextAccent) async {
    if (_accent == nextAccent) return;
    AppHaptics.selectionClick();
    setState(() {
      _accent = nextAccent;
    });
    try {
      await widget.repository.updatePronunciationAccent(nextAccent);
    } catch (_) {
      // Ignore transient preference write error.
    }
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

  SpellingEvaluation _handleEvaluate(
    String userInput, {
    required bool isReveal,
  }) {
    final outcome = isReveal
        ? _engine.submitRevealAnswer()
        : _engine.submitSpelling(userInput);
    return outcome.evaluation;
  }

  void _handleFinishedFeedback(
    String userInput,
    SpellingEvaluation evaluation,
  ) {
    if (!mounted) return;
    if (evaluation.isMismatch) {
      final missedWord = _displayedItem?.word;
      setState(() {
        _detailWord = missedWord;
      });
      return;
    }

    setState(() {
      _attemptSerial++;
      _displayedItem = _engine.currentItem;
    });
  }

  void _handleDismissDetail() {
    AppHaptics.selectionClick();
    setState(() {
      _detailWord = null;
      _attemptSerial++;
      _displayedItem = _engine.currentItem;
    });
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

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    final isShowingSummary =
        _detailWord == null && _displayedItem == null && _engine.isFinished;
    final activeWord = _detailWord ?? _displayedItem?.word;
    final isStarred =
        activeWord != null && _starredWordIds.contains(activeWord.id);

    return Scaffold(
      key: const Key('spelling_practice_screen'),
      backgroundColor: theme.bgVoid,
      resizeToAvoidBottomInset: true,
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
                    backButtonKey: const Key('spelling_back_btn'),
                    onBack: () => Navigator.of(context).pop(),
                    progressTextKey: const Key('spelling_progress_text'),
                    progressText: !isShowingSummary &&
                            _engine.totalInitialWords > 0
                        ? '${_engine.passedWordCount}/${_engine.totalInitialWords}'
                        : null,
                    starButtonKey: const Key('spelling_star_btn'),
                    showStarButton: activeWord != null && !isShowingSummary,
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
    if (_detailWord != null) {
      return _buildDetailView(_detailWord!, theme);
    }

    if (_engine.totalInitialWords == 0 ||
        (_displayedItem == null && _engine.isFinished)) {
      return _buildCompletedView(theme);
    }

    final item = _displayedItem!;
    return NativeSpellingView(
      key: ValueKey<String>(
        'optional_spelling_${item.word.id}_$_attemptSerial',
      ),
      entry: item.word,
      puzzle: item.puzzle,
      accent: _accent,
      onAccentChanged: _handleAccentChanged,
      onSpeak: _handleSpeak,
      onEvaluate: _handleEvaluate,
      onFinishedFeedback: _handleFinishedFeedback,
      exactAdvanceDelay: widget.exactAdvanceDelay,
      mismatchDelay: widget.mismatchDelay,
    );
  }

  Widget _buildDetailView(WordEntry word, AppThemePack theme) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            key: const Key('spelling_detail_scroll_view'),
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                  child: Text(
                    '拼写未通过 · 已安排稍后重练',
                    key: const Key('spelling_detail_caption'),
                    style: TextStyle(
                      color: studyErrorCoral.withValues(alpha: 0.92),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                WordDetailContent(
                  entry: word,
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
            key: const Key('spelling_detail_next_btn'),
            onPressed: _handleDismissDetail,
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

  Widget _buildCompletedView(AppThemePack theme) {
    return Center(
      child: SingleChildScrollView(
        key: const Key('spelling_completed_view'),
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Center(
                child: HakimiAvatarSlot(
                  variant: HakimiSpriteVariant.boxCheer,
                  width: 128,
                  height: 144,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                '本轮拼写已全部通关',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: theme.textPrimary,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                theme.spellingCompletedSubtitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: theme.textSecondary,
                  fontSize: 13.5,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 24),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 18,
                ),
                decoration: BoxDecoration(
                  color: theme.surfaceCard.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.06),
                    width: 0.8,
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _SpellingStatColumn(
                        label: '全部拼通',
                        value: '${_engine.passedWordCount}',
                        accent: theme.successColor,
                      ),
                    ),
                    Container(
                      width: 1,
                      height: 28,
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                    Expanded(
                      child: _SpellingStatColumn(
                        label: '精准全对',
                        value: '${_engine.exactMatchCount}',
                        accent: theme.accentSoft,
                      ),
                    ),
                    Container(
                      width: 1,
                      height: 28,
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                    Expanded(
                      child: _SpellingStatColumn(
                        label: '容错通过',
                        value: '${_engine.tolerantMatchCount}',
                        accent: theme.warningColor,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 28),
              FilledButton(
                key: const Key('spelling_finish_back_btn'),
                onPressed: () => Navigator.of(context).pop(),
                style: FilledButton.styleFrom(
                  backgroundColor: theme.accentPrimary,
                  foregroundColor: theme.onAccentPrimary,
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: const Text(
                  '完成返回',
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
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

class _SpellingStatColumn extends StatelessWidget {
  const _SpellingStatColumn({
    required this.label,
    required this.value,
    required this.accent,
  });

  final String label;
  final String value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: TextStyle(
            color: accent,
            fontSize: 23,
            fontWeight: FontWeight.w700,
            height: 1.0,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: TextStyle(
            color: theme.textMuted,
            fontSize: 12,
          ),
        ),
      ],
    );
  }
}
