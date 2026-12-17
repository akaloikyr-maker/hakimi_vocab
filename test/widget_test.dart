import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hakimi_vocab/main.dart';
import 'package:hakimi_vocab/models/user_data_models.dart';
import 'package:hakimi_vocab/models/vocab_models.dart';
import 'package:hakimi_vocab/services/database_helper.dart';
import 'package:hakimi_vocab/services/vocab_repository.dart';
import 'package:hakimi_vocab/theme/app_theme.dart';
import 'package:hakimi_vocab/widgets/unboxing_ceremony_overlay.dart';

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
        phoneticUs: 'əˈbændən',
        translation: 'v. 放弃；抛弃\nn. 放任',
        definition: 'give up completely',
        pos: 'v/n',
        collins: 4,
        oxford: 1,
        tags: 'cet4 cet6 ky',
        bnc: 2100,
        frq: 1900,
        exchange: '',
        sentences: [],
        phrases: [],
        synonyms: [],
        relWords: [],
        remMethod: '',
        syllableWord: 'a·ban·don',
        distractors: [],
      ),
    ];
  }

  late final List<VocabBook> _books;
  late final List<WordEntry> _dictionary;

  String _selectedBookId = DatabaseHelper.defaultBookId;
  int _dailyNewGoal = 20;
  bool _checkedInToday;
  int _totalCheckedInDays;
  int _streakDays;
  int checkInCalls = 0;
  final Set<int> _notebookIds = <int>{};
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
    return HomeDashboardData(
      currentBook: book,
      bookProgress: BookProgressStats(
        bookId: book.id,
        totalWords: book.wordCount,
        unlearnedCount: book.wordCount - 128,
        learningCount: 16,
        masteredCount: 112,
        slashedCount: 0,
      ),
      dueReviewCount: 12,
      dailyNewGoal: _dailyNewGoal,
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
  Future<String> getSelectedBookId() async => _selectedBookId;

  @override
  Future<void> selectBook(String bookId) async {
    _selectedBookId = bookId;
  }

  @override
  Future<void> updateDailyNewGoal(int goal) async {
    _dailyNewGoal = goal;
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
  Future<ProfileOverviewData> loadProfileOverview() async {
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
        schemaVersion: 2,
        builtAt: '2026-12-16',
        totalWords: 19509,
        totalBooks: 17,
        sources: 'ECDICT',
        raw: {},
      ),
      currentBook: _activeBook,
      dailyNewGoal: _dailyNewGoal,
      completedPlanCount: _sortedCompletedPlans.length,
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
}
