import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:hakimi_vocab/models/user_data_models.dart';
import 'package:hakimi_vocab/models/vocab_models.dart';
import 'package:hakimi_vocab/screens/learn_screen.dart';
import 'package:hakimi_vocab/screens/review_screen.dart';
import 'package:hakimi_vocab/services/app_update_service.dart';
import 'package:hakimi_vocab/services/database_helper.dart';
import 'package:hakimi_vocab/services/study_engine.dart';
import 'package:hakimi_vocab/services/study_session_persistence.dart';
import 'package:hakimi_vocab/services/user_data_backup.dart';
import 'package:hakimi_vocab/services/vocab_repository.dart';
import 'package:hakimi_vocab/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

WordEntry _word(int id, String word, String translation) {
  return WordEntry(
    id: id,
    word: word,
    wordLower: word.toLowerCase(),
    phoneticUk: '/$word/',
    phoneticUs: '/$word/',
    translation: translation,
    definition: 'definition of $word',
    pos: 'n.',
    collins: 3,
    oxford: 1,
    tags: 'cet4',
    bnc: 100 + id,
    frq: 100 + id,
    exchange: '',
    sentences: [
      WordSentence(
        en: 'We studied the word $word carefully today.',
        cn: '今天我们认真学习了单词 $word。',
      ),
    ],
    phrases: [
      WordPhrase(en: 'use $word', cn: '使用 $word'),
    ],
    synonyms: const [],
    relWords: const [],
    remMethod: '',
    syllableWord: word,
    distractors: [
      WordDistractor(word: 'otherA$id', translation: 'n. 干扰项A$id'),
      WordDistractor(word: 'otherB$id', translation: 'v. 干扰项B$id'),
      WordDistractor(word: 'otherC$id', translation: 'adj. 干扰项C$id'),
    ],
  );
}

List<WordEntry> _makeWords(int count, {int startId = 1}) {
  return List<WordEntry>.generate(
    count,
    (index) {
      final id = startId + index;
      return _word(id, 'alpha$id', 'n. 词义$id');
    },
    growable: false,
  );
}

class _MemoryVocabRepository implements VocabRepository {
  _MemoryVocabRepository({
    required List<WordEntry> words,
    String bookId = 'cet46_core',
    PronunciationAccent accent = PronunciationAccent.us,
    DateTime? now,
  })  : _selectedBookId = bookId,
        _accent = PronunciationAccent.fromStorageKey(accent.storageKey),
        _now = now ?? DateTime(2026, 12, 18, 10, 0),
        _wordsById = {for (final w in words) w.id: w},
        _orderedWords = List<WordEntry>.of(words);

  final Map<int, WordEntry> _wordsById;
  final List<WordEntry> _orderedWords;
  final Map<int, WordProgress> progressById = <int, WordProgress>{};
  final Set<int> starredIds = <int>{};
  final List<int> completedNewWordCalls = <int>[];
  final List<(int, ReviewRating)> reviewCalls = <(int, ReviewRating)>[];

  String _selectedBookId;
  PronunciationAccent _accent;
  final DateTime _now;

  void seedDueReviews(List<WordEntry> words, {int stage = 2}) {
    final dueAt = DateTime.utc(_now.year, _now.month, _now.day);
    for (final w in words) {
      _wordsById[w.id] = w;
      progressById[w.id] = WordProgress(
        wordId: w.id,
        stage: stage,
        status: WordLearningStatus.learning,
        nextReviewAt: dueAt,
        learnedDate: '2026-12-01',
        updatedAt: _now.toUtc(),
      );
    }
  }

  @override
  Future<HomeDashboardData> loadHomeDashboard() async {
    final learnedCount = progressById.values
        .where((p) => p.status != WordLearningStatus.unlearned)
        .length;
    final unlearnedCount = math.max(0, _orderedWords.length - learnedCount);
    final dueCount = progressById.values
        .where((p) => SpacedRepetitionScheduler.isDueForReview(p, now: _now))
        .length;
    return HomeDashboardData(
      currentBook: VocabBook(
        id: _selectedBookId,
        name: '测试词书 $_selectedBookId',
        category: 'college',
        description: '测试用离线词书',
        wordCount: _orderedWords.length,
        sortOrder: 1,
      ),
      bookProgress: BookProgressStats(
        bookId: _selectedBookId,
        totalWords: _orderedWords.length,
        unlearnedCount: unlearnedCount,
        learningCount: learnedCount,
        masteredCount: 0,
        slashedCount: 0,
      ),
      dueReviewCount: dueCount,
      dailyNewGoal: _orderedWords.length,
      dailyReviewCap: 100,
      todayLog: DailyLog(
        dateStr: SpacedRepetitionScheduler.formatCalendarDate(_now),
        checkedIn: true,
        newCount: completedNewWordCalls.length,
        reviewCount: reviewCalls.length,
      ),
      checkedInStreak: 3,
      totalCheckedInDays: 3,
    );
  }

  @override
  Future<LearnQueueBatch> fetchTodayLearnQueue(
    String bookId,
    int dailyNewGoal, {
    DateTime? now,
  }) async {
    final unlearned = _orderedWords.where((w) {
      final p = progressById[w.id];
      return p == null || p.status == WordLearningStatus.unlearned;
    }).take(dailyNewGoal).toList(growable: false);
    return LearnQueueBatch(
      bookId: bookId,
      dailyNewGoal: dailyNewGoal,
      learnedTodayInBook: completedNewWordCalls.length,
      remainingGoalCount: unlearned.length,
      words: unlearned,
      fallbackDistractorPool: _orderedWords,
    );
  }

  @override
  Future<ReviewQueueBatch> fetchTodayReviewQueue(
    String bookId,
    int dailyReviewCap, {
    DateTime? now,
  }) async {
    final effectiveNow = now ?? _now;
    final due = SpacedRepetitionScheduler.prioritizeDueReviews(
      progressById.values,
      now: effectiveNow,
      dailyReviewCap: dailyReviewCap,
      alreadyReviewedToday: 0,
    );
    final items = <ReviewQueueItem>[
      for (final p in due.items)
        if (_wordsById.containsKey(p.wordId))
          ReviewQueueItem(word: _wordsById[p.wordId]!, progress: p),
    ];
    return ReviewQueueBatch(
      bookId: bookId,
      dailyReviewCap: dailyReviewCap,
      reviewedTodayCount: reviewCalls.length,
      totalDueCount: due.totalDueCount,
      items: items,
      deferredCount: due.deferredCount,
      fallbackDistractorPool: _orderedWords,
    );
  }

  @override
  Future<WordProgress> completeNewWordLearn(
    int wordId, {
    DateTime? now,
  }) async {
    completedNewWordCalls.add(wordId);
    final updated = SpacedRepetitionScheduler.completeNewWord(
      wordId: wordId,
      existing: progressById[wordId],
      now: now ?? _now,
    );
    progressById[wordId] = updated;
    return updated;
  }

  @override
  Future<WordProgress> markWordMastered(
    int wordId, {
    DateTime? now,
  }) async {
    final updated = SpacedRepetitionScheduler.markMastered(
      wordId: wordId,
      existing: progressById[wordId],
      now: now ?? _now,
    );
    progressById[wordId] = updated;
    return updated;
  }

  @override
  Future<ReviewScheduleOutcome> submitWordReview(
    int wordId,
    ReviewRating rating, {
    DateTime? now,
  }) async {
    reviewCalls.add((wordId, rating));
    final current = progressById[wordId] ??
        WordProgress(
          wordId: wordId,
          stage: 1,
          status: WordLearningStatus.learning,
          updatedAt: (now ?? _now).toUtc(),
        );
    final outcome = SpacedRepetitionScheduler.scheduleReview(
      current: current,
      rating: rating,
      now: now ?? _now,
    );
    progressById[wordId] = outcome.progress;
    return outcome;
  }

  @override
  Future<WordEntry?> getWordById(int wordId) async => _wordsById[wordId];

  @override
  Future<WordEntry?> getWordByText(String word) async {
    final lower = word.trim().toLowerCase();
    for (final entry in _wordsById.values) {
      if (entry.wordLower == lower) return entry;
    }
    return null;
  }

  @override
  Future<WordProgress?> getWordProgress(int wordId) async =>
      progressById[wordId];

  @override
  Future<Set<int>> getNotebookWordIds(List<int> wordIds) async =>
      wordIds.where(starredIds.contains).toSet();

  @override
  Future<bool> toggleNotebookWord(WordEntry entry) async {
    if (!starredIds.add(entry.id)) {
      starredIds.remove(entry.id);
      return false;
    }
    return true;
  }

  @override
  Future<bool> toggleStar(WordEntry entry) => toggleNotebookWord(entry);

  @override
  Future<String> getSelectedBookId() async => _selectedBookId;

  @override
  Future<void> selectBook(String bookId) async {
    if (_selectedBookId != bookId) {
      _selectedBookId = bookId;
      await StudySessionPersistence.clearLearnSnapshot();
    }
  }

  @override
  Future<PronunciationAccent> getPronunciationAccent() async => _accent;

  @override
  Future<void> updatePronunciationAccent(PronunciationAccent accent) async {
    _accent = accent;
  }

  @override
  Future<bool> getShowCatTree() async => false;

  @override
  Future<void> clearAllUserData() async {
    progressById.clear();
    starredIds.clear();
    completedNewWordCalls.clear();
    reviewCalls.clear();
    await StudySessionPersistence.clearAllSnapshots();
  }

  @override
  Future<UserDataBackupSummary> importUserDataBackupJson(
    String jsonContent,
  ) async {
    await StudySessionPersistence.clearAllSnapshots();
    return const UserDataBackupSummary(
      schemaVersion: UserDataBackup.currentSchemaVersion,
      exportedAt: null,
      wordProgressCount: 0,
      dailyLogCount: 0,
      checkedInDaysCount: 0,
      notebookCount: 0,
      userPlanCount: 0,
    );
  }

  @override
  Future<CheckInResult> performDailyCheckIn() async => CheckInResult(
        dailyLog: DailyLog(
          dateStr: SpacedRepetitionScheduler.formatCalendarDate(_now),
          checkedIn: true,
        ),
        streakDays: 1,
        totalCheckedInDays: 1,
        newlyCheckedIn: false,
      );

  @override
  Future<List<VocabBook>> getAllBooks({String? category}) async => const [];

  @override
  Future<Map<String, BookProgressStats>> getAllBookProgressStats() async =>
      const {};

  @override
  Future<UserPreferences> getUserPreferences() async =>
      UserPreferences(pronunciationAccent: _accent, showCatTree: false);

  @override
  Future<void> updateNickname(String nickname) async {}

  @override
  Future<void> updateDailyNewGoal(int goal) async {}

  @override
  Future<void> updateDailyReviewCap(int cap) async {}

  @override
  Future<void> updateStudyPlanGoals({
    required int dailyNewGoal,
    required int dailyReviewCap,
  }) async {}

  @override
  Future<BookSortMode> getBookSortMode() async => BookSortMode.highToLow;

  @override
  Future<void> updateBookSortMode(BookSortMode mode) async {}

  @override
  Future<bool> getHapticEnabled() async => false;

  @override
  Future<void> updateHapticEnabled(bool enabled) async {}

  @override
  Future<String> getThemePackId() async => UserPreferences.defaultThemePackId;

  @override
  Future<void> updateThemePackId(String themePackId) async {}

  @override
  Future<void> updateShowCatTree(bool show) async {}

  @override
  Future<String> exportUserDataBackupJson() async => '{}';

  @override
  Future<List<WordEntry>> searchDictionary(String query, {int limit = 30}) async =>
      const [];

  @override
  Future<ProfileOverviewData> loadProfileOverview() async =>
      const ProfileOverviewData(
        userStats: UserStudyStats(
          checkedInStreak: 0,
          totalCheckedInDays: 0,
          masteredCount: 0,
          slashedCount: 0,
          learningCount: 0,
          notebookCount: 0,
        ),
        metadata: VocabMetadata(
          schemaVersion: 3,
          builtAt: '',
          totalWords: 0,
          totalBooks: 0,
          sources: '',
          raw: {},
        ),
        currentBook: null,
        dailyNewGoal: 30,
      );

  @override
  Future<UserPlan?> getActivePlan() async => null;

  @override
  Future<UserPlan?> saveActivePlan(String content) async => null;

  @override
  Future<UserPlan?> completePlan(int planId) async => null;

  @override
  Future<UserPlan?> undoCompletePlan(int planId) async => null;

  @override
  Future<List<UserPlan>> getCompletedPlans() async => const [];

  @override
  Future<void> deleteCompletedPlan(int planId) async {}
}

Widget _wrapScreen(Widget child) {
  final controller = AppThemeController();
  return AppThemeScope(
    controller: controller,
    child: MaterialApp(
      theme: HakimiTheme.darkThemeFor(controller.value),
      home: child,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Learn session snapshot persistence', () {
    test(
      'preserves stage1/stage2/stage3 progression, queue order, and pending Stage-3 commit across restore',
      () async {
        SharedPreferences.setMockInitialValues({});
        final today = DateTime(2026, 12, 18, 14, 0);
        final words = _makeWords(8);
        final repo = _MemoryVocabRepository(words: words, now: today);

        final engine = LearnSessionEngine(
          words: words,
          random: math.Random(42),
        );

        // Pass word 1 through Stage 1 -> promoted to Stage 2.
        final w1 = engine.currentItem!.word;
        expect(w1.id, 1);
        engine.submitStageResult(passed: true);
        expect(engine.showingDetail, isTrue);
        engine.advanceFromDetail();

        // Advance words 2..7 through Stage 1 so word 1 reappears at Stage 2.
        while (engine.currentItem!.word.id != 1) {
          engine.submitStageResult(passed: true);
          engine.advanceFromDetail();
        }
        expect(engine.currentItem!.stage, LearnStage.stage2);

        // Pass word 1 through Stage 2 -> promoted to Stage 3, and stay on detail
        // (simulating OS kill while viewing Stage 2 detail screen!).
        engine.submitRecallJudgment(recognized: true);
        expect(engine.showingDetail, isTrue);

        final expectedQueueSnapshot = engine.pendingQueue
            .map((item) => (item.word.id, item.stage, item.mistakeCount))
            .toList(growable: false);

        await StudySessionPersistence.saveLearnSession(
          engine: engine,
          bookId: 'cet46_core',
          now: today,
        );

        final restored = await StudySessionPersistence.loadLearnSession(
          repository: repo,
          bookId: 'cet46_core',
          now: today,
          random: math.Random(42),
        );

        expect(restored, isNotNull);
        expect(restored!.engine, isNotNull);
        final restoredEngine = restored.engine!;

        // Restored engine starts ready on next card with exact queue & stages preserved.
        expect(restoredEngine.showingDetail, isFalse);
        expect(restoredEngine.totalInitialWords, words.length);
        expect(
          restoredEngine.pendingQueue
              .map((item) => (item.word.id, item.stage, item.mistakeCount))
              .toList(growable: false),
          expectedQueueSnapshot,
        );

        final restoredW1 = restoredEngine.pendingQueue
            .firstWhere((item) => item.word.id == 1);
        expect(restoredW1.stage, LearnStage.stage3);

        // Now advance until word 1 reaches Stage 3, pass it, and simulate OS kill
        // BEFORE pressing "下一词" (pending Stage 3 DB commit).
        while (restoredEngine.currentItem!.word.id != 1) {
          restoredEngine.submitStageResult(passed: true);
          restoredEngine.advanceFromDetail();
        }
        expect(restoredEngine.currentItem!.stage, LearnStage.stage3);
        final stage3Outcome = restoredEngine.submitRecallJudgment(recognized: true);
        expect(stage3Outcome.wordCompleted, isTrue);
        expect(restoredEngine.showingDetail, isTrue);

        await StudySessionPersistence.saveLearnSession(
          engine: restoredEngine,
          bookId: 'cet46_core',
          now: today,
          pendingCommitWordIds: [stage3Outcome.word.id],
        );

        final restoredAfterStage3 =
            await StudySessionPersistence.loadLearnSession(
          repository: repo,
          bookId: 'cet46_core',
          now: today,
        );

        expect(restoredAfterStage3, isNotNull);
        expect(restoredAfterStage3!.pendingCommitWordIds, [1]);
        expect(
          restoredAfterStage3.engine!.completedWords.map((w) => w.id),
          contains(1),
        );
        expect(
          restoredAfterStage3.engine!.pendingQueue.any((e) => e.word.id == 1),
          isFalse,
        );
      },
    );

    testWidgets(
      'LearnScreen auto-plays word audio once on entering detail and restores progress on reopen',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final today = DateTime(2026, 12, 18, 15, 0);
        final words = _makeWords(4);
        final repo = _MemoryVocabRepository(
          words: words,
          accent: PronunciationAccent.uk,
          now: today,
        );
        final spokenCalls = <(String, String)>[];

        await tester.pumpWidget(
          _wrapScreen(
            LearnScreen(
              repository: repo,
              now: today,
              random: math.Random(7),
              choiceFeedbackDuration: Duration.zero,
              wrongFeedbackDuration: Duration.zero,
              onSpeak: (text, {String language = 'en-US'}) async {
                spokenCalls.add((text, language));
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('alpha1'), findsOneWidget);
        expect(spokenCalls, isEmpty);

        // Choose the correct meaning for alpha1 (passes Stage 1 -> enters detail).
        await tester.tap(find.text('n. 词义1'));
        await tester.pump();
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('learn_detail_next_btn')), findsOneWidget);
        // Auto-played once with UK preference.
        expect(spokenCalls, [('alpha1', 'en-GB')]);

        // Unrelated setState (toggle star) must NOT replay audio.
        await tester.tap(find.byKey(const Key('learn_star_btn')));
        await tester.pumpAndSettle();
        expect(spokenCalls.length, 1);

        // Simulate OS killing the app while on alpha1's detail page and reopening LearnScreen.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        await tester.pumpWidget(
          _wrapScreen(
            LearnScreen(
              repository: repo,
              now: today,
              random: math.Random(7),
              choiceFeedbackDuration: Duration.zero,
              wrongFeedbackDuration: Duration.zero,
              onSpeak: (text, {String language = 'en-US'}) async {
                spokenCalls.add((text, language));
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Resumes at alpha2 (alpha1 was promoted to Stage 2 and reinserted at tail).
        expect(find.text('alpha2'), findsOneWidget);
        expect(spokenCalls.length, 1);
      },
    );
  });

  group('Review session snapshot persistence', () {
    test(
      'preserves rescue branch stages (rescueStage1~3), rated IDs, and remaining queue across restore',
      () async {
        SharedPreferences.setMockInitialValues({});
        final today = DateTime(2026, 12, 18, 16, 0);
        final words = _makeWords(6, startId: 101);
        final repo = _MemoryVocabRepository(words: words, now: today)
          ..seedDueReviews(words);

        final batch = await repo.fetchTodayReviewQueue(
          'cet46_core',
          100,
          now: today,
        );
        final engine = ReviewSessionEngine(
          items: batch.items,
          random: math.Random(99),
        );

        // Word 101: forgot -> rescueStage1.
        engine.submitRecallRating(ReviewRating.forgot, now: today);
        engine.advanceFromDetail();

        // Word 102: vague -> rescueStage2.
        engine.submitRecallRating(ReviewRating.vague, now: today);
        engine.advanceFromDetail();

        // Word 103: know -> completed immediately.
        engine.submitRecallRating(ReviewRating.know, now: today);
        engine.advanceFromDetail();

        // Advance words 104..106 as know so rescue items surface.
        for (var i = 0; i < 3; i++) {
          engine.submitRecallRating(ReviewRating.know, now: today);
          engine.advanceFromDetail();
        }

        // Word 101 is now at rescueStage1; pass with know -> rescueStage2.
        expect(engine.currentItem!.word.id, 101);
        expect(engine.currentItem!.stage, ReviewCardStage.rescueStage1);
        engine.submitRecallRating(ReviewRating.know, now: today);
        engine.advanceFromDetail();

        // Word 102 is now at rescueStage2; pass choice -> rescueStage3.
        expect(engine.currentItem!.word.id, 102);
        expect(engine.currentItem!.stage, ReviewCardStage.rescueStage2);
        engine.submitRescueChoice(isCorrect: true);
        // Stay on detail page to simulate kill right after passing rescueStage2.
        expect(engine.showingDetail, isTrue);

        final expectedQueue = engine.pendingQueue
            .map((e) => (e.word.id, e.stage, e.triggerRating, e.attemptCount))
            .toList(growable: false);

        await StudySessionPersistence.saveReviewSession(
          engine: engine,
          bookId: 'cet46_core',
          now: today,
        );

        final restored = await StudySessionPersistence.loadReviewSession(
          repository: repo,
          bookId: 'cet46_core',
          now: today,
          random: math.Random(99),
        );

        expect(restored, isNotNull);
        expect(restored!.showingDetail, isFalse);
        expect(restored.totalInitialWords, 6);
        expect(restored.completedWordCount, 4);
        expect(restored.ratedCount, 6);
        expect(
          restored.completedWords.map((w) => w.id).toList(),
          [103, 104, 105, 106],
        );
        expect(
          restored.pendingQueue
              .map((e) => (e.word.id, e.stage, e.triggerRating, e.attemptCount))
              .toList(growable: false),
          expectedQueue,
        );
        expect(
          restored.pendingQueue
              .firstWhere((e) => e.word.id == 101)
              .stage,
          ReviewCardStage.rescueStage2,
        );
        expect(
          restored.pendingQueue
              .firstWhere((e) => e.word.id == 102)
              .stage,
          ReviewCardStage.rescueStage3,
        );
      },
    );

    testWidgets(
      'ReviewScreen auto-plays word audio once on entering detail and restores rescue branch on reopen',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final today = DateTime(2026, 12, 18, 17, 0);
        final words = _makeWords(2, startId: 201);
        final repo = _MemoryVocabRepository(
          words: words,
          accent: PronunciationAccent.us,
          now: today,
        )..seedDueReviews(words);
        final spokenCalls = <(String, String)>[];

        await tester.pumpWidget(
          _wrapScreen(
            ReviewScreen(
              repository: repo,
              now: today,
              random: math.Random(5),
              onSpeak: (text, {String language = 'en-US'}) async {
                spokenCalls.add((text, language));
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('alpha201'), findsOneWidget);
        expect(spokenCalls, isEmpty);

        // Mark alpha201 as "模糊" -> enters rescueStage2 and opens detail page.
        await tester.tap(find.byKey(const Key('review_btn_vague')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('review_detail_next_btn')), findsOneWidget);
        expect(spokenCalls, [('alpha201', 'en-US')]);

        // Unrelated star toggle must NOT replay audio.
        await tester.tap(find.byKey(const Key('review_star_btn')));
        await tester.pumpAndSettle();
        expect(spokenCalls.length, 1);

        // Simulate app restart while on detail page.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        await tester.pumpWidget(
          _wrapScreen(
            ReviewScreen(
              repository: repo,
              now: today,
              random: math.Random(5),
              onSpeak: (text, {String language = 'en-US'}) async {
                spokenCalls.add((text, language));
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Resumes at alpha202, and alpha201 remains scheduled in rescueStage2.
        expect(find.text('alpha202'), findsOneWidget);
        await tester.tap(find.byKey(const Key('review_btn_know')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('review_detail_next_btn')));
        await tester.pumpAndSettle();

        // alpha201 surfaces in rescueStage2 (4-choice card).
        expect(find.byKey(const Key('review_rescue2_word')), findsOneWidget);
        expect(find.text('alpha201'), findsOneWidget);
      },
    );
  });

  group('Snapshot invalidation on date change, book switch, and data clear', () {
    test('cross-day date change invalidates Learn and Review snapshots', () async {
      SharedPreferences.setMockInitialValues({});
      final day1 = DateTime(2026, 12, 18, 22, 0);
      final day2 = DateTime(2026, 12, 19, 8, 0);
      final words = _makeWords(4, startId: 301);
      final repo = _MemoryVocabRepository(words: words, now: day1)
        ..seedDueReviews(words);

      final learnEngine = LearnSessionEngine(words: words);
      await StudySessionPersistence.saveLearnSession(
        engine: learnEngine,
        bookId: 'cet46_core',
        now: day1,
      );

      final reviewBatch =
          await repo.fetchTodayReviewQueue('cet46_core', 100, now: day1);
      final reviewEngine = ReviewSessionEngine(items: reviewBatch.items);
      await StudySessionPersistence.saveReviewSession(
        engine: reviewEngine,
        bookId: 'cet46_core',
        now: day1,
      );

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(StudySessionPersistence.learnSessionKey), isTrue);
      expect(prefs.containsKey(StudySessionPersistence.reviewSessionKey), isTrue);

      // Loading on day 2 invalidates and deletes stale snapshots.
      final restoredLearn = await StudySessionPersistence.loadLearnSession(
        repository: repo,
        bookId: 'cet46_core',
        now: day2,
      );
      final restoredReview = await StudySessionPersistence.loadReviewSession(
        repository: repo,
        bookId: 'cet46_core',
        now: day2,
      );

      expect(restoredLearn, isNull);
      expect(restoredReview, isNull);
      expect(
        prefs.containsKey(StudySessionPersistence.learnSessionKey),
        isFalse,
      );
      expect(
        prefs.containsKey(StudySessionPersistence.reviewSessionKey),
        isFalse,
      );
    });

    test('switching book or clearing user data invalidates snapshots cleanly', () async {
      SharedPreferences.setMockInitialValues({
        'hakimi_selected_book_id': 'cet46_core',
        'hakimi_theme_pack_id': 'gemini_starry',
      });
      final today = DateTime(2026, 12, 18, 12, 0);
      final words = _makeWords(3, startId: 401);
      final repo = _MemoryVocabRepository(words: words, now: today)
        ..seedDueReviews(words);

      await StudySessionPersistence.saveLearnSession(
        engine: LearnSessionEngine(words: words),
        bookId: 'cet46_core',
        now: today,
      );

      // Mismatched bookId invalidates Learn snapshot even before explicit clear.
      final wrongBookRestore = await StudySessionPersistence.loadLearnSession(
        repository: repo,
        bookId: 'ielts',
        now: today,
      );
      expect(wrongBookRestore, isNull);

      // Re-save both Learn and Review snapshots, then verify clearUserCachePreferences
      // removes both while keeping user preferences intact.
      await StudySessionPersistence.saveLearnSession(
        engine: LearnSessionEngine(words: words),
        bookId: 'cet46_core',
        now: today,
      );
      final reviewBatch =
          await repo.fetchTodayReviewQueue('cet46_core', 100, now: today);
      await StudySessionPersistence.saveReviewSession(
        engine: ReviewSessionEngine(items: reviewBatch.items),
        bookId: 'cet46_core',
        now: today,
      );

      final prefs = await SharedPreferences.getInstance();
      await DatabaseHelper.clearUserCachePreferences(prefs);

      expect(
        prefs.containsKey(StudySessionPersistence.learnSessionKey),
        isFalse,
      );
      expect(
        prefs.containsKey(StudySessionPersistence.reviewSessionKey),
        isFalse,
      );
      expect(prefs.getString('hakimi_selected_book_id'), 'cet46_core');
      expect(prefs.getString('hakimi_theme_pack_id'), 'gemini_starry');

      // Corrupt JSON payload is silently discarded.
      await prefs.setString(
        StudySessionPersistence.learnSessionKey,
        '{corrupt-json',
      );
      final corruptResult = await StudySessionPersistence.loadLearnSession(
        repository: repo,
        bookId: 'cet46_core',
        now: today,
      );
      expect(corruptResult, isNull);
      expect(
        prefs.containsKey(StudySessionPersistence.learnSessionKey),
        isFalse,
      );
    });
  });

  group('AppUpdateService.cleanupStaleUpdateApks', () {
    test('deletes residual update APK and partial temp files while preserving unrelated cache', () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'hakimi_apk_cleanup_test_',
      );
      try {
        final staleApk = File(
          p.join(tempDir.path, AppUpdateService.updateApkFileName),
        );
        final stalePart = File(
          p.join(tempDir.path, '${AppUpdateService.updateApkFileName}.part'),
        );
        final staleTmp = File(
          p.join(tempDir.path, '${AppUpdateService.updateApkFileName}.tmp'),
        );
        final unrelatedFile = File(p.join(tempDir.path, 'keep_me.txt'));
        final audioCacheDir = Directory(p.join(tempDir.path, 'word_audio_cache'));
        await audioCacheDir.create(recursive: true);
        final audioFile = File(p.join(audioCacheDir.path, 'apple_us.mp3'));

        await staleApk.writeAsBytes(List<int>.filled(1024, 1));
        await stalePart.writeAsBytes(List<int>.filled(512, 2));
        await staleTmp.writeAsBytes(List<int>.filled(256, 3));
        await unrelatedFile.writeAsString('preserve');
        await audioFile.writeAsBytes(List<int>.filled(64, 4));

        final deleted = await AppUpdateService.instance.cleanupStaleUpdateApks(
          tempDirectoryProvider: () async => tempDir,
        );

        expect(deleted, 3);
        expect(await staleApk.exists(), isFalse);
        expect(await stalePart.exists(), isFalse);
        expect(await staleTmp.exists(), isFalse);
        expect(await unrelatedFile.exists(), isTrue);
        expect(await audioFile.exists(), isTrue);

        // Second call is idempotent and returns 0 without throwing.
        final deletedAgain =
            await AppUpdateService.instance.cleanupStaleUpdateApks(
          tempDirectoryProvider: () async => tempDir,
        );
        expect(deletedAgain, 0);
      } finally {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    });
  });
}
