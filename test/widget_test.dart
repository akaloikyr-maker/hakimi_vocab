import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hakimi_vocab/main.dart';
import 'package:hakimi_vocab/models/user_data_models.dart';
import 'package:hakimi_vocab/models/vocab_models.dart';
import 'package:hakimi_vocab/screens/books_screen.dart';
import 'package:hakimi_vocab/screens/profile_screen.dart';
import 'package:hakimi_vocab/screens/spelling_practice_screen.dart';
import 'package:hakimi_vocab/screens/word_detail_screen.dart';
import 'package:hakimi_vocab/services/database_helper.dart';
import 'package:hakimi_vocab/services/study_engine.dart';
import 'package:hakimi_vocab/services/user_data_backup.dart';
import 'package:hakimi_vocab/services/vocab_repository.dart';
import 'package:hakimi_vocab/theme/app_theme.dart';
import 'package:hakimi_vocab/utils/app_haptics.dart';
import 'package:hakimi_vocab/widgets/native_spelling_view.dart';
import 'package:hakimi_vocab/widgets/unboxing_ceremony_overlay.dart';
import 'package:hakimi_vocab/widgets/word_detail_content.dart';

class _FakeVocabRepository implements VocabRepository {
  _FakeVocabRepository({
    bool initiallyCheckedIn = false,
    int initialTotalDays = 0,
    int initialStreakDays = 0,
    UserPlan? initialActivePlan,
    List<UserPlan> initialCompletedPlans = const [],
    List<WordEntry>? customDictionary,
    Map<int, WordProgress>? initialWordProgress,
    int? initialDailyNewGoal,
    int initialTodayNewCount = 4,
    int initialTodayReviewCount = 6,
    bool initialHapticEnabled = UserPreferences.defaultHapticEnabled,
    String initialThemePackId = UserPreferences.defaultThemePackId,
    bool initialShowCatTree = UserPreferences.defaultShowCatTree,
    this.useDynamicStudyStats = false,
  })  : _checkedInToday = initiallyCheckedIn,
        _totalCheckedInDays = initialTotalDays,
        _streakDays = initialStreakDays,
        _dailyNewGoal =
            initialDailyNewGoal ?? UserPreferences.defaultDailyNewGoal,
        _todayNewCount = initialTodayNewCount,
        _todayReviewCount = initialTodayReviewCount,
        _hapticEnabled = initialHapticEnabled,
        _themePackId = AppThemePacks.normalizeId(initialThemePackId),
        _showCatTree = initialShowCatTree {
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
    if (initialWordProgress != null) {
      _wordProgressById.addAll(initialWordProgress);
      for (final entry in initialWordProgress.entries) {
        _wordStatusById[entry.key] = entry.value.status;
        if (entry.value.isStarred) {
          _notebookIds.add(entry.key);
        }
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

    _dictionary = customDictionary ?? const [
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
  int _dailyNewGoal;
  int _dailyReviewCap = UserPreferences.defaultDailyReviewCap;
  BookSortMode _bookSortMode = UserPreferences.defaultBookSortMode;
  PronunciationAccent _pronunciationAccent =
      UserPreferences.defaultPronunciationAccent;
  bool _hapticEnabled;
  String _themePackId;
  bool _showCatTree;
  bool _checkedInToday;
  int _totalCheckedInDays;
  int _streakDays;
  int checkInCalls = 0;
  int clearUserDataCalls = 0;
  final Set<int> _notebookIds = <int>{};
  final Map<int, WordLearningStatus> _wordStatusById =
      <int, WordLearningStatus>{};
  final Map<int, WordProgress> _wordProgressById = <int, WordProgress>{};
  final List<UserPlan> _plans = <UserPlan>[];
  int _nextPlanId = 1;
  int _todayNewCount;
  int _todayReviewCount;
  final bool useDynamicStudyStats;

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
    final dynamicLearning = _wordProgressById.values
        .where((p) => p.status == WordLearningStatus.learning)
        .length;
    final dynamicMastered = _wordProgressById.values
        .where((p) => p.status.isMastered)
        .length;
    final progress = useDynamicStudyStats
        ? BookProgressStats(
            bookId: book.id,
            totalWords: _dictionary.length,
            unlearnedCount:
                math.max(0, _dictionary.length - dynamicLearning - dynamicMastered),
            learningCount: dynamicLearning,
            masteredCount: dynamicMastered,
            slashedCount: 0,
          )
        : (_bookProgressById[book.id] ??
            BookProgressStats(
              bookId: book.id,
              totalWords: book.wordCount,
              unlearnedCount: book.wordCount - 128,
              learningCount: 16,
              masteredCount: 112,
              slashedCount: 0,
            ));
    final dueCount = useDynamicStudyStats
        ? SpacedRepetitionScheduler.prioritizeDueReviews(
            _wordProgressById.values,
            now: DateTime.now(),
            dailyReviewCap: _dailyReviewCap,
            alreadyReviewedToday: _todayReviewCount,
          ).totalDueCount
        : 12;
    return HomeDashboardData(
      currentBook: book,
      bookProgress: progress,
      dueReviewCount: dueCount,
      dailyNewGoal: _dailyNewGoal,
      dailyReviewCap: _dailyReviewCap,
      nickname: _nickname,
      todayLog: DailyLog(
        dateStr: '2026-12-16',
        checkedIn: _checkedInToday,
        newCount: _todayNewCount,
        reviewCount: _todayReviewCount,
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
      hapticEnabled: _hapticEnabled,
      themePackId: _themePackId,
      showCatTree: _showCatTree,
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
  Future<bool> getHapticEnabled() async {
    AppHaptics.setEnabled(_hapticEnabled);
    return _hapticEnabled;
  }

  @override
  Future<void> updateHapticEnabled(bool enabled) async {
    _hapticEnabled = enabled;
    AppHaptics.setEnabled(enabled);
  }

  @override
  Future<String> getThemePackId() async => _themePackId;

  @override
  Future<void> updateThemePackId(String themePackId) async {
    _themePackId = AppThemePacks.normalizeId(themePackId);
  }

  @override
  Future<bool> getShowCatTree() async => _showCatTree;

  @override
  Future<void> updateShowCatTree(bool show) async {
    _showCatTree = show;
  }

  @override
  Future<void> clearAllUserData() async {
    clearUserDataCalls++;
    _checkedInToday = false;
    _totalCheckedInDays = 0;
    _streakDays = 0;
    _todayNewCount = 0;
    _todayReviewCount = 0;
    _notebookIds.clear();
    _wordStatusById.clear();
    _wordProgressById.clear();
    _plans.clear();
    for (final book in _books) {
      _bookProgressById[book.id] = BookProgressStats(
        bookId: book.id,
        totalWords: book.wordCount,
        unlearnedCount: book.wordCount,
        learningCount: 0,
        masteredCount: 0,
        slashedCount: 0,
      );
    }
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
    final existing = _wordProgressById[wordId];
    final isStarred = _notebookIds.contains(wordId);
    if (existing != null) {
      return existing.copyWith(isStarred: isStarred);
    }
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
    final dynamicLearning = _wordProgressById.values
        .where((p) => p.status == WordLearningStatus.learning)
        .length;
    final dynamicMastered = _wordProgressById.values
        .where((p) => p.status.isMastered)
        .length;
    return ProfileOverviewData(
      userStats: UserStudyStats(
        checkedInStreak: _streakDays,
        totalCheckedInDays: _totalCheckedInDays,
        masteredCount: useDynamicStudyStats ? dynamicMastered : 112,
        slashedCount: 0,
        learningCount: useDynamicStudyStats ? dynamicLearning : 16,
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
      hapticEnabled: _hapticEnabled,
      themePackId: _themePackId,
      showCatTree: _showCatTree,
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

  @override
  Future<LearnQueueBatch> fetchTodayLearnQueue(
    String bookId,
    int dailyNewGoal, {
    DateTime? now,
  }) async {
    final effectiveNow = now ?? DateTime.now();
    final todayStr = SpacedRepetitionScheduler.formatCalendarDate(effectiveNow);
    final learnedToday = _wordProgressById.values
        .where(
          (p) =>
              p.status != WordLearningStatus.unlearned &&
              p.learnedDate == todayStr,
        )
        .length;
    final remaining =
        dailyNewGoal > learnedToday ? dailyNewGoal - learnedToday : 0;
    final unlearned = _dictionary
        .where((w) {
          final p = _wordProgressById[w.id];
          return p == null || p.status == WordLearningStatus.unlearned;
        })
        .take(remaining)
        .toList(growable: false);
    return LearnQueueBatch(
      bookId: bookId,
      dailyNewGoal: dailyNewGoal,
      learnedTodayInBook: learnedToday,
      remainingGoalCount: remaining,
      words: unlearned,
      fallbackDistractorPool: _dictionary,
    );
  }

  @override
  Future<ReviewQueueBatch> fetchTodayReviewQueue(
    String bookId,
    int dailyReviewCap, {
    DateTime? now,
  }) async {
    final effectiveNow = now ?? DateTime.now();
    final batch = SpacedRepetitionScheduler.prioritizeDueReviews(
      _wordProgressById.values,
      now: effectiveNow,
      dailyReviewCap: dailyReviewCap,
      alreadyReviewedToday: _todayReviewCount,
    );
    final byId = {for (final w in _dictionary) w.id: w};
    final items = [
      for (final p in batch.items)
        if (byId.containsKey(p.wordId))
          ReviewQueueItem(word: byId[p.wordId]!, progress: p),
    ];
    return ReviewQueueBatch(
      bookId: bookId,
      dailyReviewCap: dailyReviewCap,
      reviewedTodayCount: _todayReviewCount,
      totalDueCount: batch.totalDueCount,
      items: items,
      deferredCount: batch.deferredCount,
      fallbackDistractorPool: _dictionary,
    );
  }

  @override
  Future<WordProgress> completeNewWordLearn(
    int wordId, {
    DateTime? now,
  }) async {
    final existing = _wordProgressById[wordId];
    final wasUnlearned =
        existing == null || existing.status == WordLearningStatus.unlearned;
    final updated = SpacedRepetitionScheduler.completeNewWord(
      wordId: wordId,
      existing: existing?.copyWith(isStarred: _notebookIds.contains(wordId)),
      now: now,
    );
    _wordProgressById[wordId] = updated;
    _wordStatusById[wordId] = updated.status;
    if (wasUnlearned) {
      _todayNewCount++;
    }
    return updated;
  }

  @override
  Future<WordProgress> markWordMastered(
    int wordId, {
    DateTime? now,
  }) async {
    final existing = _wordProgressById[wordId];
    final wasUnlearned =
        existing == null || existing.status == WordLearningStatus.unlearned;
    final updated = SpacedRepetitionScheduler.markMastered(
      wordId: wordId,
      existing: existing?.copyWith(isStarred: _notebookIds.contains(wordId)),
      now: now,
    );
    _wordProgressById[wordId] = updated;
    _wordStatusById[wordId] = updated.status;
    if (wasUnlearned) {
      _todayNewCount++;
    }
    return updated;
  }

  @override
  Future<ReviewScheduleOutcome> submitWordReview(
    int wordId,
    ReviewRating rating, {
    DateTime? now,
  }) async {
    final existing = _wordProgressById[wordId] ??
        WordProgress(
          wordId: wordId,
          stage: 1,
          status: WordLearningStatus.learning,
          isStarred: _notebookIds.contains(wordId),
          updatedAt: (now ?? DateTime.now()).toUtc(),
        );
    final outcome = SpacedRepetitionScheduler.scheduleReview(
      current: existing,
      rating: rating,
      now: now,
    );
    _wordProgressById[wordId] = outcome.progress;
    _wordStatusById[wordId] = outcome.progress.status;
    _todayReviewCount++;
    return outcome;
  }

  @override
  Future<String> exportUserDataBackupJson() async {
    final progressRows = _wordProgressById.values
        .map((p) => p.copyWith(isStarred: _notebookIds.contains(p.wordId)).toMap())
        .toList(growable: false);
    final dailyLogRows = _checkedInToday || _totalCheckedInDays > 0
        ? [
            DailyLog(
              dateStr: '2026-12-16',
              checkedIn: _checkedInToday,
              newCount: _todayNewCount,
              reviewCount: _todayReviewCount,
            ).toMap(),
          ]
        : const <Map<String, Object?>>[];
    final planRows = _plans.map((p) => p.toMap()).toList(growable: false);

    return UserDataBackup(
      schemaVersion: UserDataBackup.currentSchemaVersion,
      exportedAt: DateTime.utc(2026, 12, 18),
      preferences: UserDataBackupPreferences(
        nickname: _nickname,
        pronunciationAccent: _pronunciationAccent,
        hapticEnabled: _hapticEnabled,
        selectedBookId: _selectedBookId,
        dailyNewGoal: _dailyNewGoal,
        dailyReviewCap: _dailyReviewCap,
        bookSortMode: _bookSortMode,
        themePackId: _themePackId,
        showCatTree: _showCatTree,
      ),
      wordProgressRows: progressRows,
      dailyLogRows: dailyLogRows,
      customWordRows: const [],
      userPlanRows: planRows,
    ).toJsonString();
  }

  @override
  Future<UserDataBackupSummary> importUserDataBackupJson(
    String jsonContent,
  ) async {
    final backup = UserDataBackup.parseAndValidate(jsonContent);
    _wordProgressById.clear();
    _wordStatusById.clear();
    _notebookIds.clear();
    for (final row in backup.wordProgressRows) {
      final progress = WordProgress.fromMap(row);
      _wordProgressById[progress.wordId] = progress;
      _wordStatusById[progress.wordId] = progress.status;
      if (progress.isStarred) {
        _notebookIds.add(progress.wordId);
      }
    }

    _plans
      ..clear()
      ..addAll(backup.userPlanRows.map(UserPlan.fromMap));

    _checkedInToday = backup.dailyLogRows.any(
      (r) => ((r['checked_in'] as int?) ?? 0) != 0,
    );
    _totalCheckedInDays = backup.summary.checkedInDaysCount;
    _streakDays = backup.summary.checkedInDaysCount;
    _todayNewCount = backup.dailyLogRows.isNotEmpty
        ? ((backup.dailyLogRows.last['new_count'] as int?) ?? 0)
        : 0;
    _todayReviewCount = backup.dailyLogRows.isNotEmpty
        ? ((backup.dailyLogRows.last['review_count'] as int?) ?? 0)
        : 0;

    final restoredPrefs = backup.preferences;
    _nickname = restoredPrefs.nickname;
    _pronunciationAccent = restoredPrefs.pronunciationAccent;
    _hapticEnabled = restoredPrefs.hapticEnabled;
    AppHaptics.setEnabled(_hapticEnabled);
    _selectedBookId = restoredPrefs.selectedBookId;
    _dailyNewGoal = restoredPrefs.dailyNewGoal;
    _dailyReviewCap = restoredPrefs.dailyReviewCap;
    _bookSortMode = restoredPrefs.bookSortMode;
    _themePackId = AppThemePacks.normalizeId(restoredPrefs.themePackId);
    _showCatTree = restoredPrefs.showCatTree;

    return backup.summary;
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

      // Tap Learn card -> enters real LearnScreen and returns cleanly.
      await tester.tap(find.byKey(const Key('home_learn_card')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('learn_screen')), findsOneWidget);
      expect(find.byKey(const Key('learn_stage_dots')), findsOneWidget);

      await tester.tap(find.byKey(const Key('learn_back_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // Tap Review card -> enters real ReviewScreen and returns cleanly.
      await tester.tap(find.byKey(const Key('home_review_card')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('review_screen')), findsOneWidget);

      await tester.tap(find.byKey(const Key('review_back_btn')));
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

  testWidgets(
    'Home -> LearnScreen supports one-tap slash, v0.4.1 3-stage flow, anti-slip undo, Hakimi summary with spelling entry, and live refresh on Home & Profile',
    (WidgetTester tester) async {
      const studyWords = [
        WordEntry(
          id: 201,
          word: 'abandon',
          wordLower: 'abandon',
          phoneticUk: 'əˈbændən',
          phoneticUs: 'əˈbændən',
          translation: 'v. 放弃；抛弃',
          definition: 'give up completely',
          pos: 'v',
          collins: 4,
          oxford: 1,
          tags: 'cet4 cet6 ky',
          bnc: 2000,
          frq: 1800,
          exchange: '',
          sentences: [
            WordSentence(
              en: 'They had to abandon the sinking ship.',
              cn: '他们不得不弃船逃生。',
            ),
          ],
          phrases: [],
          synonyms: [],
          relWords: [],
          remMethod: '',
          syllableWord: 'a·ban·don',
          distractors: [
            WordDistractor(word: 'abundant', translation: 'adj. 丰富的'),
            WordDistractor(word: 'absorb', translation: 'v. 吸收'),
            WordDistractor(word: 'abstract', translation: 'adj. 抽象的'),
          ],
        ),
        WordEntry(
          id: 202,
          word: 'desert',
          wordLower: 'desert',
          phoneticUk: 'ˈdezət',
          phoneticUs: 'ˈdezərt',
          translation: 'n. 沙漠',
          definition: 'a dry barren area of land',
          pos: 'n',
          collins: 4,
          oxford: 1,
          tags: 'gk cet4',
          bnc: 2500,
          frq: 2300,
          exchange: '',
          sentences: [],
          phrases: [],
          synonyms: [],
          relWords: [],
          remMethod: '',
          syllableWord: 'des·ert',
          distractors: [
            WordDistractor(word: 'dessert', translation: 'n. 甜点'),
            WordDistractor(word: 'design', translation: 'v. 设计'),
            WordDistractor(word: 'desire', translation: 'n. 渴望'),
          ],
        ),
      ];

      final repo = _FakeVocabRepository(
        initiallyCheckedIn: true,
        initialTotalDays: 5,
        initialStreakDays: 4,
        customDictionary: studyWords,
        initialDailyNewGoal: 2,
        initialTodayNewCount: 0,
        initialTodayReviewCount: 0,
        useDynamicStudyStats: true,
      );

      await tester.pumpWidget(
        HakimiVocabApp(
          repository: repo,
          enableCeremonyVideo: false,
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));

      // Home displays 2 words remaining to learn today.
      expect(
        find.descendant(
          of: find.byKey(const Key('home_learn_card')),
          matching: find.text('2'),
        ),
        findsOneWidget,
      );

      // Enter LearnScreen from Home.
      await tester.tap(find.byKey(const Key('home_learn_card')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byKey(const Key('learn_screen')), findsOneWidget);
      expect(find.byKey(const Key('learn_stage1_word')), findsOneWidget);
      expect(find.byKey(const Key('learn_stage_dots')), findsOneWidget);
      expect(find.byKey(const Key('learn_reveal_answer_btn')), findsOneWidget);
      expect(find.text('abandon'), findsOneWidget);
      expect(find.text('0/2'), findsOneWidget);
      // Zero exam tag capsules in minimalist study view.
      expect(find.text('四级'), findsNothing);
      expect(find.text('六级'), findsNothing);
      expect(find.text('考研'), findsNothing);

      // One-tap slash ("熟") masters 'abandon' immediately and advances to 'desert'.
      await tester.tap(find.byKey(const Key('learn_slash_btn')));
      await tester.pump(const Duration(milliseconds: 150));

      expect(find.text('1/2'), findsOneWidget);
      expect(find.text('desert'), findsOneWidget);

      // Top-right ↩ button opens previous completed word ('abandon') detail view.
      await tester.tap(find.byKey(const Key('learn_prev_word_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('abandon'), findsOneWidget);
      await tester.tap(find.byKey(const Key('word_detail_back_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // Stage 1 on 'desert': tap correct Chinese meaning -> mandatory detail view with '记错了'.
      await tester.tap(find.text('沙漠'));
      await tester.pump(const Duration(milliseconds: 320));

      expect(find.byKey(const Key('learn_detail_scroll_view')), findsOneWidget);
      expect(find.byKey(const Key('learn_detail_undo_btn')), findsOneWidget);
      expect(find.byKey(const Key('learn_detail_next_btn')), findsOneWidget);

      // Anti-slip '记错了' silently reverts pass back to Stage 1 without popup.
      await tester.tap(find.byKey(const Key('learn_detail_undo_btn')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('learn_detail_undo_btn')), findsNothing);

      await tester.tap(find.byKey(const Key('learn_detail_next_btn')));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byKey(const Key('learn_stage1_word')), findsOneWidget);

      // Stage 1 pass -> detail -> '下一词' -> Stage 2 (context recall with English fallback).
      await tester.tap(find.text('沙漠'));
      await tester.pump(const Duration(milliseconds: 320));
      await tester.tap(find.byKey(const Key('learn_detail_next_btn')));
      await tester.pump(const Duration(milliseconds: 150));

      expect(find.byKey(const Key('learn_stage2_word')), findsOneWidget);
      expect(find.byKey(const Key('learn_stage2_blurred_bars')), findsOneWidget);
      expect(find.byKey(const Key('learn_stage2_context_card')), findsOneWidget);
      expect(find.byKey(const Key('learn_stage2_hint_btn')), findsOneWidget);
      expect(find.text('提示一下'), findsOneWidget);

      // Stage 2 '认识' -> mandatory detail -> '下一词' -> Stage 3 (bare word).
      await tester.tap(find.byKey(const Key('learn_btn_know')));
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byKey(const Key('learn_detail_scroll_view')), findsOneWidget);
      await tester.tap(find.byKey(const Key('learn_detail_next_btn')));
      await tester.pump(const Duration(milliseconds: 150));

      expect(find.byKey(const Key('learn_stage3_word')), findsOneWidget);
      expect(find.byKey(const Key('learn_stage3_blurred_bars')), findsOneWidget);
      expect(find.byKey(const Key('learn_stage3_hint')), findsOneWidget);

      // Stage 3 '认识' -> mandatory detail -> '下一词' -> Hakimi summary view.
      await tester.tap(find.byKey(const Key('learn_btn_know')));
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byKey(const Key('learn_detail_scroll_view')), findsOneWidget);
      await tester.tap(find.byKey(const Key('learn_detail_next_btn')));
      await tester.pump(const Duration(milliseconds: 150));

      // Session finishes -> Hakimi summary view displays metrics & optional spelling entry.
      expect(find.byKey(const Key('session_summary_view')), findsOneWidget);
      expect(find.byKey(const Key('summary_hakimi_sprite')), findsOneWidget);
      expect(find.text('本轮新词已点亮'), findsOneWidget);
      expect(find.byKey(const Key('summary_spelling_btn')), findsOneWidget);
      expect(find.text('拼写巩固本轮单词（1 词）'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('summary_stat_completed')),
          matching: find.text('2'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('summary_stat_slashed')),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );

      // Return to Home -> today's remaining learn count refreshes live to 0.
      await tester.ensureVisible(find.byKey(const Key('summary_home_btn')));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(find.byKey(const Key('summary_home_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(
        find.descendant(
          of: find.byKey(const Key('home_learn_card')),
          matching: find.text('0'),
        ),
        findsOneWidget,
      );

      // Switch to Profile tab -> learning (1) & mastered (1) counts updated live.
      await tester.tap(find.byKey(const Key('nav_tab_2')));
      await tester.pump(const Duration(milliseconds: 200));

      final abandonProgress = await repo.getWordProgress(201);
      final desertProgress = await repo.getWordProgress(202);
      expect(abandonProgress?.status, WordLearningStatus.mastered);
      expect(desertProgress?.status, WordLearningStatus.learning);
      expect(find.text('正在学习'), findsOneWidget);
      expect(find.text('累计已掌握'), findsOneWidget);
    },
  );

  testWidgets(
    'NativeSpellingView & SpellingPracticeScreen use native keyboard input, submit-only evaluation, tolerant amber diff, and mismatch detail requeue',
    (WidgetTester tester) async {
      const envWord = WordEntry(
        id: 301,
        word: 'environment',
        wordLower: 'environment',
        phoneticUk: 'ɪnˈvaɪrənmənt',
        phoneticUs: 'ɪnˈvaɪrənmənt',
        translation: 'n. 环境；外界',
        definition: 'the surroundings or conditions in which a person lives',
        pos: 'n',
        collins: 5,
        oxford: 1,
        tags: 'gk cet4',
        bnc: 500,
        frq: 450,
        exchange: '',
        sentences: [],
        phrases: [],
        synonyms: [],
        relWords: [],
        remMethod: '',
        syllableWord: 'en·vi·ron·ment',
        distractors: [],
      );
      const hyphenWord = WordEntry(
        id: 302,
        word: 'well-known',
        wordLower: 'well-known',
        phoneticUk: 'ˌwel ˈnəʊn',
        phoneticUs: 'ˌwel ˈnoʊn',
        translation: 'adj. 著名的；众所周知的',
        definition: 'known widely or thoroughly',
        pos: 'adj',
        collins: 4,
        oxford: 1,
        tags: 'gk cet4',
        bnc: 1200,
        frq: 1100,
        exchange: '',
        sentences: [],
        phrases: [],
        synonyms: [],
        relWords: [],
        remMethod: '',
        syllableWord: '',
        distractors: [],
      );

      final repo = _FakeVocabRepository(
        initiallyCheckedIn: true,
        customDictionary: const [envWord, hyphenWord],
      );
      final spokenCalls = <(String, String)>[];

      await tester.pumpWidget(
        MaterialApp(
          theme: HakimiTheme.darkTheme,
          home: SpellingPracticeScreen(
            words: const [envWord, hyphenWord],
            repository: repo,
            random: math.Random(7),
            exactAdvanceDelay: const Duration(milliseconds: 120),
            mismatchDelay: const Duration(milliseconds: 100),
            onSpeak: (text, {String language = 'en-US'}) async {
              spokenCalls.add((text, language));
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      // Native TextField configured with autofocus + disabled autocorrect/suggestions; zero scrambled tiles.
      expect(find.byType(NativeSpellingView), findsOneWidget);
      expect(find.byKey(const Key('spelling_tile_0')), findsNothing);
      final textField = tester.widget<TextField>(
        find.byKey(const Key('spelling_native_input')),
      );
      expect(textField.autofocus, isTrue);
      expect(textField.autocorrect, isFalse);
      expect(textField.enableSuggestions, isFalse);
      expect(textField.textCapitalization, TextCapitalization.none);

      // Typing does NOT evaluate before tapping '提交'.
      await tester.enterText(
        find.byKey(const Key('spelling_native_input')),
        'enviornment',
      );
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.byKey(const Key('spelling_tolerant_banner')), findsNothing);
      expect(find.text('0/2'), findsOneWidget);

      // Tap '提交' -> 1-edit tolerantMatch highlights amber & waits for '记住了，继续'.
      await tester.tap(find.byKey(const Key('spelling_submit_btn')));
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.byKey(const Key('spelling_tolerant_banner')), findsOneWidget);
      expect(find.text('差一点点 · 正确拼写'), findsOneWidget);
      expect(
        find.byKey(const Key('spelling_tolerant_continue_btn')),
        findsOneWidget,
      );
      expect(spokenCalls.last.$1, 'environment');

      await tester.tap(find.byKey(const Key('spelling_tolerant_continue_btn')));
      await tester.pump(const Duration(milliseconds: 100));

      // Second word ('well-known') keeps fixed '-' slot and starts at 1/2.
      expect(find.text('1/2'), findsOneWidget);
      expect(find.text('-'), findsOneWidget);

      // Tap '看答案' -> red flash -> enters WordDetailContent review -> '下一词' requeues word.
      await tester.tap(find.byKey(const Key('spelling_reveal_btn')));
      await tester.pump(const Duration(milliseconds: 160));
      expect(find.byKey(const Key('spelling_detail_scroll_view')), findsOneWidget);
      expect(find.text('well-known'), findsOneWidget);

      await tester.tap(find.byKey(const Key('spelling_detail_next_btn')));
      await tester.pump(const Duration(milliseconds: 100));

      // 'well-known' reappears; test '提示首字母', then type full word and submit exactMatch.
      await tester.tap(find.byKey(const Key('spelling_hint_btn')));
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byKey(const Key('spelling_exact_banner')), findsNothing);

      await tester.enterText(
        find.byKey(const Key('spelling_native_input')),
        'wellknown',
      );
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(find.byKey(const Key('spelling_submit_btn')));
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byKey(const Key('spelling_exact_banner')), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 160));
      expect(find.byKey(const Key('spelling_completed_view')), findsOneWidget);
      expect(find.text('本轮拼写已全部通关'), findsOneWidget);
    },
  );

  testWidgets(
    'Home -> ReviewScreen executes v0.4.1 forgot rescue flow (图一/图二/图三), opens optional spelling from summary, and refreshes Home due count',
    (WidgetTester tester) async {
      final now = DateTime.now();
      final yesterday = now.subtract(const Duration(days: 1));
      final twoDaysAgo = now.subtract(const Duration(days: 2));

      const reviewWords = [
        WordEntry(
          id: 401,
          word: 'abandon',
          wordLower: 'abandon',
          phoneticUk: 'əˈbændən',
          phoneticUs: 'əˈbændən',
          translation: 'v. 放弃；抛弃',
          definition: 'give up completely',
          pos: 'v',
          collins: 4,
          oxford: 1,
          tags: 'cet4 cet6',
          bnc: 2000,
          frq: 1800,
          exchange: '',
          sentences: [
            WordSentence(
              en: 'They had to abandon the sinking ship.',
              cn: '他们不得不弃船逃生。',
            ),
          ],
          phrases: [],
          synonyms: [],
          relWords: [],
          remMethod: '',
          syllableWord: 'a·ban·don',
          distractors: [
            WordDistractor(word: 'abundant', translation: 'adj. 丰富的'),
            WordDistractor(word: 'absorb', translation: 'v. 吸收'),
            WordDistractor(word: 'abstract', translation: 'adj. 抽象的'),
          ],
        ),
        WordEntry(
          id: 402,
          word: 'desert',
          wordLower: 'desert',
          phoneticUk: 'ˈdezət',
          phoneticUs: 'ˈdezərt',
          translation: 'n. 沙漠',
          definition: 'a dry barren area of land',
          pos: 'n',
          collins: 4,
          oxford: 1,
          tags: 'gk',
          bnc: 2500,
          frq: 2300,
          exchange: '',
          sentences: [],
          phrases: [],
          synonyms: [],
          relWords: [],
          remMethod: '',
          syllableWord: 'des·ert',
          distractors: [],
        ),
      ];

      final repo = _FakeVocabRepository(
        initiallyCheckedIn: true,
        initialTotalDays: 8,
        initialStreakDays: 5,
        customDictionary: reviewWords,
        initialTodayNewCount: 0,
        initialTodayReviewCount: 0,
        useDynamicStudyStats: true,
        initialWordProgress: {
          401: WordProgress(
            wordId: 401,
            stage: 1,
            status: WordLearningStatus.learning,
            learnedDate: SpacedRepetitionScheduler.formatCalendarDate(twoDaysAgo),
            nextReviewAt: yesterday,
            updatedAt: twoDaysAgo.toUtc(),
          ),
          402: WordProgress(
            wordId: 402,
            stage: 6,
            status: WordLearningStatus.mastered,
            learnedDate: SpacedRepetitionScheduler.formatCalendarDate(twoDaysAgo),
            nextReviewAt: now.subtract(const Duration(hours: 2)),
            updatedAt: twoDaysAgo.toUtc(),
          ),
        },
      );

      await tester.pumpWidget(
        HakimiVocabApp(
          repository: repo,
          enableCeremonyVideo: false,
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));

      // Home Review card shows 2 due words.
      expect(
        find.descendant(
          of: find.byKey(const Key('home_review_card')),
          matching: find.text('2'),
        ),
        findsOneWidget,
      );

      // Enter ReviewScreen.
      await tester.tap(find.byKey(const Key('home_review_card')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byKey(const Key('review_screen')), findsOneWidget);
      expect(find.byKey(const Key('review_recall_word')), findsOneWidget);
      expect(find.byKey(const Key('review_stage1_blurred_bars')), findsOneWidget);
      expect(find.text('0/2'), findsOneWidget);
      expect(find.text('abandon'), findsOneWidget);
      expect(find.byKey(const Key('review_slash_btn')), findsOneWidget);

      // Rate '不认识' -> mandatory detail view with '已打回巩固' + routes to Rescue Branch A.
      await tester.tap(find.byKey(const Key('review_btn_forgot')));
      await tester.pump(const Duration(milliseconds: 150));

      expect(find.byKey(const Key('review_detail_scroll_view')), findsOneWidget);
      expect(find.byKey(const Key('review_schedule_hint')), findsOneWidget);
      expect(find.textContaining('已打回巩固'), findsOneWidget);

      // Tap '下一词' -> advances to 'desert' (already mastered, so '熟' slash button is hidden).
      await tester.tap(find.byKey(const Key('review_detail_next_btn')));
      await tester.pump(const Duration(milliseconds: 150));

      expect(find.text('desert'), findsOneWidget);
      expect(find.byKey(const Key('review_slash_btn')), findsNothing);

      // Rate '认识' -> persists Stage 6 -> Stage 7 (60 days) and shows WordDetailContent.
      await tester.tap(find.byKey(const Key('review_btn_know')));
      await tester.pump(const Duration(milliseconds: 150));

      expect(find.byKey(const Key('review_detail_scroll_view')), findsOneWidget);
      expect(find.textContaining('60 天后复查'), findsOneWidget);
      await tester.tap(find.byKey(const Key('review_detail_next_btn')));
      await tester.pump(const Duration(milliseconds: 150));

      // Rescue Branch A -> 支线图一 (rescueStage1) for 'abandon'.
      expect(find.text('1/2'), findsOneWidget);
      expect(find.byKey(const Key('review_recall_word')), findsOneWidget);
      expect(find.text('abandon'), findsOneWidget);
      await tester.tap(find.byKey(const Key('review_btn_know')));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byKey(const Key('review_detail_scroll_view')), findsOneWidget);
      await tester.tap(find.byKey(const Key('review_detail_next_btn')));
      await tester.pump(const Duration(milliseconds: 150));

      // Rescue Branch A -> 支线图二 (rescueStage2 · 4-choice quiz).
      expect(find.byKey(const Key('review_rescue2_word')), findsOneWidget);
      expect(find.byKey(const Key('review_reveal_answer_btn')), findsOneWidget);
      await tester.tap(find.text('放弃；抛弃'));
      await tester.pump(const Duration(milliseconds: 320));
      expect(find.byKey(const Key('review_detail_scroll_view')), findsOneWidget);
      await tester.tap(find.byKey(const Key('review_detail_next_btn')));
      await tester.pump(const Duration(milliseconds: 150));

      // Rescue Branch A -> 支线图三 (rescueStage3 · 看中想英 with blurred word mask).
      expect(find.byKey(const Key('review_rescue3_word_mask')), findsOneWidget);
      expect(find.byKey(const Key('review_rescue3_meaning')), findsOneWidget);
      expect(find.text('放弃；抛弃'), findsOneWidget);
      expect(find.byKey(const Key('review_stage3_guide')), findsOneWidget);
      await tester.tap(find.byKey(const Key('review_btn_know')));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byKey(const Key('review_detail_scroll_view')), findsOneWidget);
      await tester.tap(find.byKey(const Key('review_detail_next_btn')));
      await tester.pump(const Duration(milliseconds: 150));

      // Summary screen appears with optional spelling button -> launch SpellingPracticeScreen & return.
      expect(find.byKey(const Key('session_summary_view')), findsOneWidget);
      expect(find.text('本轮复习已巩固'), findsOneWidget);
      expect(find.byKey(const Key('summary_spelling_btn')), findsOneWidget);
      expect(find.text('拼写巩固本轮单词（2 词）'), findsOneWidget);

      await tester.tap(find.byKey(const Key('summary_spelling_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byKey(const Key('spelling_practice_screen')), findsOneWidget);

      await tester.tap(find.byKey(const Key('spelling_back_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // Return to Home -> due review count refreshed to 0.
      await tester.ensureVisible(find.byKey(const Key('summary_home_btn')));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(find.byKey(const Key('summary_home_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(
        find.descendant(
          of: find.byKey(const Key('home_review_card')),
          matching: find.text('0'),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Global haptic toggle defaults to off with zero platform vibration, and persists when enabled',
    (WidgetTester tester) async {
      AppHaptics.setEnabled(false);
      final hapticCalls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          hapticCalls.add(call);
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
        AppHaptics.setEnabled(false);
      });

      final repo = _FakeVocabRepository(
        initiallyCheckedIn: true,
        initialTotalDays: 3,
        initialStreakDays: 2,
      );
      await tester.pumpWidget(
        HakimiVocabApp(
          repository: repo,
          enableCeremonyVideo: false,
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));

      expect(UserPreferences.defaultHapticEnabled, isFalse);
      expect(AppHaptics.enabled, isFalse);
      expect(await repo.getHapticEnabled(), isFalse);

      // Navigate to Profile and interact with accent toggle while haptics are OFF.
      await tester.tap(find.byKey(const Key('nav_tab_2')));
      await tester.pump(const Duration(milliseconds: 150));

      await tester.ensureVisible(find.byKey(const Key('profile_haptic_card')));
      await tester.drag(
        find.byKey(const Key('profile_scroll_view')),
        const Offset(0, -120),
      );
      await tester.pump(const Duration(milliseconds: 150));

      expect(find.text('交互震动反馈'), findsOneWidget);
      final initialSwitch = tester.widget<Switch>(
        find.byKey(const Key('profile_haptic_switch')),
      );
      expect(initialSwitch.value, isFalse);

      await tester.tap(find.byKey(const Key('profile_accent_uk_btn')));
      await tester.pump(const Duration(milliseconds: 120));
      expect(hapticCalls, isEmpty);

      // Toggle haptics ON -> persists true and enables platform haptics.
      await tester.tap(find.byKey(const Key('profile_haptic_switch')));
      await tester.pump(const Duration(milliseconds: 150));
      expect(await repo.getHapticEnabled(), isTrue);
      expect(AppHaptics.enabled, isTrue);
      expect(hapticCalls, isNotEmpty);

      final countAfterEnable = hapticCalls.length;
      await tester.tap(find.byKey(const Key('profile_accent_us_btn')));
      await tester.pump(const Duration(milliseconds: 120));
      expect(hapticCalls.length, greaterThan(countAfterEnable));

      // Toggle haptics OFF -> persists false and suppresses further vibration.
      final countBeforeDisable = hapticCalls.length;
      await tester.tap(find.byKey(const Key('profile_haptic_switch')));
      await tester.pump(const Duration(milliseconds: 150));
      expect(await repo.getHapticEnabled(), isFalse);
      expect(AppHaptics.enabled, isFalse);
      expect(hapticCalls.length, countBeforeDisable);
    },
  );

  testWidgets(
    'Clear user data dialog resets Home/Profile stats to zero while preserving user preferences',
    (WidgetTester tester) async {
      final repo = _FakeVocabRepository(
        initiallyCheckedIn: true,
        initialTotalDays: 9,
        initialStreakDays: 4,
        initialDailyNewGoal: 45,
        initialHapticEnabled: true,
        useDynamicStudyStats: true,
        initialActivePlan: UserPlan(
          id: 1,
          content: '冲刺四六级核心词',
          isCompleted: false,
          createdAt: DateTime.utc(2026, 12, 15),
        ),
        initialCompletedPlans: [
          UserPlan(
            id: 2,
            content: '完成 100 词复习',
            isCompleted: true,
            createdAt: DateTime.utc(2026, 12, 14),
            completedAt: DateTime.utc(2026, 12, 15),
          ),
        ],
        initialWordProgress: {
          101: WordProgress(
            wordId: 101,
            stage: 2,
            status: WordLearningStatus.learning,
            isStarred: true,
            updatedAt: DateTime.utc(2026, 12, 16),
          ),
          102: WordProgress(
            wordId: 102,
            stage: 6,
            status: WordLearningStatus.mastered,
            updatedAt: DateTime.utc(2026, 12, 16),
          ),
        },
      );
      await repo.updateNickname('星穹测试员');
      await repo.updatePronunciationAccent(PronunciationAccent.uk);
      await repo.updateBookSortMode(BookSortMode.wordCountDesc);
      await repo.updateDailyReviewCap(160);

      addTearDown(() => AppHaptics.setEnabled(false));

      await tester.pumpWidget(
        HakimiVocabApp(
          repository: repo,
          enableCeremonyVideo: false,
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.text('已签 9'), findsOneWidget);
      expect(find.text('连签 4'), findsOneWidget);

      await tester.tap(find.byKey(const Key('nav_tab_2')));
      await tester.pump(const Duration(milliseconds: 150));

      await tester.scrollUntilVisible(
        find.byKey(const Key('profile_clear_user_data_btn')),
        240,
        scrollable: find.descendant(
          of: find.byKey(const Key('profile_scroll_view')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.drag(
        find.byKey(const Key('profile_scroll_view')),
        const Offset(0, -160),
      );
      await tester.pump(const Duration(milliseconds: 120));

      // Cancel keeps user data intact.
      await tester.tap(find.byKey(const Key('profile_clear_user_data_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.byKey(const Key('clear_user_data_dialog')), findsOneWidget);

      await tester.tap(find.byKey(const Key('clear_user_data_cancel_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      expect(repo.clearUserDataCalls, 0);

      // Confirm clears all user study data and refreshes Home & Profile.
      await tester.tap(find.byKey(const Key('profile_clear_user_data_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      await tester.tap(find.byKey(const Key('clear_user_data_confirm_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));

      expect(repo.clearUserDataCalls, 1);
      expect(find.text('已清除所有用户学习数据'), findsOneWidget);
      expect(await repo.getActivePlan(), isNull);
      expect(await repo.getCompletedPlans(), isEmpty);
      expect(await repo.getWordProgress(101), isNull);
      expect(await repo.getWordProgress(102), isNull);

      // Basic preferences remain intact.
      final prefs = await repo.getUserPreferences();
      expect(prefs.nickname, '星穹测试员');
      expect(prefs.pronunciationAccent, PronunciationAccent.uk);
      expect(prefs.hapticEnabled, isTrue);
      expect(prefs.bookSortMode, BookSortMode.wordCountDesc);
      expect(prefs.dailyNewGoal, 45);
      expect(prefs.dailyReviewCap, 160);

      // Home stats refreshed to 0.
      await tester.tap(find.byKey(const Key('nav_tab_0')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('已签 0'), findsOneWidget);
      expect(find.text('连签 0'), findsOneWidget);
    },
  );

  testWidgets(
    'After clearing user data, tapping top-left star commits today check-in, refreshes Home & Profile, and subsequent taps replay without duplicates',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'vocab_db_schema_version': 3,
        'hakimi_user_nickname': '星穹测试员',
        'hakimi_daily_new_goal': 35,
        'hakimi_last_unboxing_date': '2026-12-17',
        'last_checked_in_date': '2026-12-17',
        'unboxing_ceremony_played_date': '2026-12-17',
        'lastCheckInDate': '2026-12-17',
      });
      final prefs = await SharedPreferences.getInstance();
      await DatabaseHelper.clearUserCachePreferences(prefs);
      expect(prefs.getString('hakimi_last_unboxing_date'), isNull);
      expect(prefs.getString('last_checked_in_date'), isNull);
      expect(prefs.getString('unboxing_ceremony_played_date'), isNull);
      expect(prefs.getString('lastCheckInDate'), isNull);
      expect(prefs.getInt('vocab_db_schema_version'), 3);
      expect(prefs.getString('hakimi_user_nickname'), '星穹测试员');
      expect(prefs.getInt('hakimi_daily_new_goal'), 35);

      final repo = _FakeVocabRepository(
        initiallyCheckedIn: true,
        initialTotalDays: 6,
        initialStreakDays: 3,
      );

      await tester.pumpWidget(
        HakimiVocabApp(
          repository: repo,
          enableCeremonyVideo: false,
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.text('已签 6'), findsOneWidget);
      expect(find.text('连签 3'), findsOneWidget);

      // Go to Profile, verify temporary review seed button is gone, and clear user data.
      await tester.tap(find.byKey(const Key('nav_tab_2')));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byKey(const Key('profile_temp_seed_review_btn')), findsNothing);

      await tester.scrollUntilVisible(
        find.byKey(const Key('profile_clear_user_data_btn')),
        240,
        scrollable: find.descendant(
          of: find.byKey(const Key('profile_scroll_view')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.drag(
        find.byKey(const Key('profile_scroll_view')),
        const Offset(0, -160),
      );
      await tester.pump(const Duration(milliseconds: 120));

      await tester.tap(find.byKey(const Key('profile_clear_user_data_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      await tester.tap(find.byKey(const Key('clear_user_data_confirm_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));

      expect(repo.clearUserDataCalls, 1);

      // Return to Home: stats are cleared to 0 and today is unchecked.
      await tester.tap(find.byKey(const Key('nav_tab_0')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('已签 0'), findsOneWidget);
      expect(find.text('连签 0'), findsOneWidget);

      // Tap top-left Gemini star -> runs ceremony and commits today's check-in.
      await tester.tap(find.byKey(const Key('home_gemini_replay_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byKey(const Key('unboxing_ceremony_overlay')), findsOneWidget);

      await tester.tap(find.byKey(const Key('unboxing_box_tap_target')));
      await tester.pump(const Duration(milliseconds: 3800));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump(const Duration(milliseconds: 150));

      expect(repo.checkInCalls, 1);
      expect(find.byKey(const Key('unboxing_ceremony_overlay')), findsNothing);
      expect(find.text('已签 1'), findsOneWidget);
      expect(find.text('连签 1'), findsOneWidget);

      // Profile stats are also synchronized to 1 streak day & 1 total check-in day.
      await tester.tap(find.byKey(const Key('nav_tab_2')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.scrollUntilVisible(
        find.text('1 天'),
        -240,
        scrollable: find.descendant(
          of: find.byKey(const Key('profile_scroll_view')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pump(const Duration(milliseconds: 150));

      final profileData = await repo.loadProfileOverview();
      expect(profileData.userStats.checkedInStreak, 1);
      expect(profileData.userStats.totalCheckedInDays, 1);
      expect(find.text('1 天'), findsOneWidget);

      // Return to Home and tap top-left star again -> pure replay without duplicate check-in.
      await tester.tap(find.byKey(const Key('nav_tab_0')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      await tester.tap(find.byKey(const Key('home_gemini_replay_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byKey(const Key('unboxing_ceremony_overlay')), findsOneWidget);

      await tester.tap(find.byKey(const Key('unboxing_box_tap_target')));
      await tester.pump(const Duration(milliseconds: 3800));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump(const Duration(milliseconds: 150));

      expect(repo.checkInCalls, 1);
      expect(find.byKey(const Key('unboxing_ceremony_overlay')), findsNothing);
      expect(find.text('已签 1'), findsOneWidget);
      expect(find.text('连签 1'), findsOneWidget);
    },
  );

  test(
    'AppThemePacks preserves default gemini_starry zero-regression tokens, asset slots, and SharedPreferences persistence',
    () async {
      const defaultPack = AppThemePacks.geminiStarry;
      const amberPack = AppThemePacks.obsidianAmber;

      expect(AppThemePacks.defaultId, 'gemini_starry');
      expect(UserPreferences.defaultThemePackId, 'gemini_starry');
      expect(const UserPreferences().themePackId, 'gemini_starry');
      expect(AppThemePacks.builtIn.map((p) => p.id), [
        'gemini_starry',
        'obsidian_amber',
      ]);
      expect(AppThemePacks.byId('unknown_skin').id, 'gemini_starry');
      expect(AppThemePacks.byId(null).id, 'gemini_starry');
      expect(AppThemePacks.byId('obsidian_amber').id, 'obsidian_amber');

      // Default theme zero-regression color & artwork assertions.
      expect(defaultPack.bgVoid, HakimiColors.bgVoid);
      expect(defaultPack.bgDeep, HakimiColors.bgDeep);
      expect(defaultPack.bgIndigo, HakimiColors.bgIndigo);
      expect(defaultPack.surfaceCard, HakimiColors.surfaceCard);
      expect(defaultPack.surfaceElevated, HakimiColors.surfaceElevated);
      expect(defaultPack.accentPrimary, HakimiColors.primaryPurple);
      expect(defaultPack.accentDeep, HakimiColors.deepPurple);
      expect(defaultPack.accentSoft, HakimiColors.softLavender);
      expect(defaultPack.accentSecondary, HakimiColors.starCyan);
      expect(defaultPack.accentTertiary, HakimiColors.starGold);
      expect(defaultPack.textPrimary, HakimiColors.textPrimary);
      expect(defaultPack.textSecondary, HakimiColors.textSecondary);
      expect(defaultPack.textMuted, HakimiColors.textMuted);
      expect(defaultPack.borderSubtle, HakimiColors.borderSubtle);
      expect(defaultPack.borderHighlight, HakimiColors.borderHighlight);
      expect(defaultPack.homeArtworkTint, isNull);
      expect(defaultPack.homeBgOpenPath, 'assets/images/home_bg_open.webp');
      expect(defaultPack.homeBgBlinkPath, 'assets/images/home_bg_blink.webp');

      // Reserved cat-tree & audio asset slots on both built-in packs.
      for (final pack in [defaultPack, amberPack]) {
        expect(pack.sleepingCatPath, 'assets/images/cat_tree_sleep.png');
        expect(pack.hissingCatPath, 'assets/images/cat_tree_hiss.png');
        expect(pack.hissAudioPath, 'assets/audio/hiss.mp3');
        expect(pack.homeTapAudioPath, 'assets/audio/meow.mp3');
        expect(pack.previewColors.length, greaterThanOrEqualTo(3));
        expect(pack.homeTapQuotes, isNotEmpty);
        expect(pack.planPraiseTemplates, isNotEmpty);
      }

      // DatabaseHelper persists themePackId and preserves it when clearing caches.
      SharedPreferences.setMockInitialValues(<String, Object>{
        'hakimi_last_unboxing_date': '2026-12-18',
      });
      final db = DatabaseHelper.instance;
      expect(await db.getThemePackId(), 'gemini_starry');

      await db.setThemePackId('obsidian_amber');
      expect(await db.getThemePackId(), 'obsidian_amber');
      final loadedPrefs = await db.getUserPreferences();
      expect(loadedPrefs.themePackId, 'obsidian_amber');

      final rawPrefs = await SharedPreferences.getInstance();
      await DatabaseHelper.clearUserCachePreferences(rawPrefs);
      expect(await db.getThemePackId(), 'obsidian_amber');
    },
  );

  testWidgets(
    'Profile theme switcher hot-swaps full-app theme in real time, persists across restarts, and keeps default zero regression',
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
      await tester.pump(const Duration(milliseconds: 150));

      // Verify default gemini_starry zero-regression on initial Home screen.
      final initialApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(
        initialApp.theme?.scaffoldBackgroundColor,
        HakimiColors.bgVoid,
      );
      expect(
        initialApp.theme?.colorScheme.primary,
        HakimiColors.primaryPurple,
      );
      final initialBackdrop = tester.widget<ColoredBox>(
        find.byKey(const Key('home_root_backdrop')),
      );
      expect(initialBackdrop.color, AppThemePacks.geminiStarry.homeBackdropBase);
      final initialHomeImage = tester.widget<Image>(
        find.byKey(const Key('home_bg_open_image')),
      );
      expect(
        (initialHomeImage.image as AssetImage).assetName,
        'assets/images/home_bg_open.webp',
      );

      // Navigate to Profile tab and open the theme skin picker sheet.
      await tester.tap(find.byKey(const Key('nav_tab_2')));
      await tester.pump(const Duration(milliseconds: 160));

      await tester.scrollUntilVisible(
        find.byKey(const Key('profile_theme_pack_card')),
        200,
        scrollable: find.descendant(
          of: find.byKey(const Key('profile_scroll_view')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        tester
            .widget<Text>(find.byKey(const Key('profile_current_theme_name')))
            .data,
        '星穹 Gemini',
      );

      await tester.tap(find.byKey(const Key('profile_theme_pack_card')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 240));

      expect(find.byKey(const Key('theme_pack_picker_sheet')), findsOneWidget);
      expect(
        find.byKey(const Key('theme_pack_selected_gemini_starry')),
        findsOneWidget,
      );

      // Tap obsidian_amber -> instant live hot-swap across the whole app.
      await tester.tap(
        find.byKey(const Key('theme_pack_option_obsidian_amber')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));

      expect(await repo.getThemePackId(), 'obsidian_amber');
      expect(
        find.byKey(const Key('theme_pack_selected_obsidian_amber')),
        findsOneWidget,
      );
      final swappedApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(
        swappedApp.theme?.scaffoldBackgroundColor,
        AppThemePacks.obsidianAmber.bgVoid,
      );
      expect(
        swappedApp.theme?.colorScheme.primary,
        AppThemePacks.obsidianAmber.accentPrimary,
      );

      // Close sheet and verify Profile label & Home backdrop updated live.
      await tester.tap(find.byKey(const Key('theme_pack_picker_close_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 240));

      expect(
        tester
            .widget<Text>(find.byKey(const Key('profile_current_theme_name')))
            .data,
        '暖夜琥珀',
      );

      await tester.tap(find.byKey(const Key('nav_tab_0')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 180));

      final amberBackdrop = tester.widget<ColoredBox>(
        find.byKey(const Key('home_root_backdrop')),
      );
      expect(amberBackdrop.color, AppThemePacks.obsidianAmber.homeBackdropBase);

      // JSON backup export/import preserves themePackId.
      final exportedJson = await repo.exportUserDataBackupJson();
      final parsedBackup = UserDataBackup.parseAndValidate(exportedJson);
      expect(parsedBackup.preferences.themePackId, 'obsidian_amber');

      // Re-mount a fresh app instance to confirm persisted theme restoration.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pumpWidget(
        HakimiVocabApp(
          repository: repo,
          enableCeremonyVideo: false,
        ),
      );
      await tester.pump(const Duration(milliseconds: 180));

      final restoredApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(
        restoredApp.theme?.scaffoldBackgroundColor,
        AppThemePacks.obsidianAmber.bgVoid,
      );
      expect(
        restoredApp.theme?.colorScheme.primary,
        AppThemePacks.obsidianAmber.accentPrimary,
      );

      // Switch back to default gemini_starry and verify zero-regression restore.
      await tester.tap(find.byKey(const Key('nav_tab_2')));
      await tester.pump(const Duration(milliseconds: 160));
      await tester.scrollUntilVisible(
        find.byKey(const Key('profile_theme_pack_card')),
        200,
        scrollable: find.descendant(
          of: find.byKey(const Key('profile_scroll_view')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.tap(find.byKey(const Key('profile_theme_pack_card')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 240));
      await tester.tap(
        find.byKey(const Key('theme_pack_option_gemini_starry')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(await repo.getThemePackId(), 'gemini_starry');
      final resetApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(resetApp.theme?.scaffoldBackgroundColor, HakimiColors.bgVoid);
      expect(resetApp.theme?.colorScheme.primary, HakimiColors.primaryPurple);
    },
  );
}
