import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:hakimi_vocab/models/user_data_models.dart';
import 'package:hakimi_vocab/models/vocab_models.dart';
import 'package:hakimi_vocab/services/study_engine.dart';

WordEntry _makeWord(
  int id,
  String word,
  String translation, {
  List<WordDistractor> distractors = const [],
}) {
  return WordEntry(
    id: id,
    word: word,
    wordLower: word.toLowerCase(),
    phoneticUk: '',
    phoneticUs: '',
    translation: translation,
    definition: '',
    pos: '',
    collins: 0,
    oxford: 0,
    tags: '',
    bnc: 0,
    frq: 0,
    exchange: '',
    sentences: const [],
    phrases: const [],
    synonyms: const [],
    relWords: const [],
    remMethod: '',
    syllableWord: '',
    distractors: distractors,
  );
}

void main() {
  group('SpacedRepetitionScheduler', () {
    test('completeNewWord enters stage 1 learning due tomorrow midnight and excluded today', () {
      final today = DateTime(2026, 12, 17, 20, 30);
      final progress = SpacedRepetitionScheduler.completeNewWord(
        wordId: 101,
        existing: WordProgress(
          wordId: 101,
          isStarred: true,
          updatedAt: today.toUtc(),
        ),
        now: today,
      );

      expect(progress.status, WordLearningStatus.learning);
      expect(progress.stage, 1);
      expect(progress.learnedDate, '2026-12-17');
      expect(progress.nextReviewAt, DateTime(2026, 12, 18));
      expect(progress.isStarred, isTrue);

      // Must NOT enter today's review pool.
      expect(
        SpacedRepetitionScheduler.isDueForReview(progress, now: today),
        isFalse,
      );
      expect(
        SpacedRepetitionScheduler.isDueForReview(
          progress,
          now: DateTime(2026, 12, 17, 23, 59, 59),
        ),
        isFalse,
      );

      // Enters review pool on the next calendar day.
      expect(
        SpacedRepetitionScheduler.isDueForReview(
          progress,
          now: DateTime(2026, 12, 18, 0, 0, 1),
        ),
        isTrue,
      );
    });

    test('advances strictly along 1/2/4/7/15 -> 30/60/120/180 and loops forever at 180 days', () {
      var now = DateTime.utc(2026, 1, 1, 9, 0);
      var progress = SpacedRepetitionScheduler.completeNewWord(
        wordId: 1,
        now: now,
      );

      expect(progress.stage, 1);
      expect(progress.status, WordLearningStatus.learning);
      expect(progress.nextReviewAt, DateTime.utc(2026, 1, 2));

      final expectedLadder = <(int stage, int days, WordLearningStatus status)>[
        (2, 2, WordLearningStatus.learning),
        (3, 4, WordLearningStatus.learning),
        (4, 7, WordLearningStatus.learning),
        (5, 15, WordLearningStatus.learning),
        (6, 30, WordLearningStatus.mastered),
        (7, 60, WordLearningStatus.mastered),
        (8, 120, WordLearningStatus.mastered),
        (9, 180, WordLearningStatus.mastered),
        // Beyond stage 9: stays at stage 9 with 180-day loop forever.
        (9, 180, WordLearningStatus.mastered),
        (9, 180, WordLearningStatus.mastered),
      ];

      for (final (expectedStage, expectedDays, expectedStatus) in expectedLadder) {
        now = progress.nextReviewAt!.add(const Duration(hours: 8));
        expect(
          SpacedRepetitionScheduler.isDueForReview(progress, now: now),
          isTrue,
        );

        final outcome = SpacedRepetitionScheduler.scheduleReview(
          current: progress,
          rating: ReviewRating.know,
          now: now,
        );

        expect(outcome.nextStage, expectedStage);
        expect(outcome.intervalDays, expectedDays);
        expect(outcome.progress.stage, expectedStage);
        expect(outcome.progress.status, expectedStatus);
        expect(outcome.needsSpellingReinforcement, isFalse);
        expect(
          outcome.progress.nextReviewAt,
          SpacedRepetitionScheduler.nextMidnightAfterDays(now, expectedDays),
        );

        if (expectedStage == 6) {
          expect(outcome.promotedToMastered, isTrue);
        }
        progress = outcome.progress;
      }
    });

    test('vague and forgot demote mastered words back to learning and request spelling reinforcement', () {
      final now = DateTime.utc(2026, 5, 10, 14, 0);
      final masteredStage7 = WordProgress(
        wordId: 42,
        stage: 7,
        status: WordLearningStatus.mastered,
        nextReviewAt: DateTime.utc(2026, 5, 10),
        learnedDate: '2026-01-01',
        lapseCount: 1,
        isStarred: true,
        updatedAt: DateTime.utc(2026, 3, 11),
      );

      final vagueOutcome = SpacedRepetitionScheduler.scheduleReview(
        current: masteredStage7,
        rating: ReviewRating.vague,
        now: now,
      );
      expect(vagueOutcome.progress.status, WordLearningStatus.learning);
      expect(vagueOutcome.progress.stage, 5); // max(1, 7 - 2)
      expect(vagueOutcome.progress.nextReviewAt, DateTime.utc(2026, 5, 11));
      expect(vagueOutcome.progress.lapseCount, 1);
      expect(vagueOutcome.needsSpellingReinforcement, isTrue);
      expect(vagueOutcome.demotedFromMastered, isTrue);
      expect(vagueOutcome.progress.isStarred, isTrue);

      final forgotOutcome = SpacedRepetitionScheduler.scheduleReview(
        current: masteredStage7,
        rating: ReviewRating.forgot,
        now: now,
      );
      expect(forgotOutcome.progress.status, WordLearningStatus.learning);
      expect(forgotOutcome.progress.stage, 1);
      expect(forgotOutcome.progress.lapseCount, 2);
      expect(forgotOutcome.progress.nextReviewAt, DateTime.utc(2026, 5, 11));
      expect(forgotOutcome.needsSpellingReinforcement, isTrue);
      expect(forgotOutcome.demotedFromMastered, isTrue);
    });

    test('markMastered sets stage 6 mastered due in 30 days and demotes if forgotten later', () {
      final day0 = DateTime.utc(2026, 6, 1, 10, 0);
      final slashed = SpacedRepetitionScheduler.markMastered(
        wordId: 88,
        now: day0,
      );

      expect(slashed.status, WordLearningStatus.mastered);
      expect(slashed.stage, 6);
      expect(slashed.nextReviewAt, DateTime.utc(2026, 7, 1));
      expect(
        SpacedRepetitionScheduler.isDueForReview(
          slashed,
          now: DateTime.utc(2026, 6, 30, 23, 0),
        ),
        isFalse,
      );

      final day30 = DateTime.utc(2026, 7, 1, 9, 0);
      expect(
        SpacedRepetitionScheduler.isDueForReview(slashed, now: day30),
        isTrue,
      );

      final forgotten = SpacedRepetitionScheduler.scheduleReview(
        current: slashed,
        rating: ReviewRating.forgot,
        now: day30,
      );
      expect(forgotten.progress.status, WordLearningStatus.learning);
      expect(forgotten.progress.stage, 1);
      expect(forgotten.demotedFromMastered, isTrue);
    });

    test('prioritizeDueReviews orders by most overdue first then lowest stage and enforces daily cap', () {
      final now = DateTime.utc(2026, 12, 17, 12, 0);
      final candidates = <WordProgress>[
        // Newly learned today: MUST be excluded even if nextReviewAt were today.
        WordProgress(
          wordId: 1,
          stage: 1,
          status: WordLearningStatus.learning,
          nextReviewAt: DateTime.utc(2026, 12, 17),
          learnedDate: '2026-12-17',
          updatedAt: now,
        ),
        // Future due (tomorrow): MUST be excluded.
        WordProgress(
          wordId: 2,
          stage: 1,
          status: WordLearningStatus.learning,
          nextReviewAt: DateTime.utc(2026, 12, 18),
          learnedDate: '2026-12-10',
          updatedAt: now,
        ),
        // Due today, stage 6 mastered (30-day return).
        WordProgress(
          wordId: 3,
          stage: 6,
          status: WordLearningStatus.mastered,
          nextReviewAt: DateTime.utc(2026, 12, 17),
          learnedDate: '2026-11-01',
          updatedAt: now,
        ),
        // Due today, stage 2 learning (same due date as #3, lower stage => higher priority).
        WordProgress(
          wordId: 4,
          stage: 2,
          status: WordLearningStatus.learning,
          nextReviewAt: DateTime.utc(2026, 12, 17),
          learnedDate: '2026-12-10',
          updatedAt: now,
        ),
        // Overdue by 3 days, stage 4.
        WordProgress(
          wordId: 5,
          stage: 4,
          status: WordLearningStatus.learning,
          nextReviewAt: DateTime.utc(2026, 12, 14),
          learnedDate: '2026-12-01',
          updatedAt: now,
        ),
        // Overdue by 3 days, stage 1 (same overdue as #5, lower stage => MUST come first).
        WordProgress(
          wordId: 6,
          stage: 1,
          status: WordLearningStatus.learning,
          nextReviewAt: DateTime.utc(2026, 12, 14),
          learnedDate: '2026-12-12',
          updatedAt: now,
        ),
      ];

      final batch = SpacedRepetitionScheduler.prioritizeDueReviews(
        candidates,
        now: now,
        dailyReviewCap: 3,
      );

      expect(batch.totalDueCount, 4);
      expect(batch.cappedCount, 3);
      expect(batch.deferredCount, 1);
      expect(
        batch.items.map((p) => p.wordId).toList(),
        equals([6, 5, 4]),
      );

      // Respects alreadyReviewedToday quota deduction.
      final secondBatch = SpacedRepetitionScheduler.prioritizeDueReviews(
        candidates,
        now: now,
        dailyReviewCap: 3,
        alreadyReviewedToday: 2,
      );
      expect(secondBatch.totalDueCount, 4);
      expect(secondBatch.cappedCount, 1);
      expect(secondBatch.deferredCount, 3);
      expect(secondBatch.items.single.wordId, 6);
    });
  });

  group('LearnSessionEngine', () {
    test('strictly advances Stage 1 -> Stage 2 -> Stage 3 with 2..4 interleave spacing and requeues mistakes', () {
      final words = [
        _makeWord(1, 'abandon', 'v. 放弃'),
        _makeWord(2, 'benefit', 'n. 益处'),
        _makeWord(3, 'capture', 'v. 捕获'),
        _makeWord(4, 'deliver', 'v. 递送'),
        _makeWord(5, 'explore', 'v. 探索'),
      ];
      final completedIds = <int>[];
      final engine = LearnSessionEngine(
        words: words,
        onWordCompleted: (w) => completedIds.add(w.id),
        random: math.Random(7),
      );

      // First word passes Stage 1 -> promoted to Stage 2 and interleaved 2..4 slots back.
      expect(engine.currentItem!.word.id, 1);
      expect(engine.currentItem!.stage, LearnStage.enToCnChoice);
      final s1Pass = engine.submitStageResult(passed: true);
      expect(s1Pass.passed, isTrue);
      expect(s1Pass.nextStage, LearnStage.cnToEnChoice);
      expect(s1Pass.wordCompleted, isFalse);
      expect(s1Pass.reinsertedIndex, inInclusiveRange(2, 4));

      // Next word (#2) misses Stage 1 -> keeps Stage 1, pushed to tail, shows detail card.
      expect(engine.currentItem!.word.id, 2);
      final s1Fail = engine.submitStageResult(passed: false);
      expect(s1Fail.passed, isFalse);
      expect(s1Fail.shouldShowDetailCard, isTrue);
      expect(s1Fail.nextStage, LearnStage.enToCnChoice);
      expect(engine.pendingQueue.last.word.id, 2);
      expect(engine.pendingQueue.last.stage, LearnStage.enToCnChoice);
      expect(engine.pendingQueue.last.mistakeCount, 1);

      // Drive the entire session to completion, answering all stages correctly.
      var safety = 0;
      while (!engine.isFinished && safety < 50) {
        safety++;
        final item = engine.currentItem!;
        if (item.stage == LearnStage.spelling) {
          final res = engine.submitSpelling(item.word.word);
          expect(res.wordCompleted, isTrue);
        } else {
          final res = engine.submitStageResult(passed: true);
          expect(res.wordCompleted, isFalse);
        }
      }

      expect(engine.isFinished, isTrue);
      expect(completedIds.toSet(), equals({1, 2, 3, 4, 5}));
      expect(engine.completedWords.length, 5);
      expect(engine.totalMistakeCount, 1);
    });

    test('skipCurrentAsMastered removes word immediately and invokes onWordMastered', () {
      final words = [
        _makeWord(10, 'simple', 'adj. 简单的'),
        _makeWord(11, 'complex', 'adj. 复杂的'),
      ];
      final masteredIds = <int>[];
      final completedIds = <int>[];
      final engine = LearnSessionEngine(
        words: words,
        onWordCompleted: (w) => completedIds.add(w.id),
        onWordMastered: (w) => masteredIds.add(w.id),
      );

      final skipped = engine.skipCurrentAsMastered();
      expect(skipped.slashedAsMastered, isTrue);
      expect(skipped.word.id, 10);
      expect(masteredIds, equals([10]));
      expect(completedIds, isEmpty);
      expect(engine.currentItem!.word.id, 11);
      expect(engine.remainingWordCount, 1);
      expect(engine.finishedWordCount, 1);
    });
  });

  group('ReviewSessionEngine', () {
    test('schedules in-session spelling reinforcement on vague/forgot ratings', () {
      final now = DateTime.utc(2026, 12, 17, 10, 0);
      final w1 = _makeWord(1, 'abandon', 'v. 放弃');
      final w2 = _makeWord(2, 'benefit', 'n. 益处');
      final p1 = WordProgress(
        wordId: 1,
        stage: 3,
        status: WordLearningStatus.learning,
        nextReviewAt: DateTime.utc(2026, 12, 17),
        updatedAt: now,
      );
      final p2 = WordProgress(
        wordId: 2,
        stage: 2,
        status: WordLearningStatus.learning,
        nextReviewAt: DateTime.utc(2026, 12, 17),
        updatedAt: now,
      );

      final engine = ReviewSessionEngine(
        items: [
          ReviewQueueItem(word: w1, progress: p1),
          ReviewQueueItem(word: w2, progress: p2),
        ],
      );

      // Rate w1 as forgot -> triggers spelling reinforcement in session.
      final r1 = engine.submitRecallRating(ReviewRating.forgot, now: now);
      expect(r1.spellingScheduled, isTrue);
      expect(r1.completedInSession, isFalse);
      expect(r1.scheduleOutcome!.progress.stage, 1);

      // Rate w2 as know -> completes immediately.
      final r2 = engine.submitRecallRating(ReviewRating.know, now: now);
      expect(r2.spellingScheduled, isFalse);
      expect(r2.completedInSession, isTrue);

      // Now w1 appears in spellingReinforcement phase.
      expect(engine.currentItem!.word.id, 1);
      expect(engine.currentItem!.phase, ReviewCardPhase.spellingReinforcement);

      // Wrong spelling keeps it in queue; tolerant spelling passes and finishes.
      final bad = engine.submitReinforcementSpelling('xyz');
      expect(bad.completedInSession, isFalse);
      expect(engine.isFinished, isFalse);

      final tolerant = engine.submitReinforcementSpelling('abnadon');
      expect(tolerant.completedInSession, isTrue);
      expect(tolerant.spellingEvaluation!.result, SpellingResult.tolerantMatch);
      expect(engine.isFinished, isTrue);
    });
  });

  group('SpellingEvaluator', () {
    test('builds scrambled letter tiles while keeping hyphens and spaces fixed in slots', () {
      final puzzle = SpellingEvaluator.buildPuzzle(
        'well-known',
        random: math.Random(42),
      );

      expect(puzzle.slots.length, 10);
      expect(puzzle.slots[4].expectedChar, '-');
      expect(puzzle.slots[4].isFixed, isTrue);
      expect(puzzle.editableLetterCount, 9);
      expect(
        puzzle.scrambledTiles.any((t) => t.letter == '-'),
        isFalse,
      );

      final sortedOriginal = 'wellknown'.split('')..sort();
      final sortedTiles = puzzle.scrambledTiles.map((t) => t.letter).toList()
        ..sort();
      expect(sortedTiles, equals(sortedOriginal));

      // Assembles answer restoring the fixed hyphen automatically.
      final assembled = puzzle.assembleAnswer('wellknown'.split(''));
      expect(assembled, 'well-known');

      final spacePuzzle = SpellingEvaluator.buildPuzzle(
        'take off',
        random: math.Random(1),
      );
      expect(spacePuzzle.slots[4].expectedChar, ' ');
      expect(spacePuzzle.slots[4].isFixed, isTrue);
      expect(spacePuzzle.editableLetterCount, 7);
    });

    test('supports exactMatch, 1-edit tolerantMatch (omission/insertion/substitution/transposition), and strict mismatch', () {
      // Exact match (case-insensitive & ignores hyphen/spaces).
      expect(
        SpellingEvaluator.evaluate(
          targetWord: 'Abandon',
          userInput: 'abandon',
        ).result,
        SpellingResult.exactMatch,
      );
      expect(
        SpellingEvaluator.evaluate(
          targetWord: 'well-known',
          userInput: 'wellknown',
        ).result,
        SpellingResult.exactMatch,
      );

      // 1-edit omission (漏字).
      final omission = SpellingEvaluator.evaluate(
        targetWord: 'abandon',
        userInput: 'abndon',
      );
      expect(omission.result, SpellingResult.tolerantMatch);
      expect(omission.errorKind, SpellingErrorKind.omission);
      expect(omission.highlightIndices, equals([2]));

      // 1-edit insertion (多字).
      final insertion = SpellingEvaluator.evaluate(
        targetWord: 'abandon',
        userInput: 'abanddon',
      );
      expect(insertion.result, SpellingResult.tolerantMatch);
      expect(insertion.errorKind, SpellingErrorKind.insertion);

      // 1-edit substitution (错字).
      final substitution = SpellingEvaluator.evaluate(
        targetWord: 'abandon',
        userInput: 'abanden',
      );
      expect(substitution.result, SpellingResult.tolerantMatch);
      expect(substitution.errorKind, SpellingErrorKind.substitution);
      expect(substitution.highlightIndices, equals([5]));

      // 1-edit adjacent transposition (相邻换位).
      final transposition = SpellingEvaluator.evaluate(
        targetWord: 'abandon',
        userInput: 'abnadon',
      );
      expect(transposition.result, SpellingResult.tolerantMatch);
      expect(transposition.errorKind, SpellingErrorKind.transposition);
      expect(transposition.highlightIndices, equals([2, 3]));

      // Words with pure letter length < 4 NEVER receive tolerance.
      expect(
        SpellingEvaluator.evaluate(targetWord: 'cat', userInput: 'car').result,
        SpellingResult.mismatch,
      );
      expect(
        SpellingEvaluator.evaluate(targetWord: 'cat', userInput: 'cta').result,
        SpellingResult.mismatch,
      );

      // Words with pure letter length == 4 DO receive 1-edit tolerance.
      expect(
        SpellingEvaluator.evaluate(targetWord: 'test', userInput: 'tset').result,
        SpellingResult.tolerantMatch,
      );

      // Distance >= 2 is always mismatch.
      expect(
        SpellingEvaluator.evaluate(
          targetWord: 'abandon',
          userInput: 'abnedon',
        ).result,
        SpellingResult.mismatch,
      );
    });
  });

  group('QuizOptionBuilder', () {
    test('prioritizes precomputed distractors, deduplicates meanings/words, and backfills from fallback pool', () {
      final target = _makeWord(
        1,
        'abandon',
        'v. 放弃；抛弃\nn. 放任',
        distractors: const [
          WordDistractor(word: 'abundant', translation: 'adj. 丰富的'),
          // Duplicate meaning with target -> must be filtered out.
          WordDistractor(word: 'forsake', translation: 'v. 放弃；抛弃'),
          // Duplicate word with earlier distractor -> must be filtered out.
          WordDistractor(word: 'ABUNDANT', translation: 'adj. 充裕的'),
        ],
      );

      final fallbackPool = [
        target, // Must be excluded.
        _makeWord(2, 'absorb', 'v. 吸收'),
        _makeWord(3, 'abstract', 'adj. 抽象的'),
        _makeWord(4, 'absurd', 'adj. 荒谬的'),
      ];

      final options = QuizOptionBuilder.buildOptions(
        target: target,
        fallbackPool: fallbackPool,
        random: math.Random(99),
      );

      expect(options.length, 4);
      expect(options.where((o) => o.isCorrect).length, 1);
      expect(
        options.where((o) => o.fromPrecomputedDistractor).length,
        1,
      );
      expect(
        options.map((o) => o.word.toLowerCase()).toSet().length,
        4,
      );
      expect(
        options.map((o) => o.translation).toSet().length,
        4,
      );
      expect(
        options.any((o) => o.word == 'abundant'),
        isTrue,
      );
    });
  });

  group('WordProgress serialization & legacy compatibility', () {
    test('preserves v3 fields in toMap/fromMap and falls back gracefully on legacy v2 maps', () {
      final nextReview = DateTime.utc(2026, 12, 20);
      final lastReviewed = DateTime.utc(2026, 12, 17, 10, 0);
      final progress = WordProgress(
        wordId: 77,
        stage: 4,
        nextReviewAt: nextReview,
        learnedDate: '2026-12-01',
        lastReviewedAt: lastReviewed,
        lapseCount: 2,
        status: WordLearningStatus.learning,
        isStarred: true,
        updatedAt: lastReviewed,
      );

      final decoded = WordProgress.fromMap(progress.toMap());
      expect(decoded.wordId, 77);
      expect(decoded.stage, 4);
      expect(decoded.nextReviewAt, nextReview);
      expect(decoded.dueDate, nextReview);
      expect(decoded.learnedDate, '2026-12-01');
      expect(decoded.lastReviewedAt, lastReviewed);
      expect(decoded.lapseCount, 2);
      expect(decoded.lapses, 2);
      expect(decoded.status, WordLearningStatus.learning);
      expect(decoded.isStarred, isTrue);

      // Legacy v2 row lacking stage/next_review_at/learned_date/last_reviewed_at/lapse_count.
      final legacy = WordProgress.fromMap({
        'word_id': 55,
        'due_date': '2026-12-15T00:00:00.000Z',
        'lapses': 3,
        'status': '学习中',
        'is_starred': 1,
        'updated_at': '2026-12-10T08:00:00.000Z',
      });
      expect(legacy.wordId, 55);
      expect(legacy.nextReviewAt, DateTime.utc(2026, 12, 15));
      expect(legacy.lapseCount, 3);
      expect(legacy.stage, 0);
      expect(legacy.learnedDate, isNull);
      expect(legacy.isStarred, isTrue);
    });
  });
}
