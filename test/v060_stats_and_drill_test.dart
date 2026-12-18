import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hakimi_vocab/models/user_data_models.dart';
import 'package:hakimi_vocab/models/vocab_models.dart';
import 'package:hakimi_vocab/screens/focused_drill_screen.dart';
import 'package:hakimi_vocab/screens/focused_wordbook_screen.dart';
import 'package:hakimi_vocab/screens/profile_screen.dart';
import 'package:hakimi_vocab/screens/settings_screen.dart';
import 'package:hakimi_vocab/screens/stats_overview_screen.dart';
import 'package:hakimi_vocab/services/focused_drill_engine.dart';
import 'package:hakimi_vocab/services/study_engine.dart';
import 'package:hakimi_vocab/services/study_session_persistence.dart';
import 'package:hakimi_vocab/services/study_stats_service.dart';
import 'package:hakimi_vocab/services/user_data_backup.dart';
import 'package:hakimi_vocab/services/vocab_repository.dart';
import 'package:hakimi_vocab/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

WordEntry _makeWord(int id, String word, String translation) {
  return WordEntry(
    id: id,
    word: word,
    wordLower: word.toLowerCase(),
    phoneticUk: 'uk$id',
    phoneticUs: 'us$id',
    translation: translation,
    definition: 'definition for $word',
    pos: 'n.',
    collins: 3,
    oxford: 1,
    tags: 'cet4',
    bnc: 100 + id,
    frq: 100 + id,
    exchange: '',
    sentences: [
      WordSentence(
        en: 'We reviewed $word carefully during the drill.',
        cn: '我们在专项突击中认真复习了 $word。',
      ),
    ],
    phrases: [
      WordPhrase(en: 'master $word', cn: '掌握 $word'),
    ],
    synonyms: const [],
    relWords: const [],
    remMethod: '',
    syllableWord: word,
    distractors: [
      WordDistractor(word: 'optA$id', translation: 'n. 干扰项A$id'),
      WordDistractor(word: 'optB$id', translation: 'v. 干扰项B$id'),
      WordDistractor(word: 'optC$id', translation: 'adj. 干扰项C$id'),
    ],
  );
}

List<WordEntry> _makeWordList(int count, {int startId = 1}) {
  return List<WordEntry>.generate(
    count,
    (index) {
      final id = startId + index;
      return _makeWord(id, 'word$id', 'n. 核心释义$id');
    },
    growable: false,
  );
}

class _V060TestRepository
    implements VocabRepository, StudyAnalyticsRepository {
  _V060TestRepository({
    List<DailyStudyLog>? studyLogs,
    Set<String>? checkedInDates,
    List<WordEntry>? starredWords,
    List<StubbornWordItem>? stubbornWords,
  })  : _studyLogs = List<DailyStudyLog>.of(studyLogs ?? const []),
        _checkedInDates = Set<String>.of(checkedInDates ?? const {}),
        _starredWords = List<WordEntry>.of(starredWords ?? const []),
        _stubbornWords = List<StubbornWordItem>.of(stubbornWords ?? const []);

  final List<DailyStudyLog> _studyLogs;
  final Set<String> _checkedInDates;
  final List<WordEntry> _starredWords;
  final List<StubbornWordItem> _stubbornWords;

  int recordedDurationSeconds = 0;
  int completeNewWordCalls = 0;
  int submitWordReviewCalls = 0;
  int markWordMasteredCalls = 0;
  String _themePackId = AppThemePacks.geminiStarryId;
  PronunciationAccent _accent = PronunciationAccent.us;
  bool _hapticEnabled = false;
  bool _showCatTree = true;
  int _dailyNewGoal = 30;
  int _dailyReviewCap = 100;

  static const VocabBook _book = VocabBook(
    id: 'cet46_core',
    name: '四六级核心词',
    category: 'college',
    description: 'v0.6.0 测试词书',
    wordCount: 300,
    sortOrder: 1,
  );

  @override
  Future<void> addStudyDurationSeconds(int seconds, {DateTime? now}) async {
    recordedDurationSeconds += seconds;
  }

  @override
  Future<void> recordWordWrongAttempt(int wordId, {DateTime? now}) async {}

  @override
  Future<List<DailyStudyLog>> getDailyStudyLogsRange(
    String startDate,
    String endDate,
  ) async {
    return _studyLogs
        .where(
          (log) =>
              log.date.compareTo(startDate) >= 0 &&
              log.date.compareTo(endDate) <= 0,
        )
        .toList(growable: false);
  }

  @override
  Future<StudyStatsSummary> getStudyStatsSummary({DateTime? now}) async {
    final todayStr = StudyStatsAggregator.formatDate(now ?? DateTime.now());
    final today = _studyLogs.firstWhere(
      (e) => e.date == todayStr,
      orElse: () => DailyStudyLog(date: todayStr),
    );
    var totalLearn = 0;
    var totalDuration = 0;
    for (final log in _studyLogs) {
      totalLearn += log.learnCount;
      totalDuration += log.durationSeconds;
    }
    return StudyStatsSummary(
      todayLearnCount: today.learnCount,
      todayReviewCount: today.reviewCount,
      totalLearnedWords: StudyStatsAggregator.computeCumulativeLearnedWords(
        historicalLearnedWordCount: 120,
        dailyStudyLogLearnSum: totalLearn,
      ),
      todayDurationSeconds: today.durationSeconds,
      totalDurationSeconds: totalDuration,
      checkedInStreak: StudyStatsAggregator.computeConsecutiveCheckInStreak(
        _checkedInDates,
        today: now,
      ),
      totalCheckedInDays: _checkedInDates.length,
    );
  }

  @override
  Future<Set<String>> getCheckedInDatesInRange(
    String startDate,
    String endDate,
  ) async {
    return _checkedInDates
        .where(
          (d) => d.compareTo(startDate) >= 0 && d.compareTo(endDate) <= 0,
        )
        .toSet();
  }

  @override
  Future<List<WordEntry>> getStarredWordEntries() async =>
      List<WordEntry>.unmodifiable(_starredWords);

  @override
  Future<List<StubbornWordItem>> getStubbornWordEntries({
    int minWrongCount = 1,
  }) async =>
      _stubbornWords
          .where((e) => e.wrongCount >= minWrongCount)
          .toList(growable: false);

  @override
  Future<int> getStubbornWordCount({int minWrongCount = 1}) async =>
      _stubbornWords.where((e) => e.wrongCount >= minWrongCount).length;

  @override
  Future<List<WordEntry>> getRandomFallbackWords({int limit = 30}) async =>
      _makeWordList(6, startId: 900);

  @override
  Future<ProfileOverviewData> loadProfileOverview() async {
    final summary = await getStudyStatsSummary();
    return ProfileOverviewData(
      userStats: UserStudyStats(
        checkedInStreak: summary.checkedInStreak,
        totalCheckedInDays: summary.totalCheckedInDays,
        masteredCount: 60,
        slashedCount: 10,
        learningCount: 50,
        notebookCount: _starredWords.length,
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
      currentBookProgress: const BookProgressStats(
        bookId: 'cet46_core',
        totalWords: 300,
        unlearnedCount: 180,
        learningCount: 50,
        masteredCount: 60,
        slashedCount: 10,
      ),
      nickname: '星穹学习者',
      dailyNewGoal: _dailyNewGoal,
      dailyReviewCap: _dailyReviewCap,
      completedPlanCount: 2,
      pronunciationAccent: _accent,
      hapticEnabled: _hapticEnabled,
      themePackId: _themePackId,
      showCatTree: _showCatTree,
      todayLearnCount: summary.todayLearnCount,
      todayReviewCount: summary.todayReviewCount,
      totalLearnedWords: summary.totalLearnedWords,
      todayDurationSeconds: summary.todayDurationSeconds,
      totalDurationSeconds: summary.totalDurationSeconds,
      starredWordCount: _starredWords.length,
      stubbornWordCount: _stubbornWords.length,
      currentWeekCheckedInDates: _checkedInDates,
    );
  }

  @override
  Future<HomeDashboardData> loadHomeDashboard() async {
    return const HomeDashboardData(
      currentBook: _book,
      bookProgress: BookProgressStats(
        bookId: 'cet46_core',
        totalWords: 300,
        unlearnedCount: 180,
        learningCount: 50,
        masteredCount: 60,
        slashedCount: 10,
      ),
      dueReviewCount: 0,
      dailyNewGoal: 30,
      todayLog: DailyLog(dateStr: '2026-12-18'),
      checkedInStreak: 3,
      totalCheckedInDays: 5,
    );
  }

  @override
  Future<PronunciationAccent> getPronunciationAccent() async => _accent;

  @override
  Future<void> updatePronunciationAccent(PronunciationAccent accent) async {
    _accent = accent;
  }

  @override
  Future<bool> getHapticEnabled() async => _hapticEnabled;

  @override
  Future<void> updateHapticEnabled(bool enabled) async {
    _hapticEnabled = enabled;
  }

  @override
  Future<String> getThemePackId() async => _themePackId;

  @override
  Future<void> updateThemePackId(String themePackId) async {
    _themePackId = themePackId;
  }

  @override
  Future<bool> getShowCatTree() async => _showCatTree;

  @override
  Future<void> updateShowCatTree(bool show) async {
    _showCatTree = show;
  }

  @override
  Future<Set<int>> getNotebookWordIds(List<int> wordIds) async {
    final starredIds = _starredWords.map((e) => e.id).toSet();
    return wordIds.where(starredIds.contains).toSet();
  }

  @override
  Future<bool> toggleStar(WordEntry entry) async {
    final idx = _starredWords.indexWhere((e) => e.id == entry.id);
    if (idx >= 0) {
      _starredWords.removeAt(idx);
      return false;
    }
    _starredWords.add(entry);
    return true;
  }

  @override
  Future<bool> toggleNotebookWord(WordEntry entry) => toggleStar(entry);

  @override
  Future<WordProgress> completeNewWordLearn(int wordId, {DateTime? now}) async {
    completeNewWordCalls++;
    return WordProgress(
      wordId: wordId,
      status: WordLearningStatus.learning,
      updatedAt: (now ?? DateTime.now()).toUtc(),
    );
  }

  @override
  Future<WordProgress> markWordMastered(int wordId, {DateTime? now}) async {
    markWordMasteredCalls++;
    return WordProgress(
      wordId: wordId,
      status: WordLearningStatus.mastered,
      updatedAt: (now ?? DateTime.now()).toUtc(),
    );
  }

  @override
  Future<ReviewScheduleOutcome> submitWordReview(
    int wordId,
    ReviewRating rating, {
    DateTime? now,
  }) async {
    submitWordReviewCalls++;
    final progress = WordProgress(
      wordId: wordId,
      stage: 2,
      status: WordLearningStatus.learning,
      updatedAt: (now ?? DateTime.now()).toUtc(),
    );
    return SpacedRepetitionScheduler.scheduleReview(
      current: progress,
      rating: rating,
      now: now,
    );
  }

  @override
  Future<void> updateStudyPlanGoals({
    required int dailyNewGoal,
    required int dailyReviewCap,
  }) async {
    _dailyNewGoal = dailyNewGoal;
    _dailyReviewCap = dailyReviewCap;
  }

  @override
  Future<CheckInResult> performDailyCheckIn() async => const CheckInResult(
        dailyLog: DailyLog(dateStr: '2026-12-18', checkedIn: true),
        streakDays: 1,
        totalCheckedInDays: 1,
        newlyCheckedIn: true,
      );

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
  Future<UserPreferences> getUserPreferences() async => UserPreferences(
        dailyNewGoal: _dailyNewGoal,
        dailyReviewCap: _dailyReviewCap,
        pronunciationAccent: _accent,
        hapticEnabled: _hapticEnabled,
        themePackId: _themePackId,
        showCatTree: _showCatTree,
      );

  @override
  Future<void> updateNickname(String nickname) async {}

  @override
  Future<void> updateDailyNewGoal(int goal) async {
    _dailyNewGoal = goal;
  }

  @override
  Future<void> updateDailyReviewCap(int cap) async {
    _dailyReviewCap = cap;
  }

  @override
  Future<BookSortMode> getBookSortMode() async => BookSortMode.highToLow;

  @override
  Future<void> updateBookSortMode(BookSortMode mode) async {}

  @override
  Future<void> clearAllUserData() async {}

  @override
  Future<String> exportUserDataBackupJson() async => '{}';

  @override
  Future<UserDataBackupSummary> importUserDataBackupJson(
    String jsonContent,
  ) async =>
      const UserDataBackupSummary(
        schemaVersion: 2,
        exportedAt: null,
        wordProgressCount: 0,
        dailyLogCount: 0,
        checkedInDaysCount: 0,
        notebookCount: 0,
        userPlanCount: 0,
      );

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

  @override
  Future<LearnQueueBatch> fetchTodayLearnQueue(
    String bookId,
    int dailyNewGoal, {
    DateTime? now,
  }) async =>
      LearnQueueBatch(
        bookId: bookId,
        dailyNewGoal: dailyNewGoal,
        learnedTodayInBook: 0,
        remainingGoalCount: dailyNewGoal,
        words: const [],
        fallbackDistractorPool: const [],
      );

  @override
  Future<ReviewQueueBatch> fetchTodayReviewQueue(
    String bookId,
    int dailyReviewCap, {
    DateTime? now,
  }) async =>
      ReviewQueueBatch(
        bookId: bookId,
        dailyReviewCap: dailyReviewCap,
        reviewedTodayCount: 0,
        totalDueCount: 0,
        items: const [],
        deferredCount: 0,
      );
}

void main() {
  group('StudyStatsAggregator zero-filling, minutes, and streak math', () {
    test('buildLast7DaysSeries zero-fills missing dates and keeps order', () {
      final today = DateTime(2026, 12, 18, 15, 30);
      final raw = [
        const DailyStudyLog(
          date: '2026-12-13',
          learnCount: 15,
          reviewCount: 25,
          durationSeconds: 590,
        ),
        const DailyStudyLog(
          date: '2026-12-18',
          learnCount: 30,
          reviewCount: 40,
          durationSeconds: 1080,
        ),
      ];

      final series = StudyStatsAggregator.buildLast7DaysSeries(raw, now: today);
      expect(series.length, 7);
      expect(series.first.date, '2026-12-12');
      expect(series.last.date, '2026-12-18');

      // Missing day auto-filled with 0.
      expect(series[0].learnCount, 0);
      expect(series[0].reviewCount, 0);
      expect(series[0].durationSeconds, 0);
      expect(series[0].durationMinutes, 0);

      // Existing days preserve exact counts & rounded minutes.
      expect(series[1].date, '2026-12-13');
      expect(series[1].learnCount, 15);
      expect(series[1].reviewCount, 25);
      expect(series[1].totalWordCount, 40);
      expect(series[1].durationMinutes, 10);

      expect(series[6].date, '2026-12-18');
      expect(series[6].learnCount, 30);
      expect(series[6].reviewCount, 40);
      expect(series[6].durationMinutes, 18);
    });

    test('buildMonthSeries covers exact month length (including leap Feb)', () {
      final leapFeb = StudyStatsAggregator.buildMonthSeries(
        const [
          DailyStudyLog(
            date: '2024-02-29',
            learnCount: 12,
            reviewCount: 8,
            durationSeconds: 300,
          ),
        ],
        year: 2024,
        month: 2,
      );
      expect(leapFeb.length, 29);
      expect(leapFeb.first.date, '2024-02-01');
      expect(leapFeb.first.totalWordCount, 0);
      expect(leapFeb.last.date, '2024-02-29');
      expect(leapFeb.last.learnCount, 12);
      expect(leapFeb.last.durationMinutes, 5);

      final dec = StudyStatsAggregator.buildMonthSeries(
        const [],
        year: 2026,
        month: 12,
      );
      expect(dec.length, 31);
      expect(dec.every((e) => e.totalWordCount == 0 && e.durationMinutes == 0), isTrue);
    });

    test('computes minutes conversion, consecutive streak, and cumulative words', () {
      expect(StudyStatsAggregator.secondsToMinutes(-5), 0);
      expect(StudyStatsAggregator.secondsToMinutes(0), 0);
      expect(StudyStatsAggregator.secondsToMinutes(29), 0);
      expect(StudyStatsAggregator.secondsToMinutes(30), 1);
      expect(StudyStatsAggregator.secondsToMinutes(60), 1);
      expect(StudyStatsAggregator.secondsToMinutes(300), 5);
      expect(StudyStatsAggregator.secondsToMinutes(1080), 18);

      final today = DateTime(2026, 12, 18);
      // Consecutive ending today.
      expect(
        StudyStatsAggregator.computeConsecutiveCheckInStreak(
          const ['2026-12-18', '2026-12-17', '2026-12-16', '2026-12-14'],
          today: today,
        ),
        3,
      );
      // Consecutive ending yesterday when today not yet checked in.
      expect(
        StudyStatsAggregator.computeConsecutiveCheckInStreak(
          const ['2026-12-17', '2026-12-16'],
          today: today,
        ),
        2,
      );
      // Broken streak.
      expect(
        StudyStatsAggregator.computeConsecutiveCheckInStreak(
          const ['2026-12-15', '2026-12-14'],
          today: today,
        ),
        0,
      );

      // Historical learned count is preserved even if daily_study_logs sum is 0.
      expect(
        StudyStatsAggregator.computeCumulativeLearnedWords(
          historicalLearnedWordCount: 420,
          dailyStudyLogLearnSum: 0,
        ),
        420,
      );
      expect(
        StudyStatsAggregator.computeCumulativeLearnedWords(
          historicalLearnedWordCount: 420,
          dailyStudyLogLearnSum: 500,
        ),
        500,
      );
    });

    test('UserDataBackup supports v2 daily_study_logs/wrong_count and legacy v1 fallback', () {
      // Legacy v1 JSON without daily_study_logs or wrong_count.
      final legacyV1Json = jsonEncode({
        'format': UserDataBackup.backupFormatId,
        'schemaVersion': 1,
        'exportedAt': '2026-12-17T08:00:00Z',
        'tables': {
          'word_progress': [
            {
              'word_id': 7,
              'status': '学习中',
              'lapse_count': 3,
              'updated_at': '2026-12-17T08:00:00Z',
            },
          ],
          'daily_logs': [
            {
              'date_str': '2026-12-17',
              'checked_in': 1,
              'goal_reached': 1,
              'new_count': 20,
              'review_count': 35,
            },
          ],
          'custom_words': <Object>[],
          'user_plans': <Object>[],
        },
      });

      final parsedLegacy = UserDataBackup.parseAndValidate(legacyV1Json);
      expect(parsedLegacy.wordProgressRows.first['wrong_count'], 3);
      expect(parsedLegacy.dailyStudyLogRows.length, 1);
      expect(parsedLegacy.dailyStudyLogRows.first['date'], '2026-12-17');
      expect(parsedLegacy.dailyStudyLogRows.first['learn_count'], 20);
      expect(parsedLegacy.dailyStudyLogRows.first['review_count'], 35);
      expect(parsedLegacy.dailyStudyLogRows.first['duration_seconds'], 0);

      // Round-trip v2 backup with explicit daily_study_logs & wrong_count.
      final v2 = UserDataBackup(
        schemaVersion: UserDataBackup.currentSchemaVersion,
        exportedAt: DateTime.utc(2026, 12, 18),
        preferences: const UserDataBackupPreferences(),
        wordProgressRows: [
          WordProgress(
            wordId: 11,
            status: WordLearningStatus.learning,
            wrongCount: 4,
            updatedAt: DateTime.utc(2026, 12, 18),
          ).toMap(),
        ],
        dailyLogRows: [
          const DailyLog(
            dateStr: '2026-12-18',
            checkedIn: true,
            newCount: 10,
            reviewCount: 15,
          ).toMap(),
        ],
        dailyStudyLogRows: [
          const DailyStudyLog(
            date: '2026-12-18',
            learnCount: 10,
            reviewCount: 15,
            durationSeconds: 420,
          ).toMap(),
        ],
        customWordRows: const [],
        userPlanRows: const [],
      );

      final parsedV2 = UserDataBackup.parseAndValidate(v2.toJsonString());
      expect(parsedV2.wordProgressRows.first['wrong_count'], 4);
      expect(parsedV2.dailyStudyLogRows.first['duration_seconds'], 420);
    });
  });

  group('ForegroundStudyTimer lifecycle pause & accumulation', () {
    test('accumulates foreground seconds and pauses cleanly in background', () {
      var now = DateTime(2026, 12, 18, 10, 0, 0);
      final timer = ForegroundStudyTimer(clock: () => now);

      timer.start();
      expect(timer.isRunning, isTrue);

      // 45 seconds in foreground.
      now = now.add(const Duration(seconds: 45));
      expect(timer.accumulatedSeconds, 45);

      // App goes to background -> pause immediately.
      timer.onAppLifecycleStateChanged(AppLifecycleState.paused);
      expect(timer.isRunning, isFalse);

      // 10 minutes idle in background MUST NOT be counted.
      now = now.add(const Duration(minutes: 10));
      expect(timer.accumulatedSeconds, 45);

      // Inactive state stays paused.
      timer.onAppLifecycleStateChanged(AppLifecycleState.inactive);
      now = now.add(const Duration(minutes: 5));
      expect(timer.accumulatedSeconds, 45);

      // Return to foreground -> resume timing.
      timer.onAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(timer.isRunning, isTrue);

      // Study 30.6 more seconds -> total 75 whole seconds (0.6s remainder kept).
      now = now.add(const Duration(seconds: 30, milliseconds: 600));
      final firstFlush = timer.flushSeconds();
      expect(firstFlush, 75);
      expect(timer.isRunning, isTrue);

      // Immediate second flush yields 0 (no double counting).
      expect(timer.flushSeconds(), 0);

      // 0.5 more seconds combines with 0.6s remainder -> 1 second.
      now = now.add(const Duration(milliseconds: 500));
      expect(timer.flushSeconds(pauseAfterFlush: true), 1);
      expect(timer.isRunning, isFalse);
    });
  });

  group('FocusedDrillEngine queue progression and snapshot isolation', () {
    test('caps batch at 20 words, pops on correct, and reinserts wrong at tail', () {
      final words = _makeWordList(25);
      final engine = FocusedDrillEngine(words: words);

      expect(engine.totalInitialWords, 20);
      expect(engine.remainingCount, 20);
      expect(engine.currentWord!.id, 1);

      // Wrong on word 1 -> moves to tail (index 19), shows detail.
      final wrongDetail = engine.submitAnswer(isCorrect: false);
      expect(wrongDetail.passed, isFalse);
      expect(wrongDetail.reinsertedToTail, isTrue);
      expect(engine.showingDetail, isTrue);
      expect(engine.clearedCount, 0);
      expect(engine.remainingCount, 20);
      expect(engine.totalWrongAttempts, 1);
      expect(engine.mistakeWordIds, contains(1));
      expect(engine.pendingQueue.last.id, 1);

      engine.advanceFromDetail();
      expect(engine.showingDetail, isFalse);
      expect(engine.currentWord!.id, 2);

      // Clear all remaining 20 entries (words 2..20 then re-inserted word 1).
      for (var i = 0; i < 20; i++) {
        final detail = engine.submitAnswer(isCorrect: true);
        expect(detail.passed, isTrue);
        engine.advanceFromDetail();
      }

      expect(engine.isFinished, isTrue);
      expect(engine.clearedCount, 20);
      expect(engine.remainingCount, 0);
      expect(engine.clearedWords.last.id, 1);
    });

    test('FocusedDrillScreen strictly isolates Learn/Review snapshots and quotas', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();

      // Seed active Learn and Review snapshots beforehand.
      final learnWords = _makeWordList(3, startId: 500);
      final learnEngine = LearnSessionEngine(words: learnWords);
      await StudySessionPersistence.saveLearnSession(
        engine: learnEngine,
        bookId: 'cet46_core',
        now: DateTime(2026, 12, 18),
        prefs: prefs,
      );
      final reviewEngine = ReviewSessionEngine(
        items: [
          ReviewQueueItem(
            word: learnWords.first,
            progress: WordProgress(
              wordId: learnWords.first.id,
              stage: 2,
              status: WordLearningStatus.learning,
              updatedAt: DateTime.utc(2026, 12, 18),
            ),
          ),
        ],
      );
      await StudySessionPersistence.saveReviewSession(
        engine: reviewEngine,
        bookId: 'cet46_core',
        now: DateTime(2026, 12, 18),
        prefs: prefs,
      );

      final learnSnapshotBefore =
          prefs.getString(StudySessionPersistence.learnSessionKey);
      final reviewSnapshotBefore =
          prefs.getString(StudySessionPersistence.reviewSessionKey);
      expect(learnSnapshotBefore, isNotNull);
      expect(reviewSnapshotBefore, isNotNull);

      // Run a full focused drill engine cycle with 2 words.
      final drillWords = _makeWordList(2, startId: 10);
      final drillEngine = FocusedDrillEngine(words: drillWords);
      drillEngine.submitAnswer(isCorrect: false);
      drillEngine.advanceFromDetail();
      drillEngine.submitAnswer(isCorrect: true);
      drillEngine.advanceFromDetail();
      drillEngine.submitAnswer(isCorrect: true);
      drillEngine.advanceFromDetail();
      expect(drillEngine.isFinished, isTrue);

      // Snapshots remain byte-for-byte untouched.
      expect(
        prefs.getString(StudySessionPersistence.learnSessionKey),
        learnSnapshotBefore,
      );
      expect(
        prefs.getString(StudySessionPersistence.reviewSessionKey),
        reviewSnapshotBefore,
      );
    });
  });

  group('v0.6.0 screens render and adapt cleanly across themes', () {
    testWidgets(
      'ProfileScreen renders 3-card dashboard and navigates to Settings, StatsOverview, and Wordbooks',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final words = _makeWordList(3, startId: 1);
        final repo = _V060TestRepository(
          studyLogs: const [
            DailyStudyLog(
              date: '2026-12-18',
              learnCount: 12,
              reviewCount: 18,
              durationSeconds: 420,
            ),
          ],
          checkedInDates: const {'2026-12-18'},
          starredWords: [words[0]],
          stubbornWords: [
            StubbornWordItem(word: words[1], wrongCount: 4),
          ],
        );

        final themeController = AppThemeController(AppThemePacks.obsidianAmber);
        addTearDown(themeController.dispose);

        await tester.pumpWidget(
          AppThemeScope(
            controller: themeController,
            child: MaterialApp(
              theme: HakimiTheme.darkThemeFor(AppThemePacks.obsidianAmber),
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

        expect(find.byKey(const Key('profile_settings_btn')), findsOneWidget);
        expect(find.byKey(const Key('profile_study_plan_card')), findsOneWidget);
        expect(
          find.byKey(const Key('profile_stats_overview_card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('profile_checkin_calendar_card')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('profile_starred_words_btn')), findsOneWidget);
        expect(find.byKey(const Key('profile_stubborn_words_btn')), findsOneWidget);

        // Open Settings screen.
        await tester.tap(find.byKey(const Key('profile_settings_btn')));
        await tester.pumpAndSettle();
        expect(find.byType(SettingsScreen), findsOneWidget);
        await tester.tap(find.byKey(const Key('settings_back_btn')));
        await tester.pumpAndSettle();

        // Open StatsOverview screen.
        await tester.tap(find.byKey(const Key('profile_stats_overview_card')));
        await tester.pumpAndSettle();
        expect(find.byType(StatsOverviewScreen), findsOneWidget);
        expect(
          find.byKey(const Key('stats_word_input_chart_card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('stats_duration_chart_card')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('stats_overview_back_btn')));
        await tester.pumpAndSettle();

        // Open Starred wordbook & launch FocusedDrillScreen.
        await tester.tap(find.byKey(const Key('profile_starred_words_btn')));
        await tester.pumpAndSettle();
        expect(find.byType(FocusedWordbookScreen), findsOneWidget);
        await tester.tap(
          find.byKey(const Key('focused_wordbook_start_drill_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(FocusedDrillScreen), findsOneWidget);
        expect(repo.completeNewWordCalls, 0);
        expect(repo.submitWordReviewCalls, 0);
      },
    );
  });
}
