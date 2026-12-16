import '../models/user_data_models.dart';
import '../models/vocab_models.dart';
import 'database_helper.dart';

/// Snapshot of data rendered on the minimalist home dashboard.
class HomeDashboardData {
  const HomeDashboardData({
    required this.currentBook,
    required this.bookProgress,
    required this.dueReviewCount,
    required this.dailyNewGoal,
    required this.todayLog,
    required this.checkedInStreak,
    required this.totalCheckedInDays,
    this.activePlan,
  });

  final VocabBook currentBook;
  final BookProgressStats bookProgress;
  final int dueReviewCount;
  final int dailyNewGoal;
  final DailyLog todayLog;
  final int checkedInStreak;
  final int totalCheckedInDays;
  final UserPlan? activePlan;

  bool get isCheckedInToday => todayLog.checkedIn;

  int get remainingNewTarget {
    final remaining = dailyNewGoal - todayLog.newCount;
    if (remaining <= 0) return 0;
    if (bookProgress.totalWords > 0 &&
        bookProgress.unlearnedCount < remaining) {
      return bookProgress.unlearnedCount;
    }
    return remaining;
  }

  HomeDashboardData copyWith({
    VocabBook? currentBook,
    BookProgressStats? bookProgress,
    int? dueReviewCount,
    int? dailyNewGoal,
    DailyLog? todayLog,
    int? checkedInStreak,
    int? totalCheckedInDays,
    UserPlan? activePlan,
    bool clearActivePlan = false,
  }) {
    return HomeDashboardData(
      currentBook: currentBook ?? this.currentBook,
      bookProgress: bookProgress ?? this.bookProgress,
      dueReviewCount: dueReviewCount ?? this.dueReviewCount,
      dailyNewGoal: dailyNewGoal ?? this.dailyNewGoal,
      todayLog: todayLog ?? this.todayLog,
      checkedInStreak: checkedInStreak ?? this.checkedInStreak,
      totalCheckedInDays: totalCheckedInDays ?? this.totalCheckedInDays,
      activePlan: clearActivePlan ? null : (activePlan ?? this.activePlan),
    );
  }
}

/// Snapshot of data rendered on the profile screen.
class ProfileOverviewData {
  const ProfileOverviewData({
    required this.userStats,
    required this.metadata,
    required this.currentBook,
    required this.dailyNewGoal,
    this.completedPlanCount = 0,
  });

  final UserStudyStats userStats;
  final VocabMetadata metadata;
  final VocabBook? currentBook;
  final int dailyNewGoal;
  final int completedPlanCount;
}

/// Abstract repository decoupling UI screens from concrete SQLite storage,
/// enabling both real offline dual-database operation and deterministic widget tests.
abstract class VocabRepository {
  Future<HomeDashboardData> loadHomeDashboard();

  Future<CheckInResult> performDailyCheckIn();

  Future<List<VocabBook>> getAllBooks({String? category});

  Future<String> getSelectedBookId();

  Future<void> selectBook(String bookId);

  Future<void> updateDailyNewGoal(int goal);

  Future<List<WordEntry>> searchDictionary(String query, {int limit = 30});

  Future<Set<int>> getNotebookWordIds(List<int> wordIds);

  Future<bool> toggleNotebookWord(WordEntry entry);

  Future<ProfileOverviewData> loadProfileOverview();

  Future<UserPlan?> getActivePlan();

  Future<UserPlan?> saveActivePlan(String content);

  Future<UserPlan?> completePlan(int planId);

  Future<UserPlan?> undoCompletePlan(int planId);

  Future<List<UserPlan>> getCompletedPlans();

  Future<void> deleteCompletedPlan(int planId);
}

/// Production repository backed by [DatabaseHelper] (`vocab.db` + `user_data.db`).
class SqliteVocabRepository implements VocabRepository {
  SqliteVocabRepository({DatabaseHelper? db})
      : _db = db ?? DatabaseHelper.instance;

  final DatabaseHelper _db;

  Future<VocabBook> _resolveActiveBook() async {
    final selectedId = await _db.getSelectedBookId();
    final selected = await _db.getBookById(selectedId);
    if (selected != null) return selected;

    final fallback = await _db.getBookById(DatabaseHelper.defaultBookId);
    if (fallback != null) return fallback;

    final all = await _db.getAllBooks();
    if (all.isNotEmpty) return all.first;

    return const VocabBook(
      id: DatabaseHelper.defaultBookId,
      name: '大学英语四六级核心词汇',
      category: 'college',
      description: '四六级核心高频词库',
      wordCount: 0,
      sortOrder: 35,
    );
  }

  @override
  Future<HomeDashboardData> loadHomeDashboard() async {
    final book = await _resolveActiveBook();
    final today = DateTime.now();
    final todayStr = DatabaseHelper.formatDateStr(today);

    final results = await Future.wait<Object?>([
      _db.getBookProgressStats(book.id),
      _db.getDueReviewCountForBook(book.id, now: today),
      _db.getDailyNewGoal(),
      _db.getDailyLog(todayStr),
      _db.getCheckedInStreak(today: today),
      _db.getTotalCheckedInDays(),
      _db.getActivePlan(),
    ]);

    final progress = results[0] as BookProgressStats;
    final dueCount = results[1] as int;
    final dailyGoal = results[2] as int;
    final todayLog = (results[3] as DailyLog?) ?? DailyLog(dateStr: todayStr);
    final streak = results[4] as int;
    final totalCheckedInDays = results[5] as int;
    final activePlan = results[6] as UserPlan?;

    return HomeDashboardData(
      currentBook: book,
      bookProgress: progress,
      dueReviewCount: dueCount,
      dailyNewGoal: dailyGoal,
      todayLog: todayLog,
      checkedInStreak: streak,
      totalCheckedInDays: totalCheckedInDays,
      activePlan: activePlan,
    );
  }

  @override
  Future<CheckInResult> performDailyCheckIn() {
    return _db.checkInToday();
  }

  @override
  Future<List<VocabBook>> getAllBooks({String? category}) {
    return _db.getAllBooks(category: category);
  }

  @override
  Future<String> getSelectedBookId() {
    return _db.getSelectedBookId();
  }

  @override
  Future<void> selectBook(String bookId) {
    return _db.setSelectedBookId(bookId);
  }

  @override
  Future<void> updateDailyNewGoal(int goal) {
    return _db.setDailyNewGoal(goal);
  }

  @override
  Future<List<WordEntry>> searchDictionary(String query, {int limit = 30}) {
    return _db.searchWords(query, limit: limit);
  }

  @override
  Future<Set<int>> getNotebookWordIds(List<int> wordIds) {
    return _db.getStarredWordIdsIn(wordIds);
  }

  @override
  Future<bool> toggleNotebookWord(WordEntry entry) {
    return _db.toggleDictionaryNotebookWord(entry);
  }

  @override
  Future<ProfileOverviewData> loadProfileOverview() async {
    final results = await Future.wait<Object?>([
      _db.getUserStudyStats(),
      _db.getMetadata(),
      _resolveActiveBook(),
      _db.getDailyNewGoal(),
      _db.getCompletedPlanCount(),
    ]);

    return ProfileOverviewData(
      userStats: results[0] as UserStudyStats,
      metadata: results[1] as VocabMetadata,
      currentBook: results[2] as VocabBook,
      dailyNewGoal: results[3] as int,
      completedPlanCount: results[4] as int,
    );
  }

  @override
  Future<UserPlan?> getActivePlan() {
    return _db.getActivePlan();
  }

  @override
  Future<UserPlan?> saveActivePlan(String content) {
    return _db.saveActivePlan(content);
  }

  @override
  Future<UserPlan?> completePlan(int planId) {
    return _db.completePlan(planId);
  }

  @override
  Future<UserPlan?> undoCompletePlan(int planId) {
    return _db.undoCompletePlan(planId);
  }

  @override
  Future<List<UserPlan>> getCompletedPlans() {
    return _db.getCompletedPlans();
  }

  @override
  Future<void> deleteCompletedPlan(int planId) async {
    await _db.deleteCompletedPlan(planId);
  }
}
