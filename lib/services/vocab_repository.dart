import 'dart:math' as math;

import '../models/user_data_models.dart';
import '../models/vocab_models.dart';
import 'database_helper.dart';
import 'study_engine.dart';
import 'study_stats_service.dart';
import 'user_data_backup.dart';

/// Three-tier dynamic rhythm intensity for the home heartbeat waveform,
/// derived from recent 7-day study volume and current check-in streak.
enum LearningActivityLevel {
  /// Low recent activity: calm, slow, low-amplitude breathing wave.
  calm('平稳'),

  /// Steady check-ins or regular study: rhythmic heartbeat pulse + gentle sine.
  active('律动'),

  /// High-frequency study or long streak: energetic dual-track pulse + bright stardust.
  energetic('高能');

  const LearningActivityLevel(this.label);

  final String label;

  /// Cycles through `平稳 -> 律动 -> 高能 -> 平稳` for preview verification.
  LearningActivityLevel get next => switch (this) {
        LearningActivityLevel.calm => LearningActivityLevel.active,
        LearningActivityLevel.active => LearningActivityLevel.energetic,
        LearningActivityLevel.energetic => LearningActivityLevel.calm,
      };
}

/// Maps recent 7-day learning/review metrics and current check-in streak to
/// one of the 3 waveform rhythm levels.
LearningActivityLevel computeLearningActivityLevel({
  required int recent7DaysWordCount,
  required int todayWordCount,
  required int recent7DaysActiveDays,
  required int checkedInStreak,
}) {
  final effective7dWords = math.max(recent7DaysWordCount, todayWordCount);
  if (effective7dWords >= 120 ||
      todayWordCount >= 40 ||
      checkedInStreak >= 7 ||
      (effective7dWords >= 60 && checkedInStreak >= 5)) {
    return LearningActivityLevel.energetic;
  }
  if (effective7dWords >= 20 ||
      todayWordCount >= 10 ||
      checkedInStreak >= 2 ||
      recent7DaysActiveDays >= 3) {
    return LearningActivityLevel.active;
  }
  return LearningActivityLevel.calm;
}

/// Snapshot of data rendered on the minimalist home dashboard.
class HomeDashboardData {
  const HomeDashboardData({
    required this.currentBook,
    required this.bookProgress,
    required this.dueReviewCount,
    required this.dailyNewGoal,
    this.dailyReviewCap = UserPreferences.defaultDailyReviewCap,
    this.nickname = UserPreferences.defaultNickname,
    required this.todayLog,
    required this.checkedInStreak,
    required this.totalCheckedInDays,
    this.activePlan,
    this.recent7DaysWordCount = 0,
    this.recent7DaysActiveDays = 0,
    LearningActivityLevel? activityLevel,
  }) : _explicitActivityLevel = activityLevel;

  final VocabBook currentBook;
  final BookProgressStats bookProgress;
  final int dueReviewCount;
  final int dailyNewGoal;
  final int dailyReviewCap;
  final String nickname;
  final DailyLog todayLog;
  final int checkedInStreak;
  final int totalCheckedInDays;
  final UserPlan? activePlan;
  final int recent7DaysWordCount;
  final int recent7DaysActiveDays;
  final LearningActivityLevel? _explicitActivityLevel;

  bool get isCheckedInToday => todayLog.checkedIn;

  LearningActivityLevel get activityLevel =>
      _explicitActivityLevel ??
      computeLearningActivityLevel(
        recent7DaysWordCount: recent7DaysWordCount,
        todayWordCount: todayLog.newCount + todayLog.reviewCount,
        recent7DaysActiveDays: recent7DaysActiveDays,
        checkedInStreak: checkedInStreak,
      );

  int get remainingNewTarget {
    final remaining = dailyNewGoal - todayLog.newCount;
    if (remaining <= 0) return 0;
    if (bookProgress.totalWords > 0 &&
        bookProgress.unlearnedCount < remaining) {
      return bookProgress.unlearnedCount;
    }
    return remaining;
  }

  int get remainingReviewQuota {
    final remaining = dailyReviewCap - todayLog.reviewCount;
    return remaining <= 0 ? 0 : remaining;
  }

  int get effectiveDueReviewCount =>
      math.min(dueReviewCount, remainingReviewQuota);

  HomeDashboardData copyWith({
    VocabBook? currentBook,
    BookProgressStats? bookProgress,
    int? dueReviewCount,
    int? dailyNewGoal,
    int? dailyReviewCap,
    String? nickname,
    DailyLog? todayLog,
    int? checkedInStreak,
    int? totalCheckedInDays,
    UserPlan? activePlan,
    bool clearActivePlan = false,
    int? recent7DaysWordCount,
    int? recent7DaysActiveDays,
    LearningActivityLevel? activityLevel,
  }) {
    return HomeDashboardData(
      currentBook: currentBook ?? this.currentBook,
      bookProgress: bookProgress ?? this.bookProgress,
      dueReviewCount: dueReviewCount ?? this.dueReviewCount,
      dailyNewGoal: dailyNewGoal ?? this.dailyNewGoal,
      dailyReviewCap: dailyReviewCap ?? this.dailyReviewCap,
      nickname: nickname ?? this.nickname,
      todayLog: todayLog ?? this.todayLog,
      checkedInStreak: checkedInStreak ?? this.checkedInStreak,
      totalCheckedInDays: totalCheckedInDays ?? this.totalCheckedInDays,
      activePlan: clearActivePlan ? null : (activePlan ?? this.activePlan),
      recent7DaysWordCount: recent7DaysWordCount ?? this.recent7DaysWordCount,
      recent7DaysActiveDays:
          recent7DaysActiveDays ?? this.recent7DaysActiveDays,
      activityLevel: activityLevel ?? _explicitActivityLevel,
    );
  }
}

/// Snapshot of data rendered on the profile screen.
class ProfileOverviewData {
  const ProfileOverviewData({
    required this.userStats,
    required this.metadata,
    required this.currentBook,
    this.currentBookProgress,
    this.nickname = UserPreferences.defaultNickname,
    required this.dailyNewGoal,
    this.dailyReviewCap = UserPreferences.defaultDailyReviewCap,
    this.completedPlanCount = 0,
    this.pronunciationAccent = UserPreferences.defaultPronunciationAccent,
    this.hapticEnabled = UserPreferences.defaultHapticEnabled,
    this.themePackId = UserPreferences.defaultThemePackId,
    this.showCatTree = UserPreferences.defaultShowCatTree,
    this.todayLearnCount = 0,
    this.todayReviewCount = 0,
    this.totalLearnedWords,
    this.todayDurationSeconds = 0,
    this.totalDurationSeconds = 0,
    this.starredWordCount,
    this.stubbornWordCount = 0,
    this.currentWeekCheckedInDates = const <String>{},
  });

  final UserStudyStats userStats;
  final VocabMetadata metadata;
  final VocabBook? currentBook;
  final BookProgressStats? currentBookProgress;
  final String nickname;
  final int dailyNewGoal;
  final int dailyReviewCap;
  final int completedPlanCount;
  final PronunciationAccent pronunciationAccent;
  final bool hapticEnabled;
  final String themePackId;
  final bool showCatTree;
  final int todayLearnCount;
  final int todayReviewCount;
  final int? totalLearnedWords;
  final int todayDurationSeconds;
  final int totalDurationSeconds;
  final int? starredWordCount;
  final int stubbornWordCount;
  final Set<String> currentWeekCheckedInDates;

  int get todayTotalWords => todayLearnCount + todayReviewCount;

  /// Cumulative learned words with graceful fallback to [userStats] when
  /// created from legacy test fixtures.
  int get effectiveTotalLearnedWords =>
      totalLearnedWords ??
      (userStats.learningCount + userStats.totalCompletedCount);

  int get effectiveStarredWordCount =>
      starredWordCount ?? userStats.notebookCount;

  int get todayDurationMinutes =>
      StudyStatsAggregator.secondsToMinutes(todayDurationSeconds);

  int get totalDurationMinutes =>
      StudyStatsAggregator.secondsToMinutes(totalDurationSeconds);

  /// Remaining unlearned words in the active wordbook.
  int get remainingUnlearnedInCurrentBook {
    if (currentBookProgress != null) {
      return currentBookProgress!.unlearnedCount;
    }
    return currentBook?.wordCount ?? 0;
  }

  /// Learned words in the active wordbook (`learning + mastered + slashed`).
  int get learnedInCurrentBook {
    if (currentBookProgress != null) {
      return currentBookProgress!.learnedCount;
    }
    return 0;
  }

  /// Total words in the active wordbook.
  int get totalWordsInCurrentBook {
    if (currentBookProgress != null) {
      return currentBookProgress!.totalWords;
    }
    return currentBook?.wordCount ?? 0;
  }

  /// Estimated remaining days to finish the active wordbook.
  int get estimatedRemainingDays {
    final remaining = remainingUnlearnedInCurrentBook;
    if (remaining <= 0) return 0;
    final safeDaily = dailyNewGoal <= 0 ? 1 : dailyNewGoal;
    return (remaining / safeDaily).ceil();
  }
}

/// Vocabulary entry paired with its accumulated mistake count for the
/// stubborn-words list & focused drill module.
class StubbornWordItem {
  const StubbornWordItem({
    required this.word,
    required this.wrongCount,
    this.isStarred = false,
  });

  final WordEntry word;
  final int wrongCount;
  final bool isStarred;
}

/// Optional analytics, duration-tracking, check-in calendar, and focused-drill
/// repository capability implemented by [SqliteVocabRepository].
///
/// Kept as a separate interface from [VocabRepository] so existing test fakes
/// implementing [VocabRepository] stay 100% source-compatible.
abstract class StudyAnalyticsRepository {
  Future<void> addStudyDurationSeconds(int seconds, {DateTime? now});

  Future<void> recordWordWrongAttempt(int wordId, {DateTime? now});

  Future<List<DailyStudyLog>> getDailyStudyLogsRange(
    String startDate,
    String endDate,
  );

  Future<StudyStatsSummary> getStudyStatsSummary({DateTime? now});

  Future<Set<String>> getCheckedInDatesInRange(
    String startDate,
    String endDate,
  );

  Future<List<WordEntry>> getStarredWordEntries();

  Future<List<StubbornWordItem>> getStubbornWordEntries({
    int minWrongCount = 1,
  });

  Future<int> getStubbornWordCount({int minWrongCount = 1});

  Future<List<WordEntry>> getRandomFallbackWords({int limit = 30});
}

/// Safe accessor for v0.6.0 analytics capabilities on any [VocabRepository].
extension VocabRepositoryAnalyticsExtension on VocabRepository {
  StudyAnalyticsRepository? get analytics =>
      this is StudyAnalyticsRepository ? this as StudyAnalyticsRepository : null;
}

/// Abstract repository decoupling UI screens from concrete SQLite storage,
/// enabling both real offline dual-database operation and deterministic widget tests.
abstract class VocabRepository {
  Future<HomeDashboardData> loadHomeDashboard();

  Future<CheckInResult> performDailyCheckIn();

  Future<List<VocabBook>> getAllBooks({String? category});

  Future<Map<String, BookProgressStats>> getAllBookProgressStats();

  Future<String> getSelectedBookId();

  Future<void> selectBook(String bookId);

  Future<UserPreferences> getUserPreferences();

  Future<void> updateNickname(String nickname);

  Future<void> updateDailyNewGoal(int goal);

  Future<void> updateDailyReviewCap(int cap);

  Future<void> updateStudyPlanGoals({
    required int dailyNewGoal,
    required int dailyReviewCap,
  });

  Future<BookSortMode> getBookSortMode();

  Future<void> updateBookSortMode(BookSortMode mode);

  Future<PronunciationAccent> getPronunciationAccent();

  Future<void> updatePronunciationAccent(PronunciationAccent accent);

  Future<bool> getHapticEnabled();

  Future<void> updateHapticEnabled(bool enabled);

  Future<String> getThemePackId();

  Future<void> updateThemePackId(String themePackId);

  Future<bool> getShowCatTree();

  Future<void> updateShowCatTree(bool show);

  Future<void> clearAllUserData();

  Future<String> exportUserDataBackupJson();

  Future<UserDataBackupSummary> importUserDataBackupJson(String jsonContent);

  Future<List<WordEntry>> searchDictionary(String query, {int limit = 30});

  Future<WordEntry?> getWordById(int wordId);

  Future<WordEntry?> getWordByText(String word);

  Future<WordProgress?> getWordProgress(int wordId);

  Future<Set<int>> getNotebookWordIds(List<int> wordIds);

  Future<bool> toggleNotebookWord(WordEntry entry);

  Future<bool> toggleStar(WordEntry entry);

  Future<ProfileOverviewData> loadProfileOverview();

  Future<UserPlan?> getActivePlan();

  Future<UserPlan?> saveActivePlan(String content);

  Future<UserPlan?> completePlan(int planId);

  Future<UserPlan?> undoCompletePlan(int planId);

  Future<List<UserPlan>> getCompletedPlans();

  Future<void> deleteCompletedPlan(int planId);

  Future<LearnQueueBatch> fetchTodayLearnQueue(
    String bookId,
    int dailyNewGoal, {
    DateTime? now,
  });

  Future<ReviewQueueBatch> fetchTodayReviewQueue(
    String bookId,
    int dailyReviewCap, {
    DateTime? now,
  });

  Future<WordProgress> completeNewWordLearn(
    int wordId, {
    DateTime? now,
  });

  Future<WordProgress> markWordMastered(
    int wordId, {
    DateTime? now,
  });

  Future<ReviewScheduleOutcome> submitWordReview(
    int wordId,
    ReviewRating rating, {
    DateTime? now,
  });
}

/// Production repository backed by [DatabaseHelper] (`vocab.db` + `user_data.db`).
class SqliteVocabRepository
    implements VocabRepository, StudyAnalyticsRepository {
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
    final todayDate = DateTime(today.year, today.month, today.day);
    final todayStr = DatabaseHelper.formatDateStr(todayDate);
    final sevenDaysStartStr = DatabaseHelper.formatDateStr(
      todayDate.subtract(const Duration(days: 6)),
    );

    final results = await Future.wait<Object?>([
      _db.getBookProgressStats(book.id),
      _db.getDueReviewCountForBook(book.id, now: today),
      _db.getUserPreferences(),
      _db.getDailyLog(todayStr),
      _db.getCheckedInStreak(today: today),
      _db.getTotalCheckedInDays(),
      _db.getActivePlan(),
      _db.getDailyLogsRange(sevenDaysStartStr, todayStr),
    ]);

    final progress = results[0] as BookProgressStats;
    final dueCount = results[1] as int;
    final prefs = results[2] as UserPreferences;
    final todayLog = (results[3] as DailyLog?) ?? DailyLog(dateStr: todayStr);
    final streak = results[4] as int;
    final totalCheckedInDays = results[5] as int;
    final activePlan = results[6] as UserPlan?;
    final recentLogs = results[7] as List<DailyLog>;

    var recent7DaysWordCount = 0;
    var recent7DaysActiveDays = 0;
    for (final log in recentLogs) {
      final words = log.newCount + log.reviewCount;
      recent7DaysWordCount += words;
      if (log.checkedIn || words > 0) {
        recent7DaysActiveDays++;
      }
    }

    return HomeDashboardData(
      currentBook: book,
      bookProgress: progress,
      dueReviewCount: dueCount,
      dailyNewGoal: prefs.dailyNewGoal,
      dailyReviewCap: prefs.dailyReviewCap,
      nickname: prefs.nickname,
      todayLog: todayLog,
      checkedInStreak: streak,
      totalCheckedInDays: totalCheckedInDays,
      activePlan: activePlan,
      recent7DaysWordCount: recent7DaysWordCount,
      recent7DaysActiveDays: recent7DaysActiveDays,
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
  Future<Map<String, BookProgressStats>> getAllBookProgressStats() {
    return _db.getAllBookProgressStats();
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
  Future<UserPreferences> getUserPreferences() {
    return _db.getUserPreferences();
  }

  @override
  Future<void> updateNickname(String nickname) {
    return _db.setNickname(nickname);
  }

  @override
  Future<void> updateDailyNewGoal(int goal) {
    return _db.setDailyNewGoal(goal);
  }

  @override
  Future<void> updateDailyReviewCap(int cap) {
    return _db.setDailyReviewCap(cap);
  }

  @override
  Future<void> updateStudyPlanGoals({
    required int dailyNewGoal,
    required int dailyReviewCap,
  }) {
    return _db.updateStudyPlanGoals(
      dailyNewGoal: dailyNewGoal,
      dailyReviewCap: dailyReviewCap,
    );
  }

  @override
  Future<BookSortMode> getBookSortMode() {
    return _db.getBookSortMode();
  }

  @override
  Future<void> updateBookSortMode(BookSortMode mode) {
    return _db.setBookSortMode(mode);
  }

  @override
  Future<PronunciationAccent> getPronunciationAccent() {
    return _db.getPronunciationAccent();
  }

  @override
  Future<void> updatePronunciationAccent(PronunciationAccent accent) {
    return _db.setPronunciationAccent(accent);
  }

  @override
  Future<bool> getHapticEnabled() {
    return _db.getHapticEnabled();
  }

  @override
  Future<void> updateHapticEnabled(bool enabled) {
    return _db.setHapticEnabled(enabled);
  }

  @override
  Future<String> getThemePackId() {
    return _db.getThemePackId();
  }

  @override
  Future<void> updateThemePackId(String themePackId) {
    return _db.setThemePackId(themePackId);
  }

  @override
  Future<bool> getShowCatTree() {
    return _db.getShowCatTree();
  }

  @override
  Future<void> updateShowCatTree(bool show) {
    return _db.setShowCatTree(show);
  }

  @override
  Future<void> clearAllUserData() {
    return _db.clearAllUserData();
  }

  @override
  Future<String> exportUserDataBackupJson() {
    return _db.exportUserDataBackupJson();
  }

  @override
  Future<UserDataBackupSummary> importUserDataBackupJson(String jsonContent) {
    return _db.importUserDataBackupJson(jsonContent);
  }

  @override
  Future<List<WordEntry>> searchDictionary(String query, {int limit = 30}) {
    return _db.searchWords(query, limit: limit);
  }

  @override
  Future<WordEntry?> getWordById(int wordId) {
    return _db.getWordById(wordId);
  }

  @override
  Future<WordEntry?> getWordByText(String word) {
    return _db.getWordByText(word);
  }

  @override
  Future<WordProgress?> getWordProgress(int wordId) {
    return _db.getWordProgress(wordId);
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
  Future<bool> toggleStar(WordEntry entry) {
    return _db.toggleDictionaryNotebookWord(entry);
  }

  @override
  Future<ProfileOverviewData> loadProfileOverview() async {
    final activeBook = await _resolveActiveBook();
    final now = DateTime.now();
    final weekDays = StudyStatsAggregator.buildCurrentWeekDays(today: now);
    final weekStartStr = StudyStatsAggregator.formatDate(weekDays.first);
    final weekEndStr = StudyStatsAggregator.formatDate(weekDays.last);

    final results = await Future.wait<Object?>([
      _db.getUserStudyStats(today: now),
      _db.getMetadata(),
      _db.getBookProgressStats(activeBook.id),
      _db.getUserPreferences(),
      _db.getCompletedPlanCount(),
      _db.getStudyStatsSummary(now: now),
      _db.getStarredWordCount(),
      _db.getStubbornWordCount(),
      _db.getCheckedInDatesInRange(weekStartStr, weekEndStr),
    ]);

    final prefs = results[3] as UserPreferences;
    final statsSummary = results[5] as StudyStatsSummary;
    return ProfileOverviewData(
      userStats: results[0] as UserStudyStats,
      metadata: results[1] as VocabMetadata,
      currentBook: activeBook,
      currentBookProgress: results[2] as BookProgressStats,
      nickname: prefs.nickname,
      dailyNewGoal: prefs.dailyNewGoal,
      dailyReviewCap: prefs.dailyReviewCap,
      completedPlanCount: results[4] as int,
      pronunciationAccent: prefs.pronunciationAccent,
      hapticEnabled: prefs.hapticEnabled,
      themePackId: prefs.themePackId,
      showCatTree: prefs.showCatTree,
      todayLearnCount: statsSummary.todayLearnCount,
      todayReviewCount: statsSummary.todayReviewCount,
      totalLearnedWords: statsSummary.totalLearnedWords,
      todayDurationSeconds: statsSummary.todayDurationSeconds,
      totalDurationSeconds: statsSummary.totalDurationSeconds,
      starredWordCount: results[6] as int,
      stubbornWordCount: results[7] as int,
      currentWeekCheckedInDates: results[8] as Set<String>,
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

  @override
  Future<LearnQueueBatch> fetchTodayLearnQueue(
    String bookId,
    int dailyNewGoal, {
    DateTime? now,
  }) {
    return _db.fetchTodayLearnQueue(bookId, dailyNewGoal, now: now);
  }

  @override
  Future<ReviewQueueBatch> fetchTodayReviewQueue(
    String bookId,
    int dailyReviewCap, {
    DateTime? now,
  }) {
    return _db.fetchTodayReviewQueue(bookId, dailyReviewCap, now: now);
  }

  @override
  Future<WordProgress> completeNewWordLearn(
    int wordId, {
    DateTime? now,
  }) {
    return _db.completeNewWordLearn(wordId, now: now);
  }

  @override
  Future<WordProgress> markWordMastered(
    int wordId, {
    DateTime? now,
  }) {
    return _db.markWordMastered(wordId, now: now);
  }

  @override
  Future<ReviewScheduleOutcome> submitWordReview(
    int wordId,
    ReviewRating rating, {
    DateTime? now,
  }) {
    return _db.submitWordReview(wordId, rating, now: now);
  }

  @override
  Future<void> addStudyDurationSeconds(int seconds, {DateTime? now}) async {
    if (seconds <= 0) return;
    await _db.addDailyStudyDuration(seconds, now: now);
  }

  @override
  Future<void> recordWordWrongAttempt(int wordId, {DateTime? now}) {
    return _db.incrementWordWrongCount(wordId, now: now);
  }

  @override
  Future<List<DailyStudyLog>> getDailyStudyLogsRange(
    String startDate,
    String endDate,
  ) {
    return _db.getDailyStudyLogsRange(startDate, endDate);
  }

  @override
  Future<StudyStatsSummary> getStudyStatsSummary({DateTime? now}) {
    return _db.getStudyStatsSummary(now: now);
  }

  @override
  Future<Set<String>> getCheckedInDatesInRange(
    String startDate,
    String endDate,
  ) {
    return _db.getCheckedInDatesInRange(startDate, endDate);
  }

  @override
  Future<List<WordEntry>> getStarredWordEntries() {
    return _db.getStarredWordEntries();
  }

  @override
  Future<List<StubbornWordItem>> getStubbornWordEntries({
    int minWrongCount = 1,
  }) async {
    final rows = await _db.getStubbornWordEntries(minWrongCount: minWrongCount);
    return [
      for (final row in rows)
        StubbornWordItem(
          word: row.word,
          wrongCount: row.wrongCount,
          isStarred: row.isStarred,
        ),
    ];
  }

  @override
  Future<int> getStubbornWordCount({int minWrongCount = 1}) {
    return _db.getStubbornWordCount(minWrongCount: minWrongCount);
  }

  @override
  Future<List<WordEntry>> getRandomFallbackWords({int limit = 30}) {
    return _db.getRandomFallbackWords(limit: limit);
  }
}
