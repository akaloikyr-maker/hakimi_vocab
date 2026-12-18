import 'dart:math' as math;

import '../models/user_data_models.dart';
import '../models/vocab_models.dart';

// =============================================================================
// 1. 5-Stage + Long-Cycle Never-Disappearing Spaced Repetition Scheduler
// =============================================================================

/// User recall feedback during spaced-repetition review sessions.
enum ReviewRating {
  know('认识'),
  vague('模糊'),
  forgot('不认识');

  const ReviewRating(this.label);

  final String label;

  static ReviewRating? fromName(String? raw) {
    return switch (raw?.trim()) {
      'know' => ReviewRating.know,
      'vague' => ReviewRating.vague,
      'forgot' => ReviewRating.forgot,
      _ => null,
    };
  }
}

/// Result of applying [SpacedRepetitionScheduler.scheduleReview] to a word.
class ReviewScheduleOutcome {
  const ReviewScheduleOutcome({
    required this.progress,
    required this.rating,
    required this.previousStage,
    required this.nextStage,
    required this.intervalDays,
    required this.needsSpellingReinforcement,
    required this.demotedFromMastered,
    required this.promotedToMastered,
  });

  final WordProgress progress;
  final ReviewRating rating;
  final int previousStage;
  final int nextStage;
  final int intervalDays;

  /// `true` when [rating] is [ReviewRating.vague] or [ReviewRating.forgot],
  /// signaling the active review session to schedule a spelling reinforcement card.
  final bool needsSpellingReinforcement;

  /// `true` when a previously mastered word was demoted back to `learning`.
  final bool demotedFromMastered;

  /// `true` when a `learning` word crossed the 15-day stage into `mastered`.
  final bool promotedToMastered;
}

/// Prioritized and capped slice of due review progress rows for a given day.
class PrioritizedReviewBatch {
  const PrioritizedReviewBatch({
    required this.totalDueCount,
    required this.items,
    required this.deferredCount,
    required this.dailyReviewCap,
    required this.alreadyReviewedToday,
  });

  final int totalDueCount;
  final List<WordProgress> items;
  final int deferredCount;
  final int dailyReviewCap;
  final int alreadyReviewedToday;

  int get cappedCount => items.length;
}

/// Pure Dart spaced-repetition scheduler implementing a 5-stage active learning
/// ladder followed by an indefinite long-cycle retention loop so no word ever
/// disappears permanently from the review pool.
class SpacedRepetitionScheduler {
  const SpacedRepetitionScheduler._();

  /// Stage interval table (in calendar days) for `stage = 1..9`.
  ///
  /// - Stages 1..5 (`1, 2, 4, 7, 15` days): `learning`
  /// - Stages 6..9 (`30, 60, 120, 180` days): `mastered` long-cycle maintenance
  static const List<int> stageIntervalDays = <int>[
    1,
    2,
    4,
    7,
    15,
    30,
    60,
    120,
    180,
  ];

  static const int minStage = 1;
  static const int maxStage = 9;

  /// Crossing stage 5 (15 days) into stage 6 (30 days) promotes a word to `mastered`.
  static const int masteredStageThreshold = 6;

  /// Returns the review interval (days) for [stage], clamped to `1..9`.
  static int intervalDaysForStage(int stage) {
    final clamped = stage.clamp(minStage, maxStage);
    return stageIntervalDays[clamped - 1];
  }

  /// Formats [date] as `YYYY-MM-DD` in its own time zone representation.
  static String formatCalendarDate(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Returns `00:00:00.000` of [date]'s calendar day, preserving UTC/local kind.
  static DateTime startOfCalendarDay(DateTime date) {
    return date.isUtc
        ? DateTime.utc(date.year, date.month, date.day)
        : DateTime(date.year, date.month, date.day);
  }

  /// Returns `00:00:00.000` of the calendar day [days] after [from].
  static DateTime nextMidnightAfterDays(DateTime from, int days) {
    return from.isUtc
        ? DateTime.utc(from.year, from.month, from.day + days)
        : DateTime(from.year, from.month, from.day + days);
  }

  /// Returns `23:59:59.999` of [date]'s calendar day.
  static DateTime endOfCalendarDay(DateTime date) {
    return nextMidnightAfterDays(date, 1)
        .subtract(const Duration(milliseconds: 1));
  }

  /// Transitions a newly learned word after passing all 3 Learn stages:
  /// - `stage = 1`
  /// - `status = WordLearningStatus.learning`
  /// - `nextReviewAt = tomorrow 00:00` (does not consume today's review quota)
  /// - `learnedDate = today (YYYY-MM-DD)` (preserving any prior first-learn date)
  static WordProgress completeNewWord({
    required int wordId,
    WordProgress? existing,
    DateTime? now,
  }) {
    final currentNow = now ?? DateTime.now();
    final todayStr = formatCalendarDate(currentNow);
    final nextReview = nextMidnightAfterDays(
      currentNow,
      intervalDaysForStage(minStage),
    );
    final preservedLearnedDate =
        (existing?.learnedDate != null && existing!.learnedDate!.isNotEmpty)
            ? existing.learnedDate
            : todayStr;

    return WordProgress(
      wordId: wordId,
      stability: intervalDaysForStage(minStage).toDouble(),
      difficulty: existing?.difficulty ?? 0.0,
      nextReviewAt: nextReview,
      reps: (existing?.reps ?? 0) + 1,
      lapseCount: existing?.lapseCount ?? 0,
      wrongCount: existing?.wrongCount ?? 0,
      stage: minStage,
      learnedDate: preservedLearnedDate,
      lastReviewedAt: existing?.lastReviewedAt,
      status: WordLearningStatus.learning,
      isStarred: existing?.isStarred ?? false,
      updatedAt: currentNow.toUtc(),
    );
  }

  /// Immediately marks a word as `mastered` ("一键斩词 / 太简单"):
  /// - `status = WordLearningStatus.mastered`
  /// - `stage = 6`
  /// - `nextReviewAt = 30 days later at 00:00` (retains long-cycle retention check)
  static WordProgress markMastered({
    required int wordId,
    WordProgress? existing,
    DateTime? now,
  }) {
    final currentNow = now ?? DateTime.now();
    final todayStr = formatCalendarDate(currentNow);
    final intervalDays = intervalDaysForStage(masteredStageThreshold);
    final nextReview = nextMidnightAfterDays(currentNow, intervalDays);
    final preservedLearnedDate =
        (existing?.learnedDate != null && existing!.learnedDate!.isNotEmpty)
            ? existing.learnedDate
            : todayStr;

    return WordProgress(
      wordId: wordId,
      stability: intervalDays.toDouble(),
      difficulty: existing?.difficulty ?? 0.0,
      nextReviewAt: nextReview,
      reps: (existing?.reps ?? 0) + 1,
      lapseCount: existing?.lapseCount ?? 0,
      wrongCount: existing?.wrongCount ?? 0,
      stage: masteredStageThreshold,
      learnedDate: preservedLearnedDate,
      lastReviewedAt: currentNow.toUtc(),
      status: WordLearningStatus.mastered,
      isStarred: existing?.isStarred ?? false,
      updatedAt: currentNow.toUtc(),
    );
  }

  /// Advances or demotes a word's spaced-repetition state based on [rating].
  static ReviewScheduleOutcome scheduleReview({
    required WordProgress current,
    required ReviewRating rating,
    DateTime? now,
  }) {
    final currentNow = now ?? DateTime.now();
    final effectiveStage = current.stage > 0
        ? current.stage.clamp(minStage, maxStage)
        : (current.status.isMastered ? masteredStageThreshold : minStage);
    final wasMastered = current.status.isMastered;

    late final int nextStage;
    late final WordLearningStatus nextStatus;
    late final int intervalDays;
    late final int nextLapseCount;
    late final int nextWrongCount;
    late final bool needsSpelling;

    switch (rating) {
      case ReviewRating.know:
        nextStage = math.min(effectiveStage + 1, maxStage);
        final reachedMastered =
            effectiveStage >= 5 || nextStage >= masteredStageThreshold;
        nextStatus = reachedMastered
            ? WordLearningStatus.mastered
            : WordLearningStatus.learning;
        intervalDays = intervalDaysForStage(nextStage);
        nextLapseCount = current.lapseCount;
        nextWrongCount = current.wrongCount;
        needsSpelling = false;
      case ReviewRating.vague:
        nextStage = math.max(minStage, effectiveStage - 2);
        nextStatus = WordLearningStatus.learning;
        intervalDays = 1;
        nextLapseCount = current.lapseCount;
        nextWrongCount = current.wrongCount + 1;
        needsSpelling = true;
      case ReviewRating.forgot:
        nextStage = minStage;
        nextStatus = WordLearningStatus.learning;
        intervalDays = 1;
        nextLapseCount = current.lapseCount + 1;
        nextWrongCount = current.wrongCount + 1;
        needsSpelling = true;
    }

    final nextReview = nextMidnightAfterDays(currentNow, intervalDays);
    final updated = current.copyWith(
      stability: intervalDays.toDouble(),
      nextReviewAt: nextReview,
      reps: current.reps + 1,
      lapseCount: nextLapseCount,
      wrongCount: nextWrongCount,
      stage: nextStage,
      lastReviewedAt: currentNow.toUtc(),
      status: nextStatus,
      updatedAt: currentNow.toUtc(),
    );

    return ReviewScheduleOutcome(
      progress: updated,
      rating: rating,
      previousStage: effectiveStage,
      nextStage: nextStage,
      intervalDays: intervalDays,
      needsSpellingReinforcement: needsSpelling,
      demotedFromMastered: wasMastered && nextStatus == WordLearningStatus.learning,
      promotedToMastered: !wasMastered && nextStatus == WordLearningStatus.mastered,
    );
  }

  /// Returns `true` if [progress] is due for review on [now]'s calendar day
  /// and was not newly learned today.
  static bool isDueForReview(
    WordProgress progress, {
    required DateTime now,
  }) {
    if (progress.status != WordLearningStatus.learning &&
        progress.status != WordLearningStatus.mastered) {
      return false;
    }
    final nextReview = progress.nextReviewAt;
    if (nextReview == null) return false;

    final todayStr = formatCalendarDate(now);
    if (progress.learnedDate != null && progress.learnedDate == todayStr) {
      return false;
    }

    final tomorrowMidnightUtcMs =
        nextMidnightAfterDays(now, 1).toUtc().millisecondsSinceEpoch;
    return nextReview.toUtc().millisecondsSinceEpoch < tomorrowMidnightUtcMs;
  }

  /// Filters due words, sorts strictly by:
  /// 1. Most overdue first (`nextReviewAt ASC`)
  /// 2. Lowest stage first (`stage ASC`)
  /// 3. Deterministic tie-breaker (`wordId ASC`)
  ///
  /// Then truncates by remaining daily cap (`dailyReviewCap - alreadyReviewedToday`),
  /// automatically deferring overflow items to subsequent days.
  static PrioritizedReviewBatch prioritizeDueReviews(
    Iterable<WordProgress> candidates, {
    required DateTime now,
    required int dailyReviewCap,
    int alreadyReviewedToday = 0,
  }) {
    final due = candidates
        .where((p) => isDueForReview(p, now: now))
        .toList(growable: true);

    due.sort((a, b) {
      final aMs = a.nextReviewAt!.toUtc().millisecondsSinceEpoch;
      final bMs = b.nextReviewAt!.toUtc().millisecondsSinceEpoch;
      final overdueCmp = aMs.compareTo(bMs);
      if (overdueCmp != 0) return overdueCmp;

      final stageCmp = a.stage.compareTo(b.stage);
      if (stageCmp != 0) return stageCmp;

      return a.wordId.compareTo(b.wordId);
    });

    final safeCap = math.max(0, dailyReviewCap);
    final safeReviewed = math.max(0, alreadyReviewedToday);
    final remainingQuota = math.max(0, safeCap - safeReviewed);
    final selected = due.take(remainingQuota).toList(growable: false);
    final deferred = math.max(0, due.length - selected.length);

    return PrioritizedReviewBatch(
      totalDueCount: due.length,
      items: List<WordProgress>.unmodifiable(selected),
      deferredCount: deferred,
      dailyReviewCap: safeCap,
      alreadyReviewedToday: safeReviewed,
    );
  }
}

// =============================================================================
// 2. 3-Stage New-Word Learning Queue Engine (LearnSessionEngine)
// =============================================================================

/// Strict three-stage progression for each newly learned word (v0.4.1):
/// - [stage1]: English word -> choose Chinese meaning (4 options; "看答案" = wrong)
/// - [stage2]: English-only context sentence recall (fallback to English-only phrase)
/// - [stage3]: Bare word final recognition judgment (no options, no context)
enum LearnStage {
  /// Stage 1: EN -> CN 4-choice quiz (including "看答案" treated as wrong).
  stage1(1, '看词选义'),

  /// Stage 2: English-only example sentence recall (falls back to English-only phrase).
  stage2(2, '语境例句回忆'),

  /// Stage 3: Bare word final judgment with no hints or options.
  stage3(3, '裸词终极判断');

  const LearnStage(this.stepNumber, this.label);

  final int stepNumber;
  final String label;

  // Compatibility aliases kept until Round 2 migrates UI screens.
  static const LearnStage enToCnChoice = stage1;
  static const LearnStage cnToEnChoice = stage2;
  static const LearnStage spelling = stage3;

  LearnStage? get next => switch (this) {
        LearnStage.stage1 => LearnStage.stage2,
        LearnStage.stage2 => LearnStage.stage3,
        LearnStage.stage3 => null,
      };

  static LearnStage? fromName(String? raw) {
    return switch (raw?.trim()) {
      'stage1' => LearnStage.stage1,
      'stage2' => LearnStage.stage2,
      'stage3' => LearnStage.stage3,
      _ => null,
    };
  }
}

/// Source kind of the English-only context prompt displayed in [LearnStage.stage2].
enum LearnContextPromptKind {
  sentence,
  phrase,
  none,
}

/// English-only context prompt for [LearnStage.stage2] (Chinese translation stripped).
class LearnContextPrompt {
  const LearnContextPrompt({
    required this.kind,
    required this.englishText,
  });

  final LearnContextPromptKind kind;
  final String englishText;

  bool get hasContext =>
      kind != LearnContextPromptKind.none && englishText.isNotEmpty;

  /// Resolves an English-only example sentence for [word], falling back to an
  /// English-only collocation/phrase when no sentence is available.
  static LearnContextPrompt resolve(WordEntry word) {
    for (final sentence in word.sentences) {
      final en = sentence.en.trim();
      if (en.isNotEmpty) {
        return LearnContextPrompt(
          kind: LearnContextPromptKind.sentence,
          englishText: en,
        );
      }
    }
    for (final phrase in word.phrases) {
      final en = phrase.en.trim();
      if (en.isNotEmpty) {
        return LearnContextPrompt(
          kind: LearnContextPromptKind.phrase,
          englishText: en,
        );
      }
    }
    return const LearnContextPrompt(
      kind: LearnContextPromptKind.none,
      englishText: '',
    );
  }
}

/// Active item inside [LearnSessionEngine]'s interleaved learning queue.
class LearnQueueItem {
  const LearnQueueItem({
    required this.word,
    this.stage = LearnStage.stage1,
    this.mistakeCount = 0,
    this.lastAttemptFailed = false,
  });

  final WordEntry word;
  final LearnStage stage;
  final int mistakeCount;
  final bool lastAttemptFailed;

  LearnQueueItem copyWith({
    LearnStage? stage,
    int? mistakeCount,
    bool? lastAttemptFailed,
  }) {
    return LearnQueueItem(
      word: word,
      stage: stage ?? this.stage,
      mistakeCount: mistakeCount ?? this.mistakeCount,
      lastAttemptFailed: lastAttemptFailed ?? this.lastAttemptFailed,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'wordId': word.id,
        'stage': stage.name,
        'mistakeCount': mistakeCount,
        'lastAttemptFailed': lastAttemptFailed,
      };
}

/// Snapshot of the mandatory detail-view state inside [LearnSessionEngine].
class LearnDetailState {
  const LearnDetailState({
    required this.word,
    required this.stage,
    required this.passed,
    required this.wordCompleted,
    required this.canUndoAsWrong,
    this.undoneAsWrong = false,
    this.nextStage,
    this.reinsertedIndex,
  });

  final WordEntry word;
  final LearnStage stage;
  final bool passed;
  final bool wordCompleted;

  /// `true` when the last interaction was a positive pass that the user can
  /// still revert via [LearnSessionEngine.undoLastPassAsWrong] ("记错了").
  final bool canUndoAsWrong;

  /// `true` after [LearnSessionEngine.undoLastPassAsWrong] has reverted this step.
  final bool undoneAsWrong;

  final LearnStage? nextStage;
  final int? reinsertedIndex;
}

/// Outcome returned after each user interaction in [LearnSessionEngine].
class LearnStepOutcome {
  const LearnStepOutcome({
    required this.word,
    required this.stage,
    required this.passed,
    required this.wordCompleted,
    required this.slashedAsMastered,
    required this.shouldShowDetailCard,
    this.canUndoAsWrong = false,
    this.undoneAsWrong = false,
    this.spellingEvaluation,
    this.nextStage,
    this.reinsertedIndex,
  });

  final WordEntry word;
  final LearnStage stage;
  final bool passed;

  /// `true` when the word passed [LearnStage.stage3] and finished today's new-word learning.
  final bool wordCompleted;

  /// `true` when the word was skipped via "太简单 / 斩掉".
  final bool slashedAsMastered;

  /// Always `true` for normal stage interactions (mandatory detail view);
  /// `false` when immediately slashed via [LearnSessionEngine.skipCurrentAsMastered].
  final bool shouldShowDetailCard;

  /// `true` when this interaction was a positive pass eligible for "记错了" undo.
  final bool canUndoAsWrong;

  /// `true` when produced by [LearnSessionEngine.undoLastPassAsWrong].
  final bool undoneAsWrong;

  /// Kept for compatibility with Round-1 untouched screens.
  final SpellingEvaluation? spellingEvaluation;

  /// Next stage re-inserted into the queue (`null` if completed or slashed).
  final LearnStage? nextStage;

  /// Queue index where the item was re-inserted (`null` if completed or slashed).
  final int? reinsertedIndex;
}

/// Pure Dart queue state machine driving the v0.4.1 3-stage new-word flow:
/// - `stage1` (EN->CN 4-choice / 看答案)
/// - `stage2` (English-only sentence/phrase context recall: 认识 / 不认识)
/// - `stage3` (Bare word final judgment: 认识 / 不认识)
///
/// Key invariants:
/// - Every re-insertion skips strictly 6..7 words after the current head
///   (or appends to the tail when fewer than 6 words remain).
/// - Any wrong answer / "看答案" / "不认识" silently resets the word to
///   [LearnStage.stage1] without any demotion alert text or popup state.
/// - Every stage interaction enters [showingDetail] state; positive passes
///   expose [canUndoAsWrong] and [undoLastPassAsWrong] ("记错了").
class LearnSessionEngine {
  LearnSessionEngine({
    required List<WordEntry> words,
    this.onWordCompleted,
    this.onWordCompletionReverted,
    this.onWordMastered,
    this.minInterleaveGap = 6,
    this.maxInterleaveGap = 7,
    math.Random? random,
  })  : assert(minInterleaveGap >= 1),
        assert(maxInterleaveGap >= minInterleaveGap),
        _random = random ?? math.Random(),
        _totalInitialWords = words.length,
        _queue = words
            .map((word) => LearnQueueItem(word: word))
            .toList(growable: true);

  LearnSessionEngine._restored({
    required int totalInitialWords,
    required List<LearnQueueItem> queue,
    required List<WordEntry> completedWords,
    required List<WordEntry> masteredWords,
    required int totalMistakeCount,
    List<LearnStage> recentStages = const [],
    int? lastAnsweredWordId,
    this.onWordCompleted,
    this.onWordCompletionReverted,
    this.onWordMastered,
    this.minInterleaveGap = 6,
    this.maxInterleaveGap = 7,
    math.Random? random,
  })  : assert(minInterleaveGap >= 1),
        assert(maxInterleaveGap >= minInterleaveGap),
        _random = random ?? math.Random(),
        _totalInitialWords = totalInitialWords < 0 ? 0 : totalInitialWords,
        _queue = List<LearnQueueItem>.of(queue),
        _totalMistakeCount = totalMistakeCount < 0 ? 0 : totalMistakeCount {
    _completedWords.addAll(completedWords);
    _masteredWords.addAll(masteredWords);
    _lastAnsweredWordId = lastAnsweredWordId;
    if (recentStages.isNotEmpty) {
      final start = math.max(0, recentStages.length - 2);
      _recentStages.addAll(recentStages.sublist(start));
    }
  }

  /// Callback invoked when a word clears [LearnStage.stage3].
  final void Function(WordEntry word)? onWordCompleted;

  /// Optional callback invoked when a [LearnStage.stage3] completion is
  /// reverted via [undoLastPassAsWrong].
  final void Function(WordEntry word)? onWordCompletionReverted;

  /// Callback invoked immediately when a word is skipped via one-tap mastery ("斩词").
  final void Function(WordEntry word)? onWordMastered;

  /// Minimum number of intervening words before the same word reappears (default 6).
  final int minInterleaveGap;

  /// Maximum number of intervening words before the same word reappears (default 7).
  final int maxInterleaveGap;

  static const int _antiStreakLookahead = 4;

  final math.Random _random;
  final int _totalInitialWords;
  final List<LearnQueueItem> _queue;
  final List<WordEntry> _completedWords = <WordEntry>[];
  final List<WordEntry> _masteredWords = <WordEntry>[];
  final List<LearnStage> _recentStages = <LearnStage>[];
  int? _lastAnsweredWordId;
  int _totalMistakeCount = 0;

  LearnDetailState? _activeDetail;
  LearnQueueItem? _lastSubmittedItem;

  int get totalInitialWords => _totalInitialWords;

  LearnQueueItem? get currentItem => _queue.isEmpty ? null : _queue.first;

  /// `true` while waiting for the user on the mandatory detail view.
  bool get showingDetail => _activeDetail != null;

  /// Current detail-view snapshot when [showingDetail] is `true`.
  LearnDetailState? get activeDetail => _activeDetail;

  /// `true` when currently showing detail after a positive pass and the user
  /// may tap "记错了" to revert via [undoLastPassAsWrong].
  bool get canUndoAsWrong => _activeDetail?.canUndoAsWrong ?? false;

  /// `true` only once all queued words have finished AND the final detail page
  /// has been dismissed via [advanceFromDetail].
  bool get isFinished => _queue.isEmpty && !showingDetail;

  List<LearnQueueItem> get pendingQueue =>
      List<LearnQueueItem>.unmodifiable(_queue);

  /// Words that cleared [LearnStage.stage3] in this session (available for
  /// post-session [OptionalSpellingEngine]).
  List<WordEntry> get completedWords =>
      List<WordEntry>.unmodifiable(_completedWords);

  List<WordEntry> get masteredWords =>
      List<WordEntry>.unmodifiable(_masteredWords);

  int get finishedWordCount => _completedWords.length + _masteredWords.length;

  int get remainingWordCount => _queue.length;

  int get totalMistakeCount => _totalMistakeCount;

  double get progressRatio => _totalInitialWords == 0
      ? 1.0
      : finishedWordCount / _totalInitialWords;

  /// Resolves the English-only context prompt for the current word's Stage 2 card.
  LearnContextPrompt? get currentContextPrompt {
    final item = currentItem;
    if (item == null) return null;
    return LearnContextPrompt.resolve(item.word);
  }

  int _insertWithGap(LearnQueueItem item) {
    if (_queue.isEmpty) {
      _queue.add(item);
      return 0;
    }

    if (_queue.length < minInterleaveGap) {
      final tailIndex = _queue.length;
      _queue.add(item);
      return tailIndex;
    }

    final minCandidate = minInterleaveGap;
    final maxCandidate = math.min(maxInterleaveGap, _queue.length);
    final midPoint = (minCandidate + maxCandidate) / 2.0;

    var bestScore = -1 << 30;
    var bestDistFromMid = double.infinity;
    final bestIndices = <int>[];

    for (var idx = minCandidate; idx <= maxCandidate; idx++) {
      final score = _scoreInsertionIndex(item, idx);
      final distFromMid = (idx - midPoint).abs();
      if (score > bestScore ||
          (score == bestScore && distFromMid < bestDistFromMid - 1e-9)) {
        bestScore = score;
        bestDistFromMid = distFromMid;
        bestIndices
          ..clear()
          ..add(idx);
      } else if (score == bestScore &&
          (distFromMid - bestDistFromMid).abs() <= 1e-9) {
        bestIndices.add(idx);
      }
    }

    final insertIndex = bestIndices.length == 1
        ? bestIndices.first
        : bestIndices[_random.nextInt(bestIndices.length)];
    _queue.insert(insertIndex, item);
    return insertIndex;
  }

  /// Scores a candidate insertion slot [index] to prevent same-stage clumping
  /// while preserving strict same-word non-adjacency and natural stage alternation.
  int _scoreInsertionIndex(LearnQueueItem item, int index) {
    final prev = index > 0 ? _queue[index - 1] : null;
    final prev2 = index > 1 ? _queue[index - 2] : null;
    final next = index < _queue.length ? _queue[index] : null;
    final next2 = index + 1 < _queue.length ? _queue[index + 1] : null;

    var score = 0;

    if ((prev != null && prev.word.id == item.word.id) ||
        (next != null && next.word.id == item.word.id) ||
        (index == 0 && _lastAnsweredWordId == item.word.id)) {
      score -= 10000;
    }

    var leftRun = 0;
    if (prev != null && prev.stage == item.stage) {
      leftRun = 1;
      if (prev2 != null && prev2.stage == item.stage) {
        leftRun = 2;
      }
    }
    var rightRun = 0;
    if (next != null && next.stage == item.stage) {
      rightRun = 1;
      if (next2 != null && next2.stage == item.stage) {
        rightRun = 2;
      }
    }

    final runLength = leftRun + 1 + rightRun;
    if (runLength >= 3) {
      score -= 500 + (runLength - 3) * 100;
    } else if (runLength == 2) {
      score -= 100;
    }

    final prevDiff = prev != null && prev.stage != item.stage;
    final nextDiff = next != null && next.stage != item.stage;

    if (prevDiff && nextDiff) {
      score += 80;
      if (prev.stage == next.stage) {
        score += 30;
      } else {
        score += 15;
      }
    } else if (prevDiff && next == null) {
      score += 35;
    } else if (nextDiff && prev == null) {
      score += 35;
    } else if (prevDiff || nextDiff) {
      score += 10;
    }

    return score;
  }

  void _recordAnsweredCard(int wordId, LearnStage stage) {
    _lastAnsweredWordId = wordId;
    _recentStages.add(stage);
    if (_recentStages.length > 2) {
      _recentStages.removeAt(0);
    }
  }

  /// Lightweight pre-presentation look-ahead that prevents back-to-back same
  /// words and breaks up imminent 3+ same-stage streaks by promoting the nearest
  /// different-stage card within the next 1..4 queue positions.
  void _adjustHeadForAntiStreak() {
    if (_queue.length <= 1) return;

    final head = _queue.first;

    if (_lastAnsweredWordId != null && head.word.id == _lastAnsweredWordId) {
      int? fallbackIndex;
      for (var i = 1; i < _queue.length; i++) {
        final candidate = _queue[i];
        if (candidate.word.id == _lastAnsweredWordId) continue;
        fallbackIndex ??= i;
        if (i <= _antiStreakLookahead && candidate.stage != head.stage) {
          final promoted = _queue.removeAt(i);
          _queue.insert(0, promoted);
          return;
        }
      }
      if (fallbackIndex != null) {
        final promoted = _queue.removeAt(fallbackIndex);
        _queue.insert(0, promoted);
      }
      return;
    }

    final wouldBeThirdSameStage = _recentStages.length >= 2 &&
        _recentStages[_recentStages.length - 1] == head.stage &&
        _recentStages[_recentStages.length - 2] == head.stage;
    final wouldFeedMidQueueCluster = _recentStages.isNotEmpty &&
        _recentStages.last == head.stage &&
        _queue.length >= 3 &&
        _queue[1].stage == head.stage &&
        _queue[2].stage == head.stage;

    if (!wouldBeThirdSameStage && !wouldFeedMidQueueCluster) {
      return;
    }

    final scanLimit = math.min(_antiStreakLookahead, _queue.length - 1);
    for (var i = 1; i <= scanLimit; i++) {
      final candidate = _queue[i];
      if (candidate.stage != head.stage &&
          candidate.word.id != _lastAnsweredWordId) {
        final promoted = _queue.removeAt(i);
        _queue.insert(0, promoted);
        return;
      }
    }
  }

  void _ensureReadyForCardInput() {
    if (showingDetail) {
      throw StateError(
        'LearnSessionEngine is currently showing detail; call advanceFromDetail() first.',
      );
    }
    if (_queue.isEmpty) {
      throw StateError('LearnSessionEngine has no remaining words.');
    }
  }

  /// Submits a 4-choice selection for [LearnStage.stage1].
  LearnStepOutcome submitChoiceAnswer(QuizOption selected) {
    _ensureReadyForCardInput();
    if (_queue.first.stage != LearnStage.stage1) {
      throw StateError(
        'submitChoiceAnswer is only valid in LearnStage.stage1 (current: ${_queue.first.stage}).',
      );
    }
    return submitStageResult(passed: selected.isCorrect);
  }

  /// Submits "看答案" in [LearnStage.stage1], treated as a wrong answer.
  LearnStepOutcome submitRevealAnswer() {
    _ensureReadyForCardInput();
    if (_queue.first.stage != LearnStage.stage1) {
      throw StateError(
        'submitRevealAnswer is only valid in LearnStage.stage1 (current: ${_queue.first.stage}).',
      );
    }
    return submitStageResult(passed: false);
  }

  /// Submits `认识` (`recognized: true`) or `不认识` (`recognized: false`)
  /// for [LearnStage.stage2] or [LearnStage.stage3].
  LearnStepOutcome submitRecallJudgment({required bool recognized}) {
    _ensureReadyForCardInput();
    final stage = _queue.first.stage;
    if (stage != LearnStage.stage2 && stage != LearnStage.stage3) {
      throw StateError(
        'submitRecallJudgment is only valid in stage2 or stage3 (current: $stage).',
      );
    }
    return submitStageResult(passed: recognized);
  }

  /// Compatibility helper kept for Round-1 untouched UI pages.
  LearnStepOutcome submitSpelling(
    String userInput, {
    bool acceptTolerantMatch = true,
  }) {
    _ensureReadyForCardInput();
    final item = _queue.first;
    final evaluation = SpellingEvaluator.evaluate(
      targetWord: item.word.word,
      userInput: userInput,
    );
    final passed = evaluation.result == SpellingResult.exactMatch ||
        (acceptTolerantMatch &&
            evaluation.result == SpellingResult.tolerantMatch);
    return submitStageResult(
      passed: passed,
      spellingEvaluation: evaluation,
    );
  }

  /// Advances or silently resets the current word based on whether [passed],
  /// and enters [showingDetail] state.
  LearnStepOutcome submitStageResult({
    required bool passed,
    SpellingEvaluation? spellingEvaluation,
  }) {
    _ensureReadyForCardInput();

    final current = _queue.removeAt(0);
    _lastSubmittedItem = current;
    _recordAnsweredCard(current.word.id, current.stage);

    if (!passed) {
      _totalMistakeCount++;
      // Silent reset to stage1 — no demotion prompt/banner state emitted.
      final requeued = current.copyWith(
        stage: LearnStage.stage1,
        mistakeCount: current.mistakeCount + 1,
        lastAttemptFailed: true,
      );
      final insertIndex = _insertWithGap(requeued);
      _activeDetail = LearnDetailState(
        word: current.word,
        stage: current.stage,
        passed: false,
        wordCompleted: false,
        canUndoAsWrong: false,
        nextStage: LearnStage.stage1,
        reinsertedIndex: insertIndex,
      );
      return LearnStepOutcome(
        word: current.word,
        stage: current.stage,
        passed: false,
        wordCompleted: false,
        slashedAsMastered: false,
        shouldShowDetailCard: true,
        canUndoAsWrong: false,
        spellingEvaluation: spellingEvaluation,
        nextStage: LearnStage.stage1,
        reinsertedIndex: insertIndex,
      );
    }

    final nextStage = current.stage.next;
    if (nextStage == null) {
      _completedWords.add(current.word);
      onWordCompleted?.call(current.word);
      _activeDetail = LearnDetailState(
        word: current.word,
        stage: current.stage,
        passed: true,
        wordCompleted: true,
        canUndoAsWrong: true,
      );
      return LearnStepOutcome(
        word: current.word,
        stage: current.stage,
        passed: true,
        wordCompleted: true,
        slashedAsMastered: false,
        shouldShowDetailCard: true,
        canUndoAsWrong: true,
        spellingEvaluation: spellingEvaluation,
      );
    }

    final promoted = current.copyWith(
      stage: nextStage,
      lastAttemptFailed: false,
    );
    final insertIndex = _insertWithGap(promoted);
    _activeDetail = LearnDetailState(
      word: current.word,
      stage: current.stage,
      passed: true,
      wordCompleted: false,
      canUndoAsWrong: true,
      nextStage: nextStage,
      reinsertedIndex: insertIndex,
    );

    return LearnStepOutcome(
      word: current.word,
      stage: current.stage,
      passed: true,
      wordCompleted: false,
      slashedAsMastered: false,
      shouldShowDetailCard: true,
      canUndoAsWrong: true,
      spellingEvaluation: spellingEvaluation,
      nextStage: nextStage,
      reinsertedIndex: insertIndex,
    );
  }

  /// Anti-slip undo ("记错了") available while [showingDetail] and
  /// [canUndoAsWrong] are both `true`.
  ///
  /// Immediately reverts the previous positive pass (including withdrawing
  /// completion count if it was a [LearnStage.stage3] completion), silently
  /// resets the word to [LearnStage.stage1], and re-inserts it 6..7 words later.
  LearnStepOutcome undoLastPassAsWrong() {
    final detail = _activeDetail;
    final original = _lastSubmittedItem;
    if (detail == null || original == null || !detail.canUndoAsWrong) {
      throw StateError(
        'Cannot undo last pass: no undoable positive pass is active in detail state.',
      );
    }

    if (detail.wordCompleted) {
      final completedIdx = _completedWords.lastIndexWhere(
        (w) => w.id == original.word.id,
      );
      if (completedIdx >= 0) {
        _completedWords.removeAt(completedIdx);
      }
      onWordCompletionReverted?.call(original.word);
    } else {
      final queuedIdx = _queue.indexWhere((item) => item.word.id == original.word.id);
      if (queuedIdx >= 0) {
        _queue.removeAt(queuedIdx);
      }
    }

    _totalMistakeCount++;
    final resetItem = original.copyWith(
      stage: LearnStage.stage1,
      mistakeCount: original.mistakeCount + 1,
      lastAttemptFailed: true,
    );
    final insertIndex = _insertWithGap(resetItem);

    _activeDetail = LearnDetailState(
      word: original.word,
      stage: original.stage,
      passed: false,
      wordCompleted: false,
      canUndoAsWrong: false,
      undoneAsWrong: true,
      nextStage: LearnStage.stage1,
      reinsertedIndex: insertIndex,
    );

    return LearnStepOutcome(
      word: original.word,
      stage: original.stage,
      passed: false,
      wordCompleted: false,
      slashedAsMastered: false,
      shouldShowDetailCard: true,
      canUndoAsWrong: false,
      undoneAsWrong: true,
      nextStage: LearnStage.stage1,
      reinsertedIndex: insertIndex,
    );
  }

  /// Dismisses the mandatory detail view ("下一词") and exposes the next card.
  /// Returns `true` if a detail view was active and dismissed.
  bool advanceFromDetail() {
    if (!showingDetail) return false;
    _activeDetail = null;
    _lastSubmittedItem = null;
    _adjustHeadForAntiStreak();
    return true;
  }

  /// Immediately removes the current word from the learning queue and invokes
  /// [onWordMastered] ("一键跳过 / 太简单 / 斩掉").
  LearnStepOutcome skipCurrentAsMastered() {
    _ensureReadyForCardInput();
    final current = _queue.removeAt(0);
    _masteredWords.add(current.word);
    onWordMastered?.call(current.word);
    return LearnStepOutcome(
      word: current.word,
      stage: current.stage,
      passed: true,
      wordCompleted: false,
      slashedAsMastered: true,
      shouldShowDetailCard: false,
      canUndoAsWrong: false,
    );
  }

  /// Serializes the active learning session state (queue order, per-word stage,
  /// completed/mastered word IDs, mistake count, optional [bookId] and [dateKey]).
  ///
  /// Because every interaction immediately updates `_queue` and `_completedWords`,
  /// calling [toJson] even while [showingDetail] is `true` captures the post-answer
  /// progression cleanly so app restarts never roll back a cleared stage.
  Map<String, dynamic> toJson({
    String? bookId,
    String? dateKey,
    List<int> pendingCommitWordIds = const [],
  }) {
    return <String, dynamic>{
      'version': 1,
      'bookId': ?bookId,
      'dateKey': ?dateKey,
      'totalInitialWords': _totalInitialWords,
      'totalMistakeCount': _totalMistakeCount,
      'queue': _queue.map((item) => item.toJson()).toList(growable: false),
      'completedWordIds':
          _completedWords.map((w) => w.id).toList(growable: false),
      'masteredWordIds':
          _masteredWords.map((w) => w.id).toList(growable: false),
      'completedWordCount': _completedWords.length,
      'finishedWordCount': finishedWordCount,
      if (_recentStages.isNotEmpty)
        'recentStages':
            _recentStages.map((stage) => stage.name).toList(growable: false),
      if (_lastAnsweredWordId != null)
        'lastAnsweredWordId': _lastAnsweredWordId,
      if (pendingCommitWordIds.isNotEmpty)
        'pendingCommitWordIds': List<int>.unmodifiable(pendingCommitWordIds),
    };
  }

  /// Collects all unique `wordId`s referenced by a serialized Learn snapshot
  /// so callers can batch-resolve [WordEntry] objects from storage.
  static Set<int> extractWordIdsFromJson(Map<String, dynamic> json) {
    final ids = <int>{};
    final rawQueue = json['queue'];
    if (rawQueue is List) {
      for (final rawItem in rawQueue) {
        if (rawItem is Map) {
          final id = _parseJsonInt(rawItem['wordId']);
          if (id != null) ids.add(id);
        }
      }
    }
    for (final key in const [
      'completedWordIds',
      'masteredWordIds',
      'pendingCommitWordIds',
    ]) {
      final rawList = json[key];
      if (rawList is List) {
        for (final entry in rawList) {
          final id = _parseJsonInt(entry);
          if (id != null) ids.add(id);
        }
      }
    }
    return ids;
  }

  /// Restores a [LearnSessionEngine] from [json] using pre-resolved [wordsById].
  ///
  /// Returns `null` if the payload is malformed, fails [expectedBookId] or
  /// [expectedDateKey] validation, has an empty queue (unless [allowEmptyQueue]
  /// is `true`), or references any word missing from [wordsById].
  static LearnSessionEngine? fromJson(
    Map<String, dynamic> json, {
    required Map<int, WordEntry> wordsById,
    String? expectedBookId,
    String? expectedDateKey,
    bool allowEmptyQueue = false,
    void Function(WordEntry word)? onWordCompleted,
    void Function(WordEntry word)? onWordCompletionReverted,
    void Function(WordEntry word)? onWordMastered,
    int minInterleaveGap = 6,
    int maxInterleaveGap = 7,
    math.Random? random,
  }) {
    if (expectedDateKey != null) {
      final storedDate = (json['dateKey'] as String?)?.trim() ?? '';
      if (storedDate != expectedDateKey) return null;
    }
    if (expectedBookId != null) {
      final storedBook = (json['bookId'] as String?)?.trim() ?? '';
      if (storedBook != expectedBookId) return null;
    }

    final rawQueue = json['queue'];
    if (rawQueue is! List) return null;

    final restoredQueue = <LearnQueueItem>[];
    for (final rawItem in rawQueue) {
      if (rawItem is! Map) return null;
      final wordId = _parseJsonInt(rawItem['wordId']);
      final stage = LearnStage.fromName(rawItem['stage'] as String?);
      if (wordId == null || stage == null) return null;
      final word = wordsById[wordId];
      if (word == null) return null;
      final mistakeCount = math.max(0, _parseJsonInt(rawItem['mistakeCount']) ?? 0);
      final lastFailed = rawItem['lastAttemptFailed'] == true;
      restoredQueue.add(
        LearnQueueItem(
          word: word,
          stage: stage,
          mistakeCount: mistakeCount,
          lastAttemptFailed: lastFailed,
        ),
      );
    }

    if (!allowEmptyQueue && restoredQueue.isEmpty) {
      return null;
    }

    final completedWords = _resolveWordListFromJson(
      json['completedWordIds'],
      wordsById,
    );
    final masteredWords = _resolveWordListFromJson(
      json['masteredWordIds'],
      wordsById,
    );
    if (completedWords == null || masteredWords == null) {
      return null;
    }

    final minInitial =
        restoredQueue.length + completedWords.length + masteredWords.length;
    final parsedInitial = _parseJsonInt(json['totalInitialWords']) ?? minInitial;
    final totalInitialWords = math.max(parsedInitial, minInitial);
    final totalMistakeCount =
        math.max(0, _parseJsonInt(json['totalMistakeCount']) ?? 0);

    final restoredRecentStages = <LearnStage>[];
    final rawRecentStages = json['recentStages'];
    if (rawRecentStages is List) {
      for (final entry in rawRecentStages) {
        final parsed = entry is String ? LearnStage.fromName(entry) : null;
        if (parsed != null) {
          restoredRecentStages.add(parsed);
        }
      }
      if (restoredRecentStages.length > 2) {
        restoredRecentStages.removeRange(0, restoredRecentStages.length - 2);
      }
    }
    final restoredLastWordId = _parseJsonInt(json['lastAnsweredWordId']);

    return LearnSessionEngine._restored(
      totalInitialWords: totalInitialWords,
      queue: restoredQueue,
      completedWords: completedWords,
      masteredWords: masteredWords,
      totalMistakeCount: totalMistakeCount,
      recentStages: restoredRecentStages,
      lastAnsweredWordId: restoredLastWordId,
      onWordCompleted: onWordCompleted,
      onWordCompletionReverted: onWordCompletionReverted,
      onWordMastered: onWordMastered,
      minInterleaveGap: minInterleaveGap,
      maxInterleaveGap: maxInterleaveGap,
      random: random,
    );
  }
}

// =============================================================================
// 2B. Review Queue & 3-Stage Rescue Branch Engine (ReviewSessionEngine)
// =============================================================================

/// Paired dictionary entry + user progress item for a review session.
class ReviewQueueItem {
  const ReviewQueueItem({
    required this.word,
    required this.progress,
  });

  final WordEntry word;
  final WordProgress progress;
}

/// Stage of a card inside an active [ReviewSessionEngine] session (v0.4.1).
enum ReviewCardStage {
  /// 图一 · 初始看英想中 (`认识` / `模糊` / `不认识`).
  initialRecognize(0, '初见回忆'),

  /// 支线图一 · 重学看英想中 (`认识` / `模糊` / `不认识`).
  rescueStage1(1, '重学回忆'),

  /// 支线图二 · 看英选义四选一（含「看答案」）.
  rescueStage2(2, '看词选义'),

  /// 支线图三 · 看中想英终极检验 (`认识` / `模糊` / `不认识`).
  rescueStage3(3, '看中想英');

  const ReviewCardStage(this.stepIndex, this.label);

  final int stepIndex;
  final String label;

  bool get isRescue => this != ReviewCardStage.initialRecognize;

  static ReviewCardStage? fromName(String? raw) {
    return switch (raw?.trim()) {
      'initialRecognize' => ReviewCardStage.initialRecognize,
      'rescueStage1' => ReviewCardStage.rescueStage1,
      'rescueStage2' => ReviewCardStage.rescueStage2,
      'rescueStage3' => ReviewCardStage.rescueStage3,
      _ => null,
    };
  }
}

/// Compatibility enum kept until Round 2 migrates `ReviewScreen` to [ReviewCardStage].
enum ReviewCardPhase {
  recall,
  spellingReinforcement,
}

/// Active item inside [ReviewSessionEngine].
class ReviewSessionItem {
  const ReviewSessionItem({
    required this.word,
    required this.progress,
    this.stage = ReviewCardStage.initialRecognize,
    this.triggerRating,
    this.attemptCount = 0,
  });

  final WordEntry word;
  final WordProgress progress;
  final ReviewCardStage stage;

  /// Initial rating (`forgot` or `vague`) that routed this word into a rescue branch.
  final ReviewRating? triggerRating;

  /// Number of rescue re-insertions this word has gone through in the current session.
  final int attemptCount;

  /// Compatibility getter for Round-1 untouched UI pages.
  ReviewCardPhase get phase => ReviewCardPhase.recall;

  ReviewSessionItem copyWith({
    WordProgress? progress,
    ReviewCardStage? stage,
    ReviewRating? triggerRating,
    int? attemptCount,
  }) {
    return ReviewSessionItem(
      word: word,
      progress: progress ?? this.progress,
      stage: stage ?? this.stage,
      triggerRating: triggerRating ?? this.triggerRating,
      attemptCount: attemptCount ?? this.attemptCount,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'wordId': word.id,
        'stage': stage.name,
        if (triggerRating != null) 'triggerRating': triggerRating!.name,
        'attemptCount': attemptCount,
        'progress': progress.toMap(),
      };
}

/// Snapshot of the mandatory detail-view state inside [ReviewSessionEngine].
class ReviewDetailState {
  const ReviewDetailState({
    required this.word,
    required this.stage,
    required this.passedStage,
    required this.completedInSession,
    this.nextStage,
    this.rating,
    this.scheduleOutcome,
    this.reinsertedIndex,
  });

  final WordEntry word;
  final ReviewCardStage stage;
  final bool passedStage;
  final bool completedInSession;
  final ReviewCardStage? nextStage;
  final ReviewRating? rating;
  final ReviewScheduleOutcome? scheduleOutcome;
  final int? reinsertedIndex;
}

/// Outcome returned when advancing a card inside [ReviewSessionEngine].
class ReviewStepOutcome {
  const ReviewStepOutcome({
    required this.word,
    required this.stage,
    required this.completedInSession,
    this.passedStage = false,
    this.shouldShowDetailCard = true,
    this.nextStage,
    this.rating,
    this.scheduleOutcome,
    this.reinsertedIndex,
  });

  final WordEntry word;
  final ReviewCardStage stage;
  final bool completedInSession;
  final bool passedStage;
  final bool shouldShowDetailCard;
  final ReviewCardStage? nextStage;
  final ReviewRating? rating;

  /// Non-null ONLY on [ReviewCardStage.initialRecognize]; rescue stages preserve
  /// the initial SRS schedule without re-triggering persistence.
  final ReviewScheduleOutcome? scheduleOutcome;

  /// Queue index where the item was re-inserted (`null` if completed or slashed).
  final int? reinsertedIndex;

  /// Compatibility getter for Round-1 untouched UI pages.
  ReviewCardPhase get phase => ReviewCardPhase.recall;
}

/// Pure Dart review session state machine (v0.4.1):
/// - [ReviewCardStage.initialRecognize] (图一):
///   - `know`: completes review immediately + triggers SRS `know` callback.
///   - `forgot`: triggers SRS `forgot` callback + Rescue Branch A -> `rescueStage1` (gap 9..10).
///   - `vague`: triggers SRS `vague` callback + Rescue Branch B (skips 图一) -> `rescueStage2` (gap 9..10).
/// - [ReviewCardStage.rescueStage1] (支线图一):
///   - `know` / `vague` -> `rescueStage2` (gap 9..10).
///   - `forgot` -> stays at `rescueStage1` (no demotion, gap 9..10).
/// - [ReviewCardStage.rescueStage2] (支线图二 · 四选一):
///   - correct -> `rescueStage3` (extended gap 11..12).
///   - wrong / 看答案 -> stays at `rescueStage2` (no demotion, gap 9..10).
/// - [ReviewCardStage.rescueStage3] (支线图三 · 看中想英):
///   - `know` -> completes review (no duplicate SRS callback).
///   - `vague` / `forgot` -> stays at `rescueStage3` (no demotion, gap 11..12).
/// - Every interaction enters [showingDetail] and waits for [advanceFromDetail].
class ReviewSessionEngine {
  ReviewSessionEngine({
    required List<ReviewQueueItem> items,
    this.onReviewRated,
    this.minRescueGap = 9,
    this.maxRescueGap = 10,
    this.minStage3Gap = 11,
    this.maxStage3Gap = 12,
    math.Random? random,
  })  : assert(minRescueGap >= 1),
        assert(maxRescueGap >= minRescueGap),
        assert(minStage3Gap >= 1),
        assert(maxStage3Gap >= minStage3Gap),
        _random = random ?? math.Random(),
        _totalInitialWords = items.length,
        _queue = items
            .map(
              (item) => ReviewSessionItem(
                word: item.word,
                progress: item.progress,
              ),
            )
            .toList(growable: true);

  ReviewSessionEngine._restored({
    required int totalInitialWords,
    required List<ReviewSessionItem> queue,
    required Set<int> ratedWordIds,
    required Set<int> completedWordIds,
    required Set<int> slashedWordIds,
    required List<WordEntry> completedWords,
    required List<WordEntry> slashedWords,
    this.onReviewRated,
    this.minRescueGap = 9,
    this.maxRescueGap = 10,
    this.minStage3Gap = 11,
    this.maxStage3Gap = 12,
    math.Random? random,
  })  : assert(minRescueGap >= 1),
        assert(maxRescueGap >= minRescueGap),
        assert(minStage3Gap >= 1),
        assert(maxStage3Gap >= minStage3Gap),
        _random = random ?? math.Random(),
        _totalInitialWords = totalInitialWords < 0 ? 0 : totalInitialWords,
        _queue = List<ReviewSessionItem>.of(queue) {
    _ratedWordIds.addAll(ratedWordIds);
    _completedWordIds.addAll(completedWordIds);
    _slashedWordIds.addAll(slashedWordIds);
    _completedWords.addAll(completedWords);
    _slashedWords.addAll(slashedWords);
  }

  final void Function(WordEntry word, ReviewScheduleOutcome outcome)?
      onReviewRated;

  /// Interleave gap for initial->rescue, rescueStage1, and rescueStage2 miss (default 9..10).
  final int minRescueGap;
  final int maxRescueGap;

  /// Extended interleave gap for advancing into or retrying rescueStage3 (default 11..12).
  final int minStage3Gap;
  final int maxStage3Gap;

  final math.Random _random;
  final int _totalInitialWords;
  final List<ReviewSessionItem> _queue;
  final Set<int> _ratedWordIds = <int>{};
  final Set<int> _completedWordIds = <int>{};
  final Set<int> _slashedWordIds = <int>{};
  final List<WordEntry> _completedWords = <WordEntry>[];
  final List<WordEntry> _slashedWords = <WordEntry>[];

  ReviewDetailState? _activeDetail;

  int get totalInitialWords => _totalInitialWords;

  ReviewSessionItem? get currentItem => _queue.isEmpty ? null : _queue.first;

  /// `true` while waiting on the mandatory detail page before advancing.
  bool get showingDetail => _activeDetail != null;

  /// Active detail-view snapshot when [showingDetail] is `true`.
  ReviewDetailState? get activeDetail => _activeDetail;

  /// `true` once all queued review cards have completed AND the last detail
  /// view has been dismissed via [advanceFromDetail].
  bool get isFinished => _queue.isEmpty && !showingDetail;

  int get ratedCount => _ratedWordIds.length;

  int get completedWordCount => _completedWordIds.length;

  int get slashedWordCount => _slashedWordIds.length;

  int get remainingCardCount => _queue.length;

  List<ReviewSessionItem> get pendingQueue =>
      List<ReviewSessionItem>.unmodifiable(_queue);

  /// Words that completed review in this session (available for post-session
  /// [OptionalSpellingEngine]).
  List<WordEntry> get completedWords =>
      List<WordEntry>.unmodifiable(_completedWords);

  List<WordEntry> get slashedWords =>
      List<WordEntry>.unmodifiable(_slashedWords);

  int _insertWithGap(
    ReviewSessionItem item, {
    required int minGap,
    required int maxGap,
  }) {
    final span = maxGap - minGap + 1;
    final desiredGap = minGap + _random.nextInt(span);
    final insertIndex = math.min(desiredGap, _queue.length);
    _queue.insert(insertIndex, item);
    return insertIndex;
  }

  void _ensureReadyForCardInput() {
    if (showingDetail) {
      throw StateError(
        'ReviewSessionEngine is currently showing detail; call advanceFromDetail() first.',
      );
    }
    if (_queue.isEmpty) {
      throw StateError('ReviewSessionEngine has no remaining items.');
    }
  }

  void _recordCompletedWord(WordEntry word) {
    if (_completedWordIds.add(word.id)) {
      _completedWords.add(word);
    }
  }

  /// Submits a 3-choice recall rating (`认识` / `模糊` / `不认识`) for
  /// [ReviewCardStage.initialRecognize], [ReviewCardStage.rescueStage1], or
  /// [ReviewCardStage.rescueStage3].
  ReviewStepOutcome submitRecallRating(
    ReviewRating rating, {
    DateTime? now,
  }) {
    _ensureReadyForCardInput();
    final current = _queue.first;
    if (current.stage == ReviewCardStage.rescueStage2) {
      throw StateError(
        'Current card is in rescueStage2 (4-choice quiz); call submitRescueChoiceAnswer or submitRescueRevealAnswer instead.',
      );
    }

    _queue.removeAt(0);

    switch (current.stage) {
      case ReviewCardStage.initialRecognize:
        final scheduleOutcome = SpacedRepetitionScheduler.scheduleReview(
          current: current.progress,
          rating: rating,
          now: now,
        );
        _ratedWordIds.add(current.word.id);
        onReviewRated?.call(current.word, scheduleOutcome);

        if (rating == ReviewRating.know) {
          _recordCompletedWord(current.word);
          _activeDetail = ReviewDetailState(
            word: current.word,
            stage: ReviewCardStage.initialRecognize,
            passedStage: true,
            completedInSession: true,
            rating: rating,
            scheduleOutcome: scheduleOutcome,
          );
          return ReviewStepOutcome(
            word: current.word,
            stage: ReviewCardStage.initialRecognize,
            completedInSession: true,
            passedStage: true,
            shouldShowDetailCard: true,
            rating: rating,
            scheduleOutcome: scheduleOutcome,
          );
        }

        // Branch A (forgot) -> rescueStage1; Branch B (vague) -> rescueStage2.
        final targetStage = rating == ReviewRating.forgot
            ? ReviewCardStage.rescueStage1
            : ReviewCardStage.rescueStage2;
        final requeued = current.copyWith(
          progress: scheduleOutcome.progress,
          stage: targetStage,
          triggerRating: rating,
          attemptCount: current.attemptCount + 1,
        );
        final insertIndex = _insertWithGap(
          requeued,
          minGap: minRescueGap,
          maxGap: maxRescueGap,
        );
        _activeDetail = ReviewDetailState(
          word: current.word,
          stage: ReviewCardStage.initialRecognize,
          passedStage: false,
          completedInSession: false,
          nextStage: targetStage,
          rating: rating,
          scheduleOutcome: scheduleOutcome,
          reinsertedIndex: insertIndex,
        );
        return ReviewStepOutcome(
          word: current.word,
          stage: ReviewCardStage.initialRecognize,
          completedInSession: false,
          passedStage: false,
          shouldShowDetailCard: true,
          nextStage: targetStage,
          rating: rating,
          scheduleOutcome: scheduleOutcome,
          reinsertedIndex: insertIndex,
        );

      case ReviewCardStage.rescueStage1:
        // know / vague -> advance to rescueStage2 (gap 9..10);
        // forgot -> stay in rescueStage1 (no demotion, gap 9..10).
        final passed = rating != ReviewRating.forgot;
        final nextStage = passed
            ? ReviewCardStage.rescueStage2
            : ReviewCardStage.rescueStage1;
        final requeued = current.copyWith(
          stage: nextStage,
          attemptCount: current.attemptCount + 1,
        );
        final insertIndex = _insertWithGap(
          requeued,
          minGap: minRescueGap,
          maxGap: maxRescueGap,
        );
        _activeDetail = ReviewDetailState(
          word: current.word,
          stage: ReviewCardStage.rescueStage1,
          passedStage: passed,
          completedInSession: false,
          nextStage: nextStage,
          rating: rating,
          reinsertedIndex: insertIndex,
        );
        return ReviewStepOutcome(
          word: current.word,
          stage: ReviewCardStage.rescueStage1,
          completedInSession: false,
          passedStage: passed,
          shouldShowDetailCard: true,
          nextStage: nextStage,
          rating: rating,
          reinsertedIndex: insertIndex,
        );

      case ReviewCardStage.rescueStage3:
        // know -> completes review without re-triggering SRS callback;
        // vague / forgot -> stay in rescueStage3 (no demotion, gap 11..12).
        if (rating == ReviewRating.know) {
          _recordCompletedWord(current.word);
          _activeDetail = ReviewDetailState(
            word: current.word,
            stage: ReviewCardStage.rescueStage3,
            passedStage: true,
            completedInSession: true,
            rating: rating,
          );
          return ReviewStepOutcome(
            word: current.word,
            stage: ReviewCardStage.rescueStage3,
            completedInSession: true,
            passedStage: true,
            shouldShowDetailCard: true,
            rating: rating,
          );
        }

        final requeued = current.copyWith(
          stage: ReviewCardStage.rescueStage3,
          attemptCount: current.attemptCount + 1,
        );
        final insertIndex = _insertWithGap(
          requeued,
          minGap: minStage3Gap,
          maxGap: maxStage3Gap,
        );
        _activeDetail = ReviewDetailState(
          word: current.word,
          stage: ReviewCardStage.rescueStage3,
          passedStage: false,
          completedInSession: false,
          nextStage: ReviewCardStage.rescueStage3,
          rating: rating,
          reinsertedIndex: insertIndex,
        );
        return ReviewStepOutcome(
          word: current.word,
          stage: ReviewCardStage.rescueStage3,
          completedInSession: false,
          passedStage: false,
          shouldShowDetailCard: true,
          nextStage: ReviewCardStage.rescueStage3,
          rating: rating,
          reinsertedIndex: insertIndex,
        );

      case ReviewCardStage.rescueStage2:
        throw StateError('Unreachable: rescueStage2 guarded above.');
    }
  }

  /// Submits a 4-choice option selection for [ReviewCardStage.rescueStage2].
  ReviewStepOutcome submitRescueChoiceAnswer(QuizOption selected) {
    return submitRescueChoice(isCorrect: selected.isCorrect);
  }

  /// Submits "看答案" for [ReviewCardStage.rescueStage2], treated as wrong
  /// (stays in `rescueStage2`, re-inserted at gap 9..10).
  ReviewStepOutcome submitRescueRevealAnswer() {
    return submitRescueChoice(isCorrect: false);
  }

  /// Evaluates a [ReviewCardStage.rescueStage2] 4-choice quiz result:
  /// - `isCorrect: true` -> promotes to [ReviewCardStage.rescueStage3] with
  ///   extended gap 11..12.
  /// - `isCorrect: false` -> stays at [ReviewCardStage.rescueStage2] (no
  ///   demotion) with gap 9..10.
  ReviewStepOutcome submitRescueChoice({required bool isCorrect}) {
    _ensureReadyForCardInput();
    if (_queue.first.stage != ReviewCardStage.rescueStage2) {
      throw StateError(
        'submitRescueChoice is only valid in ReviewCardStage.rescueStage2 (current: ${_queue.first.stage}).',
      );
    }

    final current = _queue.removeAt(0);
    final nextStage = isCorrect
        ? ReviewCardStage.rescueStage3
        : ReviewCardStage.rescueStage2;
    final requeued = current.copyWith(
      stage: nextStage,
      attemptCount: current.attemptCount + 1,
    );
    final insertIndex = _insertWithGap(
      requeued,
      minGap: isCorrect ? minStage3Gap : minRescueGap,
      maxGap: isCorrect ? maxStage3Gap : maxRescueGap,
    );

    _activeDetail = ReviewDetailState(
      word: current.word,
      stage: ReviewCardStage.rescueStage2,
      passedStage: isCorrect,
      completedInSession: false,
      nextStage: nextStage,
      reinsertedIndex: insertIndex,
    );

    return ReviewStepOutcome(
      word: current.word,
      stage: ReviewCardStage.rescueStage2,
      completedInSession: false,
      passedStage: isCorrect,
      shouldShowDetailCard: true,
      nextStage: nextStage,
      reinsertedIndex: insertIndex,
    );
  }

  /// Dismisses the mandatory detail view ("下一词") and advances to the next card.
  /// Returns `true` if a detail view was active and dismissed.
  bool advanceFromDetail() {
    if (!showingDetail) return false;
    _activeDetail = null;
    return true;
  }

  /// Compatibility stub kept until Round 2 migrates `ReviewScreen`.
  ReviewStepOutcome submitReinforcementSpelling(
    String userInput, {
    bool acceptTolerantMatch = true,
  }) {
    throw StateError(
      'In-session spelling reinforcement was replaced by OptionalSpellingEngine in v0.4.1.',
    );
  }

  /// Immediately marks the current review card's word as mastered ("一键斩词")
  /// and removes all remaining cards for that word from the session queue.
  ReviewStepOutcome skipCurrentAsMastered() {
    _ensureReadyForCardInput();
    final current = _queue.removeAt(0);
    _queue.removeWhere((item) => item.word.id == current.word.id);
    _ratedWordIds.add(current.word.id);
    _completedWordIds.add(current.word.id);
    if (_slashedWordIds.add(current.word.id)) {
      _slashedWords.add(current.word);
    }
    return ReviewStepOutcome(
      word: current.word,
      stage: current.stage,
      completedInSession: true,
      passedStage: true,
      shouldShowDetailCard: false,
    );
  }

  /// Serializes the active review session state (queue order, per-item stage,
  /// rescue trigger rating, progress snapshot, completed/slashed/rated word IDs,
  /// and optional [bookId] / [dateKey]).
  Map<String, dynamic> toJson({
    String? bookId,
    String? dateKey,
  }) {
    return <String, dynamic>{
      'version': 1,
      'bookId': ?bookId,
      'dateKey': ?dateKey,
      'totalInitialWords': _totalInitialWords,
      'queue': _queue.map((item) => item.toJson()).toList(growable: false),
      'ratedWordIds': _ratedWordIds.toList(growable: false),
      'completedWordIds':
          _completedWords.map((w) => w.id).toList(growable: false),
      'completedWordIdSet': _completedWordIds.toList(growable: false),
      'slashedWordIds': _slashedWords.map((w) => w.id).toList(growable: false),
      'completedWordCount': _completedWordIds.length,
    };
  }

  /// Collects all unique `wordId`s referenced by a serialized Review snapshot
  /// so callers can batch-resolve [WordEntry] objects from storage.
  static Set<int> extractWordIdsFromJson(Map<String, dynamic> json) {
    final ids = <int>{};
    final rawQueue = json['queue'];
    if (rawQueue is List) {
      for (final rawItem in rawQueue) {
        if (rawItem is Map) {
          final id = _parseJsonInt(rawItem['wordId']);
          if (id != null) ids.add(id);
        }
      }
    }
    for (final key in const [
      'completedWordIds',
      'slashedWordIds',
      'ratedWordIds',
      'completedWordIdSet',
    ]) {
      final rawList = json[key];
      if (rawList is List) {
        for (final entry in rawList) {
          final id = _parseJsonInt(entry);
          if (id != null) ids.add(id);
        }
      }
    }
    return ids;
  }

  /// Restores a [ReviewSessionEngine] from [json] using pre-resolved [wordsById]
  /// (and optional [progressById] fallback if an item omits embedded progress).
  ///
  /// Returns `null` if the payload is malformed, fails [expectedDateKey] or
  /// [expectedBookId] checks, has an empty queue (unless [allowEmptyQueue] is
  /// `true`), or references any missing word/progress entry.
  static ReviewSessionEngine? fromJson(
    Map<String, dynamic> json, {
    required Map<int, WordEntry> wordsById,
    Map<int, WordProgress>? progressById,
    String? expectedBookId,
    String? expectedDateKey,
    bool allowEmptyQueue = false,
    void Function(WordEntry word, ReviewScheduleOutcome outcome)? onReviewRated,
    int minRescueGap = 9,
    int maxRescueGap = 10,
    int minStage3Gap = 11,
    int maxStage3Gap = 12,
    math.Random? random,
  }) {
    if (expectedDateKey != null) {
      final storedDate = (json['dateKey'] as String?)?.trim() ?? '';
      if (storedDate != expectedDateKey) return null;
    }
    if (expectedBookId != null) {
      final storedBook = (json['bookId'] as String?)?.trim() ?? '';
      if (storedBook.isNotEmpty && storedBook != expectedBookId) return null;
    }

    final rawQueue = json['queue'];
    if (rawQueue is! List) return null;

    final restoredQueue = <ReviewSessionItem>[];
    for (final rawItem in rawQueue) {
      if (rawItem is! Map) return null;
      final wordId = _parseJsonInt(rawItem['wordId']);
      final stage = ReviewCardStage.fromName(rawItem['stage'] as String?);
      if (wordId == null || stage == null) return null;
      final word = wordsById[wordId];
      if (word == null) return null;

      WordProgress? progress;
      final rawProgress = rawItem['progress'];
      if (rawProgress is Map) {
        progress = WordProgress.fromMap(Map<String, Object?>.from(rawProgress));
      } else {
        progress = progressById?[wordId];
      }
      if (progress == null) return null;

      final triggerRating =
          ReviewRating.fromName(rawItem['triggerRating'] as String?);
      final attemptCount =
          math.max(0, _parseJsonInt(rawItem['attemptCount']) ?? 0);
      restoredQueue.add(
        ReviewSessionItem(
          word: word,
          progress: progress,
          stage: stage,
          triggerRating: triggerRating,
          attemptCount: attemptCount,
        ),
      );
    }

    if (!allowEmptyQueue && restoredQueue.isEmpty) {
      return null;
    }

    final completedWords = _resolveWordListFromJson(
      json['completedWordIds'],
      wordsById,
    );
    final slashedWords = _resolveWordListFromJson(
      json['slashedWordIds'],
      wordsById,
    );
    if (completedWords == null || slashedWords == null) {
      return null;
    }

    final slashedWordIds = <int>{for (final w in slashedWords) w.id};
    final completedWordIds = <int>{
      for (final w in completedWords) w.id,
      ...slashedWordIds,
      ..._parseJsonIntList(json['completedWordIdSet']),
    };
    final ratedWordIds = <int>{
      ..._parseJsonIntList(json['ratedWordIds']),
      ...completedWordIds,
      for (final item in restoredQueue)
        if (item.stage.isRescue) item.word.id,
    };

    final uniqueWordIds = <int>{
      for (final item in restoredQueue) item.word.id,
      ...completedWordIds,
    };
    final parsedInitial =
        _parseJsonInt(json['totalInitialWords']) ?? uniqueWordIds.length;
    final totalInitialWords = math.max(parsedInitial, uniqueWordIds.length);

    return ReviewSessionEngine._restored(
      totalInitialWords: totalInitialWords,
      queue: restoredQueue,
      ratedWordIds: ratedWordIds,
      completedWordIds: completedWordIds,
      slashedWordIds: slashedWordIds,
      completedWords: completedWords,
      slashedWords: slashedWords,
      onReviewRated: onReviewRated,
      minRescueGap: minRescueGap,
      maxRescueGap: maxRescueGap,
      minStage3Gap: minStage3Gap,
      maxStage3Gap: maxStage3Gap,
      random: random,
    );
  }
}

int? _parseJsonInt(Object? raw) {
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  if (raw is String) return int.tryParse(raw.trim());
  return null;
}

List<int> _parseJsonIntList(Object? raw) {
  if (raw is! List) return const [];
  final result = <int>[];
  for (final item in raw) {
    final parsed = _parseJsonInt(item);
    if (parsed != null) result.add(parsed);
  }
  return result;
}

List<WordEntry>? _resolveWordListFromJson(
  Object? raw,
  Map<int, WordEntry> wordsById,
) {
  if (raw == null) return const [];
  if (raw is! List) return null;
  final result = <WordEntry>[];
  final seen = <int>{};
  for (final entry in raw) {
    final id = _parseJsonInt(entry);
    if (id == null) return null;
    if (!seen.add(id)) continue;
    final word = wordsById[id];
    if (word == null) return null;
    result.add(word);
  }
  return result;
}

// =============================================================================
// 2C. Post-Session Optional Spelling Engine (OptionalSpellingEngine)
// =============================================================================

/// Active item inside [OptionalSpellingEngine].
class OptionalSpellingItem {
  const OptionalSpellingItem({
    required this.word,
    required this.puzzle,
    this.mistakeCount = 0,
    this.lastAttemptFailed = false,
  });

  final WordEntry word;
  final SpellingPuzzle puzzle;
  final int mistakeCount;
  final bool lastAttemptFailed;

  /// Character slots where ASCII letters are editable and hyphens/spaces are fixed.
  List<SpellingSlot> get slots => puzzle.slots;

  /// Count of editable letter slots (excludes fixed hyphens/spaces/punctuation).
  int get editableLetterCount => puzzle.editableLetterCount;

  OptionalSpellingItem copyWith({
    SpellingPuzzle? puzzle,
    int? mistakeCount,
    bool? lastAttemptFailed,
  }) {
    return OptionalSpellingItem(
      word: word,
      puzzle: puzzle ?? this.puzzle,
      mistakeCount: mistakeCount ?? this.mistakeCount,
      lastAttemptFailed: lastAttemptFailed ?? this.lastAttemptFailed,
    );
  }
}

/// Outcome returned after submitting a spelling attempt in [OptionalSpellingEngine].
class OptionalSpellingStepOutcome {
  const OptionalSpellingStepOutcome({
    required this.word,
    required this.evaluation,
    required this.passed,
    required this.mistakeCount,
    required this.sessionFinished,
    this.reinsertedIndex,
  });

  final WordEntry word;
  final SpellingEvaluation evaluation;
  final bool passed;
  final int mistakeCount;
  final bool sessionFinished;

  /// Queue index where a misspelled word was re-inserted (`null` when passed).
  final int? reinsertedIndex;

  bool get exactMatch => evaluation.isExact;

  bool get tolerantMatch => evaluation.isTolerant;
}

/// Optional post-session spelling engine shared by completed Learn and Review
/// batches.
///
/// - Builds letter-length slots via [SpellingEvaluator.buildPuzzle] (only ASCII
///   letters are editable slots; hyphens/spaces stay fixed in place).
/// - Evaluates input via [SpellingEvaluator.evaluate] (`exactMatch` /
///   1-edit `tolerantMatch` / `mismatch`).
/// - Re-inserts mismatched words 6..7 slots later (or at the tail when fewer
///   than 6 words remain) until every word is spelled through.
class OptionalSpellingEngine {
  OptionalSpellingEngine({
    required List<WordEntry> words,
    this.minRequeueGap = 6,
    this.maxRequeueGap = 7,
    this.acceptTolerantMatch = true,
    math.Random? random,
  })  : assert(minRequeueGap >= 1),
        assert(maxRequeueGap >= minRequeueGap),
        _random = random ?? math.Random(),
        _queue = <OptionalSpellingItem>[] {
    final seenIds = <int>{};
    for (final word in words) {
      if (seenIds.add(word.id)) {
        _queue.add(
          OptionalSpellingItem(
            word: word,
            puzzle: SpellingEvaluator.buildPuzzle(word.word, random: _random),
          ),
        );
      }
    }
    _totalInitialWords = _queue.length;
  }

  final int minRequeueGap;
  final int maxRequeueGap;
  final bool acceptTolerantMatch;

  final math.Random _random;
  late final int _totalInitialWords;
  final List<OptionalSpellingItem> _queue;
  final List<WordEntry> _passedWords = <WordEntry>[];
  int _totalMistakeCount = 0;
  int _exactMatchCount = 0;
  int _tolerantMatchCount = 0;

  int get totalInitialWords => _totalInitialWords;

  OptionalSpellingItem? get currentItem => _queue.isEmpty ? null : _queue.first;

  SpellingPuzzle? get currentPuzzle => currentItem?.puzzle;

  bool get isFinished => _queue.isEmpty;

  List<OptionalSpellingItem> get pendingQueue =>
      List<OptionalSpellingItem>.unmodifiable(_queue);

  List<WordEntry> get passedWords => List<WordEntry>.unmodifiable(_passedWords);

  int get passedWordCount => _passedWords.length;

  int get remainingWordCount => _queue.length;

  int get totalMistakeCount => _totalMistakeCount;

  int get exactMatchCount => _exactMatchCount;

  int get tolerantMatchCount => _tolerantMatchCount;

  double get progressRatio =>
      _totalInitialWords == 0 ? 1.0 : passedWordCount / _totalInitialWords;

  /// Evaluates [userInput] against the current word using [SpellingEvaluator].
  /// Misspelled words are re-inserted 6..7 words later until all words pass.
  OptionalSpellingStepOutcome submitSpelling(
    String userInput, {
    bool? acceptTolerantMatch,
  }) {
    if (_queue.isEmpty) {
      throw StateError('OptionalSpellingEngine has no remaining words.');
    }

    final current = _queue.removeAt(0);
    final evaluation = SpellingEvaluator.evaluate(
      targetWord: current.word.word,
      userInput: userInput,
    );
    final allowTolerant = acceptTolerantMatch ?? this.acceptTolerantMatch;
    final passed = evaluation.isExact || (allowTolerant && evaluation.isTolerant);

    if (passed) {
      _passedWords.add(current.word);
      if (evaluation.isExact) {
        _exactMatchCount++;
      } else if (evaluation.isTolerant) {
        _tolerantMatchCount++;
      }
      return OptionalSpellingStepOutcome(
        word: current.word,
        evaluation: evaluation,
        passed: true,
        mistakeCount: current.mistakeCount,
        sessionFinished: _queue.isEmpty,
      );
    }

    _totalMistakeCount++;
    final nextMistakeCount = current.mistakeCount + 1;
    final span = maxRequeueGap - minRequeueGap + 1;
    final desiredGap = minRequeueGap + _random.nextInt(span);
    final insertIndex = math.min(desiredGap, _queue.length);
    _queue.insert(
      insertIndex,
      current.copyWith(
        puzzle: SpellingEvaluator.buildPuzzle(current.word.word, random: _random),
        mistakeCount: nextMistakeCount,
        lastAttemptFailed: true,
      ),
    );

    return OptionalSpellingStepOutcome(
      word: current.word,
      evaluation: evaluation,
      passed: false,
      mistakeCount: nextMistakeCount,
      sessionFinished: false,
      reinsertedIndex: insertIndex,
    );
  }

  /// Treats "看答案 / 不会拼" as a mismatch and re-inserts the word 6..7 slots later.
  OptionalSpellingStepOutcome submitRevealAnswer() {
    return submitSpelling('');
  }
}

// =============================================================================
// 3. Repository Queue Payloads
// =============================================================================

/// Payload returned by `VocabRepository.fetchTodayLearnQueue`.
class LearnQueueBatch {
  const LearnQueueBatch({
    required this.bookId,
    required this.dailyNewGoal,
    required this.learnedTodayInBook,
    required this.remainingGoalCount,
    required this.words,
    required this.fallbackDistractorPool,
  });

  final String bookId;
  final int dailyNewGoal;
  final int learnedTodayInBook;
  final int remainingGoalCount;
  final List<WordEntry> words;
  final List<WordEntry> fallbackDistractorPool;
}

/// Payload returned by `VocabRepository.fetchTodayReviewQueue`.
class ReviewQueueBatch {
  const ReviewQueueBatch({
    required this.bookId,
    required this.dailyReviewCap,
    required this.reviewedTodayCount,
    required this.totalDueCount,
    required this.items,
    required this.deferredCount,
    this.fallbackDistractorPool = const [],
  });

  final String bookId;
  final int dailyReviewCap;
  final int reviewedTodayCount;

  /// Total due review words in [bookId] today prior to applying [dailyReviewCap].
  final int totalDueCount;

  /// Truncated review items ready for today's session.
  final List<ReviewQueueItem> items;

  /// Number of due words deferred to tomorrow due to [dailyReviewCap].
  final int deferredCount;

  final List<WordEntry> fallbackDistractorPool;

  /// Actual number of review items in today's session after cap truncation.
  int get cappedCount => items.length;
}

// =============================================================================
// 4. Tolerant Scrambled-Letter Spelling Evaluator
// =============================================================================

/// Outcome classification for [SpellingEvaluator.evaluate].
enum SpellingResult {
  /// Exact match after letter normalization (case-insensitive).
  exactMatch,

  /// Pure letter length >= 4 and Damerau-Levenshtein distance == 1
  /// (single omission, insertion, substitution, or adjacent transposition).
  tolerantMatch,

  /// Too short for tolerance (< 4 letters) or edit distance >= 2.
  mismatch,
}

/// Fine-grained classification of the spelling discrepancy for UI feedback.
enum SpellingErrorKind {
  none,
  omission,
  insertion,
  substitution,
  transposition,
  multiple,
}

/// Character slot inside a [SpellingPuzzle]. Non-letter characters such as
/// hyphens (`-`) or spaces (` `) are fixed in place (`isFixed == true`).
class SpellingSlot {
  const SpellingSlot({
    required this.index,
    required this.expectedChar,
    required this.isFixed,
  });

  final int index;
  final String expectedChar;
  final bool isFixed;
}

/// Selectable letter tile inside [SpellingPuzzle.scrambledTiles].
class SpellingTile {
  const SpellingTile({
    required this.id,
    required this.letter,
  });

  final int id;
  final String letter;
}

/// Scrambled-letter spelling challenge built for a target word.
class SpellingPuzzle {
  const SpellingPuzzle({
    required this.targetWord,
    required this.slots,
    required this.scrambledTiles,
  });

  final String targetWord;
  final List<SpellingSlot> slots;
  final List<SpellingTile> scrambledTiles;

  int get editableLetterCount => scrambledTiles.length;

  /// Combines user-selected letters with fixed punctuation/space slots in order.
  String assembleAnswer(List<String> enteredLetters) {
    final buffer = StringBuffer();
    var cursor = 0;
    for (final slot in slots) {
      if (slot.isFixed) {
        buffer.write(slot.expectedChar);
      } else if (cursor < enteredLetters.length) {
        buffer.write(enteredLetters[cursor++]);
      }
    }
    while (cursor < enteredLetters.length) {
      buffer.write(enteredLetters[cursor++]);
    }
    return buffer.toString();
  }
}

/// Detailed result returned by [SpellingEvaluator.evaluate].
class SpellingEvaluation {
  const SpellingEvaluation({
    required this.result,
    required this.distance,
    required this.errorKind,
    required this.normalizedTarget,
    required this.normalizedInput,
    this.highlightIndices = const [],
  });

  final SpellingResult result;
  final int distance;
  final SpellingErrorKind errorKind;
  final String normalizedTarget;
  final String normalizedInput;

  /// Indices in [normalizedTarget] indicating where a single-edit typo occurred.
  final List<int> highlightIndices;

  bool get isExact => result == SpellingResult.exactMatch;

  bool get isTolerant => result == SpellingResult.tolerantMatch;

  bool get isMismatch => result == SpellingResult.mismatch;
}

/// Pure Dart spelling puzzle builder and 1-edit-tolerant spelling evaluator.
class SpellingEvaluator {
  const SpellingEvaluator._();

  static const int minTolerantLetterLength = 4;

  static bool _isAsciiLetter(int codeUnit) {
    return (codeUnit >= 65 && codeUnit <= 90) ||
        (codeUnit >= 97 && codeUnit <= 122);
  }

  /// Extracts lowercase ASCII letters (`a-z`), stripping spaces/hyphens/punctuation.
  static String extractLetters(String raw) {
    final buffer = StringBuffer();
    final lower = raw.toLowerCase();
    for (var i = 0; i < lower.length; i++) {
      final unit = lower.codeUnitAt(i);
      if (_isAsciiLetter(unit)) {
        buffer.writeCharCode(unit);
      }
    }
    return buffer.toString();
  }

  /// Generates a scrambled letter tile list for [targetWord], keeping hyphens,
  /// spaces, apostrophes, and other non-letter characters fixed in [SpellingPuzzle.slots].
  static SpellingPuzzle buildPuzzle(
    String targetWord, {
    math.Random? random,
  }) {
    final trimmed = targetWord.trim();
    final rng = random ?? math.Random();
    final slots = <SpellingSlot>[];
    final letters = <String>[];

    for (var i = 0; i < trimmed.length; i++) {
      final ch = trimmed[i];
      final isLetter = _isAsciiLetter(ch.codeUnitAt(0));
      if (isLetter) {
        final lower = ch.toLowerCase();
        slots.add(
          SpellingSlot(index: i, expectedChar: lower, isFixed: false),
        );
        letters.add(lower);
      } else {
        slots.add(
          SpellingSlot(index: i, expectedChar: ch, isFixed: true),
        );
      }
    }

    final scrambled = List<String>.from(letters);
    final hasDistinctLetters = letters.toSet().length > 1;
    if (hasDistinctLetters) {
      for (var attempt = 0; attempt < 6; attempt++) {
        scrambled.shuffle(rng);
        if (!_listEquals(scrambled, letters)) {
          break;
        }
      }
      if (_listEquals(scrambled, letters)) {
        final swapIdx = scrambled.indexWhere((c) => c != scrambled.first);
        if (swapIdx > 0) {
          final tmp = scrambled[0];
          scrambled[0] = scrambled[swapIdx];
          scrambled[swapIdx] = tmp;
        }
      }
    }

    final tiles = List<SpellingTile>.generate(
      scrambled.length,
      (index) => SpellingTile(id: index, letter: scrambled[index]),
      growable: false,
    );

    return SpellingPuzzle(
      targetWord: trimmed,
      slots: List<SpellingSlot>.unmodifiable(slots),
      scrambledTiles: List<SpellingTile>.unmodifiable(tiles),
    );
  }

  /// Computes Optimal String Alignment (Damerau-Levenshtein) edit distance,
  /// treating single insertion, deletion, substitution, and adjacent
  /// transposition each as cost `1`.
  static int damerauLevenshteinDistance(String a, String b) {
    final m = a.length;
    final n = b.length;
    if (m == 0) return n;
    if (n == 0) return m;

    final dp = List<List<int>>.generate(
      m + 1,
      (_) => List<int>.filled(n + 1, 0),
    );
    for (var i = 0; i <= m; i++) {
      dp[i][0] = i;
    }
    for (var j = 0; j <= n; j++) {
      dp[0][j] = j;
    }

    for (var i = 1; i <= m; i++) {
      final ca = a.codeUnitAt(i - 1);
      for (var j = 1; j <= n; j++) {
        final cb = b.codeUnitAt(j - 1);
        final cost = ca == cb ? 0 : 1;

        var best = dp[i - 1][j] + 1;
        final ins = dp[i][j - 1] + 1;
        if (ins < best) best = ins;
        final sub = dp[i - 1][j - 1] + cost;
        if (sub < best) best = sub;

        if (i > 1 &&
            j > 1 &&
            ca == b.codeUnitAt(j - 2) &&
            a.codeUnitAt(i - 2) == cb) {
          final trans = dp[i - 2][j - 2] + 1;
          if (trans < best) best = trans;
        }
        dp[i][j] = best;
      }
    }

    return dp[m][n];
  }

  /// Evaluates [userInput] against [targetWord] with 1-edit tolerance when
  /// [targetWord]'s pure letter length is `>= 4`.
  static SpellingEvaluation evaluate({
    required String targetWord,
    required String userInput,
  }) {
    final targetLetters = extractLetters(targetWord);
    final inputLetters = extractLetters(userInput);

    // Fallback for degenerate non-ASCII-letter targets.
    if (targetLetters.isEmpty) {
      final normTarget = targetWord.trim().toLowerCase();
      final normInput = userInput.trim().toLowerCase();
      final exact = normTarget == normInput;
      return SpellingEvaluation(
        result: exact ? SpellingResult.exactMatch : SpellingResult.mismatch,
        distance: exact ? 0 : damerauLevenshteinDistance(normTarget, normInput),
        errorKind: exact ? SpellingErrorKind.none : SpellingErrorKind.multiple,
        normalizedTarget: normTarget,
        normalizedInput: normInput,
      );
    }

    if (inputLetters == targetLetters) {
      return SpellingEvaluation(
        result: SpellingResult.exactMatch,
        distance: 0,
        errorKind: SpellingErrorKind.none,
        normalizedTarget: targetLetters,
        normalizedInput: inputLetters,
      );
    }

    final distance = damerauLevenshteinDistance(targetLetters, inputLetters);
    if (targetLetters.length >= minTolerantLetterLength && distance == 1) {
      final (kind, highlights) = _classifySingleEdit(
        targetLetters,
        inputLetters,
      );
      return SpellingEvaluation(
        result: SpellingResult.tolerantMatch,
        distance: 1,
        errorKind: kind,
        normalizedTarget: targetLetters,
        normalizedInput: inputLetters,
        highlightIndices: List<int>.unmodifiable(highlights),
      );
    }

    return SpellingEvaluation(
      result: SpellingResult.mismatch,
      distance: distance,
      errorKind: distance == 1
          ? _classifySingleEdit(targetLetters, inputLetters).$1
          : SpellingErrorKind.multiple,
      normalizedTarget: targetLetters,
      normalizedInput: inputLetters,
    );
  }

  static (SpellingErrorKind, List<int>) _classifySingleEdit(
    String target,
    String input,
  ) {
    if (input.length == target.length - 1) {
      var idx = 0;
      while (idx < input.length && target[idx] == input[idx]) {
        idx++;
      }
      return (SpellingErrorKind.omission, [idx]);
    }

    if (input.length == target.length + 1) {
      var idx = 0;
      while (idx < target.length && target[idx] == input[idx]) {
        idx++;
      }
      final clamped = idx >= target.length ? target.length - 1 : idx;
      return (SpellingErrorKind.insertion, [clamped]);
    }

    if (input.length == target.length) {
      final diffs = <int>[];
      for (var i = 0; i < target.length; i++) {
        if (target[i] != input[i]) {
          diffs.add(i);
        }
      }
      if (diffs.length == 1) {
        return (SpellingErrorKind.substitution, diffs);
      }
      if (diffs.length == 2 &&
          diffs[1] == diffs[0] + 1 &&
          target[diffs[0]] == input[diffs[1]] &&
          target[diffs[1]] == input[diffs[0]]) {
        return (SpellingErrorKind.transposition, diffs);
      }
    }

    return (SpellingErrorKind.multiple, const []);
  }

  static bool _listEquals(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

// =============================================================================
// 5. Offline 4-Choice Quiz Option Builder
// =============================================================================

/// Direction of a 4-option multiple-choice question.
enum QuizDirection {
  enToCn,
  cnToEn,
}

/// Single option rendered in Stage 1 (EN->CN) or Stage 2 (CN->EN) quizzes.
class QuizOption {
  const QuizOption({
    required this.word,
    required this.translation,
    required this.isCorrect,
    this.wordId,
    this.fromPrecomputedDistractor = false,
  });

  final String word;
  final String translation;
  final bool isCorrect;
  final int? wordId;
  final bool fromPrecomputedDistractor;

  String labelFor(QuizDirection direction) => switch (direction) {
        QuizDirection.enToCn => translation,
        QuizDirection.cnToEn => word,
      };
}

/// Builds deduplicated, shuffled 4-option quizzes by prioritizing precomputed
/// orthographic distractors (`words.distractors_json`) and seamlessly
/// backfilling from same-book candidates when fewer than 3 unique distractors exist.
class QuizOptionBuilder {
  const QuizOptionBuilder._();

  /// Extracts a clean single-line core Chinese meaning for quiz display & dedupe.
  static String extractCoreTranslation(String raw) {
    final normalized = raw.replaceAll(r'\n', '\n').trim();
    if (normalized.isEmpty) return '';
    return normalized
        .split('\n')
        .map((line) => line.trim())
        .firstWhere((line) => line.isNotEmpty, orElse: () => '');
  }

  static String _canonicalMeaningKey(String meaning) {
    return meaning
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'\s+'), ' ');
  }

  /// Constructs up to [optionCount] (default `4`) shuffled [QuizOption]s with
  /// unique English words and unique core Chinese translations.
  static List<QuizOption> buildOptions({
    required WordEntry target,
    List<WordEntry> fallbackPool = const [],
    int optionCount = 4,
    math.Random? random,
  }) {
    final rng = random ?? math.Random();
    final targetWord = target.word.trim();
    final targetTranslation = extractCoreTranslation(
      target.briefTranslation.isNotEmpty
          ? target.briefTranslation
          : target.translation,
    );
    final effectiveTargetTranslation =
        targetTranslation.isNotEmpty ? targetTranslation : targetWord;

    final correctOption = QuizOption(
      word: targetWord,
      translation: effectiveTargetTranslation,
      isCorrect: true,
      wordId: target.id,
    );

    final neededDistractors = math.max(0, optionCount - 1);
    final seenWords = <String>{targetWord.toLowerCase()};
    final seenMeanings = <String>{
      if (effectiveTargetTranslation.isNotEmpty)
        _canonicalMeaningKey(effectiveTargetTranslation),
    };
    final distractors = <QuizOption>[];

    // Priority 1: Precomputed orthographic distractors from `vocab.db` v3.
    if (target.distractors.isNotEmpty && distractors.length < neededDistractors) {
      final precomputed = List<WordDistractor>.from(target.distractors)
        ..shuffle(rng);
      for (final d in precomputed) {
        if (distractors.length >= neededDistractors) break;
        final w = d.word.trim();
        final t = extractCoreTranslation(d.translation);
        if (w.isEmpty || t.isEmpty) continue;
        final wKey = w.toLowerCase();
        final mKey = _canonicalMeaningKey(t);
        if (seenWords.contains(wKey) || seenMeanings.contains(mKey)) continue;

        seenWords.add(wKey);
        seenMeanings.add(mKey);
        distractors.add(
          QuizOption(
            word: w,
            translation: t,
            isCorrect: false,
            fromPrecomputedDistractor: true,
          ),
        );
      }
    }

    // Priority 2: Random backfill from same-book candidate pool.
    if (distractors.length < neededDistractors && fallbackPool.isNotEmpty) {
      final candidates = List<WordEntry>.from(fallbackPool)..shuffle(rng);
      for (final candidate in candidates) {
        if (distractors.length >= neededDistractors) break;
        if (candidate.id == target.id) continue;
        final w = candidate.word.trim();
        final t = extractCoreTranslation(
          candidate.briefTranslation.isNotEmpty
              ? candidate.briefTranslation
              : candidate.translation,
        );
        if (w.isEmpty || t.isEmpty) continue;
        final wKey = w.toLowerCase();
        final mKey = _canonicalMeaningKey(t);
        if (seenWords.contains(wKey) || seenMeanings.contains(mKey)) continue;

        seenWords.add(wKey);
        seenMeanings.add(mKey);
        distractors.add(
          QuizOption(
            word: w,
            translation: t,
            isCorrect: false,
            wordId: candidate.id,
            fromPrecomputedDistractor: false,
          ),
        );
      }
    }

    final allOptions = <QuizOption>[correctOption, ...distractors]..shuffle(rng);
    return List<QuizOption>.unmodifiable(allOptions);
  }
}
