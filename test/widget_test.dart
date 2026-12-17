import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hakimi_vocab/main.dart';
import 'package:hakimi_vocab/models/user_data_models.dart';
import 'package:hakimi_vocab/models/vocab_models.dart';
import 'package:hakimi_vocab/screens/books_screen.dart';
import 'package:hakimi_vocab/screens/profile_screen.dart';
import 'package:hakimi_vocab/screens/word_detail_screen.dart';
import 'package:hakimi_vocab/services/database_helper.dart';
import 'package:hakimi_vocab/services/vocab_repository.dart';
import 'package:hakimi_vocab/theme/app_theme.dart';
import 'package:hakimi_vocab/widgets/unboxing_ceremony_overlay.dart';
import 'package:hakimi_vocab/widgets/word_detail_content.dart';

class _FakeVocabRepository implements VocabRepository {
  _FakeVocabRepository({
    bool initiallyCheckedIn = false,
    int initialTotalDays = 0,
    int initialStreakDays = 0,
    UserPlan? initialActivePlan,
    List<UserPlan> initialCompletedPlans = const [],
  })  : _checkedInToday = initiallyCheckedIn,
        _totalCheckedInDays = initialTotalDays,
        _streakDays = initialStreakDays {
    if (initialActivePlan != null) {
      _plans.add(initialActivePlan);
    }
    _plans.addAll(initialCompletedPlans);
    for (final plan in _plans) {
      final id = plan.id ?? 0;
      if (id >= _nextPlanId) {
        _nextPlanId = id + 1;
      }
    }
    _books = const [
      VocabBook(
        id: 'pep_3a',
        name: '小学人教三上词汇',
        category: 'primary',
        description: '人教版三年级上册基础词汇',
        wordCount: 320,
        sortOrder: 10,
      ),
      VocabBook(
        id: 'zk',
        name: '中考核心词汇',
        category: 'middle',
        description: '初中中考核心大纲词汇',
        wordCount: 1600,
        sortOrder: 20,
      ),
      VocabBook(
        id: 'gk',
        name: '高考核心词汇',
        category: 'high',
        description: '高中高考大纲词汇',
        wordCount: 3500,
        sortOrder: 30,
      ),
      VocabBook(
        id: DatabaseHelper.defaultBookId,
        name: '大学英语四六级核心词汇',
        category: 'college',
        description: '精选四六级高频核心词',
        wordCount: 4896,
        sortOrder: 35,
      ),
      VocabBook(
        id: 'ky',
        name: '考研核心词汇',
        category: 'grad',
        description: '考研大纲核心词库',
        wordCount: 4801,
        sortOrder: 60,
      ),
      VocabBook(
        id: 'ielts',
        name: 'IELTS 雅思词汇',
        category: 'abroad',
        description: '雅思听说读写高频词汇',
        wordCount: 5040,
        sortOrder: 80,
      ),
    ];

    _bookProgressById = {
      'pep_3a': const BookProgressStats(
        bookId: 'pep_3a',
        totalWords: 320,
        unlearnedCount: 320,
        learningCount: 0,
        masteredCount: 0,
        slashedCount: 0,
      ),
      'zk': const BookProgressStats(
        bookId: 'zk',
        totalWords: 1600,
        unlearnedCount: 1300,
        learningCount: 100,
        masteredCount: 200,
        slashedCount: 0,
      ),
      'gk': const BookProgressStats(
        bookId: 'gk',
        totalWords: 3500,
        unlearnedCount: 3450,
        learningCount: 20,
        masteredCount: 30,
        slashedCount: 0,
      ),
      DatabaseHelper.defaultBookId: const BookProgressStats(
        bookId: DatabaseHelper.defaultBookId,
        totalWords: 4896,
        unlearnedCount: 4768,
        learningCount: 16,
        masteredCount: 112,
        slashedCount: 0,
      ),
      'ky': const BookProgressStats(
        bookId: 'ky',
        totalWords: 4801,
        unlearnedCount: 4551,
        learningCount: 50,
        masteredCount: 200,
        slashedCount: 0,
      ),
      'ielts': const BookProgressStats(
        bookId: 'ielts',
        totalWords: 5040,
        unlearnedCount: 5040,
        learningCount: 0,
        masteredCount: 0,
        slashedCount: 0,
      ),
    };

    _dictionary = const [
      WordEntry(
        id: 101,
        word: 'serendipity',
        wordLower: 'serendipity',
        phoneticUk: 'ˌserənˈdɪpəti',
        phoneticUs: 'ˌserənˈdɪpəti',
        translation: 'n. 意外发现珍奇事物的运气；机缘巧合',
        definition: 'the occurrence of finding valuable things by chance',
        pos: 'n',
        collins: 2,
        oxford: 0,
        tags: 'gre ielts',
        bnc: 12000,
        frq: 11000,
        exchange: '',
        sentences: [
          WordSentence(
            en: 'Finding this quiet bookstore was pure serendipity.',
            cn: '发现这家安静的书店纯属机缘巧合。',
          ),
        ],
        phrases: [],
        synonyms: [],
        relWords: [],
        remMethod: '源自童话《锡兰三王子》',
        syllableWord: 'ser·en·dip·i·ty',
        distractors: [],
      ),
      WordEntry(
        id: 102,
        word: 'abandon',
        wordLower: 'abandon',
        phoneticUk: 'əˈbændən',
        phoneticUs: 'əˈbændən_us',
        translation: 'v. 放弃；抛弃\nn. 放任',
        definition: 'give up completely; cease to support or look after',
        pos: 'v/n',
        collins: 4,
        oxford: 1,
        tags: 'cet4 cet6 ky ielts',
        bnc: 2100,
        frq: 1900,
        exchange: 'd:abandoned/p:abandoned/i:abandoning/3:abandons',
        sentences: [
          WordSentence(
            en: '...abandon everything quickly',
            cn: '……迅速放弃一切',
          ),
          WordSentence(
            en: 'Never abandon hope even in the darkest night.',
            cn: '',
            source: '2022年考研真题',
          ),
          WordSentence(
            en: 'They had to abandon the sinking ship.',
            cn: '他们不得不弃船逃生。',
            source: 'CET-4',
          ),
        ],
        phrases: [
          WordPhrase(en: 'good abandon', cn: '好的放弃'),
          WordPhrase(en: 'working abandon', cn: '工作放弃'),
          WordPhrase(en: 'abandon oneself to', cn: '沉溺于；纵情于'),
          WordPhrase(en: 'with abandon', cn: '放纵地；无拘无束地'),
          WordPhrase(en: 'abandon the plan to', cn: '放弃做某事的计划'),
          WordPhrase(en: 'in reckless abandon', cn: '肆无忌惮地'),
        ],
        synonyms: [
          WordSynonymGroup(
            pos: 'v.',
            tran: '抛弃；放弃',
            words: ['desert', 'forsake'],
          ),
        ],
        relWords: [
          WordRelGroup(
            pos: 'adj.',
            words: [
              WordRelItem(word: 'abandoned', tran: '被遗弃的；放纵的'),
            ],
          ),
        ],
        remMethod: 'a（加强）+ bandon（控制）→ 不再控制 → 放弃，放任',
        syllableWord: 'a·ban·don',
        distractors: [],
      ),
      WordEntry(
        id: 103,
        word: 'desert',
        wordLower: 'desert',
        phoneticUk: 'ˈdezət',
        phoneticUs: 'ˈdezərt',
        translation: 'v. 抛弃；离弃\nn. 沙漠',
        definition: 'abandon someone in a disloyal way',
        pos: 'v/n',
        collins: 4,
        oxford: 1,
        tags: 'gk cet4',
        bnc: 2800,
        frq: 2600,
        exchange: 'p:deserted/d:deserted/s:deserts',
        sentences: [],
        phrases: [],
        synonyms: [],
        relWords: [],
        remMethod: '',
        syllableWord: 'des·ert',
        distractors: [],
      ),
    ];
  }

  late final List<VocabBook> _books;
  late final Map<String, BookProgressStats> _bookProgressById;
  late final List<WordEntry> _dictionary;

  String _selectedBookId = DatabaseHelper.defaultBookId;
  String _nickname = UserPreferences.defaultNickname;
  int _dailyNewGoal = UserPreferences.defaultDailyNewGoal;
  int _dailyReviewCap = UserPreferences.defaultDailyReviewCap;
  BookSortMode _bookSortMode = UserPreferences.defaultBookSortMode;
  PronunciationAccent _pronunciationAccent =
      UserPreferences.defaultPronunciationAccent;
  bool _checkedInToday;
  int _totalCheckedInDays;
  int _streakDays;
  int checkInCalls = 0;
  final Set<int> _notebookIds = <int>{};
  final Map<int, WordLearningStatus> _wordStatusById = <int, WordLearningStatus>{};
  final List<UserPlan> _plans = <UserPlan>[];
  int _nextPlanId = 1;

  UserPlan? get _currentActivePlan {
    final active = _plans.where((p) => !p.isCompleted).toList(growable: false);
    if (active.isEmpty) return null;
    active.sort((a, b) {
      final timeCmp = b.createdAt.compareTo(a.createdAt);
      if (timeCmp != 0) return timeCmp;
      return (b.id ?? 0).compareTo(a.id ?? 0);
    });
    return active.first;
  }

  List<UserPlan> get _sortedCompletedPlans {
    final completed = _plans
        .where((p) => p.isCompleted)
        .toList(growable: false);
    completed.sort((a, b) {
      final aTime = a.completedAt ?? a.createdAt;
      final bTime = b.completedAt ?? b.createdAt;
      final timeCmp = bTime.compareTo(aTime);
      if (timeCmp != 0) return timeCmp;
      return (b.id ?? 0).compareTo(a.id ?? 0);
    });
    return completed;
  }

  VocabBook get _activeBook => _books.firstWhere(
        (b) => b.id == _selectedBookId,
        orElse: () => _books.first,
      );

  @override
  Future<HomeDashboardData> loadHomeDashboard() async {
    final book = _activeBook;
    final progress = _bookProgressById[book.id] ??
        BookProgressStats(
          bookId: book.id,
          totalWords: book.wordCount,
          unlearnedCount: book.wordCount - 128,
          learningCount: 16,
          masteredCount: 112,
          slashedCount: 0,
        );
    return HomeDashboardData(
      currentBook: book,
      bookProgress: progress,
      dueReviewCount: 12,
      dailyNewGoal: _dailyNewGoal,
      dailyReviewCap: _dailyReviewCap,
      nickname: _nickname,
      todayLog: DailyLog(
        dateStr: '2026-12-16',
        checkedIn: _checkedInToday,
        newCount: 4,
        reviewCount: 6,
      ),
      checkedInStreak: _streakDays,
      totalCheckedInDays: _totalCheckedInDays,
      activePlan: _currentActivePlan,
    );
  }

  @override
  Future<CheckInResult> performDailyCheckIn() async {
    checkInCalls++;
    final newly = !_checkedInToday;
    if (newly) {
      _checkedInToday = true;
      _totalCheckedInDays += 1;
      _streakDays += 1;
    }
    return CheckInResult(
      dailyLog: const DailyLog(
        dateStr: '2026-12-16',
        checkedIn: true,
        newCount: 4,
        reviewCount: 6,
      ),
      streakDays: _streakDays,
      totalCheckedInDays: _totalCheckedInDays,
      newlyCheckedIn: newly,
    );
  }

  @override
  Future<List<VocabBook>> getAllBooks({String? category}) async {
    if (category == null) return _books;
    return _books.where((b) => b.category == category).toList(growable: false);
  }

  @override
  Future<Map<String, BookProgressStats>> getAllBookProgressStats() async {
    return Map<String, BookProgressStats>.unmodifiable(_bookProgressById);
  }

  @override
  Future<String> getSelectedBookId() async => _selectedBookId;

  @override
  Future<void> selectBook(String bookId) async {
    _selectedBookId = bookId;
  }

  @override
  Future<UserPreferences> getUserPreferences() async {
    return UserPreferences(
      nickname: _nickname,
      dailyNewGoal: _dailyNewGoal,
      dailyReviewCap: _dailyReviewCap,
      bookSortMode: _bookSortMode,
      pronunciationAccent: _pronunciationAccent,
    );
  }

  @override
  Future<void> updateNickname(String nickname) async {
    final trimmed = nickname.trim();
    _nickname = trimmed.isEmpty ? UserPreferences.defaultNickname : trimmed;
  }

  @override
  Future<void> updateDailyNewGoal(int goal) async {
    _dailyNewGoal = goal.clamp(5, 500);
  }

  @override
  Future<void> updateDailyReviewCap(int cap) async {
    _dailyReviewCap = cap.clamp(40, 1000);
  }

  @override
  Future<void> updateStudyPlanGoals({
    required int dailyNewGoal,
    required int dailyReviewCap,
  }) async {
    _dailyNewGoal = dailyNewGoal.clamp(5, 500);
    _dailyReviewCap = dailyReviewCap.clamp(40, 1000);
  }

  @override
  Future<BookSortMode> getBookSortMode() async => _bookSortMode;

  @override
  Future<void> updateBookSortMode(BookSortMode mode) async {
    _bookSortMode = mode;
  }

  @override
  Future<PronunciationAccent> getPronunciationAccent() async =>
      _pronunciationAccent;

  @override
  Future<void> updatePronunciationAccent(PronunciationAccent accent) async {
    _pronunciationAccent = accent;
  }

  @override
  Future<List<WordEntry>> searchDictionary(String query, {int limit = 30}) async {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    return _dictionary
        .where(
          (w) =>
              w.wordLower.contains(q) ||
              w.translation.toLowerCase().contains(q),
        )
        .take(limit)
        .toList(growable: false);
  }

  @override
  Future<WordEntry?> getWordById(int wordId) async {
    for (final entry in _dictionary) {
      if (entry.id == wordId) return entry;
    }
    return null;
  }

  @override
  Future<WordEntry?> getWordByText(String word) async {
    final normalized = word.trim().toLowerCase();
    if (normalized.isEmpty) return null;
    for (final entry in _dictionary) {
      if (entry.wordLower == normalized) return entry;
    }
    return null;
  }

  @override
  Future<WordProgress?> getWordProgress(int wordId) async {
    final isStarred = _notebookIds.contains(wordId);
    final status = _wordStatusById[wordId] ?? WordLearningStatus.unlearned;
    if (!isStarred && status == WordLearningStatus.unlearned) {
      return null;
    }
    return WordProgress(
      wordId: wordId,
      status: status,
      isStarred: isStarred,
      updatedAt: DateTime.utc(2026, 12, 17),
    );
  }

  @override
  Future<Set<int>> getNotebookWordIds(List<int> wordIds) async {
    return wordIds.where(_notebookIds.contains).toSet();
  }

  @override
  Future<bool> toggleNotebookWord(WordEntry entry) async {
    if (_notebookIds.contains(entry.id)) {
      _notebookIds.remove(entry.id);
      return false;
    }
    _notebookIds.add(entry.id);
    return true;
  }

  @override
  Future<bool> toggleStar(WordEntry entry) => toggleNotebookWord(entry);

  @override
  Future<ProfileOverviewData> loadProfileOverview() async {
    final activeBook = _activeBook;
    return ProfileOverviewData(
      userStats: UserStudyStats(
        checkedInStreak: _streakDays,
        totalCheckedInDays: _totalCheckedInDays,
        masteredCount: 112,
        slashedCount: 0,
        learningCount: 16,
        notebookCount: _notebookIds.length,
      ),
      metadata: const VocabMetadata(
        schemaVersion: 3,
        builtAt: '2026-12-17',
        totalWords: 19509,
        totalBooks: 17,
        sources: 'ECDICT',
        raw: {},
      ),
      currentBook: activeBook,
      currentBookProgress: _bookProgressById[activeBook.id],
      nickname: _nickname,
      dailyNewGoal: _dailyNewGoal,
      dailyReviewCap: _dailyReviewCap,
      completedPlanCount: _sortedCompletedPlans.length,
      pronunciationAccent: _pronunciationAccent,
    );
  }

  @override
  Future<UserPlan?> getActivePlan() async => _currentActivePlan;

  @override
  Future<UserPlan?> saveActivePlan(String content) async {
    final trimmed = content.trim();
    if (trimmed.isEmpty) {
      _plans.removeWhere((p) => !p.isCompleted);
      return null;
    }

    final existing = _currentActivePlan;
    if (existing != null) {
      final idx = _plans.indexWhere((p) => p.id == existing.id);
      if (idx != -1) {
        final updated = existing.copyWith(content: trimmed);
        _plans[idx] = updated;
        return updated;
      }
    }

    final created = UserPlan(
      id: _nextPlanId++,
      content: trimmed,
      isCompleted: false,
      createdAt: DateTime.now().toUtc(),
    );
    _plans.add(created);
    return created;
  }

  @override
  Future<UserPlan?> completePlan(int planId) async {
    final idx = _plans.indexWhere((p) => p.id == planId);
    if (idx == -1) return null;
    final completed = _plans[idx].copyWith(
      isCompleted: true,
      completedAt: DateTime.now().toUtc(),
    );
    _plans[idx] = completed;
    return completed;
  }

  @override
  Future<UserPlan?> undoCompletePlan(int planId) async {
    final idx = _plans.indexWhere((p) => p.id == planId);
    if (idx == -1) return null;
    final restored = _plans[idx].copyWith(
      isCompleted: false,
      clearCompletedAt: true,
    );
    _plans[idx] = restored;
    return restored;
  }

  @override
  Future<List<UserPlan>> getCompletedPlans() async => _sortedCompletedPlans;

  @override
  Future<void> deleteCompletedPlan(int planId) async {
    _plans.removeWhere((p) => p.id == planId && p.isCompleted);
  }
}

void main() {
  testWidgets(
    'Unchecked launch opens fullscreen 4-stage unboxing ceremony, commits check-in, and supports replay without duplicates',
    (WidgetTester tester) async {
      final repo = _FakeVocabRepository(
        initiallyCheckedIn: false,
        initialTotalDays: 4,
        initialStreakDays: 2,
      );
      await tester.pumpWidget(
        HakimiVocabApp(
          repository: repo,
          enableCeremonyVideo: false,
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));

      // Stage 1: Fullscreen dark idle curtain with closed box and unlit top-left Gemini icon.
      expect(find.byKey(const Key('unboxing_ceremony_overlay')), findsOneWidget);
      expect(find.byKey(const Key('unboxing_box_tap_target')), findsOneWidget);
      final unlitBadge = tester.widget<GeminiStarEmblem>(
        find.byKey(const Key('unboxing_top_gemini_badge')),
      );
      expect(unlitBadge.active, isFalse);

      // Tap box -> Stage 2: Hakimi leaps out holding Gemini star.
      await tester.tap(find.byKey(const Key('unboxing_box_tap_target')));
      await tester.pump(const Duration(milliseconds: 520));
      expect(find.byKey(const Key('unboxing_hakimi_star_sprite')), findsOneWidget);

      // Stage 3: Rainbow star lights top-left Gemini badge & GeminiEL / @1Kyr0. appear.
      await tester.pump(const Duration(milliseconds: 1900));
      expect(find.text('GeminiEL'), findsWidgets);
      expect(find.text('@1Kyr0.'), findsOneWidget);
      final litBadge = tester.widget<GeminiStarEmblem>(
        find.byKey(const Key('unboxing_top_gemini_badge')),
      );
      expect(litBadge.active, isTrue);

      // Stage 4: Silky exit finishes, writes check-in once, and reveals minimalist home.
      await tester.pump(const Duration(milliseconds: 1400));
      await tester.pump(const Duration(milliseconds: 120));

      expect(repo.checkInCalls, 1);
      expect(find.byKey(const Key('unboxing_ceremony_overlay')), findsNothing);
      expect(find.text('已签 5'), findsOneWidget);
      expect(find.text('连签 3'), findsOneWidget);
      expect(find.byKey(const Key('home_learn_card')), findsOneWidget);
      expect(find.byKey(const Key('home_review_card')), findsOneWidget);

      // Tap top-left lit Gemini icon to replay the full unboxing ceremony without duplicate DB writes.
      await tester.tap(find.byKey(const Key('home_gemini_replay_btn')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('unboxing_ceremony_overlay')), findsOneWidget);

      await tester.tap(find.byKey(const Key('unboxing_box_tap_target')));
      await tester.pump(const Duration(milliseconds: 3800));
      await tester.pump(const Duration(milliseconds: 120));

      expect(repo.checkInCalls, 1);
      expect(find.byKey(const Key('unboxing_ceremony_overlay')), findsNothing);
      expect(find.text('已签 5'), findsOneWidget);
      expect(find.text('连签 3'), findsOneWidget);
    },
  );

  testWidgets(
    'Checked-in launch goes straight to minimalist home, cat tap shows auto-fading bubble, and Learn/Review pass modes',
    (WidgetTester tester) async {
      final repo = _FakeVocabRepository(
        initiallyCheckedIn: true,
        initialTotalDays: 7,
        initialStreakDays: 3,
      );
      await tester.pumpWidget(
        HakimiVocabApp(
          repository: repo,
          enableCeremonyVideo: false,
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));

      // Directly on minimalist home screen (no ceremony overlay, no legacy search/banner).
      expect(find.byKey(const Key('unboxing_ceremony_overlay')), findsNothing);
      expect(find.byKey(const Key('home_search_capsule')), findsNothing);
      expect(find.text('下滑秒查'), findsNothing);
      expect(find.text('已签 7'), findsOneWidget);
      expect(find.text('连签 3'), findsOneWidget);
      expect(find.text('Learn'), findsOneWidget);
      expect(find.text('Review'), findsOneWidget);
      expect(find.text('主页'), findsOneWidget);
      expect(find.text('词书'), findsOneWidget);
      expect(find.text('我的'), findsOneWidget);

      // Verify Hakimi boot-anchored breathing/sway transform and heartbeat waveform exist.
      final motionTransform = tester.widget<Transform>(
        find.byKey(const Key('home_hakimi_motion_transform')),
      );
      expect(motionTransform.alignment, const Alignment(0.35, 0.92));
      expect(find.byKey(const Key('home_heartbeat_wave')), findsOneWidget);
      expect(find.byKey(const Key('home_heartbeat_shader_mask')), findsOneWidget);
      expect(find.byKey(const Key('home_heartbeat_custom_paint')), findsOneWidget);

      // Left-edge PLAN drawer starts collapsed so Hakimi artwork remains unobstructed.
      expect(find.byKey(const Key('home_plan_drawer_handle')), findsOneWidget);
      expect(find.byKey(const Key('home_plan_card')), findsNothing);

      // Long-press left heartbeat area cycles preview badge and auto-reverts after 5s.
      final previewBefore = tester.widget<AnimatedOpacity>(
        find.byKey(const Key('home_heartbeat_preview_badge_opacity')),
      );
      expect(previewBefore.opacity, 0.0);

      await tester.longPress(find.byKey(const Key('home_heartbeat_preview_area')));
      await tester.pump(const Duration(milliseconds: 240));
      final previewShown = tester.widget<AnimatedOpacity>(
        find.byKey(const Key('home_heartbeat_preview_badge_opacity')),
      );
      expect(previewShown.opacity, 1.0);

      await tester.pump(const Duration(milliseconds: 5200));
      await tester.pump(const Duration(milliseconds: 240));
      final previewReverted = tester.widget<AnimatedOpacity>(
        find.byKey(const Key('home_heartbeat_preview_badge_opacity')),
      );
      expect(previewReverted.opacity, 0.0);

      // Upper-left tsundere bubble is hidden initially, appears on right-side cat tap, then auto-fades.
      final bubbleBefore = tester.widget<AnimatedOpacity>(
        find.byKey(const Key('home_cat_bubble_opacity')),
      );
      expect(bubbleBefore.opacity, 0.0);

      await tester.tap(find.byKey(const Key('home_cat_tap_area')));
      await tester.pump(const Duration(milliseconds: 260));
      final bubbleShown = tester.widget<AnimatedOpacity>(
        find.byKey(const Key('home_cat_bubble_opacity')),
      );
      expect(bubbleShown.opacity, 1.0);

      await tester.pump(const Duration(milliseconds: 4200));
      final bubbleHidden = tester.widget<AnimatedOpacity>(
        find.byKey(const Key('home_cat_bubble_opacity')),
      );
      expect(bubbleHidden.opacity, 0.0);

      // Tap Learn card -> enters Learn mode placeholder and returns cleanly.
      await tester.tap(find.byKey(const Key('home_learn_card')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('study_mode_badge_learn')), findsOneWidget);
      expect(find.text('今日新词学习已就绪'), findsOneWidget);

      await tester.tap(find.byKey(const Key('study_placeholder_back_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // Tap Review card -> enters Review mode placeholder and returns cleanly.
      await tester.tap(find.byKey(const Key('home_review_card')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('study_mode_badge_review')), findsOneWidget);
      expect(find.text('今日记忆复习已就绪'), findsOneWidget);

      await tester.tap(find.byKey(const Key('study_placeholder_back_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    },
  );

  testWidgets(
    'Silent pull-down gesture opens offline dictionary sheet and switches books cleanly',
    (WidgetTester tester) async {
      final repo = _FakeVocabRepository(
        initiallyCheckedIn: true,
        initialTotalDays: 2,
        initialStreakDays: 2,
      );
      await tester.pumpWidget(
        HakimiVocabApp(
          repository: repo,
          enableCeremonyVideo: false,
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));

      // Silent downward swipe anywhere on home opens OfflineDictSheet.
      await tester.drag(
        find.byKey(const Key('home_pull_down_area')),
        const Offset(0, 140),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('离线秒查词典'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('offline_dict_search_input')),
        'seren',
      );
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump(const Duration(milliseconds: 150));

      expect(find.text('serendipity'), findsOneWidget);
      expect(find.text('ser·en·dip·i·ty'), findsOneWidget);

      await tester.tap(find.byKey(const Key('dict_notebook_101')));
      await tester.pump(const Duration(milliseconds: 150));
      final notebookIds = await repo.getNotebookWordIds([101]);
      expect(notebookIds, contains(101));

      await tester.tap(find.byKey(const Key('offline_dict_close_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // Switch to Books tab, choose 考研核心词汇, and verify Home updates.
      await tester.tap(find.byKey(const Key('nav_tab_1')));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('考研核心词汇'), findsOneWidget);

      await tester.tap(find.byKey(const Key('book_card_ky')));
      await tester.pump(const Duration(milliseconds: 150));

      await tester.tap(find.byKey(const Key('nav_tab_0')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('考研核心词汇'), findsWidgets);
    },
  );

  testWidgets(
    'Home left-edge collapsible Plan drawer supports expand/collapse, active dot, create/edit/complete/undo, auto-collapse, praise linkage, and archive navigation',
    (WidgetTester tester) async {
      final repo = _FakeVocabRepository(
        initiallyCheckedIn: true,
        initialTotalDays: 5,
        initialStreakDays: 3,
      );
      await tester.pumpWidget(
        HakimiVocabApp(
          repository: repo,
          enableCeremonyVideo: false,
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));

      // Default collapsed state: narrow left handle without active dot, card hidden.
      expect(find.byKey(const Key('home_plan_drawer')), findsOneWidget);
      expect(find.byKey(const Key('home_plan_drawer_handle')), findsOneWidget);
      expect(find.byKey(const Key('home_plan_card')), findsNothing);
      expect(find.byKey(const Key('home_plan_active_dot')), findsNothing);

      final planTopBeforeBubble =
          tester.getRect(find.byKey(const Key('home_plan_drawer'))).top;

      // Tap left handle -> smoothly expands to reveal empty Plan card.
      await tester.tap(find.byKey(const Key('home_plan_drawer_handle')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byKey(const Key('home_plan_card')), findsOneWidget);
      expect(find.text('PLAN'), findsOneWidget);
      expect(find.text('足迹 >'), findsOneWidget);
      expect(find.text('+ 写下此刻的短期目标...'), findsOneWidget);
      expect(find.byKey(const Key('home_plan_complete_btn')), findsNothing);

      // Tap left handle again -> collapses back to left edge.
      await tester.tap(find.byKey(const Key('home_plan_drawer_handle')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('home_plan_card')), findsNothing);

      // Expand again, then tap outside area -> collapses cleanly.
      await tester.tap(find.byKey(const Key('home_plan_drawer_handle')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('home_plan_card')), findsOneWidget);

      await tester.tapAt(const Offset(520, 300));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('home_plan_card')), findsNothing);

      // Expand again and create a plan via dark BottomSheet editor.
      await tester.tap(find.byKey(const Key('home_plan_drawer_handle')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.byKey(const Key('home_plan_content_tap')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.enterText(
        find.byKey(const Key('plan_editor_input')),
        '攻克四级高频 200 词',
      );
      await tester.tap(find.byKey(const Key('plan_editor_save_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('攻克四级高频 200 词'), findsOneWidget);
      expect(find.byKey(const Key('home_plan_complete_btn')), findsOneWidget);

      // Collapse while an active plan exists -> glowing active dot appears on handle.
      await tester.tap(find.byKey(const Key('home_plan_drawer_handle')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('home_plan_card')), findsNothing);
      expect(find.byKey(const Key('home_plan_active_dot')), findsOneWidget);

      // Expand again and edit existing plan content.
      await tester.tap(find.byKey(const Key('home_plan_drawer_handle')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.byKey(const Key('home_plan_content_tap')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.enterText(
        find.byKey(const Key('plan_editor_input')),
        '三天刷完核心 150 词',
      );
      await tester.tap(find.byKey(const Key('plan_editor_save_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('三天刷完核心 150 词'), findsOneWidget);

      // Complete via hollow four-point star -> shows undo bar + Hakimi praise bubble.
      await tester.tap(find.byKey(const Key('home_plan_complete_btn')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 260));

      expect(find.text('+ 写下此刻的短期目标...'), findsOneWidget);
      final undoOpacity = tester.widget<AnimatedOpacity>(
        find.byKey(const Key('home_plan_undo_banner_opacity')),
      );
      expect(undoOpacity.opacity, 1.0);
      expect(find.text('目标已封存'), findsOneWidget);
      expect(find.text('撤销'), findsOneWidget);

      // Hakimi bubble pops with praise quoting the plan content, and Plan drawer does NOT jump.
      final praiseBubbleOpacity = tester.widget<AnimatedOpacity>(
        find.byKey(const Key('home_cat_bubble_opacity')),
      );
      expect(praiseBubbleOpacity.opacity, 1.0);
      expect(find.textContaining('三天刷完核心 150 词'), findsWidgets);
      final planTopWithBubble =
          tester.getRect(find.byKey(const Key('home_plan_drawer'))).top;
      expect(planTopWithBubble, planTopBeforeBubble);

      // Tap 撤销 -> immediately restores the active plan and cancels auto-collapse.
      await tester.tap(find.byKey(const Key('home_plan_undo_btn')));
      await tester.pump(const Duration(milliseconds: 260));
      await tester.pump(const Duration(milliseconds: 1700));
      expect(find.byKey(const Key('home_plan_card')), findsOneWidget);
      expect(find.text('三天刷完核心 150 词'), findsOneWidget);

      // Complete again -> auto-collapses gently after ~1.5s, and undo banner dismisses after 3s.
      await tester.tap(find.byKey(const Key('home_plan_complete_btn')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 1550));
      await tester.pump(const Duration(milliseconds: 320));
      expect(find.byKey(const Key('home_plan_card')), findsNothing);

      await tester.pump(const Duration(milliseconds: 1400));
      await tester.pump(const Duration(milliseconds: 260));
      final undoDismissed = tester.widget<AnimatedOpacity>(
        find.byKey(const Key('home_plan_undo_banner_opacity')),
      );
      expect(undoDismissed.opacity, 0.0);

      // Re-expand drawer and navigate via 足迹 > shortcut to PlanHistoryScreen.
      await tester.tap(find.byKey(const Key('home_plan_drawer_handle')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.byKey(const Key('home_plan_history_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('星光足迹'), findsOneWidget);
      expect(find.text('累计达成 1 项'), findsOneWidget);
      expect(find.text('三天刷完核心 150 词'), findsOneWidget);
      expect(find.text('当日达成'), findsOneWidget);
    },
  );

  testWidgets(
    'Profile entry opens 星光足迹 with duration labels and left-swipe Dismissible deletion syncs preview count',
    (WidgetTester tester) async {
      final nowLocal = DateTime(2026, 12, 16, 20, 30);
      final sameDayPlan = UserPlan(
        id: 11,
        content: '背完今日 30 个四级动词',
        isCompleted: true,
        createdAt: DateTime(2026, 12, 16, 9, 0).toUtc(),
        completedAt: nowLocal.toUtc(),
      );
      final multiDayPlan = UserPlan(
        id: 12,
        content: '连续复习完考研高频词表',
        isCompleted: true,
        createdAt: DateTime(2026, 12, 12, 10, 0).toUtc(),
        completedAt: DateTime(2026, 12, 15, 18, 45).toUtc(),
      );

      final repo = _FakeVocabRepository(
        initiallyCheckedIn: true,
        initialTotalDays: 6,
        initialStreakDays: 4,
        initialCompletedPlans: [sameDayPlan, multiDayPlan],
      );
      await tester.pumpWidget(
        HakimiVocabApp(
          repository: repo,
          enableCeremonyVideo: false,
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));

      // Switch to Profile tab and inspect dedicated 星光足迹 card.
      await tester.tap(find.byKey(const Key('nav_tab_2')));
      await tester.pump(const Duration(milliseconds: 150));

      // Scroll slightly so the card is well clear of the floating bottom nav bar
      // on compact viewports before tapping.
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -180),
      );
      await tester.pump(const Duration(milliseconds: 150));

      expect(find.text('星光足迹 · 已完成 Plan'), findsOneWidget);
      expect(find.text('累计 2 项'), findsOneWidget);

      await tester.tap(find.byKey(const Key('profile_plan_history_card')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('累计达成 2 项'), findsOneWidget);
      expect(find.text('背完今日 30 个四级动词'), findsOneWidget);
      expect(find.text('连续复习完考研高频词表'), findsOneWidget);
      expect(find.text('当日达成'), findsOneWidget);
      expect(find.text('历时 3 天达成'), findsOneWidget);
      expect(find.text('2026-12-16 20:30'), findsOneWidget);

      // Left-swipe Dismissible deletes the first record and updates total count.
      await tester.drag(
        find.byKey(const Key('plan_history_item_11')),
        const Offset(-500, 0),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('背完今日 30 个四级动词'), findsNothing);
      expect(find.text('累计达成 1 项'), findsOneWidget);

      // Navigate back to Profile and confirm preview count synced.
      await tester.tap(find.byKey(const Key('plan_history_back_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('累计 1 项'), findsOneWidget);
    },
  );

  testWidgets(
    'UnboxingCeremonyOverlay with enableVideo: false runs pure-code starlight fallback cleanly',
    (WidgetTester tester) async {
      var committed = 0;
      var completed = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: HakimiTheme.darkTheme,
          home: Scaffold(
            body: UnboxingCeremonyOverlay(
              isReplay: false,
              enableVideo: false,
              onCommitCheckIn: () async {
                committed++;
              },
              onCompleted: () {
                completed++;
              },
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 80));

      expect(find.byKey(const Key('intro_video_layer')), findsNothing);
      expect(find.byKey(const Key('unboxing_box_tap_target')), findsOneWidget);

      await tester.tap(find.byKey(const Key('unboxing_box_tap_target')));
      await tester.pump(const Duration(milliseconds: 520));
      expect(find.byKey(const Key('unboxing_hakimi_star_sprite')), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 3300));
      await tester.pump(const Duration(milliseconds: 120));

      expect(committed, 1);
      expect(completed, 1);
    },
  );

  testWidgets(
    'Profile supports v3 schema display, editable nickname, and dual-wheel study plan with live finish date & review cap warning',
    (WidgetTester tester) async {
      final repo = _FakeVocabRepository(
        initiallyCheckedIn: true,
        initialTotalDays: 5,
        initialStreakDays: 3,
      );
      await tester.pumpWidget(
        HakimiVocabApp(
          repository: repo,
          enableCeremonyVideo: false,
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));

      // Switch to Profile tab.
      await tester.tap(find.byKey(const Key('nav_tab_2')));
      await tester.pump(const Duration(milliseconds: 150));

      expect(find.text('Hakimi 学习者'), findsOneWidget);
      expect(find.text('v3 · 双库分离'), findsOneWidget);
      expect(find.text('30 词'), findsOneWidget);
      expect(find.text('100 词'), findsOneWidget);

      // Edit nickname via dark dialog.
      await tester.tap(find.byKey(const Key('profile_edit_nickname_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.enterText(
        find.byKey(const Key('nickname_editor_input')),
        '星穹学霸',
      );
      await tester.tap(find.byKey(const Key('nickname_editor_save_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('星穹学霸'), findsOneWidget);

      // Open dual-wheel study plan bottom sheet.
      await tester.drag(
        find.byKey(const Key('profile_scroll_view')),
        const Offset(0, -220),
      );
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.byKey(const Key('profile_study_plan_card')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byKey(const Key('study_plan_tab_new')), findsOneWidget);
      expect(find.byKey(const Key('study_plan_tab_review')), findsOneWidget);
      expect(
        find.byKey(const Key('study_plan_sheet_finish_date')),
        findsOneWidget,
      );

      // Switch to Review Cap tab and confirm helper works cleanly.
      await tester.tap(find.byKey(const Key('study_plan_tab_review')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.byKey(const Key('study_plan_confirm_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      final estimate = formatEstimatedFinishDate(
        remainingUnlearned: 300,
        dailyNewGoal: 30,
        now: DateTime(2026, 12, 17),
      );
      expect(estimate, '2026年12月27日 学完');

      // Verify compact pronunciation accent switcher persists selection.
      await tester.ensureVisible(
        find.byKey(const Key('profile_pronunciation_card')),
      );
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('默认发音'), findsOneWidget);
      expect(await repo.getPronunciationAccent(), PronunciationAccent.us);

      await tester.tap(find.byKey(const Key('profile_accent_uk_btn')));
      await tester.pump(const Duration(milliseconds: 150));
      expect(await repo.getPronunciationAccent(), PronunciationAccent.uk);
    },
  );

  testWidgets(
    'Books screen persists 4 sort modes and always pins active book at index 0',
    (WidgetTester tester) async {
      final repo = _FakeVocabRepository(
        initiallyCheckedIn: true,
        initialTotalDays: 3,
        initialStreakDays: 3,
      );
      final books = await repo.getAllBooks();
      final progress = await repo.getAllBookProgressStats();

      // Verify sortVocabBooks across all 4 modes while active book is 'zk' (middle).
      final highToLow = sortVocabBooks(
        books: books,
        selectedBookId: 'zk',
        sortMode: BookSortMode.highToLow,
        progressByBookId: progress,
      );
      expect(highToLow.first.id, 'zk');
      expect(highToLow[1].id, DatabaseHelper.defaultBookId);
      expect(highToLow.last.id, 'pep_3a');

      final lowToHigh = sortVocabBooks(
        books: books,
        selectedBookId: 'ielts',
        sortMode: BookSortMode.lowToHigh,
        progressByBookId: progress,
      );
      expect(lowToHigh.first.id, 'ielts');
      expect(lowToHigh[1].id, 'pep_3a');

      final byWordCount = sortVocabBooks(
        books: books,
        selectedBookId: 'pep_3a',
        sortMode: BookSortMode.wordCountDesc,
        progressByBookId: progress,
      );
      expect(byWordCount.first.id, 'pep_3a');
      expect(byWordCount[1].id, 'ielts');

      final byProgress = sortVocabBooks(
        books: books,
        selectedBookId: 'pep_3a',
        sortMode: BookSortMode.progressDesc,
        progressByBookId: progress,
      );
      expect(byProgress.first.id, 'pep_3a');
      expect(byProgress[1].id, 'zk');
      expect(byProgress[2].id, 'ky');

      // Verify UI sort switching persists via repository.
      await tester.pumpWidget(
        HakimiVocabApp(
          repository: repo,
          enableCeremonyVideo: false,
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));

      await tester.tap(find.byKey(const Key('nav_tab_1')));
      await tester.pump(const Duration(milliseconds: 150));

      expect(find.text('当前在学'), findsOneWidget);
      await tester.tap(find.byKey(const Key('book_sort_word_count_desc')));
      await tester.pump(const Duration(milliseconds: 150));
      expect(await repo.getBookSortMode(), BookSortMode.wordCountDesc);
    },
  );

  testWidgets(
    'WordDetailScreen renders minimalist flat headword, switchable single phonetic, curated phrases, bottom knowledge tabs, explanation modal, and hides empty blocks',
    (WidgetTester tester) async {
      // Verify safe fallback parsing for null & malformed JSON in WordEntry.fromMap.
      final malformedEntry = WordEntry.fromMap({
        'id': 999,
        'word': 'resilient',
        'word_lower': null,
        'phonetic_uk': null,
        'phonetic_us': 'rɪˈzɪliənt',
        'translation': 'adj. 有韧性的',
        'definition': null,
        'tags': 'ielts gre',
        'exchange': 'invalid/r:more resilient/1:p',
        'rem_method': null,
        'phrases_json': '{not_valid_json',
        'synonyms_json': '[123, "bad"]',
        'rel_words_json': null,
        'sentences_json': 'not-a-list',
      });
      expect(malformedEntry.wordLower, 'resilient');
      expect(malformedEntry.phrases, isEmpty);
      expect(malformedEntry.synonyms, isEmpty);
      expect(malformedEntry.relWords, isEmpty);
      expect(malformedEntry.sentences, isEmpty);
      expect(malformedEntry.displayTagLabels, ['雅思', 'GRE']);
      expect(malformedEntry.exchangeItems.length, 1);
      expect(malformedEntry.exchangeItems.first.label, '比较级');

      // Verify phrase curation drops generic combos, typos, and redundant long glosses.
      final curatedEnv = curateWordPhrases(
        const [
          WordPhrase(en: 'working environment', cn: '工作环境'),
          WordPhrase(en: 'living environment', cn: '生活环境'),
          WordPhrase(en: 'social environment', cn: '社会环境'),
          WordPhrase(en: 'external environment', cn: '外部环境'),
          WordPhrase(en: 'internal environment', cn: '内部环境'),
          WordPhrase(en: 'network environment', cn: '网络环境'),
          WordPhrase(en: 'good environment', cn: '良好的环境'),
          WordPhrase(en: 'enviiironment typo', cn: '拼写错误词组'),
          WordPhrase(
            en: 'protect environment',
            cn: '这是一个超级超级冗长并且没有任何简洁记忆价值的解释性超长句子用来测试自动过滤机制',
          ),
          WordPhrase(en: 'adapt to the environment', cn: '适应环境'),
          WordPhrase(en: 'in a hostile environment', cn: '在恶劣环境中'),
          WordPhrase(en: 'impact on the environment', cn: '对环境的影响'),
          WordPhrase(en: 'protect the environment', cn: '保护环境'),
        ],
        'environment',
      );
      expect(curatedEnv.length, 4);
      expect(
        curatedEnv.map((p) => p.en),
        containsAll([
          'adapt to the environment',
          'in a hostile environment',
          'impact on the environment',
          'protect the environment',
        ]),
      );
      expect(
        curatedEnv.any((p) => p.en == 'working environment'),
        isFalse,
      );
      expect(
        curatedEnv.any((p) => p.en == 'good environment'),
        isFalse,
      );

      final repo = _FakeVocabRepository(initiallyCheckedIn: true);
      repo._wordStatusById[102] = WordLearningStatus.learning;
      final abandon = (await repo.getWordByText('abandon'))!;

      final spokenCalls = <(String, String)>[];
      var starChangedNotifications = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: HakimiTheme.darkTheme,
          home: WordDetailScreen(
            entry: abandon,
            repository: repo,
            onSpeak: (text, {String language = 'en-US'}) async {
              spokenCalls.add((text, language));
            },
            onStarChanged: () => starChangedNotifications++,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 150));

      // Flat headword: no card box, no exam tags, no learning status badge, no syllable box, no duplicate star button.
      expect(find.byKey(const Key('word_detail_headword')), findsOneWidget);
      expect(find.text('abandon'), findsOneWidget);
      expect(find.byKey(const Key('word_detail_header_card')), findsNothing);
      expect(find.byKey(const Key('word_detail_star_btn')), findsNothing);
      expect(find.text('a·ban·don'), findsNothing);
      expect(find.text('四级'), findsNothing);
      expect(find.text('六级'), findsNothing);
      expect(find.text('考研'), findsNothing);
      expect(find.text('雅思'), findsNothing);
      expect(find.text('学习中'), findsNothing);
      expect(find.text('未学习'), findsNothing);

      // Single phonetic row: defaults to US, tapping accent label switches & persists UK, tapping phonetic triggers TTS.
      expect(find.text('美'), findsOneWidget);
      expect(find.text('/əˈbændən_us/'), findsOneWidget);

      await tester.tap(find.byKey(const Key('word_detail_phonetic_speak')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(spokenCalls.last, ('abandon', 'en-US'));

      await tester.tap(find.byKey(const Key('word_detail_accent_toggle')));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('英'), findsOneWidget);
      expect(find.text('/əˈbændən/'), findsOneWidget);
      expect(await repo.getPronunciationAccent(), PronunciationAccent.uk);

      await tester.tap(find.byKey(const Key('word_detail_phonetic_speak')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(spokenCalls.last, ('abandon', 'en-GB'));

      // Core Chinese translation line is visible right under phonetic.
      expect(find.textContaining('放弃；抛弃'), findsOneWidget);

      // Single top AppBar star button toggles favorite state & notifies listener.
      await tester.tap(find.byKey(const Key('word_detail_appbar_star_btn')));
      await tester.pump(const Duration(milliseconds: 150));
      expect(starChangedNotifications, 1);
      expect(await repo.getNotebookWordIds([102]), contains(102));

      // Card 1 (Featured Sentence): picks the highest-quality bilingual sentence, not the truncated or EN-only one.
      expect(
        find.byKey(const Key('word_detail_featured_sentence_card')),
        findsOneWidget,
      );
      expect(find.text('他们不得不弃船逃生。'), findsOneWidget);
      expect(find.text('……迅速放弃一切'), findsNothing);

      // Card 2 (Bottom-tabbed Knowledge Card): defaults to curated phrases (top 3 shown, generics excluded).
      expect(find.byKey(const Key('word_detail_knowledge_card')), findsOneWidget);
      expect(find.byKey(const Key('word_detail_tab_phrases')), findsOneWidget);
      expect(find.byKey(const Key('word_detail_tab_derived')), findsOneWidget);
      expect(find.byKey(const Key('word_detail_tab_root')), findsOneWidget);
      expect(find.byKey(const Key('word_detail_tab_synonyms')), findsOneWidget);

      expect(find.text('good abandon'), findsNothing);
      expect(find.text('working abandon'), findsNothing);
      expect(find.text('abandon oneself to'), findsOneWidget);
      expect(find.text('查看全部 4 条搭配 >'), findsOneWidget);

      // Expand to view all 4 curated phrases.
      await tester.tap(find.byKey(const Key('word_detail_phrases_toggle_btn')));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('收起搭配'), findsOneWidget);
      expect(find.text('in reckless abandon'), findsOneWidget);

      // Switch to 派生 tab: flat clickable derived word row + bottom exchange footnote.
      await tester.tap(find.byKey(const Key('word_detail_tab_derived')));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byKey(const Key('word_detail_rel_abandoned')), findsOneWidget);
      expect(
        find.byKey(const Key('word_detail_exchange_footnote')),
        findsOneWidget,
      );
      expect(find.textContaining('过去式 abandoned'), findsOneWidget);

      // Switch to 词根 tab: clean rem_method text.
      await tester.tap(find.byKey(const Key('word_detail_tab_root')));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.textContaining('不再控制'), findsOneWidget);

      // Switch to 近义 tab: flat clickable synonyms; absent word shows gentle toast.
      await tester.tap(find.byKey(const Key('word_detail_tab_synonyms')));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byKey(const Key('word_detail_synonym_desert')), findsOneWidget);
      expect(
        find.byKey(const Key('word_detail_synonym_forsake')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('word_detail_synonym_forsake')));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('本地词库暂未收录「forsake」'), findsOneWidget);

      // Tap Chinese meaning line -> opens Explanation & Sentences modal with PageView, EN definition, exchange, and 收起卡片.
      await tester.tap(find.byKey(const Key('word_detail_meaning_line_0')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));

      expect(
        find.byKey(const Key('word_detail_explanation_modal')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('word_detail_modal_sentence_pager')),
        findsOneWidget,
      );
      expect(find.text('1/3'), findsOneWidget);
      expect(find.textContaining('give up completely'), findsOneWidget);
      expect(
        find.byKey(const Key('word_detail_modal_exchange_wrap')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('word_detail_modal_close_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));
      expect(
        find.byKey(const Key('word_detail_explanation_modal')),
        findsNothing,
      );

      // Tap Card 1 expand icon -> also opens Explanation & Sentences modal.
      await tester.tap(find.byKey(const Key('word_detail_sentence_expand_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));
      expect(
        find.byKey(const Key('word_detail_explanation_modal')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('word_detail_modal_close_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));

      // Tap 'desert' synonym -> navigates to desert detail page, where empty Card 1 & empty tabs are hidden.
      await tester.tap(find.byKey(const Key('word_detail_synonym_desert')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('desert'), findsOneWidget);
      expect(find.text('英'), findsOneWidget);
      expect(find.text('/ˈdezət/'), findsOneWidget);
      expect(
        find.byKey(const Key('word_detail_featured_sentence_card')),
        findsNothing,
      );
      expect(find.byKey(const Key('word_detail_tab_phrases')), findsNothing);
      expect(find.byKey(const Key('word_detail_tab_root')), findsNothing);
      expect(find.byKey(const Key('word_detail_tab_synonyms')), findsNothing);
      expect(find.byKey(const Key('word_detail_tab_derived')), findsOneWidget);

      // Pop back to abandon detail page.
      await tester.tap(find.byKey(const Key('word_detail_back_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('abandon'), findsOneWidget);

      // Verify single-phonetic fallback and v0.4.0 bottomActionBar reuse on WordDetailContent.
      await tester.pumpWidget(
        MaterialApp(
          theme: HakimiTheme.darkTheme,
          home: Scaffold(
            body: SingleChildScrollView(
              child: WordDetailContent(
                entry: malformedEntry,
                accent: PronunciationAccent.uk,
                bottomActionBar: const Text('下一词'),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      // UK phonetic is missing -> automatically falls back to US phonetic.
      expect(find.text('美'), findsOneWidget);
      expect(find.text('/rɪˈzɪliənt/'), findsOneWidget);
      expect(find.text('下一词'), findsOneWidget);
    },
  );

  testWidgets(
    'Offline dictionary taps navigate to WordDetailScreen, preserve query on back, and sync notebook count to Profile',
    (WidgetTester tester) async {
      final repo = _FakeVocabRepository(
        initiallyCheckedIn: true,
        initialTotalDays: 4,
        initialStreakDays: 2,
      );
      await tester.pumpWidget(
        HakimiVocabApp(
          repository: repo,
          enableCeremonyVideo: false,
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));

      // Pull down to open OfflineDictSheet and search for 'aban'.
      await tester.drag(
        find.byKey(const Key('home_pull_down_area')),
        const Offset(0, 140),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      await tester.enterText(
        find.byKey(const Key('offline_dict_search_input')),
        'aban',
      );
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump(const Duration(milliseconds: 150));

      expect(find.byKey(const Key('dict_result_102')), findsOneWidget);

      // Tap result card -> opens WordDetailScreen.
      await tester.tap(find.byKey(const Key('dict_result_102')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('单词详情'), findsOneWidget);
      expect(find.byKey(const Key('word_detail_headword')), findsOneWidget);

      // Toggle star via top AppBar star button.
      await tester.tap(find.byKey(const Key('word_detail_appbar_star_btn')));
      await tester.pump(const Duration(milliseconds: 150));
      expect(await repo.getNotebookWordIds([102]), contains(102));

      // Pop back to OfflineDictSheet -> search query and result list remain intact.
      await tester.tap(find.byKey(const Key('word_detail_back_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('离线秒查词典'), findsOneWidget);
      final inputField = tester.widget<TextField>(
        find.byKey(const Key('offline_dict_search_input')),
      );
      expect(inputField.controller?.text, 'aban');
      expect(find.byKey(const Key('dict_result_102')), findsOneWidget);

      // Close OfflineDictSheet and switch to Profile tab -> notebook count synced to 1.
      await tester.tap(find.byKey(const Key('offline_dict_close_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      await tester.tap(find.byKey(const Key('nav_tab_2')));
      await tester.pump(const Duration(milliseconds: 150));

      expect(find.text('生词本收藏'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
    },
  );
}
