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
  forgot('忘记');

  const ReviewRating(this.label);

  final String label;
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
        needsSpelling = false;
      case ReviewRating.vague:
        nextStage = math.max(minStage, effectiveStage - 2);
        nextStatus = WordLearningStatus.learning;
        intervalDays = 1;
        nextLapseCount = current.lapseCount;
        needsSpelling = true;
      case ReviewRating.forgot:
        nextStage = minStage;
        nextStatus = WordLearningStatus.learning;
        intervalDays = 1;
        nextLapseCount = current.lapseCount + 1;
        needsSpelling = true;
    }

    final nextReview = nextMidnightAfterDays(currentNow, intervalDays);
    final updated = current.copyWith(
      stability: intervalDays.toDouble(),
      nextReviewAt: nextReview,
      reps: current.reps + 1,
      lapseCount: nextLapseCount,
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
// 2. Strict 3-Stage New-Word Queue State Machine (LearnSessionEngine)
// =============================================================================

/// Strict three-stage progression for each newly learned word.
enum LearnStage {
  /// Stage 1: English word -> choose Chinese meaning (4 options).
  enToCnChoice(1, '看词识义'),

  /// Stage 2: Chinese meaning -> choose English word (4 options).
  cnToEnChoice(2, '反向巩固'),

  /// Stage 3: Tolerant scrambled-letter spelling.
  spelling(3, '乱序拼写');

  const LearnStage(this.stepNumber, this.label);

  final int stepNumber;
  final String label;

  LearnStage? get next => switch (this) {
        LearnStage.enToCnChoice => LearnStage.cnToEnChoice,
        LearnStage.cnToEnChoice => LearnStage.spelling,
        LearnStage.spelling => null,
      };
}

/// Active item inside [LearnSessionEngine]'s interleaved learning queue.
class LearnQueueItem {
  const LearnQueueItem({
    required this.word,
    this.stage = LearnStage.enToCnChoice,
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
    this.spellingEvaluation,
    this.nextStage,
    this.reinsertedIndex,
  });

  final WordEntry word;
  final LearnStage stage;
  final bool passed;

  /// `true` when the word passed Stage 3 and finished today's new-word learning.
  final bool wordCompleted;

  /// `true` when the word was skipped via "太简单 / 斩掉".
  final bool slashedAsMastered;

  /// `true` when the user missed this step and the UI should show the minimal explanation card.
  final bool shouldShowDetailCard;

  /// Populated when [stage] is [LearnStage.spelling].
  final SpellingEvaluation? spellingEvaluation;

  /// Next stage if the word advanced and was re-inserted into the queue.
  final LearnStage? nextStage;

  /// Queue index where the item was re-inserted (`null` if completed or slashed).
  final int? reinsertedIndex;
}

/// Pure Dart queue state machine driving the strict 3-stage new-word flow:
/// Stage 1 (EN->CN) -> Stage 2 (CN->EN) -> Stage 3 (tolerant spelling).
class LearnSessionEngine {
  LearnSessionEngine({
    required List<WordEntry> words,
    this.onWordCompleted,
    this.onWordMastered,
    this.minInterleaveGap = 2,
    this.maxInterleaveGap = 4,
    math.Random? random,
  })  : assert(minInterleaveGap >= 1),
        assert(maxInterleaveGap >= minInterleaveGap),
        _random = random ?? math.Random(),
        _totalInitialWords = words.length,
        _queue = words
            .map((word) => LearnQueueItem(word: word))
            .toList(growable: true);

  /// Callback invoked immediately when a word clears Stage 3.
  final void Function(WordEntry word)? onWordCompleted;

  /// Callback invoked immediately when a word is skipped via one-tap mastery ("斩词").
  final void Function(WordEntry word)? onWordMastered;

  /// Minimum number of intervening words before the same word's next stage appears.
  final int minInterleaveGap;

  /// Maximum number of intervening words before the same word's next stage appears.
  final int maxInterleaveGap;

  final math.Random _random;
  final int _totalInitialWords;
  final List<LearnQueueItem> _queue;
  final List<WordEntry> _completedWords = <WordEntry>[];
  final List<WordEntry> _masteredWords = <WordEntry>[];
  int _totalMistakeCount = 0;

  int get totalInitialWords => _totalInitialWords;

  LearnQueueItem? get currentItem => _queue.isEmpty ? null : _queue.first;

  bool get isFinished => _queue.isEmpty;

  List<LearnQueueItem> get pendingQueue => List<LearnQueueItem>.unmodifiable(_queue);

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

  /// Submits a choice selection for Stage 1 or Stage 2.
  LearnStepOutcome submitChoiceAnswer(QuizOption selected) {
    return submitStageResult(passed: selected.isCorrect);
  }

  /// Evaluates [userInput] with [SpellingEvaluator] for Stage 3 and updates queue state.
  ///
  /// When [acceptTolerantMatch] is `true` (default), both [SpellingResult.exactMatch]
  /// and [SpellingResult.tolerantMatch] advance/complete Stage 3 while still returning
  /// [LearnStepOutcome.spellingEvaluation] for gentle error highlighting.
  LearnStepOutcome submitSpelling(
    String userInput, {
    bool acceptTolerantMatch = true,
  }) {
    final item = currentItem;
    if (item == null) {
      throw StateError('LearnSessionEngine has no remaining words.');
    }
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

  /// Advances or re-queues the current word based on whether the stage [passed].
  LearnStepOutcome submitStageResult({
    required bool passed,
    SpellingEvaluation? spellingEvaluation,
  }) {
    if (_queue.isEmpty) {
      throw StateError('LearnSessionEngine has no remaining words.');
    }

    final current = _queue.removeAt(0);

    if (!passed) {
      _totalMistakeCount++;
      final requeued = current.copyWith(
        mistakeCount: current.mistakeCount + 1,
        lastAttemptFailed: true,
      );
      _queue.add(requeued);
      return LearnStepOutcome(
        word: current.word,
        stage: current.stage,
        passed: false,
        wordCompleted: false,
        slashedAsMastered: false,
        shouldShowDetailCard: true,
        spellingEvaluation: spellingEvaluation,
        nextStage: current.stage,
        reinsertedIndex: _queue.length - 1,
      );
    }

    final nextStage = current.stage.next;
    if (nextStage == null) {
      _completedWords.add(current.word);
      onWordCompleted?.call(current.word);
      return LearnStepOutcome(
        word: current.word,
        stage: current.stage,
        passed: true,
        wordCompleted: true,
        slashedAsMastered: false,
        shouldShowDetailCard: false,
        spellingEvaluation: spellingEvaluation,
      );
    }

    final span = maxInterleaveGap - minInterleaveGap + 1;
    final desiredGap = minInterleaveGap + _random.nextInt(span);
    final insertIndex = math.min(desiredGap, _queue.length);
    final promoted = current.copyWith(
      stage: nextStage,
      lastAttemptFailed: false,
    );
    _queue.insert(insertIndex, promoted);

    return LearnStepOutcome(
      word: current.word,
      stage: current.stage,
      passed: true,
      wordCompleted: false,
      slashedAsMastered: false,
      shouldShowDetailCard: false,
      spellingEvaluation: spellingEvaluation,
      nextStage: nextStage,
      reinsertedIndex: insertIndex,
    );
  }

  /// Immediately removes the current word from the learning queue and invokes
  /// [onWordMastered] ("一键跳过 / 太简单 / 斩掉").
  LearnStepOutcome skipCurrentAsMastered() {
    if (_queue.isEmpty) {
      throw StateError('LearnSessionEngine has no remaining words.');
    }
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
    );
  }
}

// =============================================================================
// 2B. Review Queue & In-Session Spelling Reinforcement Engine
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

/// Phase of a card inside an active [ReviewSessionEngine] session.
enum ReviewCardPhase {
  /// Standard recall card where user rates `know` / `vague` / `forgot`.
  recall,

  /// In-session spelling reinforcement inserted after a `vague` or `forgot` rating.
  spellingReinforcement,
}

/// Active item inside [ReviewSessionEngine].
class ReviewSessionItem {
  const ReviewSessionItem({
    required this.word,
    required this.progress,
    this.phase = ReviewCardPhase.recall,
    this.triggerRating,
  });

  final WordEntry word;
  final WordProgress progress;
  final ReviewCardPhase phase;
  final ReviewRating? triggerRating;
}

/// Outcome returned when advancing a card inside [ReviewSessionEngine].
class ReviewStepOutcome {
  const ReviewStepOutcome({
    required this.word,
    required this.phase,
    required this.completedInSession,
    this.scheduleOutcome,
    this.spellingEvaluation,
    this.spellingScheduled = false,
  });

  final WordEntry word;
  final ReviewCardPhase phase;
  final bool completedInSession;
  final ReviewScheduleOutcome? scheduleOutcome;
  final SpellingEvaluation? spellingEvaluation;
  final bool spellingScheduled;
}

/// Pure Dart review session state machine that handles recall ratings (`know` /
/// `vague` / `forgot`) and automatically inserts in-session spelling
/// reinforcement cards whenever a word is rated `vague` or `forgot`.
class ReviewSessionEngine {
  ReviewSessionEngine({
    required List<ReviewQueueItem> items,
    this.onReviewRated,
    this.reinforcementGap = 2,
  })  : _totalInitialWords = items.length,
        _queue = items
            .map(
              (item) => ReviewSessionItem(
                word: item.word,
                progress: item.progress,
              ),
            )
            .toList(growable: true);

  final void Function(WordEntry word, ReviewScheduleOutcome outcome)?
      onReviewRated;
  final int reinforcementGap;

  final int _totalInitialWords;
  final List<ReviewSessionItem> _queue;
  final Set<int> _ratedWordIds = <int>{};
  final Set<int> _completedWordIds = <int>{};
  final Set<int> _slashedWordIds = <int>{};

  int get totalInitialWords => _totalInitialWords;

  ReviewSessionItem? get currentItem => _queue.isEmpty ? null : _queue.first;

  bool get isFinished => _queue.isEmpty;

  int get ratedCount => _ratedWordIds.length;

  int get completedWordCount => _completedWordIds.length;

  int get slashedWordCount => _slashedWordIds.length;

  int get remainingCardCount => _queue.length;

  List<ReviewSessionItem> get pendingQueue =>
      List<ReviewSessionItem>.unmodifiable(_queue);

  /// Submits a recall rating (`know` / `vague` / `forgot`) for the current recall card.
  ReviewStepOutcome submitRecallRating(
    ReviewRating rating, {
    DateTime? now,
  }) {
    if (_queue.isEmpty) {
      throw StateError('ReviewSessionEngine has no remaining items.');
    }
    final current = _queue.removeAt(0);
    if (current.phase != ReviewCardPhase.recall) {
      throw StateError(
        'Current card is in spellingReinforcement phase; call submitReinforcementSpelling instead.',
      );
    }

    final outcome = SpacedRepetitionScheduler.scheduleReview(
      current: current.progress,
      rating: rating,
      now: now,
    );
    _ratedWordIds.add(current.word.id);
    onReviewRated?.call(current.word, outcome);

    if (outcome.needsSpellingReinforcement) {
      final insertIndex = math.min(reinforcementGap, _queue.length);
      _queue.insert(
        insertIndex,
        ReviewSessionItem(
          word: current.word,
          progress: outcome.progress,
          phase: ReviewCardPhase.spellingReinforcement,
          triggerRating: rating,
        ),
      );
      return ReviewStepOutcome(
        word: current.word,
        phase: ReviewCardPhase.recall,
        completedInSession: false,
        scheduleOutcome: outcome,
        spellingScheduled: true,
      );
    }

    _completedWordIds.add(current.word.id);
    return ReviewStepOutcome(
      word: current.word,
      phase: ReviewCardPhase.recall,
      completedInSession: true,
      scheduleOutcome: outcome,
      spellingScheduled: false,
    );
  }

  /// Submits spelling input for an in-session [ReviewCardPhase.spellingReinforcement] card.
  ReviewStepOutcome submitReinforcementSpelling(
    String userInput, {
    bool acceptTolerantMatch = true,
  }) {
    if (_queue.isEmpty) {
      throw StateError('ReviewSessionEngine has no remaining items.');
    }
    final current = _queue.removeAt(0);
    if (current.phase != ReviewCardPhase.spellingReinforcement) {
      throw StateError(
        'Current card is in recall phase; call submitRecallRating instead.',
      );
    }

    final evaluation = SpellingEvaluator.evaluate(
      targetWord: current.word.word,
      userInput: userInput,
    );
    final passed = evaluation.result == SpellingResult.exactMatch ||
        (acceptTolerantMatch &&
            evaluation.result == SpellingResult.tolerantMatch);

    if (!passed) {
      _queue.add(current);
      return ReviewStepOutcome(
        word: current.word,
        phase: ReviewCardPhase.spellingReinforcement,
        completedInSession: false,
        spellingEvaluation: evaluation,
      );
    }

    _completedWordIds.add(current.word.id);
    return ReviewStepOutcome(
      word: current.word,
      phase: ReviewCardPhase.spellingReinforcement,
      completedInSession: true,
      spellingEvaluation: evaluation,
    );
  }

  /// Immediately marks the current review card's word as mastered ("一键斩词")
  /// and removes all remaining cards for that word from the session queue.
  ReviewStepOutcome skipCurrentAsMastered() {
    if (_queue.isEmpty) {
      throw StateError('ReviewSessionEngine has no remaining items.');
    }
    final current = _queue.removeAt(0);
    _queue.removeWhere((item) => item.word.id == current.word.id);
    _ratedWordIds.add(current.word.id);
    _completedWordIds.add(current.word.id);
    _slashedWordIds.add(current.word.id);
    return ReviewStepOutcome(
      word: current.word,
      phase: current.phase,
      completedInSession: true,
    );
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
