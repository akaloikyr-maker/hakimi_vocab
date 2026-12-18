import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:hakimi_vocab/models/user_data_models.dart';
import 'package:hakimi_vocab/models/vocab_models.dart';
import 'package:hakimi_vocab/screens/learn_screen.dart';
import 'package:hakimi_vocab/screens/review_screen.dart';
import 'package:hakimi_vocab/services/study_engine.dart';
import 'package:hakimi_vocab/services/user_data_backup.dart';
import 'package:hakimi_vocab/services/vocab_repository.dart';
import 'package:hakimi_vocab/theme/app_theme.dart';
import 'package:hakimi_vocab/widgets/sleeping_cat_widget.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

WordEntry _buildWord(int id, String word, String translation) {
  return WordEntry(
    id: id,
    word: word,
    wordLower: word.toLowerCase(),
    phoneticUk: 'test$id',
    phoneticUs: 'test$id',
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
        en: 'We carefully practice the word $word every evening.',
        cn: '我们每天晚上认真练习单词 $word。',
      ),
    ],
    phrases: [
      WordPhrase(en: 'study $word', cn: '学习 $word'),
    ],
    synonyms: const [],
    relWords: const [],
    remMethod: '',
    syllableWord: word,
    distractors: [
      WordDistractor(word: 'distA$id', translation: 'n. 干扰项A$id'),
      WordDistractor(word: 'distB$id', translation: 'v. 干扰项B$id'),
      WordDistractor(word: 'distC$id', translation: 'adj. 干扰项C$id'),
    ],
  );
}

List<WordEntry> _buildWordBatch(int count, {int startId = 1}) {
  return List<WordEntry>.generate(
    count,
    (index) {
      final id = startId + index;
      return _buildWord(id, 'vocabword$id', 'n. 核心释义$id');
    },
    growable: false,
  );
}

class _V053TestRepository implements VocabRepository {
  _V053TestRepository({
    required this.showCatTree,
    required this.learnWords,
    this.reviewItems = const [],
  });

  static const VocabBook _book = VocabBook(
    id: 'cet46_core',
    name: '四六级核心词',
    category: 'college',
    description: 'v0.5.3 测试词书',
    wordCount: 100,
    sortOrder: 1,
  );

  bool showCatTree;
  final List<WordEntry> learnWords;
  final List<ReviewQueueItem> reviewItems;

  @override
  Future<bool> getShowCatTree() async => showCatTree;

  @override
  Future<void> updateShowCatTree(bool show) async {
    showCatTree = show;
  }

  @override
  Future<HomeDashboardData> loadHomeDashboard() async {
    return HomeDashboardData(
      currentBook: _book,
      bookProgress: const BookProgressStats(
        bookId: 'cet46_core',
        totalWords: 100,
        unlearnedCount: 80,
        learningCount: 10,
        masteredCount: 10,
        slashedCount: 0,
      ),
      dueReviewCount: reviewItems.length,
      dailyNewGoal: learnWords.length,
      todayLog: const DailyLog(dateStr: '2026-12-18'),
      checkedInStreak: 3,
      totalCheckedInDays: 5,
    );
  }

  @override
  Future<ProfileOverviewData> loadProfileOverview() async {
    return ProfileOverviewData(
      userStats: const UserStudyStats(
        checkedInStreak: 3,
        totalCheckedInDays: 5,
        masteredCount: 10,
        slashedCount: 0,
        learningCount: 10,
        notebookCount: 0,
      ),
      metadata: const VocabMetadata(
        schemaVersion: 3,
        builtAt: '2026-12-18',
        totalWords: 19509,
        totalBooks: 17,
        sources: 'ECDICT',
        raw: {},
      ),
      currentBook: _book,
      dailyNewGoal: UserPreferences.defaultDailyNewGoal,
      showCatTree: showCatTree,
    );
  }

  @override
  Future<PronunciationAccent> getPronunciationAccent() async =>
      PronunciationAccent.us;

  @override
  Future<void> updatePronunciationAccent(PronunciationAccent accent) async {}

  @override
  Future<LearnQueueBatch> fetchTodayLearnQueue(
    String bookId,
    int dailyNewGoal, {
    DateTime? now,
  }) async {
    return LearnQueueBatch(
      bookId: bookId,
      dailyNewGoal: dailyNewGoal,
      learnedTodayInBook: 0,
      remainingGoalCount: learnWords.length,
      words: learnWords,
      fallbackDistractorPool: learnWords,
    );
  }

  @override
  Future<ReviewQueueBatch> fetchTodayReviewQueue(
    String bookId,
    int dailyReviewCap, {
    DateTime? now,
  }) async {
    return ReviewQueueBatch(
      bookId: bookId,
      dailyReviewCap: dailyReviewCap,
      reviewedTodayCount: 0,
      totalDueCount: reviewItems.length,
      items: reviewItems,
      deferredCount: 0,
      fallbackDistractorPool: learnWords,
    );
  }

  @override
  Future<Set<int>> getNotebookWordIds(List<int> wordIds) async => const {};

  @override
  Future<UserPreferences> getUserPreferences() async =>
      UserPreferences(showCatTree: showCatTree);

  @override
  Future<ReviewScheduleOutcome> submitWordReview(
    int wordId,
    ReviewRating rating, {
    DateTime? now,
  }) async {
    return ReviewScheduleOutcome(
      progress: WordProgress(
        wordId: wordId,
        stage: 1,
        status: WordLearningStatus.learning,
        updatedAt: (now ?? DateTime.now()).toUtc(),
      ),
      rating: rating,
      previousStage: 1,
      nextStage: 1,
      intervalDays: 1,
      needsSpellingReinforcement: rating != ReviewRating.know,
      demotedFromMastered: false,
      promotedToMastered: false,
    );
  }

  @override
  Future<WordProgress> completeNewWordLearn(int wordId, {DateTime? now}) async {
    return WordProgress(
      wordId: wordId,
      stage: 1,
      status: WordLearningStatus.learning,
      updatedAt: (now ?? DateTime.now()).toUtc(),
    );
  }

  @override
  Future<WordProgress> markWordMastered(int wordId, {DateTime? now}) async {
    return WordProgress(
      wordId: wordId,
      stage: 6,
      status: WordLearningStatus.mastered,
      updatedAt: (now ?? DateTime.now()).toUtc(),
    );
  }

  @override
  Future<CheckInResult> performDailyCheckIn() async =>
      throw UnimplementedError();

  @override
  Future<List<VocabBook>> getAllBooks({String? category}) async => const [_book];

  @override
  Future<Map<String, BookProgressStats>> getAllBookProgressStats() async =>
      const {};

  @override
  Future<String> getSelectedBookId() async => _book.id;

  @override
  Future<void> selectBook(String bookId) async {}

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
  Future<BookSortMode> getBookSortMode() async =>
      UserPreferences.defaultBookSortMode;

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
  Future<void> clearAllUserData() async {}

  @override
  Future<String> exportUserDataBackupJson() async => '{}';

  @override
  Future<UserDataBackupSummary> importUserDataBackupJson(
    String jsonContent,
  ) async =>
      throw UnimplementedError();

  @override
  Future<List<WordEntry>> searchDictionary(
    String query, {
    int limit = 30,
  }) async =>
      const [];

  @override
  Future<WordEntry?> getWordById(int wordId) async => null;

  @override
  Future<WordEntry?> getWordByText(String word) async => null;

  @override
  Future<WordProgress?> getWordProgress(int wordId) async => null;

  @override
  Future<bool> toggleNotebookWord(WordEntry entry) async => false;

  @override
  Future<bool> toggleStar(WordEntry entry) async => false;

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

void main() {
  const canonicalHomeLines = <VoiceLine>[
    VoiceLine(id: 'home_01', text: '哼，才不是特意在等你呢，今天的词量可别想偷懒！'),
    VoiceLine(id: 'home_02', text: '盯——昨天背过的词还记得几个？快点 Review 吧！'),
    VoiceLine(id: 'home_03', text: '只是路过顺便提醒你，连签断掉我可不会安慰你哦。'),
    VoiceLine(id: 'home_04', text: '把今天的新词消灭掉，我就勉为其难夸你一句很厉害。'),
    VoiceLine(id: 'home_05', text: '别一直戳我啦！有这手速，早多记住五个核心词了！'),
    VoiceLine(id: 'home_06', text: '星光都亮起来了，不完成 Learn 目标可不许偷偷溜走。'),
    VoiceLine(id: 'home_07', text: '哼，既然都点亮星芒了，今天也乖乖把词背完吧！'),
  ];

  const canonicalHissLines = <VoiceLine>[
    VoiceLine(id: 'hiss_01', text: '别吵本喵睡觉！'),
    VoiceLine(id: 'hiss_02', text: '哈——快去背词！'),
    VoiceLine(id: 'hiss_03', text: '手拿开，在补觉！'),
    VoiceLine(id: 'hiss_04', text: '戳啥呢，词记住了？'),
    VoiceLine(id: 'hiss_05', text: '再戳就扣你连签！'),
  ];

  const canonicalCheer01 = VoiceLine(
    id: 'cheer_01',
    text: '星光已为你记下今天的努力，明天记得来复查巩固哦！',
  );
  const canonicalCheer02 = VoiceLine(
    id: 'cheer_02',
    text: '记忆星轨又稳固了一圈，哈基米为你点亮星芒！',
  );

  group('v0.5.3 built-in theme voice script & cat asset consistency', () {
    test(
      'every built-in theme matches all 14 canonical voice lines and valid cat tree asset paths',
      () {
        expect(AppThemePacks.builtIn.length, greaterThanOrEqualTo(2));

        for (final pack in AppThemePacks.builtIn) {
          expect(
            pack.homeTapVoiceLines,
            equals(canonicalHomeLines),
            reason: 'home_01..07 mismatch on theme ${pack.id}',
          );
          expect(
            pack.catHissVoiceLines,
            equals(canonicalHissLines),
            reason: 'hiss_01..05 mismatch on theme ${pack.id}',
          );
          expect(
            pack.learnSummaryVoiceLine,
            equals(canonicalCheer01),
            reason: 'cheer_01 mismatch on theme ${pack.id}',
          );
          expect(
            pack.reviewSummaryVoiceLine,
            equals(canonicalCheer02),
            reason: 'cheer_02 mismatch on theme ${pack.id}',
          );

          expect(
            pack.sleepingCatPath.trim(),
            equals('assets/images/cat_tree_sleep.png'),
            reason: 'sleepingCatPath invalid on theme ${pack.id}',
          );
          expect(
            pack.hissingCatPath.trim(),
            equals('assets/images/cat_tree_hiss.png'),
            reason: 'hissingCatPath invalid on theme ${pack.id}',
          );
        }
      },
    );
  });

  group('v0.5.3 LearnSessionEngine interval smart interleaving', () {
    test(
      'interleaves stage2/stage3 cleanly across 6..8 word batches without clumping or same-word adjacency',
      () {
        for (final batchSize in const [6, 7, 8, 12]) {
          final words = _buildWordBatch(batchSize);
          final engine = LearnSessionEngine(
            words: words,
            random: math.Random(2026 + batchSize),
          );

          final presentationLog =
              <(int wordId, LearnStage stage, int distinctStagesInQueue)>[];

          var safety = 0;
          while (!engine.isFinished && safety < 200) {
            safety++;
            final item = engine.currentItem!;
            final distinctStages =
                engine.pendingQueue.map((e) => e.stage).toSet().length;
            presentationLog.add((item.word.id, item.stage, distinctStages));

            if (item.stage == LearnStage.stage1) {
              engine.submitChoiceAnswer(
                QuizOption(
                  word: item.word.word,
                  translation: item.word.translation,
                  isCorrect: true,
                ),
              );
            } else {
              engine.submitRecallJudgment(recognized: true);
            }
            engine.advanceFromDetail();
          }

          // Every word completes all 3 stages cleanly.
          expect(engine.isFinished, isTrue);
          expect(engine.completedWords.length, batchSize);
          expect(
            engine.completedWords.map((w) => w.id).toSet(),
            equals(words.map((w) => w.id).toSet()),
          );
          expect(presentationLog.length, batchSize * 3);

          // Same word must NEVER appear consecutively.
          for (var i = 1; i < presentationLog.length; i++) {
            expect(
              presentationLog[i].$1,
              isNot(equals(presentationLog[i - 1].$1)),
              reason:
                  'batchSize=$batchSize repeated word ${presentationLog[i].$1} at step $i',
            );
          }

          // In the non-tail phase (when multiple stages exist in queue),
          // Stage 2 and Stage 3 must not form a 3+ consecutive clump.
          var maxStage2Run = 0;
          var maxStage3Run = 0;
          var curRun = 0;
          LearnStage? prevStage;
          for (final (_, stage, distinctStages) in presentationLog) {
            if (distinctStages < 2) {
              // Single-stage tail cleanup phase (expected to drain linearly).
              prevStage = null;
              curRun = 0;
              continue;
            }
            if (stage == prevStage) {
              curRun++;
            } else {
              prevStage = stage;
              curRun = 1;
            }
            if (stage == LearnStage.stage2 && curRun > maxStage2Run) {
              maxStage2Run = curRun;
            }
            if (stage == LearnStage.stage3 && curRun > maxStage3Run) {
              maxStage3Run = curRun;
            }
          }

          expect(
            maxStage2Run,
            lessThanOrEqualTo(2),
            reason:
                'batchSize=$batchSize had Stage 2 streak of $maxStage2Run in non-tail phase',
          );
          expect(
            maxStage3Run,
            lessThanOrEqualTo(2),
            reason:
                'batchSize=$batchSize had Stage 3 streak of $maxStage3Run in non-tail phase',
          );
        }
      },
    );

    test(
      'scores wider [minGap, maxGap] range to split same-stage neighbors and keeps snapshot restore compatible',
      () {
        final words = _buildWordBatch(10);
        final engine = LearnSessionEngine(
          words: words,
          minInterleaveGap: 4,
          maxInterleaveGap: 7,
          random: math.Random(99),
        );

        // Pass first 4 words so promoted stage2 cards land inside [4, 7].
        for (var step = 0; step < 4; step++) {
          final outcome = engine.submitStageResult(passed: true);
          expect(outcome.reinsertedIndex, inInclusiveRange(4, 7));
          engine.advanceFromDetail();
        }

        // Round-trip via v0.5.3 JSON snapshot.
        final snapshot = engine.toJson(
          bookId: 'cet46_core',
          dateKey: '2026-12-18',
        );
        final wordsById = {for (final w in words) w.id: w};
        final restored = LearnSessionEngine.fromJson(
          snapshot,
          wordsById: wordsById,
          expectedBookId: 'cet46_core',
          expectedDateKey: '2026-12-18',
          minInterleaveGap: 4,
          maxInterleaveGap: 7,
          random: math.Random(99),
        );
        expect(restored, isNotNull);
        expect(
          restored!.pendingQueue.map((e) => (e.word.id, e.stage)).toList(),
          equals(
            engine.pendingQueue.map((e) => (e.word.id, e.stage)).toList(),
          ),
        );

        // Legacy v0.5.1 snapshot without recentStages / lastAnsweredWordId still restores cleanly.
        final legacySnapshot = Map<String, dynamic>.from(snapshot)
          ..remove('recentStages')
          ..remove('lastAnsweredWordId');
        final restoredLegacy = LearnSessionEngine.fromJson(
          legacySnapshot,
          wordsById: wordsById,
          expectedBookId: 'cet46_core',
          expectedDateKey: '2026-12-18',
          minInterleaveGap: 4,
          maxInterleaveGap: 7,
          random: math.Random(99),
        );
        expect(restoredLegacy, isNotNull);

        var safety = 0;
        while (!restoredLegacy!.isFinished && safety < 150) {
          safety++;
          restoredLegacy.submitStageResult(passed: true);
          restoredLegacy.advanceFromDetail();
        }
        expect(restoredLegacy.isFinished, isTrue);
        expect(restoredLegacy.completedWords.length, words.length);
      },
    );
  });

  group('v0.5.3 SleepingCatWidget across all Learn & Review quiz stages', () {
    testWidgets(
      'LearnScreen mounts SleepingCatWidget in Stages 1..3 under obsidianAmber and hides on detail or when disabled',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final words = [_buildWord(1, 'internationalization', 'n. 国际化')];
        final repo = _V053TestRepository(
          showCatTree: true,
          learnWords: words,
        );
        final themeController = AppThemeController(AppThemePacks.obsidianAmber);

        await tester.pumpWidget(
          AppThemeScope(
            controller: themeController,
            child: MaterialApp(
              theme: HakimiTheme.darkThemeFor(AppThemePacks.obsidianAmber),
              home: LearnScreen(
                repository: repo,
                choiceFeedbackDuration: Duration.zero,
                wrongFeedbackDuration: Duration.zero,
                onSpeak: (_, {String language = 'en-US'}) async {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Stage 1 displays SleepingCatWidget and taps show canonical hiss_01 text.
        expect(find.byKey(const Key('learn_stage1_sleeping_cat')), findsOneWidget);
        await tester.tap(find.byKey(SleepingCatWidget.tapTargetKey));
        await tester.pump(const Duration(milliseconds: 220));
        expect(find.text('别吵本喵睡觉！'), findsOneWidget);
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();

        // Pass Stage 1 -> Detail view must NOT show SleepingCatWidget.
        await tester.tap(find.text('国际化'));
        await tester.pump();
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('learn_detail_next_btn')), findsOneWidget);
        expect(find.byType(SleepingCatWidget), findsNothing);

        // Advance to Stage 2 -> SleepingCatWidget appears.
        await tester.tap(find.byKey(const Key('learn_detail_next_btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('learn_stage2_word')), findsOneWidget);
        expect(find.byKey(const Key('learn_stage2_sleeping_cat')), findsOneWidget);

        // Pass Stage 2 -> Detail hides cat -> Advance to Stage 3 -> SleepingCatWidget appears.
        await tester.tap(find.byKey(const Key('learn_btn_know')));
        await tester.pumpAndSettle();
        expect(find.byType(SleepingCatWidget), findsNothing);

        await tester.tap(find.byKey(const Key('learn_detail_next_btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('learn_stage3_word')), findsOneWidget);
        expect(find.byKey(const Key('learn_stage3_sleeping_cat')), findsOneWidget);

        // When showCatTree == false, all stages hide SleepingCatWidget cleanly.
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final hiddenRepo = _V053TestRepository(
          showCatTree: false,
          learnWords: words,
        );
        await tester.pumpWidget(
          AppThemeScope(
            controller: themeController,
            child: MaterialApp(
              theme: HakimiTheme.darkThemeFor(AppThemePacks.obsidianAmber),
              home: LearnScreen(
                key: const ValueKey<String>('learn_cat_hidden'),
                repository: hiddenRepo,
                choiceFeedbackDuration: Duration.zero,
                wrongFeedbackDuration: Duration.zero,
                onSpeak: (_, {String language = 'en-US'}) async {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(SleepingCatWidget), findsNothing);
      },
    );

    testWidgets(
      'ReviewScreen mounts SleepingCatWidget across Stage 1, 2, 3 and hides on detail or when disabled',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final words = _buildWordBatch(4);
        final reviewItem = ReviewQueueItem(
          word: words.first,
          progress: WordProgress(
            wordId: words.first.id,
            stage: 1,
            status: WordLearningStatus.learning,
            updatedAt: DateTime.utc(2026, 12, 17),
          ),
        );
        final repo = _V053TestRepository(
          showCatTree: true,
          learnWords: words,
          reviewItems: [reviewItem],
        );
        final themeController = AppThemeController(AppThemePacks.obsidianAmber);

        await tester.pumpWidget(
          AppThemeScope(
            controller: themeController,
            child: MaterialApp(
              theme: HakimiTheme.darkThemeFor(AppThemePacks.obsidianAmber),
              home: ReviewScreen(
                repository: repo,
                choiceFeedbackDuration: Duration.zero,
                wrongFeedbackDuration: Duration.zero,
                onSpeak: (_, {String language = 'en-US'}) async {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 图一 (initialRecognize) mounts SleepingCatWidget.
        expect(find.byKey(const Key('review_stage1_sleeping_cat')), findsOneWidget);

        // Tap 模糊 -> Detail hides cat -> Next -> 图二 (rescueStage2) mounts cat.
        await tester.tap(find.byKey(const Key('review_btn_vague')));
        await tester.pumpAndSettle();
        expect(find.byType(SleepingCatWidget), findsNothing);

        await tester.tap(find.byKey(const Key('review_detail_next_btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('review_stage2_sleeping_cat')), findsOneWidget);

        // Select correct meaning -> Detail hides cat -> Next -> 图三 (rescueStage3) mounts cat.
        await tester.tap(find.text('核心释义1'));
        await tester.pump();
        await tester.pumpAndSettle();
        expect(find.byType(SleepingCatWidget), findsNothing);

        await tester.tap(find.byKey(const Key('review_detail_next_btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('review_rescue3_meaning')), findsOneWidget);
        expect(find.byKey(const Key('review_stage3_sleeping_cat')), findsOneWidget);

        // When showCatTree == false, Review stages hide SleepingCatWidget.
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final hiddenRepo = _V053TestRepository(
          showCatTree: false,
          learnWords: words,
          reviewItems: [reviewItem],
        );
        await tester.pumpWidget(
          AppThemeScope(
            controller: themeController,
            child: MaterialApp(
              theme: HakimiTheme.darkThemeFor(AppThemePacks.obsidianAmber),
              home: ReviewScreen(
                key: const ValueKey<String>('review_cat_hidden'),
                repository: hiddenRepo,
                choiceFeedbackDuration: Duration.zero,
                wrongFeedbackDuration: Duration.zero,
                onSpeak: (_, {String language = 'en-US'}) async {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(SleepingCatWidget), findsNothing);
      },
    );
  });
}
