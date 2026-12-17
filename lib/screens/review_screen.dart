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
import 'word_detail_screen.dart';

/// Distraction-free 5-stage (+ long-cycle) spaced-repetition review screen
/// powered by [ReviewSessionEngine]:
/// - Default recall card: large headword + single preferred phonetic + optional
///   English-only example sentence hint + 3 direct ratings (`忘记` / `模糊` / `认识`).
/// - Every rating persists immediately via `submitWordReview` and reveals
///   [WordDetailContent] with a concise schedule status line and `下一词` button.
/// - `模糊` / `忘记` automatically schedule an in-session [ScrambledSpellingView]
///   reinforcement card (`拼写加固`).
class ReviewScreen extends StatefulWidget {
  const ReviewScreen({
    super.key,
    required this.repository,
    this.onDataMutated,
    this.onSpeak,
    this.random,
    this.now,
  });

  final VocabRepository repository;
  final VoidCallback? onDataMutated;
  final WordSpeakCallback? onSpeak;
  final math.Random? random;
  final DateTime? now;

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  static const Color _errorCoral = Color(0xFFF87171);

  bool _loading = true;
  String? _errorMessage;

  ReviewSessionEngine? _engine;
  int _deferredCount = 0;
  int _reviewedTodayCount = 0;
  int _streakDays = 0;

  PronunciationAccent _accent = UserPreferences.defaultPronunciationAccent;
  final Set<int> _starredWordIds = <int>{};
  bool _togglingStar = false;
  bool _persistingStep = false;

  bool _sentenceHintExpanded = false;
  int _spellingAttemptCounter = 0;

  WordEntry? _detailWord;
  String? _detailStatusText;
  Color _detailStatusColor = HakimiColors.starCyan;
  bool _navigatingRelated = false;

  @override
  void initState() {
    super.initState();
    _loadSession();
  }

  Future<void> _loadSession() async {
    setState(() {
      _loading = true;
      _errorMessage = null;
      _detailWord = null;
      _detailStatusText = null;
      _sentenceHintExpanded = false;
    });

    try {
      final results = await Future.wait<Object?>([
        widget.repository.loadHomeDashboard(),
        widget.repository.getPronunciationAccent(),
      ]);
      final dashboard = results[0] as HomeDashboardData;
      final accent = results[1] as PronunciationAccent;

      final batch = await widget.repository.fetchTodayReviewQueue(
        dashboard.currentBook.id,
        dashboard.dailyReviewCap,
        now: widget.now,
      );

      final wordIds =
          batch.items.map((item) => item.word.id).toList(growable: false);
      final starred = wordIds.isEmpty
          ? <int>{}
          : await widget.repository.getNotebookWordIds(wordIds);

      if (!mounted) return;

      final engine = ReviewSessionEngine(items: batch.items);

      setState(() {
        _deferredCount = batch.deferredCount;
        _reviewedTodayCount = batch.reviewedTodayCount;
        _streakDays = dashboard.checkedInStreak;
        _accent = accent;
        _starredWordIds
          ..clear()
          ..addAll(starred);
        _engine = engine;
        _loading = false;
      });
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
      // Ignore transient preference write failure.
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
        current.progress.status.isMastered) {
      return;
    }

    _persistingStep = true;
    HapticFeedback.lightImpact();

    try {
      final outcome = engine.skipCurrentAsMastered();
      await widget.repository.markWordMastered(
        outcome.word.id,
        now: widget.now,
      );
      widget.onDataMutated?.call();
      if (!mounted) return;

      setState(() {
        _sentenceHintExpanded = false;
      });
      if (engine.isFinished) {
        await _refreshSummaryStats();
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
        current.phase != ReviewCardPhase.recall ||
        _persistingStep) {
      return;
    }

    _persistingStep = true;
    HapticFeedback.selectionClick();

    try {
      final stepOutcome = engine.submitRecallRating(rating, now: widget.now);
      final dbOutcome = await widget.repository.submitWordReview(
        stepOutcome.word.id,
        rating,
        now: widget.now,
      );
      widget.onDataMutated?.call();
      if (!mounted) return;

      final (statusText, statusColor) = _formatScheduleStatus(
        rating: rating,
        outcome: dbOutcome,
      );

      setState(() {
        _sentenceHintExpanded = false;
        _detailWord = stepOutcome.word;
        _detailStatusText = statusText;
        _detailStatusColor = statusColor;
      });
    } finally {
      _persistingStep = false;
    }
  }

  (String, Color) _formatScheduleStatus({
    required ReviewRating rating,
    required ReviewScheduleOutcome outcome,
  }) {
    switch (rating) {
      case ReviewRating.know:
        if (outcome.promotedToMastered) {
          return (
            '已计入掌握 · ${outcome.intervalDays} 天后复查',
            HakimiColors.successMint,
          );
        }
        if (outcome.progress.status.isMastered) {
          return (
            '长期巩固中 · ${outcome.intervalDays} 天后复查',
            HakimiColors.successMint,
          );
        }
        return (
          '已升至 ${outcome.intervalDays} 天后复查',
          HakimiColors.starCyan,
        );
      case ReviewRating.vague:
        if (outcome.demotedFromMastered) {
          return ('已打回巩固，稍后将插播拼写加固', HakimiColors.warmAmber);
        }
        return ('稍后将插播拼写加固 · 明日复查', HakimiColors.warmAmber);
      case ReviewRating.forgot:
        if (outcome.demotedFromMastered) {
          return ('已打回巩固，稍后将插播拼写加固', _errorCoral);
        }
        return ('稍后将插播拼写加固 · 明日重学巩固', _errorCoral);
    }
  }

  Future<void> _handleReinforcementSpellingCompleted(
    String userInput,
    SpellingEvaluation evaluation,
  ) async {
    final engine = _engine;
    if (engine == null || _persistingStep) return;

    final outcome = engine.submitReinforcementSpelling(userInput);
    _spellingAttemptCounter++;

    if (!outcome.completedInSession) {
      setState(() {
        _detailWord = outcome.word;
        _detailStatusText = '拼写未通过，稍后将再次加固';
        _detailStatusColor = _errorCoral;
      });
      return;
    }

    setState(() {
      _sentenceHintExpanded = false;
    });

    if (engine.isFinished) {
      await _refreshSummaryStats();
    }
  }

  Future<void> _handleDismissDetailCard() async {
    HapticFeedback.selectionClick();
    final engine = _engine;
    setState(() {
      _detailWord = null;
      _detailStatusText = null;
      _sentenceHintExpanded = false;
    });
    if (engine != null && engine.isFinished) {
      await _refreshSummaryStats();
    }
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const Key('review_screen'),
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
    final isShowingSummary =
        hasSession && engine.isFinished && _detailWord == null;
    final activeWord = _detailWord ?? currentItem?.word;
    final isStarred =
        activeWord != null && _starredWordIds.contains(activeWord.id);
    final showSlash = !_loading &&
        _detailWord == null &&
        currentItem != null &&
        !currentItem.progress.status.isMastered &&
        !isShowingSummary;

    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 6, 10, 4),
      child: Row(
        children: [
          IconButton(
            key: const Key('review_back_btn'),
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(
              Icons.arrow_back_ios_new_rounded,
              size: 19,
              color: HakimiColors.textPrimary,
            ),
            tooltip: '返回',
          ),
          if (!_loading && hasSession && !isShowingSummary)
            Text(
              '${engine.remainingCardCount}/${engine.totalInitialWords}',
              key: const Key('review_progress_text'),
              style: const TextStyle(
                color: HakimiColors.textSecondary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          const Spacer(),
          if (!_loading && activeWord != null && !isShowingSummary)
            IconButton(
              key: const Key('review_star_btn'),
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
              key: const Key('review_slash_btn'),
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
        kind: StudySummaryKind.review,
        completedCount: engine.completedWordCount,
        slashedCount: engine.slashedWordCount,
        streakDays: _streakDays,
        deferredReviewCount: _deferredCount,
        onReturnHome: () => Navigator.of(context).pop(),
      );
    }

    final currentItem = engine.currentItem!;
    if (currentItem.phase == ReviewCardPhase.spellingReinforcement) {
      return ScrambledSpellingView(
        key: ValueKey<String>(
          'review_spelling_${currentItem.word.id}_$_spellingAttemptCounter',
        ),
        entry: currentItem.word,
        accent: _accent,
        onSpeak: _handleSpeak,
        badgeText: '拼写加固',
        random: widget.random,
        onCompleted: _handleReinforcementSpellingCompleted,
      );
    }

    return _buildRecallCard(currentItem);
  }

  Widget _buildRecallCard(ReviewSessionItem item) {
    final word = item.word;
    final resolved = _resolvePhonetic(word);
    final orderedSentences = selectOrderedSentences(word);
    final hintSentence =
        orderedSentences.isNotEmpty ? orderedSentences.first : null;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(22, 16, 22, 26 + bottomInset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Spacer(flex: 2),
          Text(
            word.word,
            key: const Key('review_recall_word'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: HakimiColors.textPrimary,
              fontSize: 36,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.3,
              height: 1.15,
            ),
          ),
          const SizedBox(height: 12),
          Center(
            child: _ReviewPhoneticLine(
              displayAccent: resolved.displayAccent,
              phonetic: resolved.phonetic,
              onToggleAccent: () => _handleAccentChanged(_accent.toggled),
              onSpeak: () => _handleSpeak(
                word.word,
                language: resolved.displayAccent.ttsLanguage,
              ),
            ),
          ),
          const SizedBox(height: 30),
          if (hintSentence != null)
            Center(
              child: _sentenceHintExpanded
                  ? _EnglishOnlySentenceHint(
                      key: const Key('review_sentence_hint_text'),
                      sentenceEn: hintSentence.en,
                      highlightRegex: buildWordHighlightRegExp(
                        word.word,
                        exchangeItems: word.exchangeItems,
                      ),
                      onSpeak: () => _handleSpeak(
                        hintSentence.en,
                        language: resolved.displayAccent.ttsLanguage,
                      ),
                    )
                  : TextButton(
                      key: const Key('review_sentence_hint_btn'),
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        setState(() {
                          _sentenceHintExpanded = true;
                        });
                      },
                      style: TextButton.styleFrom(
                        foregroundColor:
                            HakimiColors.textSecondary.withValues(alpha: 0.85),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                      ),
                      child: const Text(
                        '查看例句提示',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
            ),
          const Spacer(flex: 3),
          Row(
            children: [
              Expanded(
                child: _RecallRatingButton(
                  key: const Key('review_btn_forgot'),
                  label: ReviewRating.forgot.label,
                  accentColor: _errorCoral,
                  onTap: _persistingStep
                      ? null
                      : () => _handleRecallRating(ReviewRating.forgot),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _RecallRatingButton(
                  key: const Key('review_btn_vague'),
                  label: ReviewRating.vague.label,
                  accentColor: HakimiColors.warmAmber,
                  onTap: _persistingStep
                      ? null
                      : () => _handleRecallRating(ReviewRating.vague),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _RecallRatingButton(
                  key: const Key('review_btn_know'),
                  label: ReviewRating.know.label,
                  accentColor: HakimiColors.successMint,
                  onTap: _persistingStep
                      ? null
                      : () => _handleRecallRating(ReviewRating.know),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDetailState(WordEntry word) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return SingleChildScrollView(
      key: const Key('review_detail_scroll_view'),
      padding: EdgeInsets.fromLTRB(18, 4, 18, 28 + bottomInset),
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
            entry: word,
            accent: _accent,
            onAccentChanged: _handleAccentChanged,
            onSpeak: _handleSpeak,
            onWordTap: _handleRelatedWordTap,
            bottomActionBar: FilledButton(
              key: const Key('review_detail_next_btn'),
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
                style: const TextStyle(
                  color: HakimiColors.textPrimary,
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
                style: const TextStyle(
                  color: HakimiColors.textSecondary,
                  fontSize: 13.5,
                  height: 1.55,
                ),
              ),
              const SizedBox(height: 28),
              OutlinedButton(
                key: const Key('review_empty_home_btn'),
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

class _ReviewPhoneticLine extends StatelessWidget {
  const _ReviewPhoneticLine({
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
            key: const Key('review_accent_toggle'),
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
            key: const Key('review_phonetic_speak'),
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

class _EnglishOnlySentenceHint extends StatelessWidget {
  const _EnglishOnlySentenceHint({
    super.key,
    required this.sentenceEn,
    required this.highlightRegex,
    required this.onSpeak,
  });

  final String sentenceEn;
  final RegExp? highlightRegex;
  final VoidCallback onSpeak;

  List<InlineSpan> _buildSpans() {
    const baseStyle = TextStyle(
      color: HakimiColors.textSecondary,
      fontSize: 15,
      height: 1.55,
    );
    const highlightStyle = TextStyle(
      color: HakimiColors.softLavender,
      fontSize: 15,
      fontWeight: FontWeight.w600,
      height: 1.55,
    );

    final regex = highlightRegex;
    if (regex == null) {
      return [TextSpan(text: sentenceEn, style: baseStyle)];
    }

    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final match in regex.allMatches(sentenceEn)) {
      if (match.start > cursor) {
        spans.add(
          TextSpan(
            text: sentenceEn.substring(cursor, match.start),
            style: baseStyle,
          ),
        );
      }
      spans.add(
        TextSpan(
          text: sentenceEn.substring(match.start, match.end),
          style: highlightStyle,
        ),
      );
      cursor = match.end;
    }
    if (cursor < sentenceEn.length) {
      spans.add(
        TextSpan(
          text: sentenceEn.substring(cursor),
          style: baseStyle,
        ),
      );
    }
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onSpeak,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Text.rich(
          TextSpan(children: _buildSpans()),
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}

class _RecallRatingButton extends StatelessWidget {
  const _RecallRatingButton({
    super.key,
    required this.label,
    required this.accentColor,
    required this.onTap,
  });

  final String label;
  final Color accentColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        splashColor: accentColor.withValues(alpha: 0.16),
        child: Ink(
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(
            color: HakimiColors.surfaceCard.withValues(alpha: 0.78),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: accentColor.withValues(alpha: 0.34),
              width: 1.0,
            ),
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: accentColor,
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
