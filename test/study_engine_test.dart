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
  List<WordSentence> sentences = const [],
  List<WordPhrase> phrases = const [],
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
    sentences: sentences,
    phrases: phrases,
    synonyms: const [],
    relWords: const [],
    remMethod: '',
    syllableWord: '',
    distractors: distractors,
  );
}

List<WordEntry> _makeWordBatch(int count, {int startId = 1}) {
  return List<WordEntry>.generate(
    count,
    (index) {
      final id = startId + index;
      return _makeWord(
        id,
        'word${String.fromCharCode(97 + (index % 26))}$id',
        'n. 释义$id',
        sentences: [
          WordSentence(
            en: 'This example uses word$id in context.',
            cn: '这是一个包含第$id个词的例句。',
          ),
        ],
      );
    },
    growable: false,
  );
}

ReviewQueueItem _makeReviewItem(
  WordEntry word, {
  int stage = 3,
  WordLearningStatus status = WordLearningStatus.learning,
  required DateTime now,
}) {
  return ReviewQueueItem(
    word: word,
    progress: WordProgress(
      wordId: word.id,
      stage: stage,
      status: status,
      nextReviewAt: DateTime.utc(now.year, now.month, now.day),
      learnedDate: '2026-12-01',
      updatedAt: now,
    ),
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
    test('resolves English-only context prompt (sentence -> phrase fallback -> none)', () {
      final withSentence = _makeWord(
        1,
        'abandon',
        'v. 放弃',
        sentences: const [
          WordSentence(en: 'They had to abandon the ship.', cn: '他们不得不弃船。'),
        ],
        phrases: const [
          WordPhrase(en: 'abandon hope', cn: '放弃希望'),
        ],
      );
      final prompt1 = LearnContextPrompt.resolve(withSentence);
      expect(prompt1.kind, LearnContextPromptKind.sentence);
      expect(prompt1.englishText, 'They had to abandon the ship.');
      expect(prompt1.hasContext, isTrue);

      final phraseOnly = _makeWord(
        2,
        'take off',
        'v. 起飞',
        phrases: const [
          WordPhrase(en: 'take off quickly', cn: '迅速起飞'),
        ],
      );
      final prompt2 = LearnContextPrompt.resolve(phraseOnly);
      expect(prompt2.kind, LearnContextPromptKind.phrase);
      expect(prompt2.englishText, 'take off quickly');

      final bareOnly = _makeWord(3, 'zephyr', 'n. 和风');
      final prompt3 = LearnContextPrompt.resolve(bareOnly);
      expect(prompt3.kind, LearnContextPromptKind.none);
      expect(prompt3.hasContext, isFalse);
    });

    test('advances stage1 -> stage2 -> stage3 with strict 6..7 gap and tail fallback when < 6 remain', () {
      final words = _makeWordBatch(12);
      final completedIds = <int>[];
      final engine = LearnSessionEngine(
        words: words,
        onWordCompleted: (w) => completedIds.add(w.id),
        random: math.Random(17),
      );

      // Word #1 passes stage1 -> promoted to stage2 and reinserted skipping 6..7 words.
      expect(engine.currentItem!.word.id, 1);
      expect(engine.currentItem!.stage, LearnStage.stage1);
      final s1Pass = engine.submitChoiceAnswer(
        const QuizOption(word: 'worda1', translation: 'n. 释义1', isCorrect: true),
      );
      expect(s1Pass.passed, isTrue);
      expect(s1Pass.shouldShowDetailCard, isTrue);
      expect(s1Pass.canUndoAsWrong, isTrue);
      expect(s1Pass.nextStage, LearnStage.stage2);
      expect(s1Pass.reinsertedIndex, inInclusiveRange(6, 7));
      expect(engine.showingDetail, isTrue);
      expect(engine.canUndoAsWrong, isTrue);
      expect(engine.pendingQueue[s1Pass.reinsertedIndex!].word.id, 1);
      expect(engine.pendingQueue[s1Pass.reinsertedIndex!].stage, LearnStage.stage2);

      // Must dismiss mandatory detail view before submitting the next card.
      expect(() => engine.submitStageResult(passed: true), throwsStateError);
      expect(engine.advanceFromDetail(), isTrue);
      expect(engine.showingDetail, isFalse);

      // Word #2 clicks "看答案" in stage1 -> treated as wrong, stays stage1, reinserted 6..7 later.
      expect(engine.currentItem!.word.id, 2);
      final revealWrong = engine.submitRevealAnswer();
      expect(revealWrong.passed, isFalse);
      expect(revealWrong.shouldShowDetailCard, isTrue);
      expect(revealWrong.canUndoAsWrong, isFalse);
      expect(revealWrong.nextStage, LearnStage.stage1);
      expect(revealWrong.reinsertedIndex, inInclusiveRange(6, 7));
      expect(engine.showingDetail, isTrue);
      expect(engine.canUndoAsWrong, isFalse);
      expect(() => engine.undoLastPassAsWrong(), throwsStateError);
      engine.advanceFromDetail();

      // Drive entire session to completion while checking every pass enters detail
      // and respects 6..7 gap (or tail when remaining queue < 6).
      var safety = 0;
      while (!engine.isFinished && safety < 200) {
        safety++;
        final item = engine.currentItem!;
        final remainingAfterPop = engine.remainingWordCount - 1;
        late final LearnStepOutcome outcome;
        if (item.stage == LearnStage.stage1) {
          outcome = engine.submitChoiceAnswer(
            QuizOption(
              word: item.word.word,
              translation: item.word.translation,
              isCorrect: true,
            ),
          );
        } else {
          outcome = engine.submitRecallJudgment(recognized: true);
        }

        expect(engine.showingDetail, isTrue);
        expect(outcome.shouldShowDetailCard, isTrue);
        if (outcome.wordCompleted) {
          expect(item.stage, LearnStage.stage3);
          expect(outcome.nextStage, isNull);
          expect(outcome.reinsertedIndex, isNull);
        } else {
          if (remainingAfterPop >= 6) {
            expect(
              outcome.reinsertedIndex,
              inInclusiveRange(6, math.min(7, remainingAfterPop)),
            );
          } else {
            expect(outcome.reinsertedIndex, remainingAfterPop);
          }
        }
        engine.advanceFromDetail();
      }

      expect(engine.isFinished, isTrue);
      expect(completedIds.toSet(), equals(words.map((w) => w.id).toSet()));
      expect(engine.completedWords.length, words.length);
      expect(engine.totalMistakeCount, 1);
    });

    test('silently resets to stage1 on stage2/stage3 failure and reinserts 6..7 words later', () {
      final words = _makeWordBatch(45);
      final engine = LearnSessionEngine(
        words: words,
        random: math.Random(5),
      );

      void advanceToWord1(int expectedSteps) {
        var steps = 0;
        while (engine.currentItem!.word.id != 1) {
          engine.skipCurrentAsMastered();
          steps++;
        }
        expect(steps, expectedSteps);
      }

      // Advance word #1 to stage2, then verify it resurfaces after exact 6..7 intervening words.
      final pass1 = engine.submitStageResult(passed: true);
      expect(pass1.nextStage, LearnStage.stage2);
      expect(pass1.reinsertedIndex, inInclusiveRange(6, 7));
      engine.advanceFromDetail();

      advanceToWord1(pass1.reinsertedIndex!);
      expect(engine.currentItem!.stage, LearnStage.stage2);

      // Fail word #1 at stage2 -> silently resets to stage1 at gap 6..7.
      final failStage2 = engine.submitRecallJudgment(recognized: false);
      expect(failStage2.passed, isFalse);
      expect(failStage2.stage, LearnStage.stage2);
      expect(failStage2.nextStage, LearnStage.stage1);
      expect(failStage2.reinsertedIndex, inInclusiveRange(6, 7));
      expect(failStage2.canUndoAsWrong, isFalse);
      expect(engine.pendingQueue[failStage2.reinsertedIndex!].stage, LearnStage.stage1);
      expect(engine.pendingQueue[failStage2.reinsertedIndex!].mistakeCount, 1);
      engine.advanceFromDetail();

      // Advance word #1 back through stage1 -> stage2 -> stage3.
      advanceToWord1(failStage2.reinsertedIndex!);
      expect(engine.currentItem!.stage, LearnStage.stage1);
      final retryS1 = engine.submitStageResult(passed: true);
      expect(retryS1.nextStage, LearnStage.stage2);
      engine.advanceFromDetail();

      advanceToWord1(retryS1.reinsertedIndex!);
      expect(engine.currentItem!.stage, LearnStage.stage2);
      final retryS2 = engine.submitRecallJudgment(recognized: true);
      expect(retryS2.nextStage, LearnStage.stage3);
      engine.advanceFromDetail();

      advanceToWord1(retryS2.reinsertedIndex!);

      // Fail word #1 at stage3 -> silently resets all the way to stage1 at gap 6..7.
      expect(engine.currentItem!.word.id, 1);
      expect(engine.currentItem!.stage, LearnStage.stage3);
      final failStage3 = engine.submitRecallJudgment(recognized: false);
      expect(failStage3.passed, isFalse);
      expect(failStage3.wordCompleted, isFalse);
      expect(failStage3.nextStage, LearnStage.stage1);
      expect(failStage3.reinsertedIndex, inInclusiveRange(6, 7));
      expect(engine.pendingQueue[failStage3.reinsertedIndex!].stage, LearnStage.stage1);
      expect(engine.pendingQueue[failStage3.reinsertedIndex!].mistakeCount, 2);
      expect(engine.completedWords.any((w) => w.id == 1), isFalse);
    });

    test('undoLastPassAsWrong reverts stage1/stage2 passes and withdraws stage3 completion count', () {
      final words = _makeWordBatch(10);
      final completedIds = <int>[];
      final revertedIds = <int>[];
      final engine = LearnSessionEngine(
        words: words,
        onWordCompleted: (w) => completedIds.add(w.id),
        onWordCompletionReverted: (w) => revertedIds.add(w.id),
        random: math.Random(11),
      );

      // 1. Pass stage1 on word #1, then tap "记错了" in detail view.
      final s1Pass = engine.submitStageResult(passed: true);
      expect(s1Pass.nextStage, LearnStage.stage2);
      expect(engine.showingDetail, isTrue);
      expect(engine.canUndoAsWrong, isTrue);

      final undone1 = engine.undoLastPassAsWrong();
      expect(undone1.passed, isFalse);
      expect(undone1.undoneAsWrong, isTrue);
      expect(undone1.canUndoAsWrong, isFalse);
      expect(undone1.nextStage, LearnStage.stage1);
      expect(undone1.reinsertedIndex, inInclusiveRange(6, 7));
      expect(engine.canUndoAsWrong, isFalse);
      expect(engine.showingDetail, isTrue);
      // Exactly one copy of word #1 remains in queue, now back at stage1.
      final copiesAfterUndo1 =
          engine.pendingQueue.where((item) => item.word.id == 1).toList();
      expect(copiesAfterUndo1.length, 1);
      expect(copiesAfterUndo1.single.stage, LearnStage.stage1);
      expect(copiesAfterUndo1.single.mistakeCount, 1);
      // Cannot undo twice.
      expect(() => engine.undoLastPassAsWrong(), throwsStateError);
      engine.advanceFromDetail();

      // 2. Drive a single-word session to stage3 pass, verify final detail blocks isFinished,
      // then undo stage3 completion via "记错了".
      final singleCompleted = <int>[];
      final singleReverted = <int>[];
      final singleEngine = LearnSessionEngine(
        words: [_makeWord(99, 'resilient', 'adj. 有韧性的')],
        onWordCompleted: (w) => singleCompleted.add(w.id),
        onWordCompletionReverted: (w) => singleReverted.add(w.id),
        random: math.Random(3),
      );

      // stage1 -> stage2 -> stage3
      singleEngine.submitStageResult(passed: true);
      singleEngine.advanceFromDetail();
      singleEngine.submitRecallJudgment(recognized: true);
      singleEngine.advanceFromDetail();
      expect(singleEngine.currentItem!.stage, LearnStage.stage3);

      // stage3 pass: completed count becomes 1, but isFinished is still false while showingDetail.
      final s3Pass = singleEngine.submitRecallJudgment(recognized: true);
      expect(s3Pass.wordCompleted, isTrue);
      expect(singleCompleted, equals([99]));
      expect(singleEngine.finishedWordCount, 1);
      expect(singleEngine.completedWords.length, 1);
      expect(singleEngine.showingDetail, isTrue);
      expect(singleEngine.canUndoAsWrong, isTrue);
      expect(singleEngine.isFinished, isFalse);

      // Tap "记错了" on stage3 detail -> withdraws completion count and resets to stage1.
      final undone3 = singleEngine.undoLastPassAsWrong();
      expect(undone3.wordCompleted, isFalse);
      expect(undone3.undoneAsWrong, isTrue);
      expect(undone3.nextStage, LearnStage.stage1);
      expect(undone3.reinsertedIndex, 0);
      expect(singleReverted, equals([99]));
      expect(singleEngine.finishedWordCount, 0);
      expect(singleEngine.completedWords, isEmpty);
      expect(singleEngine.remainingWordCount, 1);
      expect(singleEngine.pendingQueue.single.stage, LearnStage.stage1);

      singleEngine.advanceFromDetail();
      expect(singleEngine.isFinished, isFalse);
      expect(singleEngine.currentItem!.word.id, 99);
      expect(singleEngine.currentItem!.stage, LearnStage.stage1);
      expect(completedIds, isEmpty);
      expect(revertedIds, isEmpty);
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
      expect(skipped.shouldShowDetailCard, isFalse);
      expect(skipped.word.id, 10);
      expect(masteredIds, equals([10]));
      expect(completedIds, isEmpty);
      expect(engine.showingDetail, isFalse);
      expect(engine.currentItem!.word.id, 11);
      expect(engine.remainingWordCount, 1);
      expect(engine.finishedWordCount, 1);
    });
  });

  group('ReviewSessionEngine', () {
    test('initial know passes immediately with SRS callback and mandatory detail view', () {
      final now = DateTime.utc(2026, 12, 17, 10, 0);
      final words = _makeWordBatch(2);
      final srsCalls = <(int, ReviewRating)>[];
      final engine = ReviewSessionEngine(
        items: [
          _makeReviewItem(words[0], stage: 3, now: now),
          _makeReviewItem(words[1], stage: 5, now: now),
        ],
        onReviewRated: (w, o) => srsCalls.add((w.id, o.rating)),
        random: math.Random(1),
      );

      final r1 = engine.submitRecallRating(ReviewRating.know, now: now);
      expect(r1.stage, ReviewCardStage.initialRecognize);
      expect(r1.completedInSession, isTrue);
      expect(r1.shouldShowDetailCard, isTrue);
      expect(r1.scheduleOutcome!.nextStage, 4);
      expect(engine.showingDetail, isTrue);
      expect(() => engine.submitRecallRating(ReviewRating.know, now: now), throwsStateError);
      engine.advanceFromDetail();

      final r2 = engine.submitRecallRating(ReviewRating.know, now: now);
      expect(r2.completedInSession, isTrue);
      expect(r2.scheduleOutcome!.promotedToMastered, isTrue);
      expect(engine.showingDetail, isTrue);
      expect(engine.isFinished, isFalse); // Waiting on final detail "下一词".

      engine.advanceFromDetail();
      expect(engine.isFinished, isTrue);
      expect(engine.completedWords.map((w) => w.id).toList(), equals([1, 2]));
      expect(
        srsCalls,
        equals([
          (1, ReviewRating.know),
          (2, ReviewRating.know),
        ]),
      );
    });

    test('Branch A (forgot): rescueStage1 -> rescueStage2 -> rescueStage3 with 9..10 / 11..12 gaps, no demotion, and single SRS write', () {
      final now = DateTime.utc(2026, 12, 17, 10, 0);
      // 90 words so every filler word passes via `know` while keeping >= 12 remaining words.
      final words = _makeWordBatch(90);
      final srsCalls = <(int, ReviewRating, int)>[];
      final engine = ReviewSessionEngine(
        items: words.map((w) => _makeReviewItem(w, stage: 4, now: now)).toList(),
        onReviewRated: (w, o) => srsCalls.add((w.id, o.rating, o.nextStage)),
        random: math.Random(42),
      );

      // Word #1 initial forgot -> triggers SRS forgot once, enters Branch A (rescueStage1) at gap 9..10.
      final initialForgot = engine.submitRecallRating(ReviewRating.forgot, now: now);
      expect(initialForgot.stage, ReviewCardStage.initialRecognize);
      expect(initialForgot.completedInSession, isFalse);
      expect(initialForgot.nextStage, ReviewCardStage.rescueStage1);
      expect(initialForgot.reinsertedIndex, inInclusiveRange(9, 10));
      expect(initialForgot.scheduleOutcome!.progress.stage, 1);
      expect(engine.showingDetail, isTrue);
      expect(engine.pendingQueue[initialForgot.reinsertedIndex!].word.id, 1);
      expect(
        engine.pendingQueue[initialForgot.reinsertedIndex!].stage,
        ReviewCardStage.rescueStage1,
      );
      engine.advanceFromDetail();

      // Advance filler words via `know` so word #1 moves forward by 1 slot per card
      // and verify it resurfaces after the exact reinserted gap.
      void advanceToWord1(int expectedSteps) {
        var steps = 0;
        while (engine.currentItem!.word.id != 1) {
          engine.submitRecallRating(ReviewRating.know, now: now);
          engine.advanceFromDetail();
          steps++;
        }
        expect(steps, expectedSteps);
      }

      // Reach word #1 at rescueStage1.
      advanceToWord1(initialForgot.reinsertedIndex!);
      expect(engine.currentItem!.stage, ReviewCardStage.rescueStage1);

      // rescueStage1 + forgot -> stays in rescueStage1 (no demotion), gap 9..10, NO SRS callback.
      final rs1Forgot = engine.submitRecallRating(ReviewRating.forgot, now: now);
      expect(rs1Forgot.stage, ReviewCardStage.rescueStage1);
      expect(rs1Forgot.nextStage, ReviewCardStage.rescueStage1);
      expect(rs1Forgot.reinsertedIndex, inInclusiveRange(9, 10));
      expect(rs1Forgot.scheduleOutcome, isNull);
      expect(engine.showingDetail, isTrue);
      engine.advanceFromDetail();

      // Reach word #1 at rescueStage1 again -> vague advances to rescueStage2 at gap 9..10.
      advanceToWord1(rs1Forgot.reinsertedIndex!);
      expect(engine.currentItem!.stage, ReviewCardStage.rescueStage1);
      final rs1Vague = engine.submitRecallRating(ReviewRating.vague, now: now);
      expect(rs1Vague.passedStage, isTrue);
      expect(rs1Vague.nextStage, ReviewCardStage.rescueStage2);
      expect(rs1Vague.reinsertedIndex, inInclusiveRange(9, 10));
      expect(rs1Vague.scheduleOutcome, isNull);
      engine.advanceFromDetail();

      // Reach word #1 at rescueStage2 (4-choice).
      advanceToWord1(rs1Vague.reinsertedIndex!);
      expect(engine.currentItem!.stage, ReviewCardStage.rescueStage2);
      expect(() => engine.submitRecallRating(ReviewRating.know), throwsStateError);

      // rescueStage2 + "看答案" -> stays in rescueStage2 (does NOT demote to rescueStage1), gap 9..10.
      final rs2Reveal = engine.submitRescueRevealAnswer();
      expect(rs2Reveal.passedStage, isFalse);
      expect(rs2Reveal.nextStage, ReviewCardStage.rescueStage2);
      expect(rs2Reveal.reinsertedIndex, inInclusiveRange(9, 10));
      expect(rs2Reveal.scheduleOutcome, isNull);
      expect(engine.showingDetail, isTrue);
      engine.advanceFromDetail();

      // Reach word #1 at rescueStage2 again -> correct choice promotes to rescueStage3 at extended gap 11..12!
      advanceToWord1(rs2Reveal.reinsertedIndex!);
      expect(engine.currentItem!.stage, ReviewCardStage.rescueStage2);
      final rs2Pass = engine.submitRescueChoiceAnswer(
        const QuizOption(word: 'worda1', translation: 'n. 释义1', isCorrect: true),
      );
      expect(rs2Pass.passedStage, isTrue);
      expect(rs2Pass.nextStage, ReviewCardStage.rescueStage3);
      expect(rs2Pass.reinsertedIndex, inInclusiveRange(11, 12));
      expect(rs2Pass.scheduleOutcome, isNull);
      expect(engine.pendingQueue[rs2Pass.reinsertedIndex!].word.id, 1);
      expect(
        engine.pendingQueue[rs2Pass.reinsertedIndex!].stage,
        ReviewCardStage.rescueStage3,
      );
      engine.advanceFromDetail();

      // Reach word #1 at rescueStage3 (CN -> EN).
      advanceToWord1(rs2Pass.reinsertedIndex!);
      expect(engine.currentItem!.stage, ReviewCardStage.rescueStage3);

      // rescueStage3 + vague -> stays in rescueStage3 (no demotion), gap 11..12.
      final rs3Vague = engine.submitRecallRating(ReviewRating.vague, now: now);
      expect(rs3Vague.passedStage, isFalse);
      expect(rs3Vague.completedInSession, isFalse);
      expect(rs3Vague.nextStage, ReviewCardStage.rescueStage3);
      expect(rs3Vague.reinsertedIndex, inInclusiveRange(11, 12));
      expect(rs3Vague.scheduleOutcome, isNull);
      engine.advanceFromDetail();

      // Reach word #1 at rescueStage3 again -> forgot also stays in rescueStage3 at gap 11..12.
      advanceToWord1(rs3Vague.reinsertedIndex!);
      final rs3Forgot = engine.submitRecallRating(ReviewRating.forgot, now: now);
      expect(rs3Forgot.nextStage, ReviewCardStage.rescueStage3);
      expect(rs3Forgot.reinsertedIndex, inInclusiveRange(11, 12));
      engine.advanceFromDetail();

      // Reach word #1 at rescueStage3 -> know completes review with NO extra SRS write.
      advanceToWord1(rs3Forgot.reinsertedIndex!);
      final rs3Pass = engine.submitRecallRating(ReviewRating.know, now: now);
      expect(rs3Pass.passedStage, isTrue);
      expect(rs3Pass.completedInSession, isTrue);
      expect(rs3Pass.nextStage, isNull);
      expect(rs3Pass.scheduleOutcome, isNull);
      expect(engine.showingDetail, isTrue);
      engine.advanceFromDetail();

      // Word #1 is in completedWords, and SRS callback fired EXACTLY once (initial forgot).
      expect(engine.completedWords.any((w) => w.id == 1), isTrue);
      final word1SrsCalls = srsCalls.where((c) => c.$1 == 1).toList();
      expect(word1SrsCalls, equals([(1, ReviewRating.forgot, 1)]));
    });

    test('Branch B (vague): skips rescueStage1 straight to rescueStage2 (9..10) -> rescueStage3 (11..12) -> done', () {
      final now = DateTime.utc(2026, 12, 17, 10, 0);
      final words = _makeWordBatch(40);
      final srsCalls = <(int, ReviewRating)>[];
      final engine = ReviewSessionEngine(
        items: words
            .map(
              (w) => _makeReviewItem(
                w,
                stage: 6,
                status: WordLearningStatus.mastered,
                now: now,
              ),
            )
            .toList(),
        onReviewRated: (w, o) => srsCalls.add((w.id, o.rating)),
        random: math.Random(19),
      );

      void advanceToWord1(int expectedSteps) {
        var steps = 0;
        while (engine.currentItem!.word.id != 1) {
          engine.submitRecallRating(ReviewRating.know, now: now);
          engine.advanceFromDetail();
          steps++;
        }
        expect(steps, expectedSteps);
      }

      // Word #1 initial vague -> demotes mastered to learning in SRS, skips rescueStage1 -> rescueStage2 (gap 9..10).
      final initialVague = engine.submitRecallRating(ReviewRating.vague, now: now);
      expect(initialVague.scheduleOutcome!.demotedFromMastered, isTrue);
      expect(initialVague.scheduleOutcome!.progress.stage, 4); // max(1, 6 - 2)
      expect(initialVague.nextStage, ReviewCardStage.rescueStage2);
      expect(initialVague.reinsertedIndex, inInclusiveRange(9, 10));
      expect(engine.pendingQueue[initialVague.reinsertedIndex!].stage, ReviewCardStage.rescueStage2);
      engine.advanceFromDetail();

      // Never entered rescueStage1; immediately surfaces at rescueStage2.
      advanceToWord1(initialVague.reinsertedIndex!);
      expect(engine.currentItem!.stage, ReviewCardStage.rescueStage2);
      final rs2Pass = engine.submitRescueChoice(isCorrect: true);
      expect(rs2Pass.nextStage, ReviewCardStage.rescueStage3);
      expect(rs2Pass.reinsertedIndex, inInclusiveRange(11, 12));
      engine.advanceFromDetail();

      advanceToWord1(rs2Pass.reinsertedIndex!);
      expect(engine.currentItem!.stage, ReviewCardStage.rescueStage3);
      final rs3Pass = engine.submitRecallRating(ReviewRating.know, now: now);
      expect(rs3Pass.completedInSession, isTrue);
      expect(rs3Pass.scheduleOutcome, isNull);
      engine.advanceFromDetail();

      expect(engine.completedWords.any((w) => w.id == 1), isTrue);
      expect(srsCalls.where((c) => c.$1 == 1).toList(), equals([(1, ReviewRating.vague)]));
    });

    test('short review queue falls back to tail insertion cleanly', () {
      final now = DateTime.utc(2026, 12, 17, 10, 0);
      final words = _makeWordBatch(3);
      final engine = ReviewSessionEngine(
        items: words.map((w) => _makeReviewItem(w, stage: 2, now: now)).toList(),
        random: math.Random(2),
      );

      final r1 = engine.submitRecallRating(ReviewRating.forgot, now: now);
      expect(r1.nextStage, ReviewCardStage.rescueStage1);
      expect(r1.reinsertedIndex, 2); // Only 2 remaining -> tail.
      engine.advanceFromDetail();

      engine.submitRecallRating(ReviewRating.know, now: now);
      engine.advanceFromDetail();
      engine.submitRecallRating(ReviewRating.know, now: now);
      engine.advanceFromDetail();

      // Only word #1 remains -> progresses rescueStage1 -> rescueStage2 -> rescueStage3 -> done.
      expect(engine.currentItem!.word.id, 1);
      expect(engine.currentItem!.stage, ReviewCardStage.rescueStage1);
      final s1 = engine.submitRecallRating(ReviewRating.know, now: now);
      expect(s1.nextStage, ReviewCardStage.rescueStage2);
      expect(s1.reinsertedIndex, 0);
      engine.advanceFromDetail();

      final s2 = engine.submitRescueChoice(isCorrect: true);
      expect(s2.nextStage, ReviewCardStage.rescueStage3);
      expect(s2.reinsertedIndex, 0);
      engine.advanceFromDetail();

      final s3 = engine.submitRecallRating(ReviewRating.know, now: now);
      expect(s3.completedInSession, isTrue);
      expect(engine.isFinished, isFalse);
      engine.advanceFromDetail();
      expect(engine.isFinished, isTrue);
      expect(engine.completedWords.length, 3);
    });
  });

  group('OptionalSpellingEngine', () {
    test('builds letter-only editable slots with fixed hyphens/spaces, applies 1-edit tolerance, and requeues mismatches 6..7 slots later', () {
      final words = <WordEntry>[
        _makeWord(1, 'well-known', 'adj. 著名的'),
        _makeWord(2, 'take off', 'v. 起飞'),
        _makeWord(3, 'abandon', 'v. 放弃'),
        _makeWord(4, 'cat', 'n. 猫'),
        ..._makeWordBatch(8, startId: 5),
      ];

      final engine = OptionalSpellingEngine(
        words: words,
        random: math.Random(23),
      );

      expect(engine.totalInitialWords, 12);

      // Word #1 ('well-known'): 9 editable letter slots, hyphen at index 4 is fixed.
      final firstItem = engine.currentItem!;
      expect(firstItem.word.word, 'well-known');
      expect(firstItem.slots.length, 10);
      expect(firstItem.slots[4].expectedChar, '-');
      expect(firstItem.slots[4].isFixed, isTrue);
      expect(firstItem.editableLetterCount, 9);

      // Misspell word #1 -> mismatch, reinserted skipping 6..7 words.
      final miss1 = engine.submitSpelling('well-xxxx');
      expect(miss1.passed, isFalse);
      expect(miss1.evaluation.result, SpellingResult.mismatch);
      expect(miss1.reinsertedIndex, inInclusiveRange(6, 7));
      expect(engine.pendingQueue[miss1.reinsertedIndex!].word.id, 1);
      expect(engine.totalMistakeCount, 1);

      // Word #2 ('take off'): 7 editable letter slots, space at index 4 is fixed.
      final secondItem = engine.currentItem!;
      expect(secondItem.slots[4].expectedChar, ' ');
      expect(secondItem.slots[4].isFixed, isTrue);
      expect(secondItem.editableLetterCount, 7);
      final exact2 = engine.submitSpelling('take off');
      expect(exact2.passed, isTrue);
      expect(exact2.exactMatch, isTrue);

      // Word #3 ('abandon'): 1-edit transposition -> tolerantMatch passes.
      final tolerant3 = engine.submitSpelling('abnadon');
      expect(tolerant3.passed, isTrue);
      expect(tolerant3.tolerantMatch, isTrue);
      expect(tolerant3.evaluation.errorKind, SpellingErrorKind.transposition);

      // Word #4 ('cat', length 3 < 4): 1-edit substitution is strict mismatch -> reinserted 6..7 later.
      final miss4 = engine.submitSpelling('car');
      expect(miss4.passed, isFalse);
      expect(miss4.evaluation.result, SpellingResult.mismatch);
      expect(miss4.reinsertedIndex, inInclusiveRange(6, 7));

      // Complete all remaining words (including requeued #1 and #4).
      var guard = 0;
      while (!engine.isFinished && guard < 50) {
        guard++;
        final target = engine.currentItem!.word.word;
        final res = engine.submitSpelling(target);
        expect(res.passed, isTrue);
      }

      expect(engine.isFinished, isTrue);
      expect(engine.passedWordCount, 12);
      expect(engine.exactMatchCount, 11);
      expect(engine.tolerantMatchCount, 1);
      expect(engine.totalMistakeCount, 2);
      expect(engine.passedWords.map((w) => w.id).toSet(), equals(words.map((w) => w.id).toSet()));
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
