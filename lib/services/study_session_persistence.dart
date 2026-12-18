import 'dart:convert';
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

import '../models/user_data_models.dart';
import '../models/vocab_models.dart';
import 'study_engine.dart';
import 'vocab_repository.dart';

/// Result of attempting to restore an active Learn session snapshot.
class RestoredLearnSession {
  const RestoredLearnSession({
    required this.engine,
    this.pendingCommitWordIds = const [],
  });

  /// Restored engine when the saved queue still has remaining cards;
  /// `null` when only a pending Stage-3 completion remained before app kill.
  final LearnSessionEngine? engine;

  /// Stage-3 completed word IDs that were waiting on the detail screen before
  /// the app was killed and still need to be committed to `user_data.db`.
  final List<int> pendingCommitWordIds;
}

/// Real-time `SharedPreferences` snapshot storage for active Learn and Review
/// sessions so killing the app in the background preserves mid-batch stage
/// progress and rescue branch state.
class StudySessionPersistence {
  const StudySessionPersistence._();

  static const String learnSessionKey = 'hakimi_active_learn_session_v1';
  static const String reviewSessionKey = 'hakimi_active_review_session_v1';

  /// Formats [now] (or current local time) into the `YYYY-MM-DD` session key.
  static String dateKeyFor([DateTime? now]) {
    return SpacedRepetitionScheduler.formatCalendarDate(now ?? DateTime.now());
  }

  static Future<SharedPreferences?> _resolvePrefs(
    SharedPreferences? override,
  ) async {
    if (override != null) return override;
    try {
      return await SharedPreferences.getInstance();
    } catch (_) {
      return null;
    }
  }

  /// Persists the current [LearnSessionEngine] snapshot immediately.
  /// Automatically clears the snapshot if no queued cards and no pending
  /// Stage-3 commits remain.
  static Future<void> saveLearnSession({
    required LearnSessionEngine engine,
    required String bookId,
    DateTime? now,
    List<int> pendingCommitWordIds = const [],
    SharedPreferences? prefs,
  }) async {
    final resolved = await _resolvePrefs(prefs);
    if (resolved == null) return;

    try {
      if (engine.pendingQueue.isEmpty && pendingCommitWordIds.isEmpty) {
        await resolved.remove(learnSessionKey);
        return;
      }
      final payload = engine.toJson(
        bookId: bookId,
        dateKey: dateKeyFor(now),
        pendingCommitWordIds: pendingCommitWordIds,
      );
      await resolved.setString(learnSessionKey, jsonEncode(payload));
    } catch (_) {
      // Best-effort persistence only.
    }
  }

  /// Attempts to restore an active Learn session snapshot for today and [bookId].
  /// Corrupt, expired, cross-book, or unresolvable snapshots are silently
  /// discarded and `null` is returned so the caller starts a fresh batch.
  static Future<RestoredLearnSession?> loadLearnSession({
    required VocabRepository repository,
    required String bookId,
    DateTime? now,
    Map<int, WordEntry> preloadedWords = const {},
    math.Random? random,
    SharedPreferences? prefs,
  }) async {
    final resolved = await _resolvePrefs(prefs);
    if (resolved == null) return null;

    final raw = resolved.getString(learnSessionKey);
    if (raw == null || raw.trim().isEmpty) return null;

    final Map<String, dynamic> map;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        await clearLearnSnapshot(prefs: resolved);
        return null;
      }
      map = Map<String, dynamic>.from(decoded);
    } catch (_) {
      await clearLearnSnapshot(prefs: resolved);
      return null;
    }

    final expectedDate = dateKeyFor(now);
    final storedDate = (map['dateKey'] as String?)?.trim() ?? '';
    final storedBook = (map['bookId'] as String?)?.trim() ?? '';
    if (storedDate != expectedDate || storedBook != bookId) {
      await clearLearnSnapshot(prefs: resolved);
      return null;
    }

    final pendingCommitWordIds = _extractIntList(map['pendingCommitWordIds']);
    final rawQueue = map['queue'];
    if (rawQueue is! List) {
      await clearLearnSnapshot(prefs: resolved);
      return null;
    }

    if (rawQueue.isEmpty) {
      if (pendingCommitWordIds.isNotEmpty) {
        return RestoredLearnSession(
          engine: null,
          pendingCommitWordIds: pendingCommitWordIds,
        );
      }
      await clearLearnSnapshot(prefs: resolved);
      return null;
    }

    final referencedIds = LearnSessionEngine.extractWordIdsFromJson(map);
    final wordsById = await _hydrateWords(
      repository: repository,
      wordIds: referencedIds,
      preloadedWords: preloadedWords,
    );

    final engine = LearnSessionEngine.fromJson(
      map,
      wordsById: wordsById,
      expectedBookId: bookId,
      expectedDateKey: expectedDate,
      random: random,
    );
    if (engine == null) {
      await clearLearnSnapshot(prefs: resolved);
      return null;
    }

    return RestoredLearnSession(
      engine: engine,
      pendingCommitWordIds: pendingCommitWordIds,
    );
  }

  /// Persists the current [ReviewSessionEngine] snapshot immediately.
  /// Automatically clears the snapshot if no queued cards remain.
  static Future<void> saveReviewSession({
    required ReviewSessionEngine engine,
    String? bookId,
    DateTime? now,
    SharedPreferences? prefs,
  }) async {
    final resolved = await _resolvePrefs(prefs);
    if (resolved == null) return;

    try {
      if (engine.pendingQueue.isEmpty) {
        await resolved.remove(reviewSessionKey);
        return;
      }
      final payload = engine.toJson(
        bookId: bookId,
        dateKey: dateKeyFor(now),
      );
      await resolved.setString(reviewSessionKey, jsonEncode(payload));
    } catch (_) {
      // Best-effort persistence only.
    }
  }

  /// Attempts to restore an active Review session snapshot for today (and
  /// matching [bookId] when stored). Corrupt, expired, or unresolvable
  /// snapshots are silently discarded and `null` is returned.
  static Future<ReviewSessionEngine?> loadReviewSession({
    required VocabRepository repository,
    String? bookId,
    DateTime? now,
    Map<int, WordEntry> preloadedWords = const {},
    Map<int, WordProgress> preloadedProgress = const {},
    math.Random? random,
    SharedPreferences? prefs,
  }) async {
    final resolved = await _resolvePrefs(prefs);
    if (resolved == null) return null;

    final raw = resolved.getString(reviewSessionKey);
    if (raw == null || raw.trim().isEmpty) return null;

    final Map<String, dynamic> map;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        await clearReviewSnapshot(prefs: resolved);
        return null;
      }
      map = Map<String, dynamic>.from(decoded);
    } catch (_) {
      await clearReviewSnapshot(prefs: resolved);
      return null;
    }

    final expectedDate = dateKeyFor(now);
    final storedDate = (map['dateKey'] as String?)?.trim() ?? '';
    if (storedDate != expectedDate) {
      await clearReviewSnapshot(prefs: resolved);
      return null;
    }
    final storedBook = (map['bookId'] as String?)?.trim() ?? '';
    if (bookId != null && storedBook.isNotEmpty && storedBook != bookId) {
      await clearReviewSnapshot(prefs: resolved);
      return null;
    }

    final referencedIds = ReviewSessionEngine.extractWordIdsFromJson(map);
    final wordsById = await _hydrateWords(
      repository: repository,
      wordIds: referencedIds,
      preloadedWords: preloadedWords,
    );

    final engine = ReviewSessionEngine.fromJson(
      map,
      wordsById: wordsById,
      progressById: preloadedProgress,
      expectedBookId: bookId,
      expectedDateKey: expectedDate,
      random: random,
    );
    if (engine == null) {
      await clearReviewSnapshot(prefs: resolved);
      return null;
    }
    return engine;
  }

  /// Removes the persisted Learn session snapshot.
  static Future<void> clearLearnSnapshot({SharedPreferences? prefs}) async {
    final resolved = await _resolvePrefs(prefs);
    if (resolved == null) return;
    try {
      await resolved.remove(learnSessionKey);
    } catch (_) {}
  }

  /// Removes the persisted Review session snapshot.
  static Future<void> clearReviewSnapshot({SharedPreferences? prefs}) async {
    final resolved = await _resolvePrefs(prefs);
    if (resolved == null) return;
    try {
      await resolved.remove(reviewSessionKey);
    } catch (_) {}
  }

  /// Removes both Learn and Review session snapshots.
  static Future<void> clearAllSnapshots({SharedPreferences? prefs}) async {
    final resolved = await _resolvePrefs(prefs);
    if (resolved == null) return;
    try {
      await Future.wait<void>([
        resolved.remove(learnSessionKey),
        resolved.remove(reviewSessionKey),
      ]);
    } catch (_) {}
  }

  static Future<Map<int, WordEntry>> _hydrateWords({
    required VocabRepository repository,
    required Set<int> wordIds,
    required Map<int, WordEntry> preloadedWords,
  }) async {
    final wordsById = <int, WordEntry>{};
    final missingIds = <int>[];

    for (final id in wordIds) {
      final existing = preloadedWords[id];
      if (existing != null) {
        wordsById[id] = existing;
      } else {
        missingIds.add(id);
      }
    }

    if (missingIds.isNotEmpty) {
      final fetched = await Future.wait<WordEntry?>(
        missingIds.map((id) async {
          try {
            return await repository.getWordById(id);
          } catch (_) {
            return null;
          }
        }),
      );
      for (final word in fetched) {
        if (word != null) {
          wordsById[word.id] = word;
        }
      }
    }

    return wordsById;
  }

  static List<int> _extractIntList(Object? raw) {
    if (raw is! List) return const [];
    final ids = <int>[];
    final seen = <int>{};
    for (final item in raw) {
      final parsed = item is int
          ? item
          : (item is num
              ? item.toInt()
              : (item is String ? int.tryParse(item.trim()) : null));
      if (parsed != null && seen.add(parsed)) {
        ids.add(parsed);
      }
    }
    return ids;
  }
}
