import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:hakimi_vocab/models/user_data_models.dart';
import 'package:hakimi_vocab/models/vocab_models.dart';
import 'package:hakimi_vocab/screens/learn_screen.dart';
import 'package:hakimi_vocab/screens/profile_screen.dart';
import 'package:hakimi_vocab/screens/review_screen.dart';
import 'package:hakimi_vocab/services/database_helper.dart';
import 'package:hakimi_vocab/services/study_engine.dart';
import 'package:hakimi_vocab/services/user_data_backup.dart';
import 'package:hakimi_vocab/services/vocab_repository.dart';
import 'package:hakimi_vocab/theme/app_theme.dart';
import 'package:hakimi_vocab/widgets/sleeping_cat_widget.dart';
import 'package:hakimi_vocab/widgets/study_session_components.dart';

class _CatTreeTestRepository implements VocabRepository {
  _CatTreeTestRepository({
    bool initialShowCatTree = UserPreferences.defaultShowCatTree,
    List<WordEntry>? learnWords,
    List<ReviewQueueItem>? reviewItems,
  })  : _showCatTree = initialShowCatTree,
        _learnWords = learnWords ?? _defaultWords,
        _reviewItems = reviewItems ?? const [];

  static const VocabBook _book = VocabBook(
    id: 'cet46_core',
    name: '四六级核心词',
    category: 'college',
    description: '测试词书',
    wordCount: 100,
    sortOrder: 1,
  );

  static WordEntry _word({
    required int id,
    required String word,
    required String phoneticUs,
    required String phoneticUk,
    required String translation,
    required String definition,
  }) {
    return WordEntry(
      id: id,
      word: word,
      wordLower: word.toLowerCase(),
      phoneticUk: phoneticUk,
      phoneticUs: phoneticUs,
      translation: translation,
      definition: definition,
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
      distractors: const [],
    );
  }

  static final List<WordEntry> _defaultWords = [
    _word(
      id: 1,
      word: 'internationalization',
      phoneticUs: 'ˌɪntərˌnæʃənələˈzeɪʃən',
      phoneticUk: 'ˌɪntəˌnæʃənəlaɪˈzeɪʃən',
      translation: 'n. 国际化',
      definition: 'n. the action or process of making something international',
    ),
    _word(
      id: 2,
      word: 'abandon',
      phoneticUs: 'əˈbændən',
      phoneticUk: 'əˈbændən',
      translation: 'vt. 放弃；抛弃',
      definition: 'v. cease to support or look after',
    ),
    _word(
      id: 3,
      word: 'resilient',
      phoneticUs: 'rɪˈzɪljənt',
      phoneticUk: 'rɪˈzɪljənt',
      translation: 'adj. 有韧性的；能迅速恢复的',
      definition: 'adj. able to withstand or recover quickly',
    ),
    _word(
      id: 4,
      word: 'catalyst',
      phoneticUs: 'ˈkætəlɪst',
      phoneticUk: 'ˈkætəlɪst',
      translation: 'n. 催化剂；促成因素',
      definition: 'n. a substance that increases the rate of a reaction',
    ),
  ];

  bool _showCatTree;
  final List<WordEntry> _learnWords;
  final List<ReviewQueueItem> _reviewItems;

  @override
  Future<bool> getShowCatTree() async => _showCatTree;

  @override
  Future<void> updateShowCatTree(bool show) async {
    _showCatTree = show;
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
      dueReviewCount: _reviewItems.length,
      dailyNewGoal: UserPreferences.defaultDailyNewGoal,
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
      showCatTree: _showCatTree,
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
      remainingGoalCount: dailyNewGoal,
      words: _learnWords,
      fallbackDistractorPool: _defaultWords,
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
      totalDueCount: _reviewItems.length,
      items: _reviewItems,
      deferredCount: 0,
      fallbackDistractorPool: _defaultWords,
    );
  }

  @override
  Future<Set<int>> getNotebookWordIds(List<int> wordIds) async => const {};

  @override
  Future<UserPreferences> getUserPreferences() async {
    return UserPreferences(showCatTree: _showCatTree);
  }

  @override
  Future<ReviewScheduleOutcome> submitWordReview(
    int wordId,
    ReviewRating rating, {
    DateTime? now,
  }) async {
    final effectiveNow = (now ?? DateTime.now()).toUtc();
    return ReviewScheduleOutcome(
      progress: WordProgress(
        wordId: wordId,
        stage: 1,
        status: WordLearningStatus.learning,
        updatedAt: effectiveNow,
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
  Future<bool> getHapticEnabled() async => UserPreferences.defaultHapticEnabled;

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
  Future<List<WordEntry>> searchDictionary(String query, {int limit = 30}) async =>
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
  group('showCatTree persistence & backup compatibility', () {
    test('defaults to true, persists, and survives clearUserCachePreferences',
        () async {
      expect(UserPreferences.defaultShowCatTree, isTrue);
      expect(const UserPreferences().showCatTree, isTrue);
      expect(
        const UserPreferences().copyWith(showCatTree: false).showCatTree,
        isFalse,
      );

      SharedPreferences.setMockInitialValues(<String, Object>{});
      final db = DatabaseHelper.instance;
      expect(await db.getShowCatTree(), isTrue);

      await db.setShowCatTree(false);
      expect(await db.getShowCatTree(), isFalse);
      expect((await db.getUserPreferences()).showCatTree, isFalse);

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('hakimi_temp_checkin_cache', '2026-12-18');
      await DatabaseHelper.clearUserCachePreferences(prefs);

      expect(prefs.containsKey('hakimi_temp_checkin_cache'), isFalse);
      expect(await db.getShowCatTree(), isFalse);
    });

    test('legacy JSON backup without showCatTree defaults to true, and round-trips false',
        () {
      final legacyJson = jsonEncode({
        'format': UserDataBackup.backupFormatId,
        'schemaVersion': 1,
        'exportedAt': '2026-12-18T00:00:00.000Z',
        'preferences': {
          'nickname': 'OldUser',
          'pronunciationAccent': 'uk',
          'hapticEnabled': true,
          'selectedBookId': 'cet46_core',
          'dailyNewGoal': 25,
          'dailyReviewCap': 80,
          'bookSortMode': 'high_to_low',
          'themePackId': 'gemini_starry',
        },
        'tables': {
          'word_progress': const <Object>[],
          'daily_logs': const <Object>[],
          'custom_words': const <Object>[],
          'user_plans': const <Object>[],
        },
      });

      final parsedLegacy = UserDataBackup.parseAndValidate(legacyJson);
      expect(parsedLegacy.preferences.showCatTree, isTrue);

      final updatedBackup = UserDataBackup(
        schemaVersion: UserDataBackup.currentSchemaVersion,
        exportedAt: DateTime.utc(2026, 12, 18),
        preferences: const UserDataBackupPreferences(showCatTree: false),
        wordProgressRows: const [],
        dailyLogRows: const [],
        customWordRows: const [],
        userPlanRows: const [],
      );
      final roundTrip =
          UserDataBackup.parseAndValidate(updatedBackup.toJsonString());
      expect(roundTrip.preferences.showCatTree, isFalse);
    });
  });

  group('SleepingCatWidget interactions', () {
    testWidgets(
      'switches to hissing state with bubble on tap, restores after 1.3s, and enforces 2s cooldown',
      (tester) async {
        final themeController = AppThemeController(AppThemePacks.geminiStarry);
        var hissTriggerCount = 0;
        var audioPlayCount = 0;

        await tester.pumpWidget(
          AppThemeScope(
            controller: themeController,
            child: MaterialApp(
              theme: HakimiTheme.darkThemeFor(AppThemePacks.geminiStarry),
              home: Scaffold(
                body: Center(
                  child: SleepingCatWidget(
                    onHissTriggered: () => hissTriggerCount++,
                    onPlayHissEffect: (_) async {
                      audioPlayCount++;
                    },
                  ),
                ),
              ),
            ),
          ),
        );

        // Idle breathing pauses automatically in test bindings so pumpAndSettle completes.
        await tester.pumpAndSettle();

        final initialImage = tester.widget<Image>(
          find.byKey(SleepingCatWidget.imageKey),
        );
        expect(
          (initialImage.image as AssetImage).assetName,
          AppThemePacks.geminiStarry.sleepingCatPath,
        );
        expect(find.byKey(SleepingCatWidget.bubbleKey), findsNothing);

        // Tap once -> transitions to hissing artwork & shows first hiss line.
        await tester.tap(find.byKey(SleepingCatWidget.tapTargetKey));
        await tester.pump(const Duration(milliseconds: 220));

        expect(hissTriggerCount, 1);
        expect(audioPlayCount, 1);

        final hissingImage = tester.widget<Image>(
          find.byKey(SleepingCatWidget.imageKey),
        );
        expect(
          (hissingImage.image as AssetImage).assetName,
          AppThemePacks.geminiStarry.hissingCatPath,
        );
        expect(find.byKey(SleepingCatWidget.bubbleKey), findsOneWidget);
        expect(
          find.text(AppThemePacks.geminiStarry.catHissLines.first),
          findsOneWidget,
        );

        // Rapid tap within cooldown is ignored.
        await tester.tap(find.byKey(SleepingCatWidget.tapTargetKey));
        await tester.pump(const Duration(milliseconds: 100));
        expect(hissTriggerCount, 1);

        // Advance past 1.3s hiss duration (220 + 100 + 1050 = 1370ms) -> restores sleeping state.
        await tester.pump(const Duration(milliseconds: 1050));
        await tester.pump(const Duration(milliseconds: 220));

        final restoredImage = tester.widget<Image>(
          find.byKey(SleepingCatWidget.imageKey),
        );
        expect(
          (restoredImage.image as AssetImage).assetName,
          AppThemePacks.geminiStarry.sleepingCatPath,
        );
        expect(find.byKey(SleepingCatWidget.bubbleKey), findsNothing);

        // Still inside 2.0s cooldown (elapsed ~1590ms) -> tap remains ignored.
        await tester.tap(find.byKey(SleepingCatWidget.tapTargetKey));
        await tester.pump(const Duration(milliseconds: 100));
        expect(hissTriggerCount, 1);
        expect(find.byKey(SleepingCatWidget.bubbleKey), findsNothing);

        // Advance past 2.0s cooldown -> second tap triggers next hiss line.
        await tester.pump(const Duration(milliseconds: 450));
        await tester.tap(find.byKey(SleepingCatWidget.tapTargetKey));
        await tester.pump(const Duration(milliseconds: 220));

        expect(hissTriggerCount, 2);
        expect(audioPlayCount, 2);
        expect(find.byKey(SleepingCatWidget.bubbleKey), findsOneWidget);
        expect(
          find.text(AppThemePacks.geminiStarry.catHissLines[1]),
          findsOneWidget,
        );

        // Finish remaining timers cleanly before test teardown.
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();
      },
    );

    testWidgets('profile switch toggles showCatTree and Learn/Review respect it',
        (tester) async {
      final repo = _CatTreeTestRepository(initialShowCatTree: true);
      final themeController = AppThemeController(AppThemePacks.geminiStarry);

      // Verify ProfileScreen switch defaults to on and persists toggle.
      await tester.pumpWidget(
        AppThemeScope(
          controller: themeController,
          child: MaterialApp(
            theme: HakimiTheme.darkThemeFor(AppThemePacks.geminiStarry),
            home: Scaffold(
              body: ProfileScreen(
                repository: repo,
                refreshTick: 0,
                onGoalUpdated: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final catSwitchFinder = find.byKey(const Key('profile_cat_tree_switch'));
      await tester.scrollUntilVisible(
        catSwitchFinder,
        240,
        scrollable: find.descendant(
          of: find.byKey(const Key('profile_scroll_view')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('背词界面猫爬架小猫'), findsOneWidget);
      expect(tester.widget<Switch>(catSwitchFinder).value, isTrue);

      await tester.tap(catSwitchFinder);
      await tester.pumpAndSettle();
      expect(await repo.getShowCatTree(), isFalse);
      expect(tester.widget<Switch>(catSwitchFinder).value, isFalse);

      // LearnScreen Stage 1 hides SleepingCatWidget when showCatTree == false.
      await tester.pumpWidget(
        AppThemeScope(
          controller: themeController,
          child: MaterialApp(
            theme: HakimiTheme.darkThemeFor(AppThemePacks.geminiStarry),
            home: LearnScreen(repository: repo),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('learn_stage1_sleeping_cat')), findsNothing);

      // Enable showCatTree -> LearnScreen Stage 1 displays SleepingCatWidget with long word safely.
      await repo.updateShowCatTree(true);
      await tester.pumpWidget(
        AppThemeScope(
          controller: themeController,
          child: MaterialApp(
            theme: HakimiTheme.darkThemeFor(AppThemePacks.geminiStarry),
            home: LearnScreen(
              key: const ValueKey<String>('learn_with_cat'),
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('learn_stage1_sleeping_cat')), findsOneWidget);
      expect(
        resolveStudyHeadwordFontSize('internationalization', compact: true),
        lessThan(36),
      );
      expect(
        resolveStudyHeadwordFontSize('internationalization', compact: false),
        36,
      );

      // ReviewScreen Stage 1 (图一) does NOT mount SleepingCatWidget; Stage 2 (图二) does.
      final reviewRepo = _CatTreeTestRepository(
        initialShowCatTree: true,
        reviewItems: [
          ReviewQueueItem(
            word: _CatTreeTestRepository._defaultWords.first,
            progress: WordProgress(
              wordId: 1,
              stage: 1,
              status: WordLearningStatus.learning,
              updatedAt: DateTime.utc(2026, 12, 17),
            ),
          ),
        ],
      );
      await tester.pumpWidget(
        AppThemeScope(
          controller: themeController,
          child: MaterialApp(
            theme: HakimiTheme.darkThemeFor(AppThemePacks.geminiStarry),
            home: ReviewScreen(repository: reviewRepo),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('review_stage2_sleeping_cat')), findsNothing);

      // Tap "模糊" -> detail -> "下一词" -> enters 图二 (rescueStage2) where SleepingCatWidget appears.
      await tester.tap(find.byKey(const Key('review_btn_vague')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('review_detail_next_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('review_stage2_sleeping_cat')), findsOneWidget);
    });
  });
}
