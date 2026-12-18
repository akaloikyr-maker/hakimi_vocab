import 'dart:convert';

import '../models/user_data_models.dart';
import '../theme/app_theme_pack.dart';

/// Exception thrown when a learning-data backup JSON file fails structure or
/// schema validation prior to restore.
class BackupValidationException implements Exception {
  const BackupValidationException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Human-readable preview statistics extracted from a validated backup file.
class UserDataBackupSummary {
  const UserDataBackupSummary({
    required this.schemaVersion,
    required this.exportedAt,
    required this.wordProgressCount,
    required this.dailyLogCount,
    required this.checkedInDaysCount,
    required this.notebookCount,
    required this.userPlanCount,
  });

  final int schemaVersion;
  final DateTime? exportedAt;
  final int wordProgressCount;
  final int dailyLogCount;
  final int checkedInDaysCount;
  final int notebookCount;
  final int userPlanCount;

  /// Concise overview shown in the restore confirmation dialog.
  String get overviewText {
    final base =
        '包含 $wordProgressCount 个学习词条、$dailyLogCount 天打卡记录、$notebookCount 个生词收藏';
    if (userPlanCount > 0) {
      return '$base、$userPlanCount 项计划';
    }
    return base;
  }

  /// Formatted local timestamp string (`YYYY-MM-DD HH:mm`), or `null` if absent.
  String? get formattedExportedAt {
    final dt = exportedAt?.toLocal();
    if (dt == null) return null;
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $hh:$mm';
  }
}

/// Core user preferences snapshot persisted alongside dynamic SQLite tables.
class UserDataBackupPreferences {
  const UserDataBackupPreferences({
    this.nickname = UserPreferences.defaultNickname,
    this.pronunciationAccent = UserPreferences.defaultPronunciationAccent,
    this.hapticEnabled = UserPreferences.defaultHapticEnabled,
    this.selectedBookId = 'cet46_core',
    this.dailyNewGoal = UserPreferences.defaultDailyNewGoal,
    this.dailyReviewCap = UserPreferences.defaultDailyReviewCap,
    this.bookSortMode = UserPreferences.defaultBookSortMode,
    this.themePackId = UserPreferences.defaultThemePackId,
    this.showCatTree = UserPreferences.defaultShowCatTree,
  });

  final String nickname;
  final PronunciationAccent pronunciationAccent;
  final bool hapticEnabled;
  final String selectedBookId;
  final int dailyNewGoal;
  final int dailyReviewCap;
  final BookSortMode bookSortMode;
  final String themePackId;
  final bool showCatTree;

  Map<String, Object?> toJson() => {
        'nickname': nickname,
        'pronunciationAccent': pronunciationAccent.storageKey,
        'hapticEnabled': hapticEnabled,
        'selectedBookId': selectedBookId,
        'dailyNewGoal': dailyNewGoal,
        'dailyReviewCap': dailyReviewCap,
        'bookSortMode': bookSortMode.storageKey,
        'themePackId': AppThemePacks.normalizeId(themePackId),
        'showCatTree': showCatTree,
      };

  factory UserDataBackupPreferences.fromJson(Map<String, dynamic> map) {
    final rawNickname = (map['nickname'] as String?)?.trim() ?? '';
    final rawBookId = (map['selectedBookId'] as String?)?.trim() ?? '';
    final rawNewGoal = _readOptionalInt(map['dailyNewGoal']);
    final rawReviewCap = _readOptionalInt(map['dailyReviewCap']);
    final rawHaptic = map['hapticEnabled'];
    final rawShowCatTree = map['showCatTree'];

    return UserDataBackupPreferences(
      nickname: rawNickname.isNotEmpty
          ? rawNickname
          : UserPreferences.defaultNickname,
      pronunciationAccent: PronunciationAccent.fromStorageKey(
        map['pronunciationAccent'] as String?,
      ),
      hapticEnabled: rawHaptic is bool
          ? rawHaptic
          : UserPreferences.defaultHapticEnabled,
      selectedBookId: rawBookId.isNotEmpty ? rawBookId : 'cet46_core',
      dailyNewGoal: (rawNewGoal != null && rawNewGoal > 0)
          ? rawNewGoal.clamp(5, 500)
          : UserPreferences.defaultDailyNewGoal,
      dailyReviewCap: (rawReviewCap != null && rawReviewCap > 0)
          ? rawReviewCap.clamp(40, 1000)
          : UserPreferences.defaultDailyReviewCap,
      bookSortMode: BookSortMode.fromStorageKey(
        map['bookSortMode'] as String?,
      ),
      themePackId: AppThemePacks.normalizeId(map['themePackId'] as String?),
      showCatTree: rawShowCatTree is bool
          ? rawShowCatTree
          : UserPreferences.defaultShowCatTree,
    );
  }
}

/// Complete validated snapshot of `user_data.db` tables and core user preferences.
/// Strictly excludes static dictionary tables from `vocab.db`.
class UserDataBackup {
  const UserDataBackup({
    required this.schemaVersion,
    required this.exportedAt,
    required this.preferences,
    required this.wordProgressRows,
    required this.dailyLogRows,
    required this.customWordRows,
    required this.userPlanRows,
    this.dailyStudyLogRows = const [],
  });

  static const int currentSchemaVersion = 2;
  static const String backupFormatId = 'hakimi_vocab_user_backup';

  static const Set<String> _validStatusValues = {
    '未学',
    '学习中',
    '已掌握',
    '已斩',
    'new',
    'learning',
    'mastered',
    'slashed',
  };

  final int schemaVersion;
  final DateTime exportedAt;
  final UserDataBackupPreferences preferences;
  final List<Map<String, Object?>> wordProgressRows;
  final List<Map<String, Object?>> dailyLogRows;
  final List<Map<String, Object?>> customWordRows;
  final List<Map<String, Object?>> userPlanRows;
  final List<Map<String, Object?>> dailyStudyLogRows;

  /// Generates default backup file name `hakimi_backup_YYYYMMDD_HHmm.json`.
  static String defaultBackupFileName([DateTime? now]) {
    final target = (now ?? DateTime.now()).toLocal();
    final y = target.year.toString().padLeft(4, '0');
    final m = target.month.toString().padLeft(2, '0');
    final d = target.day.toString().padLeft(2, '0');
    final hh = target.hour.toString().padLeft(2, '0');
    final mm = target.minute.toString().padLeft(2, '0');
    return 'hakimi_backup_$y$m${d}_$hh$mm.json';
  }

  /// Computes preview statistics consistent with `DatabaseHelper.getUserStudyStats`.
  UserDataBackupSummary get summary {
    var starredCount = 0;
    for (final row in wordProgressRows) {
      if ((_readOptionalInt(row['is_starred']) ?? 0) != 0) {
        starredCount++;
      }
    }

    var checkedInDaysCount = 0;
    for (final row in dailyLogRows) {
      if ((_readOptionalInt(row['checked_in']) ?? 0) != 0) {
        checkedInDaysCount++;
      }
    }

    var pureCustomCount = 0;
    for (final row in customWordRows) {
      if (row['source_word_id'] == null) {
        pureCustomCount++;
      }
    }

    return UserDataBackupSummary(
      schemaVersion: schemaVersion,
      exportedAt: exportedAt,
      wordProgressCount: wordProgressRows.length,
      dailyLogCount: dailyLogRows.length,
      checkedInDaysCount: checkedInDaysCount,
      notebookCount: starredCount + pureCustomCount,
      userPlanCount: userPlanRows.length,
    );
  }

  /// Serializes this backup into a pretty-printed JSON document.
  String toJsonString() {
    const encoder = JsonEncoder.withIndent('  ');
    return encoder.convert({
      'format': backupFormatId,
      'schemaVersion': schemaVersion,
      'exportedAt': exportedAt.toUtc().toIso8601String(),
      'preferences': preferences.toJson(),
      'tables': {
        'word_progress': wordProgressRows,
        'daily_logs': dailyLogRows,
        'daily_study_logs': dailyStudyLogRows,
        'custom_words': customWordRows,
        'user_plans': userPlanRows,
      },
    });
  }

  /// Strictly validates and parses [jsonContent] into a [UserDataBackup].
  /// Throws [BackupValidationException] on syntax errors, unsupported schema
  /// versions, missing required tables, or corrupted row entries.
  static UserDataBackup parseAndValidate(String jsonContent) {
    final trimmed = jsonContent.trim();
    if (trimmed.isEmpty) {
      throw const BackupValidationException('备份文件内容为空');
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException {
      throw const BackupValidationException('备份文件不是有效的 JSON 格式');
    }

    if (decoded is! Map) {
      throw const BackupValidationException('备份文件顶层结构无效');
    }
    final root = Map<String, dynamic>.from(decoded);

    final format = root['format'];
    if (format != backupFormatId) {
      throw const BackupValidationException('不是 HakimiVocab 学习数据备份文件');
    }

    final rawSchemaVersion = root['schemaVersion'];
    if (rawSchemaVersion is! int) {
      throw const BackupValidationException('备份文件缺少有效的 schemaVersion');
    }
    if (rawSchemaVersion < 1 || rawSchemaVersion > currentSchemaVersion) {
      throw BackupValidationException(
        '不支持的备份格式版本 (v$rawSchemaVersion)，请先升级应用',
      );
    }

    final rawExportedAt = root['exportedAt'];
    final exportedAt = rawExportedAt is String
        ? (DateTime.tryParse(rawExportedAt)?.toUtc() ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true))
        : DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

    final rawPrefs = root['preferences'];
    if (rawPrefs != null && rawPrefs is! Map) {
      throw const BackupValidationException('备份文件中的偏好设置字段损坏');
    }
    final preferences = rawPrefs is Map
        ? UserDataBackupPreferences.fromJson(
            Map<String, dynamic>.from(rawPrefs),
          )
        : const UserDataBackupPreferences();

    final rawTables = root['tables'];
    if (rawTables is! Map) {
      throw const BackupValidationException('备份文件缺少 tables 数据区');
    }
    final tables = Map<String, dynamic>.from(rawTables);

    final wordProgressRows = _parseWordProgressRows(tables['word_progress']);
    final dailyLogRows = _parseDailyLogRows(tables['daily_logs']);
    final dailyStudyLogRows = _parseDailyStudyLogRows(
      tables['daily_study_logs'],
      fallbackDailyLogRows: dailyLogRows,
    );
    final customWordRows = _parseCustomWordRows(tables['custom_words']);
    final userPlanRows = _parseUserPlanRows(tables['user_plans']);

    return UserDataBackup(
      schemaVersion: rawSchemaVersion,
      exportedAt: exportedAt,
      preferences: preferences,
      wordProgressRows: List<Map<String, Object?>>.unmodifiable(
        wordProgressRows,
      ),
      dailyLogRows: List<Map<String, Object?>>.unmodifiable(dailyLogRows),
      dailyStudyLogRows: List<Map<String, Object?>>.unmodifiable(
        dailyStudyLogRows,
      ),
      customWordRows: List<Map<String, Object?>>.unmodifiable(customWordRows),
      userPlanRows: List<Map<String, Object?>>.unmodifiable(userPlanRows),
    );
  }

  static List<Map<String, Object?>> _parseWordProgressRows(Object? raw) {
    if (raw is! List) {
      throw const BackupValidationException('备份文件缺少 word_progress 表');
    }
    final epochIso =
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true).toIso8601String();
    final rows = <Map<String, Object?>>[];
    final seenWordIds = <int>{};

    for (var i = 0; i < raw.length; i++) {
      final item = raw[i];
      if (item is! Map) {
        throw BackupValidationException('word_progress 第 ${i + 1} 条记录损坏');
      }
      final map = Map<String, dynamic>.from(item);
      final wordId = _readOptionalInt(map['word_id']);
      if (wordId == null || wordId <= 0) {
        throw BackupValidationException(
          'word_progress 第 ${i + 1} 条记录缺少有效的 word_id',
        );
      }
      final rawStatus = (map['status'] as String?)?.trim();
      if (rawStatus == null || !_validStatusValues.contains(rawStatus)) {
        throw BackupValidationException(
          'word_progress 第 ${i + 1} 条记录包含无效的学习状态',
        );
      }
      final canonicalStatus = WordLearningStatus.fromDbValue(rawStatus).dbValue;
      final stability = _readDouble(map['stability'], defaultValue: 0.0);
      final difficulty = _readDouble(map['difficulty'], defaultValue: 0.0);
      final reps = (_readOptionalInt(map['reps']) ?? 0).clamp(0, 1000000);
      final lapses = (_readOptionalInt(map['lapses']) ?? 0).clamp(0, 1000000);
      final lapseCount =
          (_readOptionalInt(map['lapse_count']) ?? lapses).clamp(0, 1000000);
      final wrongCount =
          (_readOptionalInt(map['wrong_count']) ?? lapseCount).clamp(0, 1000000);
      final stage = (_readOptionalInt(map['stage']) ?? 0).clamp(0, 99);
      final isStarred = _readFlagInt(map['is_starred']);
      final updatedAtRaw = (map['updated_at'] as String?)?.trim();
      final dueDateRaw = (map['due_date'] as String?)?.trim();
      final learnedDateRaw = (map['learned_date'] as String?)?.trim();

      if (!seenWordIds.add(wordId)) {
        rows.removeWhere((r) => r['word_id'] == wordId);
      }
      rows.add({
        'word_id': wordId,
        'stability': stability,
        'difficulty': difficulty,
        'due_date': (dueDateRaw != null && dueDateRaw.isNotEmpty)
            ? dueDateRaw
            : null,
        'reps': reps,
        'lapses': lapses,
        'status': canonicalStatus,
        'is_starred': isStarred,
        'updated_at': (updatedAtRaw != null && updatedAtRaw.isNotEmpty)
            ? updatedAtRaw
            : epochIso,
        'stage': stage,
        'next_review_at': _readOptionalInt(map['next_review_at']),
        'learned_date': (learnedDateRaw != null && learnedDateRaw.isNotEmpty)
            ? learnedDateRaw
            : null,
        'last_reviewed_at': _readOptionalInt(map['last_reviewed_at']),
        'lapse_count': lapseCount,
        'wrong_count': wrongCount,
      });
    }
    return rows;
  }

  static List<Map<String, Object?>> _parseDailyLogRows(Object? raw) {
    if (raw is! List) {
      throw const BackupValidationException('备份文件缺少 daily_logs 表');
    }
    final rows = <Map<String, Object?>>[];
    final seenDates = <String>{};

    for (var i = 0; i < raw.length; i++) {
      final item = raw[i];
      if (item is! Map) {
        throw BackupValidationException('daily_logs 第 ${i + 1} 条记录损坏');
      }
      final map = Map<String, dynamic>.from(item);
      final dateStr = (map['date_str'] as String?)?.trim() ?? '';
      if (dateStr.isEmpty) {
        throw BackupValidationException(
          'daily_logs 第 ${i + 1} 条记录缺少有效的 date_str',
        );
      }

      if (!seenDates.add(dateStr)) {
        rows.removeWhere((r) => r['date_str'] == dateStr);
      }
      rows.add({
        'date_str': dateStr,
        'checked_in': _readFlagInt(map['checked_in']),
        'goal_reached': _readFlagInt(map['goal_reached']),
        'new_count':
            (_readOptionalInt(map['new_count']) ?? 0).clamp(0, 1000000),
        'review_count':
            (_readOptionalInt(map['review_count']) ?? 0).clamp(0, 1000000),
      });
    }
    return rows;
  }

  static List<Map<String, Object?>> _parseDailyStudyLogRows(
    Object? raw, {
    required List<Map<String, Object?>> fallbackDailyLogRows,
  }) {
    if (raw == null) {
      // Legacy v1 backup compatibility: backfill daily_study_logs from daily_logs.
      return [
        for (final row in fallbackDailyLogRows)
          {
            'date': row['date_str'],
            'learn_count':
                (_readOptionalInt(row['new_count']) ?? 0).clamp(0, 1000000),
            'review_count':
                (_readOptionalInt(row['review_count']) ?? 0).clamp(0, 1000000),
            'duration_seconds': 0,
          },
      ];
    }
    if (raw is! List) {
      throw const BackupValidationException('备份文件中的 daily_study_logs 表格式无效');
    }
    final rows = <Map<String, Object?>>[];
    final seenDates = <String>{};

    for (var i = 0; i < raw.length; i++) {
      final item = raw[i];
      if (item is! Map) {
        throw BackupValidationException('daily_study_logs 第 ${i + 1} 条记录损坏');
      }
      final map = Map<String, dynamic>.from(item);
      final dateStr = (map['date'] as String?)?.trim() ?? '';
      if (dateStr.isEmpty) {
        throw BackupValidationException(
          'daily_study_logs 第 ${i + 1} 条记录缺少有效的 date',
        );
      }

      if (!seenDates.add(dateStr)) {
        rows.removeWhere((r) => r['date'] == dateStr);
      }
      rows.add({
        'date': dateStr,
        'learn_count':
            (_readOptionalInt(map['learn_count']) ?? 0).clamp(0, 1000000),
        'review_count':
            (_readOptionalInt(map['review_count']) ?? 0).clamp(0, 1000000),
        'duration_seconds':
            (_readOptionalInt(map['duration_seconds']) ?? 0).clamp(0, 8640000),
      });
    }
    return rows;
  }

  static List<Map<String, Object?>> _parseCustomWordRows(Object? raw) {
    if (raw is! List) {
      throw const BackupValidationException('备份文件缺少 custom_words 表');
    }
    final epochIso =
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true).toIso8601String();
    final rows = <Map<String, Object?>>[];
    final seenWordLower = <String>{};

    for (var i = 0; i < raw.length; i++) {
      final item = raw[i];
      if (item is! Map) {
        throw BackupValidationException('custom_words 第 ${i + 1} 条记录损坏');
      }
      final map = Map<String, dynamic>.from(item);
      final word = (map['word'] as String?)?.trim() ?? '';
      if (word.isEmpty) {
        throw BackupValidationException(
          'custom_words 第 ${i + 1} 条记录缺少有效的 word',
        );
      }
      final rawLower = (map['word_lower'] as String?)?.trim().toLowerCase();
      final wordLower =
          (rawLower != null && rawLower.isNotEmpty)
              ? rawLower
              : word.toLowerCase();
      final id = _readOptionalInt(map['id']);
      final createdAtRaw = (map['created_at'] as String?)?.trim();
      final updatedAtRaw = (map['updated_at'] as String?)?.trim();

      if (!seenWordLower.add(wordLower)) {
        rows.removeWhere((r) => r['word_lower'] == wordLower);
      }
      rows.add({
        if (id != null && id > 0) 'id': id,
        'word': word,
        'word_lower': wordLower,
        'phonetic': (map['phonetic'] as String?) ?? '',
        'translation': (map['translation'] as String?) ?? '',
        'example_sentence': (map['example_sentence'] as String?) ?? '',
        'note': (map['note'] as String?) ?? '',
        'source_word_id': _readOptionalInt(map['source_word_id']),
        'created_at': (createdAtRaw != null && createdAtRaw.isNotEmpty)
            ? createdAtRaw
            : epochIso,
        'updated_at': (updatedAtRaw != null && updatedAtRaw.isNotEmpty)
            ? updatedAtRaw
            : epochIso,
      });
    }
    return rows;
  }

  static List<Map<String, Object?>> _parseUserPlanRows(Object? raw) {
    if (raw is! List) {
      throw const BackupValidationException('备份文件缺少 user_plans 表');
    }
    final epochIso =
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true).toIso8601String();
    final rows = <Map<String, Object?>>[];

    for (var i = 0; i < raw.length; i++) {
      final item = raw[i];
      if (item is! Map) {
        throw BackupValidationException('user_plans 第 ${i + 1} 条记录损坏');
      }
      final map = Map<String, dynamic>.from(item);
      final content = (map['content'] as String?)?.trim() ?? '';
      if (content.isEmpty) {
        throw BackupValidationException(
          'user_plans 第 ${i + 1} 条记录缺少有效的 content',
        );
      }
      final id = _readOptionalInt(map['id']);
      final createdAtRaw = (map['created_at'] as String?)?.trim();
      final completedAtRaw = (map['completed_at'] as String?)?.trim();

      rows.add({
        if (id != null && id > 0) 'id': id,
        'content': content,
        'is_completed': _readFlagInt(map['is_completed']),
        'created_at': (createdAtRaw != null && createdAtRaw.isNotEmpty)
            ? createdAtRaw
            : epochIso,
        'completed_at':
            (completedAtRaw != null && completedAtRaw.isNotEmpty)
                ? completedAtRaw
                : null,
      });
    }
    return rows;
  }
}

int? _readOptionalInt(Object? raw) {
  if (raw == null) return null;
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  if (raw is String) return int.tryParse(raw.trim());
  return null;
}

double _readDouble(Object? raw, {required double defaultValue}) {
  if (raw is double) return raw;
  if (raw is num) return raw.toDouble();
  if (raw is String) return double.tryParse(raw.trim()) ?? defaultValue;
  return defaultValue;
}

int _readFlagInt(Object? raw) {
  if (raw is bool) return raw ? 1 : 0;
  final asInt = _readOptionalInt(raw) ?? 0;
  return asInt != 0 ? 1 : 0;
}
