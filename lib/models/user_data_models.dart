/// Learning state persisted in `user_data.db` -> `word_progress.status`.
enum WordLearningStatus {
  unlearned('未学', 'new'),
  learning('学习中', 'learning'),
  mastered('已掌握', 'mastered'),
  slashed('已斩', 'slashed');

  const WordLearningStatus(this.dbValue, this.engineCode);

  /// Persisted Chinese label matching the existing SQLite `CHECK` constraint.
  final String dbValue;

  /// Canonical engine state identifier (`new` / `learning` / `mastered` / `slashed`).
  final String engineCode;

  bool get isNew => this == WordLearningStatus.unlearned;

  bool get isLearning => this == WordLearningStatus.learning;

  bool get isMastered =>
      this == WordLearningStatus.mastered || this == WordLearningStatus.slashed;

  static WordLearningStatus fromDbValue(String? value) {
    return switch (value?.trim()) {
      '学习中' || 'learning' => WordLearningStatus.learning,
      '已掌握' || 'mastered' => WordLearningStatus.mastered,
      '已斩' || 'slashed' => WordLearningStatus.slashed,
      _ => WordLearningStatus.unlearned,
    };
  }
}

DateTime? _parseOptionalTimestamp(Object? raw) {
  if (raw == null) return null;
  if (raw is int) {
    return DateTime.fromMillisecondsSinceEpoch(raw, isUtc: true);
  }
  if (raw is num) {
    return DateTime.fromMillisecondsSinceEpoch(raw.toInt(), isUtc: true);
  }
  if (raw is String) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final asInt = int.tryParse(trimmed);
    if (asInt != null) {
      return DateTime.fromMillisecondsSinceEpoch(asInt, isUtc: true);
    }
    return DateTime.tryParse(trimmed);
  }
  return null;
}

/// Per-word spaced repetition scheduling and mastery progress (`word_progress` table).
class WordProgress {
  const WordProgress({
    required this.wordId,
    this.stability = 0.0,
    this.difficulty = 0.0,
    DateTime? dueDate,
    DateTime? nextReviewAt,
    this.reps = 0,
    int? lapses,
    int? lapseCount,
    this.wrongCount = 0,
    this.stage = 0,
    this.learnedDate,
    this.lastReviewedAt,
    this.status = WordLearningStatus.unlearned,
    this.isStarred = false,
    required this.updatedAt,
  })  : nextReviewAt = nextReviewAt ?? dueDate,
        dueDate = dueDate ?? nextReviewAt,
        lapseCount = lapseCount ?? lapses ?? 0,
        lapses = lapses ?? lapseCount ?? 0;

  final int wordId;
  final double stability;
  final double difficulty;

  /// Legacy ISO8601 mirror of [nextReviewAt], kept synchronized for backward compatibility.
  final DateTime? dueDate;

  /// Scheduled next review timestamp (`next_review_at` in `word_progress`).
  final DateTime? nextReviewAt;

  final int reps;

  /// Legacy mirror of [lapseCount], kept synchronized for backward compatibility.
  final int lapses;

  /// Cumulative forgot/lapse count (`lapse_count` in `word_progress`).
  final int lapseCount;

  /// Cumulative wrong/vague/forgot mistake count (`wrong_count` in `word_progress`).
  final int wrongCount;

  /// Current spaced-repetition stage (`0` for unlearned, `1..9` for scheduled words).
  final int stage;

  /// Local calendar date (`YYYY-MM-DD`) when the word was first learned.
  final String? learnedDate;

  /// Timestamp of the most recent review submission (`last_reviewed_at`).
  final DateTime? lastReviewedAt;

  final WordLearningStatus status;
  final bool isStarred;
  final DateTime updatedAt;

  WordProgress copyWith({
    double? stability,
    double? difficulty,
    DateTime? dueDate,
    bool clearDueDate = false,
    DateTime? nextReviewAt,
    bool clearNextReviewAt = false,
    int? reps,
    int? lapses,
    int? lapseCount,
    int? wrongCount,
    int? stage,
    String? learnedDate,
    bool clearLearnedDate = false,
    DateTime? lastReviewedAt,
    bool clearLastReviewedAt = false,
    WordLearningStatus? status,
    bool? isStarred,
    DateTime? updatedAt,
  }) {
    final shouldClearNext = clearNextReviewAt || clearDueDate;
    final resolvedNextReview = shouldClearNext
        ? null
        : (nextReviewAt ?? dueDate ?? this.nextReviewAt);
    final resolvedLapseCount = lapseCount ?? lapses ?? this.lapseCount;
    return WordProgress(
      wordId: wordId,
      stability: stability ?? this.stability,
      difficulty: difficulty ?? this.difficulty,
      dueDate: resolvedNextReview,
      nextReviewAt: resolvedNextReview,
      reps: reps ?? this.reps,
      lapses: resolvedLapseCount,
      lapseCount: resolvedLapseCount,
      wrongCount: wrongCount ?? this.wrongCount,
      stage: stage ?? this.stage,
      learnedDate:
          clearLearnedDate ? null : (learnedDate ?? this.learnedDate),
      lastReviewedAt: clearLastReviewedAt
          ? null
          : (lastReviewedAt ?? this.lastReviewedAt),
      status: status ?? this.status,
      isStarred: isStarred ?? this.isStarred,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory WordProgress.fromMap(Map<String, Object?> map) {
    final nextReview =
        _parseOptionalTimestamp(map['next_review_at']) ??
        _parseOptionalTimestamp(map['due_date']);
    final lastReviewed = _parseOptionalTimestamp(map['last_reviewed_at']);
    final updatedRaw = map['updated_at'] as String?;
    final rawLearnedDate = (map['learned_date'] as String?)?.trim();
    final rawLapseCount = map['lapse_count'] as int?;
    final rawLapses = map['lapses'] as int?;
    final resolvedLapseCount =
        rawLapseCount != null && (rawLapses == null || rawLapseCount >= rawLapses)
            ? rawLapseCount
            : (rawLapses ?? rawLapseCount ?? 0);
    final rawWrongCount = map['wrong_count'] as int?;
    final resolvedWrongCount = rawWrongCount ?? resolvedLapseCount;

    return WordProgress(
      wordId: (map['word_id'] as int?) ?? 0,
      stability: ((map['stability'] as num?) ?? 0.0).toDouble(),
      difficulty: ((map['difficulty'] as num?) ?? 0.0).toDouble(),
      dueDate: nextReview,
      nextReviewAt: nextReview,
      reps: (map['reps'] as int?) ?? 0,
      lapses: resolvedLapseCount,
      lapseCount: resolvedLapseCount,
      wrongCount: resolvedWrongCount < 0 ? 0 : resolvedWrongCount,
      stage: (map['stage'] as int?) ?? 0,
      learnedDate:
          (rawLearnedDate != null && rawLearnedDate.isNotEmpty)
              ? rawLearnedDate
              : null,
      lastReviewedAt: lastReviewed,
      status: WordLearningStatus.fromDbValue(map['status'] as String?),
      isStarred: ((map['is_starred'] as int?) ?? 0) != 0,
      updatedAt: (updatedRaw != null ? DateTime.tryParse(updatedRaw) : null) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }

  Map<String, Object?> toMap() {
    final effectiveNext = nextReviewAt ?? dueDate;
    return {
      'word_id': wordId,
      'stability': stability,
      'difficulty': difficulty,
      'due_date': effectiveNext?.toUtc().toIso8601String(),
      'reps': reps,
      'lapses': lapseCount,
      'status': status.dbValue,
      'is_starred': isStarred ? 1 : 0,
      'updated_at': updatedAt.toUtc().toIso8601String(),
      'stage': stage,
      'next_review_at': effectiveNext?.toUtc().millisecondsSinceEpoch,
      'learned_date': learnedDate,
      'last_reviewed_at': lastReviewedAt?.toUtc().millisecondsSinceEpoch,
      'lapse_count': lapseCount,
      'wrong_count': wrongCount,
    };
  }
}

/// Daily check-in and learning statistics (`daily_logs` table).
class DailyLog {
  const DailyLog({
    required this.dateStr,
    this.checkedIn = false,
    this.goalReached = false,
    this.newCount = 0,
    this.reviewCount = 0,
  });

  /// Date string in `YYYY-MM-DD` format (primary key).
  final String dateStr;
  final bool checkedIn;
  final bool goalReached;
  final int newCount;
  final int reviewCount;

  DailyLog copyWith({
    bool? checkedIn,
    bool? goalReached,
    int? newCount,
    int? reviewCount,
  }) {
    return DailyLog(
      dateStr: dateStr,
      checkedIn: checkedIn ?? this.checkedIn,
      goalReached: goalReached ?? this.goalReached,
      newCount: newCount ?? this.newCount,
      reviewCount: reviewCount ?? this.reviewCount,
    );
  }

  factory DailyLog.fromMap(Map<String, Object?> map) {
    return DailyLog(
      dateStr: (map['date_str'] as String?) ?? '',
      checkedIn: ((map['checked_in'] as int?) ?? 0) != 0,
      goalReached: ((map['goal_reached'] as int?) ?? 0) != 0,
      newCount: (map['new_count'] as int?) ?? 0,
      reviewCount: (map['review_count'] as int?) ?? 0,
    );
  }

  Map<String, Object?> toMap() => {
        'date_str': dateStr,
        'checked_in': checkedIn ? 1 : 0,
        'goal_reached': goalReached ? 1 : 0,
        'new_count': newCount,
        'review_count': reviewCount,
      };
}

/// Daily study analytics log (`daily_study_logs` table, v0.6.0).
class DailyStudyLog {
  const DailyStudyLog({
    required this.date,
    this.learnCount = 0,
    this.reviewCount = 0,
    this.durationSeconds = 0,
  });

  /// Calendar date string in `yyyy-MM-dd` format (primary key).
  final String date;
  final int learnCount;
  final int reviewCount;
  final int durationSeconds;

  int get totalWordCount => learnCount + reviewCount;

  /// Rounded whole minutes spent studying on [date].
  int get durationMinutes =>
      durationSeconds <= 0 ? 0 : (durationSeconds / 60).round();

  DailyStudyLog copyWith({
    int? learnCount,
    int? reviewCount,
    int? durationSeconds,
  }) {
    return DailyStudyLog(
      date: date,
      learnCount: learnCount ?? this.learnCount,
      reviewCount: reviewCount ?? this.reviewCount,
      durationSeconds: durationSeconds ?? this.durationSeconds,
    );
  }

  factory DailyStudyLog.fromMap(Map<String, Object?> map) {
    final learn = (map['learn_count'] as int?) ?? 0;
    final review = (map['review_count'] as int?) ?? 0;
    final duration = (map['duration_seconds'] as int?) ?? 0;
    return DailyStudyLog(
      date: (map['date'] as String?) ?? '',
      learnCount: learn < 0 ? 0 : learn,
      reviewCount: review < 0 ? 0 : review,
      durationSeconds: duration < 0 ? 0 : duration,
    );
  }

  Map<String, Object?> toMap() => {
        'date': date,
        'learn_count': learnCount,
        'review_count': reviewCount,
        'duration_seconds': durationSeconds,
      };
}

/// Aggregated study overview metrics displayed on Profile and Stats Overview.
class StudyStatsSummary {
  const StudyStatsSummary({
    this.todayLearnCount = 0,
    this.todayReviewCount = 0,
    this.totalLearnedWords = 0,
    this.todayDurationSeconds = 0,
    this.totalDurationSeconds = 0,
    this.checkedInStreak = 0,
    this.totalCheckedInDays = 0,
  });

  final int todayLearnCount;
  final int todayReviewCount;
  final int totalLearnedWords;
  final int todayDurationSeconds;
  final int totalDurationSeconds;
  final int checkedInStreak;
  final int totalCheckedInDays;

  int get todayTotalWords => todayLearnCount + todayReviewCount;

  int get todayDurationMinutes =>
      todayDurationSeconds <= 0 ? 0 : (todayDurationSeconds / 60).round();

  int get totalDurationMinutes =>
      totalDurationSeconds <= 0 ? 0 : (totalDurationSeconds / 60).round();
}

/// User-created custom vocabulary entry (`custom_words` table).
class CustomWord {
  const CustomWord({
    this.id,
    required this.word,
    required this.wordLower,
    this.phonetic = '',
    this.translation = '',
    this.exampleSentence = '',
    this.note = '',
    this.sourceWordId,
    required this.createdAt,
    required this.updatedAt,
  });

  final int? id;
  final String word;
  final String wordLower;
  final String phonetic;
  final String translation;
  final String exampleSentence;
  final String note;

  /// Optional reference to `vocab.db` -> `words.id` if imported from built-in dictionary.
  final int? sourceWordId;
  final DateTime createdAt;
  final DateTime updatedAt;

  CustomWord copyWith({
    int? id,
    String? word,
    String? wordLower,
    String? phonetic,
    String? translation,
    String? exampleSentence,
    String? note,
    int? sourceWordId,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return CustomWord(
      id: id ?? this.id,
      word: word ?? this.word,
      wordLower: wordLower ?? this.wordLower,
      phonetic: phonetic ?? this.phonetic,
      translation: translation ?? this.translation,
      exampleSentence: exampleSentence ?? this.exampleSentence,
      note: note ?? this.note,
      sourceWordId: sourceWordId ?? this.sourceWordId,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory CustomWord.fromMap(Map<String, Object?> map) {
    final createdRaw = map['created_at'] as String?;
    final updatedRaw = map['updated_at'] as String?;
    final epoch = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    return CustomWord(
      id: map['id'] as int?,
      word: (map['word'] as String?) ?? '',
      wordLower: (map['word_lower'] as String?) ?? '',
      phonetic: (map['phonetic'] as String?) ?? '',
      translation: (map['translation'] as String?) ?? '',
      exampleSentence: (map['example_sentence'] as String?) ?? '',
      note: (map['note'] as String?) ?? '',
      sourceWordId: map['source_word_id'] as int?,
      createdAt: (createdRaw != null ? DateTime.tryParse(createdRaw) : null) ??
          epoch,
      updatedAt: (updatedRaw != null ? DateTime.tryParse(updatedRaw) : null) ??
          epoch,
    );
  }

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'word': word,
        'word_lower': wordLower,
        'phonetic': phonetic,
        'translation': translation,
        'example_sentence': exampleSentence,
        'note': note,
        'source_word_id': sourceWordId,
        'created_at': createdAt.toUtc().toIso8601String(),
        'updated_at': updatedAt.toUtc().toIso8601String(),
      };
}

/// Aggregated learning progress counts for a specific wordbook.
class BookProgressStats {
  const BookProgressStats({
    required this.bookId,
    required this.totalWords,
    required this.unlearnedCount,
    required this.learningCount,
    required this.masteredCount,
    required this.slashedCount,
  });

  final String bookId;
  final int totalWords;
  final int unlearnedCount;
  final int learningCount;
  final int masteredCount;
  final int slashedCount;

  int get completedCount => masteredCount + slashedCount;

  int get learnedCount => learningCount + masteredCount + slashedCount;

  double get progressRatio =>
      totalWords == 0 ? 0.0 : completedCount / totalWords;

  double get learnedRatio =>
      totalWords == 0 ? 0.0 : learnedCount / totalWords;
}

/// Result returned when checking in for the current day.
class CheckInResult {
  const CheckInResult({
    required this.dailyLog,
    required this.streakDays,
    this.totalCheckedInDays = 0,
    required this.newlyCheckedIn,
  });

  final DailyLog dailyLog;
  final int streakDays;
  final int totalCheckedInDays;

  /// `true` if this call transitioned today's status from unchecked to checked.
  final bool newlyCheckedIn;
}

/// Aggregated user statistics for the profile overview page.
class UserStudyStats {
  const UserStudyStats({
    required this.checkedInStreak,
    required this.totalCheckedInDays,
    required this.masteredCount,
    required this.slashedCount,
    required this.learningCount,
    required this.notebookCount,
  });

  final int checkedInStreak;
  final int totalCheckedInDays;
  final int masteredCount;
  final int slashedCount;
  final int learningCount;
  final int notebookCount;

  int get totalCompletedCount => masteredCount + slashedCount;
}

/// Short-term focused goal persisted in `user_data.db` -> `user_plans`.
class UserPlan {
  const UserPlan({
    this.id,
    required this.content,
    this.isCompleted = false,
    required this.createdAt,
    this.completedAt,
  });

  final int? id;
  final String content;
  final bool isCompleted;
  final DateTime createdAt;
  final DateTime? completedAt;

  /// Formats [completedAt] in local time as `YYYY-MM-DD HH:mm`.
  String get formattedCompletedAt {
    final target = (completedAt ?? createdAt).toLocal();
    final y = target.year.toString().padLeft(4, '0');
    final m = target.month.toString().padLeft(2, '0');
    final d = target.day.toString().padLeft(2, '0');
    final hh = target.hour.toString().padLeft(2, '0');
    final mm = target.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $hh:$mm';
  }

  /// Calendar-day elapsed duration between [createdAt] and [completedAt].
  /// Returns `'当日达成'` when completed on the same local date, or
  /// `'历时 N 天达成'` when completed on a subsequent date.
  String get durationLabel {
    final startLocal = createdAt.toLocal();
    final endLocal = (completedAt ?? createdAt).toLocal();
    final startDay = DateTime.utc(
      startLocal.year,
      startLocal.month,
      startLocal.day,
    );
    final endDay = DateTime.utc(
      endLocal.year,
      endLocal.month,
      endLocal.day,
    );
    final dayDiff = endDay.difference(startDay).inDays;
    if (dayDiff <= 0) {
      return '当日达成';
    }
    return '历时 $dayDiff 天达成';
  }

  bool get isSameDayCompleted {
    final startLocal = createdAt.toLocal();
    final endLocal = (completedAt ?? createdAt).toLocal();
    return startLocal.year == endLocal.year &&
        startLocal.month == endLocal.month &&
        startLocal.day == endLocal.day;
  }

  UserPlan copyWith({
    int? id,
    String? content,
    bool? isCompleted,
    DateTime? createdAt,
    DateTime? completedAt,
    bool clearCompletedAt = false,
  }) {
    return UserPlan(
      id: id ?? this.id,
      content: content ?? this.content,
      isCompleted: isCompleted ?? this.isCompleted,
      createdAt: createdAt ?? this.createdAt,
      completedAt:
          clearCompletedAt ? null : (completedAt ?? this.completedAt),
    );
  }

  factory UserPlan.fromMap(Map<String, Object?> map) {
    final createdRaw = map['created_at'] as String?;
    final completedRaw = map['completed_at'] as String?;
    final epoch = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    return UserPlan(
      id: map['id'] as int?,
      content: (map['content'] as String?) ?? '',
      isCompleted: ((map['is_completed'] as int?) ?? 0) != 0,
      createdAt: (createdRaw != null ? DateTime.tryParse(createdRaw) : null) ??
          epoch,
      completedAt: (completedRaw != null && completedRaw.isNotEmpty)
          ? DateTime.tryParse(completedRaw)
          : null,
    );
  }

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'content': content,
        'is_completed': isCompleted ? 1 : 0,
        'created_at': createdAt.toUtc().toIso8601String(),
        'completed_at': completedAt?.toUtc().toIso8601String(),
      };
}

/// Persisted sorting mode for the wordbooks screen.
enum BookSortMode {
  highToLow('high_to_low', '高阶优先'),
  lowToHigh('low_to_high', '低阶优先'),
  wordCountDesc('word_count_desc', '词量从多到少'),
  progressDesc('progress_desc', '学习进度优先');

  const BookSortMode(this.storageKey, this.label);

  final String storageKey;
  final String label;

  static BookSortMode fromStorageKey(String? raw) {
    return switch (raw) {
      'low_to_high' => BookSortMode.lowToHigh,
      'word_count_desc' => BookSortMode.wordCountDesc,
      'progress_desc' => BookSortMode.progressDesc,
      'high_to_low' => BookSortMode.highToLow,
      _ => BookSortMode.highToLow,
    };
  }
}

/// Persisted English pronunciation preference (`'us'` or `'uk'`).
enum PronunciationAccent {
  us('us', '美', '美音', 'en-US'),
  uk('uk', '英', '英音', 'en-GB');

  const PronunciationAccent(
    this.storageKey,
    this.shortLabel,
    this.label,
    this.ttsLanguage,
  );

  final String storageKey;
  final String shortLabel;
  final String label;
  final String ttsLanguage;

  PronunciationAccent get toggled => this == PronunciationAccent.us
      ? PronunciationAccent.uk
      : PronunciationAccent.us;

  static PronunciationAccent fromStorageKey(String? raw) {
    return switch (raw?.trim().toLowerCase()) {
      'uk' => PronunciationAccent.uk,
      'us' => PronunciationAccent.us,
      _ => PronunciationAccent.us,
    };
  }
}

/// Unified persisted user preferences shared across Home, Books, Profile,
/// and the upcoming study engine.
class UserPreferences {
  const UserPreferences({
    this.nickname = defaultNickname,
    this.dailyNewGoal = defaultDailyNewGoal,
    this.dailyReviewCap = defaultDailyReviewCap,
    this.bookSortMode = defaultBookSortMode,
    this.pronunciationAccent = defaultPronunciationAccent,
    this.hapticEnabled = defaultHapticEnabled,
    this.themePackId = defaultThemePackId,
    this.showCatTree = defaultShowCatTree,
  });

  static const String defaultNickname = 'Hakimi 学习者';
  static const int defaultDailyNewGoal = 30;
  static const int defaultDailyReviewCap = 100;
  static const BookSortMode defaultBookSortMode = BookSortMode.highToLow;
  static const PronunciationAccent defaultPronunciationAccent =
      PronunciationAccent.us;
  static const bool defaultHapticEnabled = false;
  static const String defaultThemePackId = 'gemini_starry';
  static const bool defaultShowCatTree = true;

  final String nickname;
  final int dailyNewGoal;
  final int dailyReviewCap;
  final BookSortMode bookSortMode;
  final PronunciationAccent pronunciationAccent;
  final bool hapticEnabled;
  final String themePackId;
  final bool showCatTree;

  UserPreferences copyWith({
    String? nickname,
    int? dailyNewGoal,
    int? dailyReviewCap,
    BookSortMode? bookSortMode,
    PronunciationAccent? pronunciationAccent,
    bool? hapticEnabled,
    String? themePackId,
    bool? showCatTree,
  }) {
    return UserPreferences(
      nickname: nickname ?? this.nickname,
      dailyNewGoal: dailyNewGoal ?? this.dailyNewGoal,
      dailyReviewCap: dailyReviewCap ?? this.dailyReviewCap,
      bookSortMode: bookSortMode ?? this.bookSortMode,
      pronunciationAccent: pronunciationAccent ?? this.pronunciationAccent,
      hapticEnabled: hapticEnabled ?? this.hapticEnabled,
      themePackId: themePackId ?? this.themePackId,
      showCatTree: showCatTree ?? this.showCatTree,
    );
  }
}
