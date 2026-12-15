import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hakimi_vocab/main.dart';
import 'package:hakimi_vocab/models/user_data_models.dart';
import 'package:hakimi_vocab/models/vocab_models.dart';
import 'package:hakimi_vocab/services/database_helper.dart';
import 'package:hakimi_vocab/services/vocab_repository.dart';

class _FakeVocabRepository implements VocabRepository {
  _FakeVocabRepository() {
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
  bool _checkedInToday = false;
  int _streakDays = 0;
  int checkInCalls = 0;
  final Set<int> _notebookIds = <int>{};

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
        dateStr: '2026-12-15',
        checkedIn: _checkedInToday,
        newCount: 4,
        reviewCount: 6,
      ),
      checkedInStreak: _streakDays,
    );
  }

  @override
  Future<CheckInResult> performDailyCheckIn() async {
    checkInCalls++;
    final newly = !_checkedInToday;
    if (newly) {
      _checkedInToday = true;
      _streakDays = _streakDays + 1;
    }
    return CheckInResult(
      dailyLog: DailyLog(
        dateStr: '2026-12-15',
        checkedIn: true,
        newCount: 4,
        reviewCount: 6,
      ),
      streakDays: _streakDays,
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
        totalCheckedInDays: _checkedInToday ? 1 : 0,
        masteredCount: 112,
        slashedCount: 0,
        learningCount: 16,
        notebookCount: _notebookIds.length,
      ),
      metadata: const VocabMetadata(
        schemaVersion: 2,
        builtAt: '2026-12-15',
        totalWords: 19509,
        totalBooks: 17,
        sources: 'ECDICT',
        raw: {},
      ),
      currentBook: _activeBook,
      dailyNewGoal: _dailyNewGoal,
    );
  }
}

void main() {
  testWidgets('Home renders default cet46_core book, mascot, and navigation',
      (WidgetTester tester) async {
    final repo = _FakeVocabRepository();
    await tester.pumpWidget(HakimiVocabApp(repository: repo));
    await tester.pump(const Duration(milliseconds: 120));

    expect(find.text('HakimiVocab'), findsOneWidget);
    expect(find.text('大学英语四六级核心词汇'), findsWidgets);
    expect(find.text('神秘快递纸箱'), findsOneWidget);
    expect(find.byKey(const Key('home_card_edge_peek')), findsOneWidget);
    expect(find.text('开始今日背词'), findsOneWidget);
    expect(find.text('主页'), findsOneWidget);
    expect(find.text('词书'), findsOneWidget);
    expect(find.text('我的'), findsOneWidget);

    // Tap mascot triggers bounce & rotates dialogue without crashing.
    await tester.tap(find.byKey(const Key('hakimi_mascot_tap_target')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('哈基米'), findsOneWidget);
  });

  testWidgets('Daily check-in unboxes once and replays pulse without duplicates',
      (WidgetTester tester) async {
    final repo = _FakeVocabRepository();
    await tester.pumpWidget(HakimiVocabApp(repository: repo));
    await tester.pump(const Duration(milliseconds: 120));

    expect(find.text('神秘快递纸箱'), findsOneWidget);

    await tester.tap(find.byKey(const Key('daily_checkin_card')));
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.byKey(const Key('checkin_sprite_boxPeek')), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 520));
    expect(find.byKey(const Key('checkin_sprite_boxStar')), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1200));

    expect(repo.checkInCalls, 1);
    expect(find.byKey(const Key('checkin_sprite_boxCheer')), findsOneWidget);
    expect(find.text('今日已打卡 · 连续 1 天'), findsOneWidget);

    // Subsequent tap replays cheer animation without triggering a duplicate write.
    await tester.tap(find.byKey(const Key('daily_checkin_card')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(repo.checkInCalls, 1);
    expect(find.byKey(const Key('checkin_sprite_boxCheer')), findsOneWidget);
  });

  testWidgets('Offline dictionary sheet searches words and toggles notebook',
      (WidgetTester tester) async {
    final repo = _FakeVocabRepository();
    await tester.pumpWidget(HakimiVocabApp(repository: repo));
    await tester.pump(const Duration(milliseconds: 120));

    await tester.tap(find.byKey(const Key('home_search_capsule')));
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
    await tester.pump(const Duration(milliseconds: 350));
  });

  testWidgets('Switching books and entering study placeholder work cleanly',
      (WidgetTester tester) async {
    final repo = _FakeVocabRepository();
    await tester.pumpWidget(HakimiVocabApp(repository: repo));
    await tester.pump(const Duration(milliseconds: 120));

    // Switch to Books tab and pick 考研核心词汇.
    await tester.tap(find.byKey(const Key('nav_tab_1')));
    await tester.pump(const Duration(milliseconds: 150));

    expect(find.text('考研核心词汇'), findsOneWidget);
    await tester.tap(find.byKey(const Key('book_card_ky')));
    await tester.pump(const Duration(milliseconds: 150));

    // Return to Home tab and verify active book updated.
    await tester.tap(find.byKey(const Key('nav_tab_0')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('考研核心词汇'), findsWidgets);

    // Scroll CTA cleanly into view, enter study placeholder, and return.
    await tester.drag(
      find.byKey(const Key('home_scroll_view')),
      const Offset(0, -320),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('home_start_study_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('今日背词旅程已就绪'), findsOneWidget);

    await tester.tap(find.byKey(const Key('study_placeholder_back_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('HakimiVocab'), findsOneWidget);
  });
}
