import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../models/user_data_models.dart';
import '../models/vocab_models.dart';
import '../theme/app_theme_pack.dart';
import '../utils/app_haptics.dart';
import 'study_engine.dart';
import 'study_session_persistence.dart';
import 'study_stats_service.dart';
import 'user_data_backup.dart';

/// Singleton database service managing:
/// 1. Read-only offline vocabulary database (`vocab.db`) copied from
///    `assets/db/vocab.db` on first launch or whenever `metadata.schema_version`
///    upgrades.
/// 2. Independent read-write user data database (`user_data.db`) storing
///    `word_progress`, `daily_logs`, `custom_words`, and `user_plans` so
///    dictionary updates never overwrite user learning history.
class DatabaseHelper {
  DatabaseHelper._();

  static final DatabaseHelper instance = DatabaseHelper._();

  static const String vocabAssetPath = 'assets/db/vocab.db';
  static const String vocabDbFileName = 'vocab.db';
  static const String userDbFileName = 'user_data.db';

  /// Expected schema version bundled in `assets/db/vocab.db` (`metadata.schema_version`).
  static const int expectedVocabSchemaVersion = 3;

  /// SQLite schema version of `user_data.db`.
  static const int userDbVersion = 4;

  static const String _prefVocabSchemaVersion = 'vocab_db_schema_version';
  static const String _prefVocabBuiltAt = 'vocab_db_built_at';
  static const String _prefLastCheckedAppBuild = 'vocab_db_last_app_build';
  static const String _prefSelectedBookId = 'hakimi_selected_book_id';
  static const String _prefNickname = 'hakimi_user_nickname';
  static const String _prefDailyNewGoal = 'hakimi_daily_new_goal';
  static const String _prefDailyReviewCap = 'hakimi_daily_review_cap';
  static const String _prefBookSortMode = 'hakimi_book_sort_mode';
  static const String _prefPronunciationAccent = 'hakimi_pronunciation_accent';
  static const String _prefHapticEnabled = 'hakimi_haptic_enabled';
  static const String _prefThemePackId = 'hakimi_theme_pack_id';
  static const String _prefShowCatTree = 'hakimi_show_cat_tree';
  static const String _prefVoicePackId = 'hakimi_voice_pack_id';

  /// Keys preserved when clearing user study data so app preferences & vocab
  /// asset sync metadata remain intact.
  static const Set<String> _preservedPreferenceKeys = {
    _prefVocabSchemaVersion,
    _prefVocabBuiltAt,
    _prefLastCheckedAppBuild,
    _prefSelectedBookId,
    _prefNickname,
    _prefDailyNewGoal,
    _prefDailyReviewCap,
    _prefBookSortMode,
    _prefPronunciationAccent,
    _prefHapticEnabled,
    _prefThemePackId,
    _prefShowCatTree,
    _prefVoicePackId,
  };

  /// Default active wordbook ID bound on first launch.
  static const String defaultBookId = 'cet46_core';

  /// Default user display nickname.
  static const String defaultNickname = UserPreferences.defaultNickname;

  /// Default daily new-word study goal.
  static const int defaultDailyNewGoal = UserPreferences.defaultDailyNewGoal;

  /// Default daily review cap.
  static const int defaultDailyReviewCap = UserPreferences.defaultDailyReviewCap;

  /// Default wordbook sort mode.
  static const BookSortMode defaultBookSortMode =
      UserPreferences.defaultBookSortMode;

  /// Default pronunciation accent preference (`'us'` or `'uk'`).
  static const PronunciationAccent defaultPronunciationAccent =
      UserPreferences.defaultPronunciationAccent;

  /// Default interactive haptic feedback toggle (disabled by default).
  static const bool defaultHapticEnabled =
      UserPreferences.defaultHapticEnabled;

  /// Default active visual theme pack identifier.
  static const String defaultThemePackId = UserPreferences.defaultThemePackId;

  /// Default study-screen sleeping cat tree companion visibility (enabled by default).
  static const bool defaultShowCatTree = UserPreferences.defaultShowCatTree;

  static const int _sqlChunkSize = 500;

  Database? _vocabDb;
  Database? _userDb;
  Future<void>? _initFuture;

  /// Ensures both `vocab.db` and `user_data.db` are initialized and ready.
  Future<void> initialize() {
    return _initFuture ??= _initializeInternal().catchError((Object error) {
      _initFuture = null;
      throw error;
    });
  }

  Future<Database> get vocabDatabase async {
    await initialize();
    return _vocabDb!;
  }

  Future<Database> get userDatabase async {
    await initialize();
    return _userDb!;
  }

  Future<void> _initializeInternal() async {
    final dbDir = await getDatabasesPath();
    await Directory(dbDir).create(recursive: true);

    final vocabPath = p.join(dbDir, vocabDbFileName);
    final userPath = p.join(dbDir, userDbFileName);

    await _syncVocabDatabaseFromAsset(vocabPath);

    _vocabDb = await openDatabase(
      vocabPath,
      readOnly: true,
    );

    _userDb = await openDatabase(
      userPath,
      version: userDbVersion,
      onCreate: _onCreateUserDb,
      onUpgrade: _onUpgradeUserDb,
      onOpen: _ensureUserDbLatestSchema,
    );
  }

  /// Copies `assets/db/vocab.db` to [vocabPath] on first launch or whenever
  /// `metadata.schema_version` (or `built_at` on app update) has upgraded.
  Future<void> _syncVocabDatabaseFromAsset(String vocabPath) async {
    final prefs = await SharedPreferences.getInstance();
    final localFile = File(vocabPath);
    final currentAppBuild = await _resolveAppBuildSignature();

    if (!await localFile.exists()) {
      await _copyAssetAtomically(vocabPath);
      await _recordSyncedVocabMetadata(vocabPath, prefs, currentAppBuild);
      return;
    }

    final localMeta = await _tryReadMetadataFromFile(vocabPath);
    final localSchemaVersion = localMeta?.schemaVersion ?? 0;

    // Force upgrade immediately if the local copy is corrupt or older than expected.
    if (localMeta == null || localSchemaVersion < expectedVocabSchemaVersion) {
      await _copyAssetAtomically(vocabPath);
      await _recordSyncedVocabMetadata(vocabPath, prefs, currentAppBuild);
      return;
    }

    // When the installed app build changes, inspect the bundled asset's
    // `metadata.schema_version` and `built_at` so future asset bumps auto-sync
    // even before the Dart constant is updated.
    final lastCheckedAppBuild = prefs.getString(_prefLastCheckedAppBuild);
    if (currentAppBuild != null && currentAppBuild != lastCheckedAppBuild) {
      final stagingPath = '$vocabPath.staging';
      try {
        await _writeAssetToFile(stagingPath);
        final bundledMeta = await _tryReadMetadataFromFile(stagingPath);
        final bundledSchemaVersion = bundledMeta?.schemaVersion ?? 0;
        final localBuiltAt =
            localMeta.builtAt.isNotEmpty ? localMeta.builtAt : (prefs.getString(_prefVocabBuiltAt) ?? '');
        final bundledBuiltAt = bundledMeta?.builtAt ?? '';

        final shouldReplace = bundledMeta != null &&
            (bundledSchemaVersion > localSchemaVersion ||
                (bundledSchemaVersion >= localSchemaVersion &&
                    bundledBuiltAt.isNotEmpty &&
                    bundledBuiltAt != localBuiltAt));

        if (shouldReplace) {
          await _replaceFile(stagingPath, vocabPath);
          await _recordSyncedVocabMetadata(vocabPath, prefs, currentAppBuild);
        } else {
          await _deleteFileIfExists(stagingPath);
          await prefs.setString(_prefLastCheckedAppBuild, currentAppBuild);
        }
      } catch (_) {
        await _deleteFileIfExists(stagingPath);
        rethrow;
      }
    }
  }

  Future<String?> _resolveAppBuildSignature() async {
    try {
      final info = await PackageInfo.fromPlatform();
      return '${info.version}+${info.buildNumber}';
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<void> _copyAssetAtomically(String targetPath) async {
    final tmpPath = '$targetPath.tmp';
    try {
      await _writeAssetToFile(tmpPath);
      await _replaceFile(tmpPath, targetPath);
    } catch (_) {
      await _deleteFileIfExists(tmpPath);
      rethrow;
    }
  }

  Future<void> _writeAssetToFile(String destinationPath) async {
    final data = await rootBundle.load(vocabAssetPath);
    final bytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    final file = File(destinationPath);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
  }

  Future<void> _replaceFile(String sourcePath, String targetPath) async {
    final targetFile = File(targetPath);
    if (await targetFile.exists()) {
      await targetFile.delete();
    }
    await File(sourcePath).rename(targetPath);
  }

  Future<void> _deleteFileIfExists(String path) async {
    final file = File(path);
    if (await file.exists()) {
      await file.delete();
    }
  }

  Future<VocabMetadata?> _tryReadMetadataFromFile(String dbPath) async {
    Database? db;
    try {
      db = await openDatabase(dbPath, readOnly: true);
      final rows = await db.query('metadata', columns: ['key', 'value']);
      if (rows.isEmpty) return null;
      return VocabMetadata.fromRows(rows);
    } on DatabaseException {
      return null;
    } finally {
      await db?.close();
    }
  }

  Future<void> _recordSyncedVocabMetadata(
    String vocabPath,
    SharedPreferences prefs,
    String? appBuild,
  ) async {
    final meta = await _tryReadMetadataFromFile(vocabPath);
    if (meta != null) {
      await prefs.setInt(_prefVocabSchemaVersion, meta.schemaVersion);
      await prefs.setString(_prefVocabBuiltAt, meta.builtAt);
    }
    if (appBuild != null) {
      await prefs.setString(_prefLastCheckedAppBuild, appBuild);
    }
  }

  Future<void> _onCreateUserDb(Database db, int version) async {
    await db.execute('''
      CREATE TABLE word_progress (
        word_id INTEGER PRIMARY KEY,
        stability REAL NOT NULL DEFAULT 0.0,
        difficulty REAL NOT NULL DEFAULT 0.0,
        due_date TEXT,
        reps INTEGER NOT NULL DEFAULT 0,
        lapses INTEGER NOT NULL DEFAULT 0,
        status TEXT NOT NULL DEFAULT '未学'
          CHECK (status IN ('未学', '学习中', '已掌握', '已斩')),
        is_starred INTEGER NOT NULL DEFAULT 0,
        updated_at TEXT NOT NULL,
        stage INTEGER NOT NULL DEFAULT 0,
        next_review_at INTEGER,
        learned_date TEXT,
        last_reviewed_at INTEGER,
        lapse_count INTEGER NOT NULL DEFAULT 0,
        wrong_count INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await db.execute(
      'CREATE INDEX idx_word_progress_status_due '
      'ON word_progress(status, due_date)',
    );
    await db.execute(
      'CREATE INDEX idx_word_progress_starred '
      'ON word_progress(is_starred, updated_at)',
    );
    await db.execute(
      'CREATE INDEX idx_word_progress_review_queue '
      'ON word_progress(status, next_review_at, stage)',
    );
    await db.execute(
      'CREATE INDEX idx_word_progress_learned_date '
      'ON word_progress(learned_date)',
    );
    await db.execute(
      'CREATE INDEX idx_word_progress_wrong_count '
      'ON word_progress(wrong_count DESC, updated_at DESC)',
    );

    await db.execute('''
      CREATE TABLE daily_logs (
        date_str TEXT PRIMARY KEY,
        checked_in INTEGER NOT NULL DEFAULT 0,
        goal_reached INTEGER NOT NULL DEFAULT 0,
        new_count INTEGER NOT NULL DEFAULT 0,
        review_count INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await _createDailyStudyLogsTable(db);

    await db.execute('''
      CREATE TABLE custom_words (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        word TEXT NOT NULL,
        word_lower TEXT NOT NULL UNIQUE,
        phonetic TEXT NOT NULL DEFAULT '',
        translation TEXT NOT NULL DEFAULT '',
        example_sentence TEXT NOT NULL DEFAULT '',
        note TEXT NOT NULL DEFAULT '',
        source_word_id INTEGER,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute(
      'CREATE INDEX idx_custom_words_updated '
      'ON custom_words(updated_at DESC)',
    );

    await _createUserPlansTable(db);
  }

  Future<void> _onUpgradeUserDb(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    // Strictly additive, lossless migrations preserving all existing user tables.
    if (oldVersion < 2) {
      await _createUserPlansTable(db);
    }
    if (oldVersion < 3) {
      await _ensureWordProgressV3Schema(db);
    }
    if (oldVersion < 4) {
      await _ensureUserDbV4Schema(db);
    }
  }

  Future<void> _ensureUserDbLatestSchema(Database db) async {
    await _ensureWordProgressV3Schema(db);
    await _ensureUserDbV4Schema(db);
  }

  Future<void> _createDailyStudyLogsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS daily_study_logs (
        date TEXT PRIMARY KEY,
        learn_count INTEGER NOT NULL DEFAULT 0,
        review_count INTEGER NOT NULL DEFAULT 0,
        duration_seconds INTEGER NOT NULL DEFAULT 0
      )
    ''');
  }

  /// Non-destructively ensures v0.6.0 schema additions (`daily_study_logs`
  /// table and `word_progress.wrong_count` column) exist without wiping data.
  Future<void> _ensureUserDbV4Schema(Database db) async {
    final tableInfo = await db.rawQuery('PRAGMA table_info(word_progress)');
    if (tableInfo.isNotEmpty) {
      final existingCols = <String>{
        for (final row in tableInfo)
          if (row['name'] is String) (row['name'] as String).toLowerCase(),
      };
      if (!existingCols.contains('wrong_count')) {
        await db.execute(
          'ALTER TABLE word_progress ADD COLUMN wrong_count INTEGER NOT NULL DEFAULT 0',
        );
        await db.execute(
          'UPDATE word_progress SET wrong_count = lapse_count '
          'WHERE wrong_count = 0 AND lapse_count > 0',
        );
      }
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_word_progress_wrong_count '
        'ON word_progress(wrong_count DESC, updated_at DESC)',
      );
    }

    final existingStudyTable = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'daily_study_logs'",
    );
    final existedBefore = existingStudyTable.isNotEmpty;
    await _createDailyStudyLogsTable(db);

    if (!existedBefore) {
      await db.execute('''
        INSERT OR IGNORE INTO daily_study_logs (
          date, learn_count, review_count, duration_seconds
        )
        SELECT date_str, new_count, review_count, 0
        FROM daily_logs
      ''');
    }
  }

  /// Non-destructively verifies and adds v0.4.0 spaced-repetition columns to
  /// `word_progress` via `ALTER TABLE ADD COLUMN`, backfilling legacy rows
  /// without ever dropping or recreating user tables.
  Future<void> _ensureWordProgressV3Schema(Database db) async {
    final tableInfo = await db.rawQuery('PRAGMA table_info(word_progress)');
    if (tableInfo.isEmpty) return;

    final existingCols = <String>{
      for (final row in tableInfo)
        if (row['name'] is String) (row['name'] as String).toLowerCase(),
    };

    var addedAnyColumn = false;
    final requiredColumns = <String, String>{
      'stage': 'INTEGER NOT NULL DEFAULT 0',
      'next_review_at': 'INTEGER',
      'learned_date': 'TEXT',
      'last_reviewed_at': 'INTEGER',
      'lapse_count': 'INTEGER NOT NULL DEFAULT 0',
    };

    for (final entry in requiredColumns.entries) {
      if (!existingCols.contains(entry.key)) {
        await db.execute(
          'ALTER TABLE word_progress ADD COLUMN ${entry.key} ${entry.value}',
        );
        addedAnyColumn = true;
      }
    }

    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_word_progress_review_queue '
      'ON word_progress(status, next_review_at, stage)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_word_progress_learned_date '
      'ON word_progress(learned_date)',
    );

    if (addedAnyColumn) {
      await _backfillLegacyWordProgressRows(db);
    }
  }

  Future<void> _backfillLegacyWordProgressRows(Database db) async {
    await db.execute(
      'UPDATE word_progress SET lapse_count = lapses '
      'WHERE lapse_count = 0 AND lapses > 0',
    );
    await db.execute(
      "UPDATE word_progress SET stage = 1 "
      "WHERE status = '${WordLearningStatus.learning.dbValue}' AND stage = 0",
    );
    await db.execute(
      "UPDATE word_progress SET stage = ${SpacedRepetitionScheduler.masteredStageThreshold} "
      "WHERE status IN ('${WordLearningStatus.mastered.dbValue}', '${WordLearningStatus.slashed.dbValue}') "
      "AND stage = 0",
    );

    final legacyDueRows = await db.query(
      'word_progress',
      columns: ['word_id', 'due_date'],
      where: 'due_date IS NOT NULL AND next_review_at IS NULL',
    );
    if (legacyDueRows.isEmpty) return;

    final batch = db.batch();
    for (final row in legacyDueRows) {
      final wordId = row['word_id'] as int?;
      final dueRaw = row['due_date'] as String?;
      if (wordId == null || dueRaw == null || dueRaw.trim().isEmpty) continue;
      final parsed = DateTime.tryParse(dueRaw.trim());
      if (parsed == null) continue;
      batch.update(
        'word_progress',
        {'next_review_at': parsed.toUtc().millisecondsSinceEpoch},
        where: 'word_id = ?',
        whereArgs: [wordId],
      );
    }
    await batch.commit(noResult: true);
  }

  Future<void> _createUserPlansTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS user_plans (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        content TEXT NOT NULL,
        is_completed INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        completed_at TEXT
      )
    ''');

    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_user_plans_status_completed '
      'ON user_plans(is_completed, completed_at DESC, id DESC)',
    );
  }

  /// Closes both open SQLite handles.
  Future<void> close() async {
    await _vocabDb?.close();
    await _userDb?.close();
    _vocabDb = null;
    _userDb = null;
    _initFuture = null;
  }

  // ===========================================================================
  // Read-only vocabulary queries (`vocab.db`: metadata, books, book_words, words)
  // ===========================================================================

  /// Reads all entries from `metadata`.
  Future<VocabMetadata> getMetadata() async {
    final db = await vocabDatabase;
    final rows = await db.query('metadata', columns: ['key', 'value']);
    return VocabMetadata.fromRows(rows);
  }

  /// Reads integer `metadata.schema_version`.
  Future<int> getVocabSchemaVersion() async {
    final meta = await getMetadata();
    return meta.schemaVersion;
  }

  /// Lists all books ordered by `sort_order ASC`, optionally filtered by [category].
  Future<List<VocabBook>> getAllBooks({String? category}) async {
    final db = await vocabDatabase;
    final rows = await db.query(
      'books',
      where: category != null ? 'category = ?' : null,
      whereArgs: category != null ? [category] : null,
      orderBy: 'sort_order ASC',
    );
    return rows.map(VocabBook.fromMap).toList(growable: false);
  }

  /// Fetches a single wordbook by [bookId] (e.g. `'cet46_core'`, `'cet4'`, `'cet6'`).
  Future<VocabBook?> getBookById(String bookId) async {
    final db = await vocabDatabase;
    final rows = await db.query(
      'books',
      where: 'id = ?',
      whereArgs: [bookId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return VocabBook.fromMap(rows.first);
  }

  /// Fetches a single word by primary key `words.id`.
  Future<WordEntry?> getWordById(int wordId) async {
    final db = await vocabDatabase;
    final rows = await db.query(
      'words',
      where: 'id = ?',
      whereArgs: [wordId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return WordEntry.fromMap(rows.first);
  }

  /// Exact case-insensitive lookup by `words.word_lower`.
  Future<WordEntry?> getWordByText(String word) async {
    final normalized = word.trim().toLowerCase();
    if (normalized.isEmpty) return null;
    final db = await vocabDatabase;
    final rows = await db.query(
      'words',
      where: 'word_lower = ?',
      whereArgs: [normalized],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return WordEntry.fromMap(rows.first);
  }

  /// Batch-fetches words by [wordIds], preserving the requested order.
  Future<List<WordEntry>> getWordsByIds(List<int> wordIds) async {
    if (wordIds.isEmpty) return const [];
    final db = await vocabDatabase;
    final byId = <int, WordEntry>{};

    for (var i = 0; i < wordIds.length; i += _sqlChunkSize) {
      final chunk = wordIds.sublist(
        i,
        (i + _sqlChunkSize).clamp(0, wordIds.length),
      );
      final placeholders = List.filled(chunk.length, '?').join(',');
      final rows = await db.query(
        'words',
        where: 'id IN ($placeholders)',
        whereArgs: chunk,
      );
      for (final row in rows) {
        final entry = WordEntry.fromMap(row);
        byId[entry.id] = entry;
      }
    }

    return [
      for (final id in wordIds)
        if (byId.containsKey(id)) byId[id]!,
    ];
  }

  /// Paginated words belonging to [bookId], ordered by `book_words.word_rank ASC`.
  Future<List<WordEntry>> getBookWords(
    String bookId, {
    int limit = 50,
    int offset = 0,
  }) async {
    final db = await vocabDatabase;
    final rows = await db.rawQuery(
      '''
      SELECT w.*, bw.word_rank
      FROM book_words bw
      INNER JOIN words w ON w.id = bw.word_id
      WHERE bw.book_id = ?
      ORDER BY bw.word_rank ASC
      LIMIT ? OFFSET ?
      ''',
      [bookId, limit, offset],
    );
    return rows.map(WordEntry.fromMap).toList(growable: false);
  }

  /// Returns all `word_id`s in [bookId] ordered by `word_rank ASC`.
  Future<List<int>> getBookWordIds(String bookId) async {
    final db = await vocabDatabase;
    final rows = await db.query(
      'book_words',
      columns: ['word_id'],
      where: 'book_id = ?',
      whereArgs: [bookId],
      orderBy: 'word_rank ASC',
    );
    return rows.map((r) => r['word_id'] as int).toList(growable: false);
  }

  /// Searches English headwords (exact/prefix prioritized) and Chinese translations.
  Future<List<WordEntry>> searchWords(String query, {int limit = 30}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];

    final db = await vocabDatabase;
    final lower = trimmed.toLowerCase();
    final isAsciiEnglish = RegExp(r"^[a-zA-Z\-\s']+$").hasMatch(trimmed);

    if (isAsciiEnglish) {
      final rows = await db.rawQuery(
        '''
        SELECT *
        FROM words
        WHERE word_lower LIKE ?
        ORDER BY
          CASE WHEN word_lower = ? THEN 0 ELSE 1 END,
          LENGTH(word_lower) ASC,
          CASE WHEN frq > 0 THEN frq ELSE 999999 END ASC
        LIMIT ?
        ''',
        ['$lower%', lower, limit],
      );
      return rows.map(WordEntry.fromMap).toList(growable: false);
    }

    final rows = await db.query(
      'words',
      where: 'translation LIKE ? OR word_lower LIKE ?',
      whereArgs: ['%$trimmed%', '%$lower%'],
      orderBy: 'CASE WHEN frq > 0 THEN frq ELSE 999999 END ASC',
      limit: limit,
    );
    return rows.map(WordEntry.fromMap).toList(growable: false);
  }

  /// Fallback random distractors when a word's precomputed `distractors_json` is empty.
  Future<List<WordDistractor>> getRandomDistractors(
    int excludeWordId, {
    String? bookId,
    int count = 3,
  }) async {
    final db = await vocabDatabase;
    final List<Map<String, Object?>> rows;
    if (bookId != null && bookId.isNotEmpty) {
      rows = await db.rawQuery(
        '''
        SELECT w.word, w.translation, w.definition
        FROM book_words bw
        INNER JOIN words w ON w.id = bw.word_id
        WHERE bw.book_id = ?
          AND w.id != ?
          AND (w.translation != '' OR w.definition != '')
        ORDER BY RANDOM()
        LIMIT ?
        ''',
        [bookId, excludeWordId, count],
      );
    } else {
      rows = await db.rawQuery(
        '''
        SELECT word, translation, definition
        FROM words
        WHERE id != ?
          AND (translation != '' OR definition != '')
        ORDER BY RANDOM()
        LIMIT ?
        ''',
        [excludeWordId, count],
      );
    }

    return rows.map((row) {
      final trans = (row['translation'] as String?) ?? '';
      final defn = (row['definition'] as String?) ?? '';
      final brief = trans.isNotEmpty
          ? trans.split('\n').first.trim()
          : defn.split('\n').first.trim();
      return WordDistractor(
        word: (row['word'] as String?) ?? '',
        translation: brief,
      );
    }).toList(growable: false);
  }

  // ===========================================================================
  // User learning progress (`user_data.db` -> `word_progress`)
  // ===========================================================================

  Future<WordProgress?> getWordProgress(int wordId) async {
    final db = await userDatabase;
    final rows = await db.query(
      'word_progress',
      where: 'word_id = ?',
      whereArgs: [wordId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return WordProgress.fromMap(rows.first);
  }

  Future<Map<int, WordProgress>> getWordProgressMap(List<int> wordIds) async {
    if (wordIds.isEmpty) return const {};
    final db = await userDatabase;
    final result = <int, WordProgress>{};

    for (var i = 0; i < wordIds.length; i += _sqlChunkSize) {
      final chunk = wordIds.sublist(
        i,
        (i + _sqlChunkSize).clamp(0, wordIds.length),
      );
      final placeholders = List.filled(chunk.length, '?').join(',');
      final rows = await db.query(
        'word_progress',
        where: 'word_id IN ($placeholders)',
        whereArgs: chunk,
      );
      for (final row in rows) {
        final progress = WordProgress.fromMap(row);
        result[progress.wordId] = progress;
      }
    }
    return result;
  }

  Future<void> upsertWordProgress(WordProgress progress) async {
    final db = await userDatabase;
    await db.insert(
      'word_progress',
      progress.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> setWordStarred(int wordId, bool isStarred) async {
    final now = DateTime.now().toUtc();
    final existing = await getWordProgress(wordId);
    final updated = existing != null
        ? existing.copyWith(isStarred: isStarred, updatedAt: now)
        : WordProgress(
            wordId: wordId,
            isStarred: isStarred,
            updatedAt: now,
          );
    await upsertWordProgress(updated);
  }

  Future<void> setWordStatus(int wordId, WordLearningStatus status) async {
    final now = DateTime.now().toUtc();
    final existing = await getWordProgress(wordId);
    final updated = existing != null
        ? existing.copyWith(status: status, updatedAt: now)
        : WordProgress(
            wordId: wordId,
            status: status,
            updatedAt: now,
          );
    await upsertWordProgress(updated);
  }

  /// Fetches random words from [bookId] with non-empty translations for
  /// offline 4-option distractor backfilling.
  Future<List<WordEntry>> getRandomBookWords(
    String bookId, {
    int limit = 60,
  }) async {
    if (limit <= 0) return const [];
    final db = await vocabDatabase;
    final rows = await db.rawQuery(
      '''
      SELECT w.*, bw.word_rank
      FROM book_words bw
      INNER JOIN words w ON w.id = bw.word_id
      WHERE bw.book_id = ?
        AND (w.translation != '' OR w.definition != '')
      ORDER BY RANDOM()
      LIMIT ?
      ''',
      [bookId, limit],
    );
    return rows.map(WordEntry.fromMap).toList(growable: false);
  }

  /// Queries words currently in `'学习中'` or `'已掌握'` state whose
  /// `next_review_at` is due today (`< tomorrow 00:00`) and not newly learned today,
  /// ordered by most overdue first then lowest stage first.
  Future<List<WordProgress>> getDueWordProgress({
    DateTime? now,
    int? limit,
  }) async {
    final db = await userDatabase;
    final effectiveNow = now ?? DateTime.now();
    final todayStr = formatDateStr(effectiveNow);
    final tomorrowMidnightMs = SpacedRepetitionScheduler
        .nextMidnightAfterDays(effectiveNow, 1)
        .toUtc()
        .millisecondsSinceEpoch;
    final rows = await db.query(
      'word_progress',
      where: 'status IN (?, ?) '
          'AND next_review_at IS NOT NULL '
          'AND next_review_at < ? '
          'AND (learned_date IS NULL OR learned_date != ?)',
      whereArgs: [
        WordLearningStatus.learning.dbValue,
        WordLearningStatus.mastered.dbValue,
        tomorrowMidnightMs,
        todayStr,
      ],
      orderBy: 'next_review_at ASC, stage ASC, word_id ASC',
      limit: limit,
    );
    return rows.map(WordProgress.fromMap).toList(growable: false);
  }

  /// Fetches today's remaining new-word learning queue for [bookId] in `word_rank`
  /// order after deducting words already learned today in [bookId], together with
  /// a same-book fallback distractor pool.
  Future<LearnQueueBatch> fetchTodayLearnQueue(
    String bookId,
    int dailyNewGoal, {
    DateTime? now,
    int fallbackPoolSize = 60,
  }) async {
    final effectiveNow = now ?? DateTime.now();
    final todayStr = formatDateStr(effectiveNow);
    final safeGoal = math.max(0, dailyNewGoal);
    final allBookWordIds = await getBookWordIds(bookId);
    if (allBookWordIds.isEmpty) {
      return LearnQueueBatch(
        bookId: bookId,
        dailyNewGoal: safeGoal,
        learnedTodayInBook: 0,
        remainingGoalCount: safeGoal,
        words: const [],
        fallbackDistractorPool: const [],
      );
    }

    final progressMap = await getWordProgressMap(allBookWordIds);
    var learnedTodayInBook = 0;
    for (final id in allBookWordIds) {
      final progress = progressMap[id];
      if (progress != null &&
          progress.status != WordLearningStatus.unlearned &&
          progress.learnedDate == todayStr) {
        learnedTodayInBook++;
      }
    }

    final remainingGoalCount = math.max(0, safeGoal - learnedTodayInBook);
    final targetIds = <int>[];
    if (remainingGoalCount > 0) {
      for (final id in allBookWordIds) {
        final progress = progressMap[id];
        if (progress == null ||
            progress.status == WordLearningStatus.unlearned) {
          targetIds.add(id);
          if (targetIds.length >= remainingGoalCount) break;
        }
      }
    }

    final words = await getWordsByIds(targetIds);
    final fallbackPool = words.isEmpty
        ? const <WordEntry>[]
        : await getRandomBookWords(bookId, limit: fallbackPoolSize);

    return LearnQueueBatch(
      bookId: bookId,
      dailyNewGoal: safeGoal,
      learnedTodayInBook: learnedTodayInBook,
      remainingGoalCount: remainingGoalCount,
      words: List<WordEntry>.unmodifiable(words),
      fallbackDistractorPool: List<WordEntry>.unmodifiable(fallbackPool),
    );
  }

  /// Fetches today's due review queue for [bookId], excluding words newly learned
  /// today, strictly ordered by most overdue first then lowest stage first, and
  /// truncated by [dailyReviewCap] (accounting for reviews already completed today).
  Future<ReviewQueueBatch> fetchTodayReviewQueue(
    String bookId,
    int dailyReviewCap, {
    DateTime? now,
    int fallbackPoolSize = 40,
  }) async {
    final effectiveNow = now ?? DateTime.now();
    final todayStr = formatDateStr(effectiveNow);
    final safeCap = math.max(0, dailyReviewCap);
    final allBookWordIds = await getBookWordIds(bookId);
    final todayLog = await getDailyLog(todayStr);
    final reviewedTodayCount = todayLog?.reviewCount ?? 0;

    if (allBookWordIds.isEmpty) {
      return ReviewQueueBatch(
        bookId: bookId,
        dailyReviewCap: safeCap,
        reviewedTodayCount: reviewedTodayCount,
        totalDueCount: 0,
        items: const [],
        deferredCount: 0,
      );
    }

    final progressMap = await getWordProgressMap(allBookWordIds);
    final prioritized = SpacedRepetitionScheduler.prioritizeDueReviews(
      progressMap.values,
      now: effectiveNow,
      dailyReviewCap: safeCap,
      alreadyReviewedToday: reviewedTodayCount,
    );

    final selectedIds = prioritized.items
        .map((p) => p.wordId)
        .toList(growable: false);
    final fetchedWords = await getWordsByIds(selectedIds);
    final wordsById = <int, WordEntry>{
      for (final entry in fetchedWords) entry.id: entry,
    };

    final queueItems = <ReviewQueueItem>[
      for (final progress in prioritized.items)
        if (wordsById.containsKey(progress.wordId))
          ReviewQueueItem(
            word: wordsById[progress.wordId]!,
            progress: progress,
          ),
    ];

    final fallbackPool = queueItems.isEmpty
        ? const <WordEntry>[]
        : await getRandomBookWords(bookId, limit: fallbackPoolSize);

    return ReviewQueueBatch(
      bookId: bookId,
      dailyReviewCap: safeCap,
      reviewedTodayCount: reviewedTodayCount,
      totalDueCount: prioritized.totalDueCount,
      items: List<ReviewQueueItem>.unmodifiable(queueItems),
      deferredCount: prioritized.deferredCount,
      fallbackDistractorPool: List<WordEntry>.unmodifiable(fallbackPool),
    );
  }

  /// Persists completion of a newly learned word (Stage 3 cleared):
  /// sets `status = learning`, `stage = 1`, `next_review_at = tomorrow 00:00`,
  /// `learned_date = today`, and updates `daily_logs` compatibly with check-ins.
  Future<WordProgress> completeNewWordLearn(
    int wordId, {
    DateTime? now,
  }) async {
    final effectiveNow = now ?? DateTime.now();
    final todayStr = formatDateStr(effectiveNow);
    final dailyNewGoal = await getDailyNewGoal();
    final db = await userDatabase;

    return db.transaction((txn) async {
      final rows = await txn.query(
        'word_progress',
        where: 'word_id = ?',
        whereArgs: [wordId],
        limit: 1,
      );
      final existing = rows.isEmpty ? null : WordProgress.fromMap(rows.first);
      final wasUnlearned =
          existing == null || existing.status == WordLearningStatus.unlearned;

      final updated = SpacedRepetitionScheduler.completeNewWord(
        wordId: wordId,
        existing: existing,
        now: effectiveNow,
      );
      await txn.insert(
        'word_progress',
        updated.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

      if (wasUnlearned) {
        await _incrementDailyLogInTxn(
          txn,
          todayStr,
          addNew: 1,
          dailyNewGoal: dailyNewGoal,
        );
      }

      return updated;
    });
  }

  /// Persists one-tap mastery ("太简单 / 斩掉"):
  /// sets `status = mastered`, `stage = 6`, `next_review_at = +30 days 00:00`,
  /// and synchronizes `daily_logs` counters and check-in compatibility.
  Future<WordProgress> markWordMastered(
    int wordId, {
    DateTime? now,
  }) async {
    final effectiveNow = now ?? DateTime.now();
    final todayStr = formatDateStr(effectiveNow);
    final dailyNewGoal = await getDailyNewGoal();
    final db = await userDatabase;

    return db.transaction((txn) async {
      final rows = await txn.query(
        'word_progress',
        where: 'word_id = ?',
        whereArgs: [wordId],
        limit: 1,
      );
      final existing = rows.isEmpty ? null : WordProgress.fromMap(rows.first);
      final wasUnlearned =
          existing == null || existing.status == WordLearningStatus.unlearned;
      final wasDueReview = existing != null &&
          SpacedRepetitionScheduler.isDueForReview(existing, now: effectiveNow);

      final updated = SpacedRepetitionScheduler.markMastered(
        wordId: wordId,
        existing: existing,
        now: effectiveNow,
      );
      await txn.insert(
        'word_progress',
        updated.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

      if (wasUnlearned) {
        await _incrementDailyLogInTxn(
          txn,
          todayStr,
          addNew: 1,
          dailyNewGoal: dailyNewGoal,
        );
      } else if (wasDueReview) {
        await _incrementDailyLogInTxn(
          txn,
          todayStr,
          addReview: 1,
          dailyNewGoal: dailyNewGoal,
        );
      }

      return updated;
    });
  }

  /// Persists a spaced-repetition review rating (`know` / `vague` / `forgot`)
  /// and updates `daily_logs.review_count` atomically.
  Future<ReviewScheduleOutcome> submitWordReview(
    int wordId,
    ReviewRating rating, {
    DateTime? now,
  }) async {
    final effectiveNow = now ?? DateTime.now();
    final todayStr = formatDateStr(effectiveNow);
    final dailyNewGoal = await getDailyNewGoal();
    final db = await userDatabase;

    return db.transaction((txn) async {
      final rows = await txn.query(
        'word_progress',
        where: 'word_id = ?',
        whereArgs: [wordId],
        limit: 1,
      );
      final existing = rows.isNotEmpty
          ? WordProgress.fromMap(rows.first)
          : WordProgress(
              wordId: wordId,
              stage: SpacedRepetitionScheduler.minStage,
              status: WordLearningStatus.learning,
              updatedAt: effectiveNow.toUtc(),
            );

      final outcome = SpacedRepetitionScheduler.scheduleReview(
        current: existing,
        rating: rating,
        now: effectiveNow,
      );
      await txn.insert(
        'word_progress',
        outcome.progress.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

      await _incrementDailyLogInTxn(
        txn,
        todayStr,
        addReview: 1,
        dailyNewGoal: dailyNewGoal,
      );

      return outcome;
    });
  }

  Future<DailyLog> _incrementDailyLogInTxn(
    Transaction txn,
    String dateStr, {
    int addNew = 0,
    int addReview = 0,
    required int dailyNewGoal,
  }) async {
    final rows = await txn.query(
      'daily_logs',
      where: 'date_str = ?',
      whereArgs: [dateStr],
      limit: 1,
    );
    final existing = rows.isEmpty
        ? DailyLog(dateStr: dateStr)
        : DailyLog.fromMap(rows.first);
    final nextNewCount = existing.newCount + addNew;
    final nextReviewCount = existing.reviewCount + addReview;
    final nextGoalReached =
        existing.goalReached || (dailyNewGoal > 0 && nextNewCount >= dailyNewGoal);
    final updated = existing.copyWith(
      newCount: nextNewCount,
      reviewCount: nextReviewCount,
      checkedIn: true,
      goalReached: nextGoalReached,
    );
    await txn.insert(
      'daily_logs',
      updated.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );

    if (addNew != 0 || addReview != 0) {
      await _upsertDailyStudyLogInTxn(
        txn,
        dateStr,
        addLearn: addNew,
        addReview: addReview,
      );
    }
    return updated;
  }

  Future<DailyStudyLog> _upsertDailyStudyLogInTxn(
    Transaction txn,
    String dateStr, {
    int addLearn = 0,
    int addReview = 0,
    int addDurationSeconds = 0,
  }) async {
    final rows = await txn.query(
      'daily_study_logs',
      where: 'date = ?',
      whereArgs: [dateStr],
      limit: 1,
    );
    final existing = rows.isEmpty
        ? DailyStudyLog(date: dateStr)
        : DailyStudyLog.fromMap(rows.first);
    final updated = DailyStudyLog(
      date: dateStr,
      learnCount: math.max(0, existing.learnCount + addLearn),
      reviewCount: math.max(0, existing.reviewCount + addReview),
      durationSeconds: math.max(0, existing.durationSeconds + addDurationSeconds),
    );
    await txn.insert(
      'daily_study_logs',
      updated.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return updated;
  }

  /// Accumulates foreground study [seconds] into today's `daily_study_logs` row.
  Future<DailyStudyLog> addDailyStudyDuration(
    int seconds, {
    DateTime? now,
  }) async {
    final effectiveNow = now ?? DateTime.now();
    final dateStr = formatDateStr(effectiveNow);
    if (seconds <= 0) {
      final db = await userDatabase;
      final rows = await db.query(
        'daily_study_logs',
        where: 'date = ?',
        whereArgs: [dateStr],
        limit: 1,
      );
      return rows.isEmpty
          ? DailyStudyLog(date: dateStr)
          : DailyStudyLog.fromMap(rows.first);
    }
    final db = await userDatabase;
    return db.transaction(
      (txn) => _upsertDailyStudyLogInTxn(
        txn,
        dateStr,
        addDurationSeconds: seconds,
      ),
    );
  }

  /// Increments `word_progress.wrong_count` for [wordId] when the user misses
  /// a word or chooses "不认识 / 模糊 / 看答案 / 记错了" in Learn or Review.
  Future<void> incrementWordWrongCount(
    int wordId, {
    DateTime? now,
  }) async {
    final effectiveNow = (now ?? DateTime.now()).toUtc();
    final db = await userDatabase;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'word_progress',
        where: 'word_id = ?',
        whereArgs: [wordId],
        limit: 1,
      );
      if (rows.isEmpty) {
        final created = WordProgress(
          wordId: wordId,
          status: WordLearningStatus.unlearned,
          wrongCount: 1,
          updatedAt: effectiveNow,
        );
        await txn.insert(
          'word_progress',
          created.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      } else {
        final existing = WordProgress.fromMap(rows.first);
        final updated = existing.copyWith(
          wrongCount: existing.wrongCount + 1,
          updatedAt: effectiveNow,
        );
        await txn.insert(
          'word_progress',
          updated.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  /// Queries `daily_study_logs` rows within `[startDate, endDate]` (inclusive,
  /// `yyyy-MM-dd` ascending).
  Future<List<DailyStudyLog>> getDailyStudyLogsRange(
    String startDate,
    String endDate,
  ) async {
    final db = await userDatabase;
    final rows = await db.query(
      'daily_study_logs',
      where: 'date >= ? AND date <= ?',
      whereArgs: [startDate, endDate],
      orderBy: 'date ASC',
    );
    return rows.map(DailyStudyLog.fromMap).toList(growable: false);
  }

  /// Computes today & cumulative study overview metrics while honoring
  /// historical `word_progress` learned rows so cumulative counts never reset.
  Future<StudyStatsSummary> getStudyStatsSummary({DateTime? now}) async {
    final effectiveNow = now ?? DateTime.now();
    final todayStr = formatDateStr(effectiveNow);
    final db = await userDatabase;

    final results = await Future.wait<Object?>([
      db.query(
        'daily_study_logs',
        where: 'date = ?',
        whereArgs: [todayStr],
        limit: 1,
      ),
      getDailyLog(todayStr),
      db.rawQuery(
        'SELECT COALESCE(SUM(learn_count), 0) AS learn_sum, '
        'COALESCE(SUM(duration_seconds), 0) AS duration_sum '
        'FROM daily_study_logs',
      ),
      db.rawQuery(
        'SELECT COUNT(*) AS cnt FROM word_progress WHERE status != ?',
        [WordLearningStatus.unlearned.dbValue],
      ),
      getCheckedInStreak(today: effectiveNow),
      getTotalCheckedInDays(),
    ]);

    final todayStudyRows = results[0] as List<Map<String, Object?>>;
    final todayStudyLog = todayStudyRows.isEmpty
        ? DailyStudyLog(date: todayStr)
        : DailyStudyLog.fromMap(todayStudyRows.first);
    final legacyTodayLog = results[1] as DailyLog?;
    final sumRow = (results[2] as List<Map<String, Object?>>).first;
    final historicalLearnedRow =
        (results[3] as List<Map<String, Object?>>).first;
    final streak = results[4] as int;
    final totalCheckedInDays = results[5] as int;

    final learnSum = (sumRow['learn_sum'] as int?) ?? 0;
    final totalDurationSeconds = (sumRow['duration_sum'] as int?) ?? 0;
    final historicalLearnedCount = (historicalLearnedRow['cnt'] as int?) ?? 0;

    final todayLearnCount = math.max(
      todayStudyLog.learnCount,
      legacyTodayLog?.newCount ?? 0,
    );
    final todayReviewCount = math.max(
      todayStudyLog.reviewCount,
      legacyTodayLog?.reviewCount ?? 0,
    );

    return StudyStatsSummary(
      todayLearnCount: todayLearnCount,
      todayReviewCount: todayReviewCount,
      totalLearnedWords: StudyStatsAggregator.computeCumulativeLearnedWords(
        historicalLearnedWordCount: historicalLearnedCount,
        dailyStudyLogLearnSum: learnSum,
      ),
      todayDurationSeconds: todayStudyLog.durationSeconds,
      totalDurationSeconds: totalDurationSeconds,
      checkedInStreak: streak,
      totalCheckedInDays: totalCheckedInDays,
    );
  }

  /// Returns all checked-in date strings (`yyyy-MM-dd`) within
  /// `[startDateStr, endDateStr]` inclusive.
  Future<Set<String>> getCheckedInDatesInRange(
    String startDateStr,
    String endDateStr,
  ) async {
    final db = await userDatabase;
    final rows = await db.query(
      'daily_logs',
      columns: ['date_str'],
      where: 'checked_in = 1 AND date_str >= ? AND date_str <= ?',
      whereArgs: [startDateStr, endDateStr],
    );
    return {
      for (final row in rows)
        if (row['date_str'] is String) row['date_str'] as String,
    };
  }

  /// Counts starred vocabulary entries in `word_progress`.
  Future<int> getStarredWordCount() async {
    final db = await userDatabase;
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS cnt FROM word_progress WHERE is_starred = 1',
    );
    return (rows.first['cnt'] as int?) ?? 0;
  }

  /// Fetches all starred words ordered by most recently starred first.
  Future<List<WordEntry>> getStarredWordEntries() async {
    final ids = await getStarredWordIds();
    if (ids.isEmpty) return const [];
    return getWordsByIds(ids);
  }

  /// Counts stubborn words (`wrong_count >= minWrongCount`).
  Future<int> getStubbornWordCount({int minWrongCount = 1}) async {
    final db = await userDatabase;
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS cnt FROM word_progress WHERE wrong_count >= ?',
      [minWrongCount],
    );
    return (rows.first['cnt'] as int?) ?? 0;
  }

  /// Fetches stubborn words ordered by `wrong_count DESC, updated_at DESC`.
  Future<List<({WordEntry word, int wrongCount, bool isStarred})>>
      getStubbornWordEntries({int minWrongCount = 1}) async {
    final db = await userDatabase;
    final rows = await db.query(
      'word_progress',
      columns: ['word_id', 'wrong_count', 'is_starred'],
      where: 'wrong_count >= ?',
      whereArgs: [minWrongCount],
      orderBy: 'wrong_count DESC, updated_at DESC',
    );
    if (rows.isEmpty) return const [];

    final wordIds = <int>[
      for (final row in rows)
        if (row['word_id'] is int) row['word_id'] as int,
    ];
    final words = await getWordsByIds(wordIds);
    final byId = <int, WordEntry>{for (final w in words) w.id: w};

    return [
      for (final row in rows)
        if (row['word_id'] is int && byId.containsKey(row['word_id'] as int))
          (
            word: byId[row['word_id'] as int]!,
            wrongCount: (row['wrong_count'] as int?) ?? 0,
            isStarred: ((row['is_starred'] as int?) ?? 0) != 0,
          ),
    ];
  }

  /// Fetches random words with non-empty translations for distractor backfilling
  /// in focused drills when a word's precomputed distractors are sparse.
  Future<List<WordEntry>> getRandomFallbackWords({
    int limit = 30,
  }) async {
    if (limit <= 0) return const [];
    final db = await vocabDatabase;
    final rows = await db.rawQuery(
      '''
      SELECT *
      FROM words
      WHERE translation != '' OR definition != ''
      ORDER BY RANDOM()
      LIMIT ?
      ''',
      [limit],
    );
    return rows.map(WordEntry.fromMap).toList(growable: false);
  }

  Future<List<int>> getStarredWordIds({int? limit, int offset = 0}) async {
    final db = await userDatabase;
    final rows = await db.query(
      'word_progress',
      columns: ['word_id'],
      where: 'is_starred = 1',
      orderBy: 'updated_at DESC',
      limit: limit,
      offset: offset,
    );
    return rows.map((r) => r['word_id'] as int).toList(growable: false);
  }

  /// Computes progress statistics for [bookId] across `vocab.db` and `user_data.db`.
  Future<BookProgressStats> getBookProgressStats(String bookId) async {
    final wordIds = await getBookWordIds(bookId);
    final total = wordIds.length;
    if (total == 0) {
      return BookProgressStats(
        bookId: bookId,
        totalWords: 0,
        unlearnedCount: 0,
        learningCount: 0,
        masteredCount: 0,
        slashedCount: 0,
      );
    }

    final progressMap = await getWordProgressMap(wordIds);
    var learning = 0;
    var mastered = 0;
    var slashed = 0;

    for (final progress in progressMap.values) {
      switch (progress.status) {
        case WordLearningStatus.learning:
          learning++;
        case WordLearningStatus.mastered:
          mastered++;
        case WordLearningStatus.slashed:
          slashed++;
        case WordLearningStatus.unlearned:
          break;
      }
    }

    final unlearned = total - learning - mastered - slashed;
    return BookProgressStats(
      bookId: bookId,
      totalWords: total,
      unlearnedCount: unlearned < 0 ? 0 : unlearned,
      learningCount: learning,
      masteredCount: mastered,
      slashedCount: slashed,
    );
  }

  /// Efficiently computes progress statistics for all books in `vocab.db`.
  Future<Map<String, BookProgressStats>> getAllBookProgressStats() async {
    final books = await getAllBooks();
    if (books.isEmpty) return const {};

    final userDb = await userDatabase;
    final progressRows = await userDb.query(
      'word_progress',
      columns: ['word_id', 'status'],
      where: 'status != ?',
      whereArgs: [WordLearningStatus.unlearned.dbValue],
    );

    if (progressRows.isEmpty) {
      return {
        for (final book in books)
          book.id: BookProgressStats(
            bookId: book.id,
            totalWords: book.wordCount,
            unlearnedCount: book.wordCount,
            learningCount: 0,
            masteredCount: 0,
            slashedCount: 0,
          ),
      };
    }

    final statusByWordId = <int, WordLearningStatus>{};
    for (final row in progressRows) {
      final wordId = row['word_id'] as int?;
      if (wordId != null) {
        statusByWordId[wordId] =
            WordLearningStatus.fromDbValue(row['status'] as String?);
      }
    }

    final learningByBook = <String, int>{};
    final masteredByBook = <String, int>{};
    final slashedByBook = <String, int>{};

    final vocabDb = await vocabDatabase;
    final wordIds = statusByWordId.keys.toList(growable: false);
    for (var i = 0; i < wordIds.length; i += _sqlChunkSize) {
      final chunk = wordIds.sublist(
        i,
        (i + _sqlChunkSize).clamp(0, wordIds.length),
      );
      final placeholders = List.filled(chunk.length, '?').join(',');
      final mappingRows = await vocabDb.query(
        'book_words',
        columns: ['book_id', 'word_id'],
        where: 'word_id IN ($placeholders)',
        whereArgs: chunk,
      );
      for (final row in mappingRows) {
        final bookId = row['book_id'] as String?;
        final wordId = row['word_id'] as int?;
        if (bookId == null || wordId == null) continue;
        final status = statusByWordId[wordId];
        switch (status) {
          case WordLearningStatus.learning:
            learningByBook[bookId] = (learningByBook[bookId] ?? 0) + 1;
          case WordLearningStatus.mastered:
            masteredByBook[bookId] = (masteredByBook[bookId] ?? 0) + 1;
          case WordLearningStatus.slashed:
            slashedByBook[bookId] = (slashedByBook[bookId] ?? 0) + 1;
          case WordLearningStatus.unlearned || null:
            break;
        }
      }
    }

    return {
      for (final book in books)
        book.id: () {
          final learning = learningByBook[book.id] ?? 0;
          final mastered = masteredByBook[book.id] ?? 0;
          final slashed = slashedByBook[book.id] ?? 0;
          final unlearned = book.wordCount - learning - mastered - slashed;
          return BookProgressStats(
            bookId: book.id,
            totalWords: book.wordCount,
            unlearnedCount: unlearned < 0 ? 0 : unlearned,
            learningCount: learning,
            masteredCount: mastered,
            slashedCount: slashed,
          );
        }(),
    };
  }

  /// Fetches up to [limit] unlearned words from [bookId] in `word_rank` order.
  Future<List<WordEntry>> getNextNewWordsForBook(
    String bookId, {
    int limit = 20,
  }) async {
    if (limit <= 0) return const [];
    final allBookWordIds = await getBookWordIds(bookId);
    if (allBookWordIds.isEmpty) return const [];

    final progressMap = await getWordProgressMap(allBookWordIds);
    final unlearnedIds = <int>[];
    for (final id in allBookWordIds) {
      final progress = progressMap[id];
      if (progress == null || progress.status == WordLearningStatus.unlearned) {
        unlearnedIds.add(id);
        if (unlearnedIds.length >= limit) break;
      }
    }
    return getWordsByIds(unlearnedIds);
  }

  // ===========================================================================
  // Daily study logs (`user_data.db` -> `daily_logs`)
  // ===========================================================================

  /// Formats a [DateTime] into `YYYY-MM-DD` for `daily_logs.date_str`.
  static String formatDateStr(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  Future<DailyLog?> getDailyLog(String dateStr) async {
    final db = await userDatabase;
    final rows = await db.query(
      'daily_logs',
      where: 'date_str = ?',
      whereArgs: [dateStr],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return DailyLog.fromMap(rows.first);
  }

  Future<void> upsertDailyLog(DailyLog log) async {
    final db = await userDatabase;
    await db.insert(
      'daily_logs',
      log.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Atomically increments daily new/review counters and optionally updates flags.
  Future<DailyLog> incrementDailyCounts(
    String dateStr, {
    int addNew = 0,
    int addReview = 0,
    bool? checkedIn,
    bool? goalReached,
  }) async {
    final db = await userDatabase;
    return db.transaction((txn) async {
      final rows = await txn.query(
        'daily_logs',
        where: 'date_str = ?',
        whereArgs: [dateStr],
        limit: 1,
      );
      final existing = rows.isEmpty
          ? DailyLog(dateStr: dateStr)
          : DailyLog.fromMap(rows.first);
      final updated = existing.copyWith(
        newCount: existing.newCount + addNew,
        reviewCount: existing.reviewCount + addReview,
        checkedIn: checkedIn ?? existing.checkedIn,
        goalReached: goalReached ?? existing.goalReached,
      );
      await txn.insert(
        'daily_logs',
        updated.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      return updated;
    });
  }

  Future<List<DailyLog>> getDailyLogsRange(
    String startDateStr,
    String endDateStr,
  ) async {
    final db = await userDatabase;
    final rows = await db.query(
      'daily_logs',
      where: 'date_str >= ? AND date_str <= ?',
      whereArgs: [startDateStr, endDateStr],
      orderBy: 'date_str ASC',
    );
    return rows.map(DailyLog.fromMap).toList(growable: false);
  }

  /// Counts total cumulative checked-in days recorded in `daily_logs`.
  Future<int> getTotalCheckedInDays() async {
    final db = await userDatabase;
    final result = await db.rawQuery(
      'SELECT COUNT(*) AS cnt FROM daily_logs WHERE checked_in = 1',
    );
    return (result.first['cnt'] as int?) ?? 0;
  }

  /// Counts consecutive checked-in days ending at [today] (or yesterday if not yet checked in today).
  Future<int> getCheckedInStreak({DateTime? today}) async {
    final db = await userDatabase;
    final rows = await db.query(
      'daily_logs',
      columns: ['date_str'],
      where: 'checked_in = 1',
      orderBy: 'date_str DESC',
    );
    if (rows.isEmpty) return 0;

    final checkedSet = rows.map((r) => r['date_str'] as String).toSet();
    final base = today ?? DateTime.now();
    var cursor = DateTime(base.year, base.month, base.day);
    if (!checkedSet.contains(formatDateStr(cursor))) {
      cursor = cursor.subtract(const Duration(days: 1));
    }

    var streak = 0;
    while (checkedSet.contains(formatDateStr(cursor))) {
      streak++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return streak;
  }

  // ===========================================================================
  // Custom notebook (`user_data.db` -> `custom_words`)
  // ===========================================================================

  Future<List<CustomWord>> getAllCustomWords({
    int? limit,
    int offset = 0,
  }) async {
    final db = await userDatabase;
    final rows = await db.query(
      'custom_words',
      orderBy: 'updated_at DESC',
      limit: limit,
      offset: offset,
    );
    return rows.map(CustomWord.fromMap).toList(growable: false);
  }

  Future<List<CustomWord>> searchCustomWords(
    String query, {
    int limit = 30,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return getAllCustomWords(limit: limit);
    final db = await userDatabase;
    final lower = trimmed.toLowerCase();
    final rows = await db.query(
      'custom_words',
      where: 'word_lower LIKE ? OR translation LIKE ? OR note LIKE ?',
      whereArgs: ['%$lower%', '%$trimmed%', '%$trimmed%'],
      orderBy: 'updated_at DESC',
      limit: limit,
    );
    return rows.map(CustomWord.fromMap).toList(growable: false);
  }

  /// Inserts or updates a custom word (deduplicated by `word_lower`).
  Future<int> upsertCustomWord(CustomWord customWord) async {
    final db = await userDatabase;
    final normalizedLower = customWord.word.trim().toLowerCase();
    final now = DateTime.now().toUtc();

    final existing = await db.query(
      'custom_words',
      columns: ['id', 'created_at'],
      where: 'word_lower = ?',
      whereArgs: [normalizedLower],
      limit: 1,
    );

    if (existing.isNotEmpty) {
      final id = existing.first['id'] as int;
      final createdAt = DateTime.tryParse(
            (existing.first['created_at'] as String?) ?? '',
          ) ??
          customWord.createdAt;
      final updated = customWord.copyWith(
        id: id,
        word: customWord.word.trim(),
        wordLower: normalizedLower,
        createdAt: createdAt,
        updatedAt: now,
      );
      await db.update(
        'custom_words',
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [id],
      );
      return id;
    }

    final toInsert = customWord.copyWith(
      word: customWord.word.trim(),
      wordLower: normalizedLower,
      createdAt: customWord.createdAt,
      updatedAt: now,
    );
    return db.insert('custom_words', toInsert.toMap());
  }

  Future<int> deleteCustomWord(int id) async {
    final db = await userDatabase;
    return db.delete(
      'custom_words',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // ===========================================================================
  // Preferences, home dashboard helpers & notebook shortcuts
  // ===========================================================================

  /// Returns the currently selected wordbook ID, defaulting to [defaultBookId].
  Future<String> getSelectedBookId() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(_prefSelectedBookId);
    if (stored != null && stored.isNotEmpty) {
      return stored;
    }
    return defaultBookId;
  }

  /// Persists the currently active wordbook ID and clears any active Learn
  /// session snapshot bound to a previous wordbook.
  Future<void> setSelectedBookId(String bookId) async {
    final prefs = await SharedPreferences.getInstance();
    final previous = prefs.getString(_prefSelectedBookId);
    await prefs.setString(_prefSelectedBookId, bookId);
    if (previous != bookId) {
      await StudySessionPersistence.clearLearnSnapshot(prefs: prefs);
    }
  }

  /// Returns the user's persisted display nickname, defaulting to [defaultNickname].
  Future<String> getNickname() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(_prefNickname)?.trim();
    if (stored != null && stored.isNotEmpty) {
      return stored;
    }
    return defaultNickname;
  }

  /// Persists the user's display nickname.
  Future<void> setNickname(String nickname) async {
    final prefs = await SharedPreferences.getInstance();
    final trimmed = nickname.trim();
    await prefs.setString(
      _prefNickname,
      trimmed.isEmpty ? defaultNickname : trimmed,
    );
  }

  /// Returns the user's daily new-word goal, defaulting to [defaultDailyNewGoal].
  Future<int> getDailyNewGoal() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getInt(_prefDailyNewGoal);
    if (stored != null && stored > 0) {
      return stored.clamp(5, 500);
    }
    return defaultDailyNewGoal;
  }

  /// Persists the user's daily new-word goal (5..500).
  Future<void> setDailyNewGoal(int goal) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_prefDailyNewGoal, goal.clamp(5, 500));
  }

  /// Returns the user's daily review cap, defaulting to [defaultDailyReviewCap].
  Future<int> getDailyReviewCap() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getInt(_prefDailyReviewCap);
    if (stored != null && stored > 0) {
      return stored.clamp(40, 1000);
    }
    return defaultDailyReviewCap;
  }

  /// Persists the user's daily review cap (40..1000).
  Future<void> setDailyReviewCap(int cap) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_prefDailyReviewCap, cap.clamp(40, 1000));
  }

  /// Persists both daily new-word goal and daily review cap together.
  Future<void> updateStudyPlanGoals({
    required int dailyNewGoal,
    required int dailyReviewCap,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await Future.wait([
      prefs.setInt(_prefDailyNewGoal, dailyNewGoal.clamp(5, 500)),
      prefs.setInt(_prefDailyReviewCap, dailyReviewCap.clamp(40, 1000)),
    ]);
  }

  /// Returns the persisted wordbook sort mode, defaulting to [defaultBookSortMode].
  Future<BookSortMode> getBookSortMode() async {
    final prefs = await SharedPreferences.getInstance();
    return BookSortMode.fromStorageKey(prefs.getString(_prefBookSortMode));
  }

  /// Persists the wordbook sort mode.
  Future<void> setBookSortMode(BookSortMode mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefBookSortMode, mode.storageKey);
  }

  /// Returns the persisted pronunciation accent, defaulting to [defaultPronunciationAccent].
  Future<PronunciationAccent> getPronunciationAccent() async {
    final prefs = await SharedPreferences.getInstance();
    return PronunciationAccent.fromStorageKey(
      prefs.getString(_prefPronunciationAccent),
    );
  }

  /// Persists the pronunciation accent preference (`'us'` or `'uk'`).
  Future<void> setPronunciationAccent(PronunciationAccent accent) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefPronunciationAccent, accent.storageKey);
  }

  /// Returns the persisted interactive haptic feedback switch, defaulting to
  /// [defaultHapticEnabled] (`false`), and synchronizes [AppHaptics].
  Future<bool> getHapticEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    final enabled = prefs.getBool(_prefHapticEnabled) ?? defaultHapticEnabled;
    AppHaptics.setEnabled(enabled);
    return enabled;
  }

  /// Persists the interactive haptic feedback switch and updates [AppHaptics].
  Future<void> setHapticEnabled(bool enabled) async {
    AppHaptics.setEnabled(enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefHapticEnabled, enabled);
  }

  /// Returns the persisted theme pack ID, defaulting to [defaultThemePackId].
  Future<String> getThemePackId() async {
    final prefs = await SharedPreferences.getInstance();
    return AppThemePacks.normalizeId(prefs.getString(_prefThemePackId));
  }

  /// Persists the selected theme pack ID (normalized to a valid built-in ID).
  Future<void> setThemePackId(String themePackId) async {
    final normalized = AppThemePacks.normalizeId(themePackId);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefThemePackId, normalized);
  }

  /// Returns whether the sleeping cat tree companion is shown on study screens,
  /// defaulting to [defaultShowCatTree] (`true`).
  Future<bool> getShowCatTree() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_prefShowCatTree) ?? defaultShowCatTree;
  }

  /// Persists the sleeping cat tree companion visibility toggle.
  Future<void> setShowCatTree(bool show) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefShowCatTree, show);
  }

  /// Reads all unified user preferences in one SharedPreferences lookup.
  Future<UserPreferences> getUserPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    final rawNickname = prefs.getString(_prefNickname)?.trim();
    final rawNewGoal = prefs.getInt(_prefDailyNewGoal);
    final rawReviewCap = prefs.getInt(_prefDailyReviewCap);
    final rawSortMode = prefs.getString(_prefBookSortMode);
    final rawAccent = prefs.getString(_prefPronunciationAccent);
    final rawThemePackId = prefs.getString(_prefThemePackId);
    final hapticEnabled =
        prefs.getBool(_prefHapticEnabled) ?? defaultHapticEnabled;
    final showCatTree = prefs.getBool(_prefShowCatTree) ?? defaultShowCatTree;
    AppHaptics.setEnabled(hapticEnabled);

    return UserPreferences(
      nickname: (rawNickname != null && rawNickname.isNotEmpty)
          ? rawNickname
          : defaultNickname,
      dailyNewGoal: (rawNewGoal != null && rawNewGoal > 0)
          ? rawNewGoal.clamp(5, 500)
          : defaultDailyNewGoal,
      dailyReviewCap: (rawReviewCap != null && rawReviewCap > 0)
          ? rawReviewCap.clamp(40, 1000)
          : defaultDailyReviewCap,
      bookSortMode: BookSortMode.fromStorageKey(rawSortMode),
      pronunciationAccent: PronunciationAccent.fromStorageKey(rawAccent),
      hapticEnabled: hapticEnabled,
      themePackId: AppThemePacks.normalizeId(rawThemePackId),
      showCatTree: showCatTree,
    );
  }

  /// Clears all user-generated study data (`word_progress`, `daily_logs`,
  /// `custom_words`, `user_plans` in `user_data.db`, plus any residual
  /// check-in/unboxing/progress cache keys in `SharedPreferences`), while
  /// preserving the read-only `vocab.db` dictionary and all user preferences.
  Future<void> clearAllUserData() async {
    final db = await userDatabase;
    await db.transaction((txn) async {
      await txn.delete('word_progress');
      await txn.delete('daily_logs');
      await txn.delete('daily_study_logs');
      await txn.delete('custom_words');
      await txn.delete('user_plans');
    });

    final prefs = await SharedPreferences.getInstance();
    await StudySessionPersistence.clearAllSnapshots(prefs: prefs);
    await clearUserCachePreferences(prefs);
  }

  /// Exports all dynamic user tables (`word_progress`, `daily_logs`,
  /// `custom_words`, `user_plans`) and core user preferences to a JSON string.
  /// Strictly excludes static dictionary tables from `vocab.db`.
  Future<String> exportUserDataBackupJson({DateTime? now}) async {
    final db = await userDatabase;
    final results = await Future.wait<Object?>([
      db.query('word_progress', orderBy: 'word_id ASC'),
      db.query('daily_logs', orderBy: 'date_str ASC'),
      db.query('daily_study_logs', orderBy: 'date ASC'),
      db.query('custom_words', orderBy: 'id ASC'),
      db.query('user_plans', orderBy: 'id ASC'),
      getUserPreferences(),
      getSelectedBookId(),
    ]);

    final wordProgressRows = (results[0] as List<Map<String, Object?>>)
        .map((row) => Map<String, Object?>.from(row))
        .toList(growable: false);
    final dailyLogRows = (results[1] as List<Map<String, Object?>>)
        .map((row) => Map<String, Object?>.from(row))
        .toList(growable: false);
    final dailyStudyLogRows = (results[2] as List<Map<String, Object?>>)
        .map((row) => Map<String, Object?>.from(row))
        .toList(growable: false);
    final customWordRows = (results[3] as List<Map<String, Object?>>)
        .map((row) => Map<String, Object?>.from(row))
        .toList(growable: false);
    final userPlanRows = (results[4] as List<Map<String, Object?>>)
        .map((row) => Map<String, Object?>.from(row))
        .toList(growable: false);
    final prefs = results[5] as UserPreferences;
    final selectedBookId = results[6] as String;

    final backup = UserDataBackup(
      schemaVersion: UserDataBackup.currentSchemaVersion,
      exportedAt: (now ?? DateTime.now()).toUtc(),
      preferences: UserDataBackupPreferences(
        nickname: prefs.nickname,
        pronunciationAccent: prefs.pronunciationAccent,
        hapticEnabled: prefs.hapticEnabled,
        selectedBookId: selectedBookId,
        dailyNewGoal: prefs.dailyNewGoal,
        dailyReviewCap: prefs.dailyReviewCap,
        bookSortMode: prefs.bookSortMode,
        themePackId: prefs.themePackId,
        showCatTree: prefs.showCatTree,
      ),
      wordProgressRows: wordProgressRows,
      dailyLogRows: dailyLogRows,
      dailyStudyLogRows: dailyStudyLogRows,
      customWordRows: customWordRows,
      userPlanRows: userPlanRows,
    );
    return backup.toJsonString();
  }

  /// Validates [jsonContent], atomically replaces all dynamic tables in
  /// `user_data.db` within a single SQLite transaction, clears stale check-in /
  /// unboxing cache keys, and restores core user preferences.
  Future<UserDataBackupSummary> importUserDataBackupJson(
    String jsonContent,
  ) async {
    final backup = UserDataBackup.parseAndValidate(jsonContent);
    final db = await userDatabase;

    await db.transaction((txn) async {
      await txn.delete('word_progress');
      await txn.delete('daily_logs');
      await txn.delete('daily_study_logs');
      await txn.delete('custom_words');
      await txn.delete('user_plans');

      final batch = txn.batch();
      for (final row in backup.wordProgressRows) {
        batch.insert(
          'word_progress',
          row,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      for (final row in backup.dailyLogRows) {
        batch.insert(
          'daily_logs',
          row,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      for (final row in backup.dailyStudyLogRows) {
        batch.insert(
          'daily_study_logs',
          row,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      for (final row in backup.customWordRows) {
        batch.insert(
          'custom_words',
          row,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      for (final row in backup.userPlanRows) {
        batch.insert(
          'user_plans',
          row,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });

    final prefs = await SharedPreferences.getInstance();
    await StudySessionPersistence.clearAllSnapshots(prefs: prefs);
    await clearUserCachePreferences(prefs);

    final restoredPrefs = backup.preferences;
    AppHaptics.setEnabled(restoredPrefs.hapticEnabled);
    await Future.wait([
      prefs.setString(_prefNickname, restoredPrefs.nickname),
      prefs.setString(
        _prefPronunciationAccent,
        restoredPrefs.pronunciationAccent.storageKey,
      ),
      prefs.setBool(_prefHapticEnabled, restoredPrefs.hapticEnabled),
      prefs.setString(_prefSelectedBookId, restoredPrefs.selectedBookId),
      prefs.setInt(_prefDailyNewGoal, restoredPrefs.dailyNewGoal),
      prefs.setInt(_prefDailyReviewCap, restoredPrefs.dailyReviewCap),
      prefs.setString(_prefBookSortMode, restoredPrefs.bookSortMode.storageKey),
      prefs.setString(
        _prefThemePackId,
        AppThemePacks.normalizeId(restoredPrefs.themePackId),
      ),
      prefs.setBool(_prefShowCatTree, restoredPrefs.showCatTree),
    ]);

    return backup.summary;
  }

  /// Removes all cached user-data, daily check-in date, and unboxing ceremony
  /// keys from [prefs] while strictly preserving [_preservedPreferenceKeys].
  static Future<void> clearUserCachePreferences(SharedPreferences prefs) async {
    final keysToRemove = <String>[
      for (final key in prefs.getKeys())
        if (!_preservedPreferenceKeys.contains(key) &&
            _isUserDataCachePreferenceKey(key))
          key,
    ];
    for (final key in keysToRemove) {
      await prefs.remove(key);
    }
  }

  static bool _isUserDataCachePreferenceKey(String key) {
    final lower = key.toLowerCase();
    return lower.startsWith('hakimi_') ||
        lower.contains('checkin') ||
        lower.contains('check_in') ||
        lower.contains('checked_in') ||
        lower.contains('checkedin') ||
        lower.contains('unbox') ||
        lower.contains('ceremony') ||
        lower.contains('intro') ||
        lower.contains('sign_in') ||
        lower.contains('signin') ||
        lower.contains('streak') ||
        lower.contains('progress') ||
        lower.contains('daily_log') ||
        lower.contains('review') ||
        lower.contains('learn') ||
        lower.contains('study_');
  }

  /// Counts words in [bookId] currently due for review (`status IN ('学习中', '已掌握')`,
  /// `next_review_at < tomorrow 00:00`, and not newly learned today).
  Future<int> getDueReviewCountForBook(String bookId, {DateTime? now}) async {
    final bookWordIds = await getBookWordIds(bookId);
    if (bookWordIds.isEmpty) return 0;

    final dueRows = await getDueWordProgress(now: now);
    if (dueRows.isEmpty) return 0;

    final bookIdSet = bookWordIds.toSet();
    var count = 0;
    for (final row in dueRows) {
      if (bookIdSet.contains(row.wordId)) {
        count++;
      }
    }
    return count;
  }

  /// Performs an idempotent check-in for [today] in `daily_logs`.
  /// If already checked in today, no duplicate write occurs.
  Future<CheckInResult> checkInToday({DateTime? today}) async {
    final base = today ?? DateTime.now();
    final dateStr = formatDateStr(base);
    final existing = await getDailyLog(dateStr);

    if (existing != null && existing.checkedIn) {
      final streak = await getCheckedInStreak(today: base);
      final totalDays = await getTotalCheckedInDays();
      return CheckInResult(
        dailyLog: existing,
        streakDays: streak,
        totalCheckedInDays: totalDays,
        newlyCheckedIn: false,
      );
    }

    final updated = await incrementDailyCounts(dateStr, checkedIn: true);
    final streak = await getCheckedInStreak(today: base);
    final totalDays = await getTotalCheckedInDays();
    return CheckInResult(
      dailyLog: updated,
      streakDays: streak,
      totalCheckedInDays: totalDays,
      newlyCheckedIn: true,
    );
  }

  /// Returns the subset of [wordIds] currently starred in the user's notebook.
  Future<Set<int>> getStarredWordIdsIn(List<int> wordIds) async {
    if (wordIds.isEmpty) return const {};
    final map = await getWordProgressMap(wordIds);
    return {
      for (final entry in map.entries)
        if (entry.value.isStarred) entry.key,
    };
  }

  /// Toggles a dictionary [WordEntry] in/out of the user's notebook (`word_progress.is_starred`
  /// synchronized with `custom_words` for future notebook features).
  /// Returns `true` if the word is now in the notebook, `false` if removed.
  Future<bool> toggleDictionaryNotebookWord(WordEntry entry) async {
    final existing = await getWordProgress(entry.id);
    final nextStarred = !(existing?.isStarred ?? false);
    await setWordStarred(entry.id, nextStarred);

    final db = await userDatabase;
    if (nextStarred) {
      final now = DateTime.now().toUtc();
      final phonetic = entry.phoneticUs.isNotEmpty
          ? entry.phoneticUs
          : entry.phoneticUk;
      final firstSentence = entry.sentences.isNotEmpty
          ? '${entry.sentences.first.en}\n${entry.sentences.first.cn}'.trim()
          : '';
      await upsertCustomWord(
        CustomWord(
          word: entry.word,
          wordLower: entry.wordLower.isNotEmpty
              ? entry.wordLower
              : entry.word.trim().toLowerCase(),
          phonetic: phonetic,
          translation: entry.translation,
          exampleSentence: firstSentence,
          sourceWordId: entry.id,
          createdAt: now,
          updatedAt: now,
        ),
      );
    } else {
      await db.delete(
        'custom_words',
        where: 'source_word_id = ? OR word_lower = ?',
        whereArgs: [entry.id, entry.word.trim().toLowerCase()],
      );
    }

    return nextStarred;
  }

  /// Aggregates check-in and learning statistics across `user_data.db`.
  Future<UserStudyStats> getUserStudyStats({DateTime? today}) async {
    final db = await userDatabase;
    final streak = await getCheckedInStreak(today: today);
    final totalCheckedInDays = await getTotalCheckedInDays();

    final statusRows = await db.rawQuery(
      'SELECT status, COUNT(*) AS cnt FROM word_progress GROUP BY status',
    );
    var mastered = 0;
    var slashed = 0;
    var learning = 0;
    for (final row in statusRows) {
      final status = WordLearningStatus.fromDbValue(row['status'] as String?);
      final count = (row['cnt'] as int?) ?? 0;
      switch (status) {
        case WordLearningStatus.mastered:
          mastered = count;
        case WordLearningStatus.slashed:
          slashed = count;
        case WordLearningStatus.learning:
          learning = count;
        case WordLearningStatus.unlearned:
          break;
      }
    }

    final starredResult = await db.rawQuery(
      'SELECT COUNT(*) AS cnt FROM word_progress WHERE is_starred = 1',
    );
    final starredCount = (starredResult.first['cnt'] as int?) ?? 0;

    final pureCustomResult = await db.rawQuery(
      'SELECT COUNT(*) AS cnt FROM custom_words WHERE source_word_id IS NULL',
    );
    final pureCustomCount = (pureCustomResult.first['cnt'] as int?) ?? 0;

    return UserStudyStats(
      checkedInStreak: streak,
      totalCheckedInDays: totalCheckedInDays,
      masteredCount: mastered,
      slashedCount: slashed,
      learningCount: learning,
      notebookCount: starredCount + pureCustomCount,
    );
  }

  // ===========================================================================
  // Focused short-term plans (`user_data.db` -> `user_plans`)
  // ===========================================================================

  /// Returns the single active (uncompleted) plan, choosing the latest row if
  /// multiple uncompleted rows ever exist.
  Future<UserPlan?> getActivePlan() async {
    final db = await userDatabase;
    final rows = await db.query(
      'user_plans',
      where: 'is_completed = 0',
      orderBy: 'created_at DESC, id DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return UserPlan.fromMap(rows.first);
  }

  /// Creates or updates the current active plan.
  /// Passing empty/whitespace [content] clears any active uncompleted plan and
  /// returns `null`.
  Future<UserPlan?> saveActivePlan(String content) async {
    final trimmed = content.trim();
    final db = await userDatabase;
    return db.transaction((txn) async {
      if (trimmed.isEmpty) {
        await txn.delete(
          'user_plans',
          where: 'is_completed = 0',
        );
        return null;
      }

      final existingRows = await txn.query(
        'user_plans',
        where: 'is_completed = 0',
        orderBy: 'created_at DESC, id DESC',
        limit: 1,
      );

      if (existingRows.isNotEmpty) {
        final current = UserPlan.fromMap(existingRows.first);
        final planId = current.id;
        if (planId != null) {
          await txn.update(
            'user_plans',
            {'content': trimmed},
            where: 'id = ?',
            whereArgs: [planId],
          );
          return current.copyWith(content: trimmed);
        }
      }

      final now = DateTime.now().toUtc();
      final id = await txn.insert('user_plans', {
        'content': trimmed,
        'is_completed': 0,
        'created_at': now.toIso8601String(),
        'completed_at': null,
      });
      return UserPlan(
        id: id,
        content: trimmed,
        isCompleted: false,
        createdAt: now,
      );
    });
  }

  /// Marks plan [planId] as completed and stamps its ISO8601 `completed_at`.
  Future<UserPlan?> completePlan(
    int planId, {
    DateTime? completedAt,
  }) async {
    final db = await userDatabase;
    final completed = (completedAt ?? DateTime.now()).toUtc();
    final affected = await db.update(
      'user_plans',
      {
        'is_completed': 1,
        'completed_at': completed.toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [planId],
    );
    if (affected == 0) return null;

    final rows = await db.query(
      'user_plans',
      where: 'id = ?',
      whereArgs: [planId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return UserPlan.fromMap(rows.first);
  }

  /// Reverts completion on [planId] (`is_completed = 0`, `completed_at = NULL`).
  Future<UserPlan?> undoCompletePlan(int planId) async {
    final db = await userDatabase;
    final affected = await db.update(
      'user_plans',
      {
        'is_completed': 0,
        'completed_at': null,
      },
      where: 'id = ?',
      whereArgs: [planId],
    );
    if (affected == 0) return null;

    final rows = await db.query(
      'user_plans',
      where: 'id = ?',
      whereArgs: [planId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return UserPlan.fromMap(rows.first);
  }

  /// Lists completed plans ordered newest-completed first (`completed_at DESC`).
  Future<List<UserPlan>> getCompletedPlans() async {
    final db = await userDatabase;
    final rows = await db.query(
      'user_plans',
      where: 'is_completed = 1',
      orderBy: 'completed_at DESC, id DESC',
    );
    return rows.map(UserPlan.fromMap).toList(growable: false);
  }

  /// Counts total completed plans stored in `user_plans`.
  Future<int> getCompletedPlanCount() async {
    final db = await userDatabase;
    final result = await db.rawQuery(
      'SELECT COUNT(*) AS cnt FROM user_plans WHERE is_completed = 1',
    );
    return (result.first['cnt'] as int?) ?? 0;
  }

  /// Deletes a single completed plan record by [planId].
  Future<int> deleteCompletedPlan(int planId) async {
    final db = await userDatabase;
    return db.delete(
      'user_plans',
      where: 'id = ? AND is_completed = 1',
      whereArgs: [planId],
    );
  }
}
