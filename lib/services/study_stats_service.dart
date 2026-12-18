import 'dart:math' as math;
import 'dart:ui' show AppLifecycleState;

import '../models/user_data_models.dart';

/// Pure-Dart foreground study duration tracker that pauses automatically when
/// the app enters background/inactive states and resumes on foreground return.
///
/// Designed with an injectable [clock] so unit tests can verify exact
/// foreground accumulation and background pause isolation deterministically.
class ForegroundStudyTimer {
  ForegroundStudyTimer({
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;

  DateTime? _runningSince;
  int _accumulatedMillis = 0;

  /// Whether the timer is actively counting foreground time.
  bool get isRunning => _runningSince != null;

  /// Total accumulated whole foreground seconds not yet flushed.
  int get accumulatedSeconds => _totalMillisNow() ~/ 1000;

  /// Starts or resumes foreground tracking. Idempotent when already running.
  void start() {
    _runningSince ??= _clock();
  }

  /// Resumes foreground tracking after a pause. Alias of [start].
  void resume() => start();

  /// Pauses foreground tracking, banking any elapsed foreground milliseconds.
  void pause() {
    final startedAt = _runningSince;
    if (startedAt == null) return;
    final elapsedMs = _clock().difference(startedAt).inMilliseconds;
    if (elapsedMs > 0) {
      _accumulatedMillis += elapsedMs;
    }
    _runningSince = null;
  }

  /// Reacts to Flutter's [AppLifecycleState] transitions so backgrounded or
  /// inactive time is never counted toward study duration.
  void onAppLifecycleStateChanged(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        resume();
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        pause();
    }
  }

  /// Drains and returns all whole foreground seconds accumulated since the
  /// previous flush while preserving any sub-second remainder.
  ///
  /// If [pauseAfterFlush] is `true`, the timer stops running after flushing;
  /// otherwise a running timer keeps running seamlessly from now.
  int flushSeconds({bool pauseAfterFlush = false}) {
    final now = _clock();
    final startedAt = _runningSince;
    if (startedAt != null) {
      final elapsedMs = now.difference(startedAt).inMilliseconds;
      if (elapsedMs > 0) {
        _accumulatedMillis += elapsedMs;
      }
      _runningSince = pauseAfterFlush ? null : now;
    }

    final wholeSeconds = _accumulatedMillis ~/ 1000;
    if (wholeSeconds > 0) {
      _accumulatedMillis -= wholeSeconds * 1000;
    }
    return wholeSeconds;
  }

  /// Resets all accumulated time and stops the timer.
  void reset() {
    _runningSince = null;
    _accumulatedMillis = 0;
  }

  int _totalMillisNow() {
    var total = _accumulatedMillis;
    final startedAt = _runningSince;
    if (startedAt != null) {
      final elapsedMs = _clock().difference(startedAt).inMilliseconds;
      if (elapsedMs > 0) {
        total += elapsedMs;
      }
    }
    return total;
  }
}

/// Pure-Dart aggregation and calendar utilities for `daily_study_logs`,
/// check-in streaks, and chart time-series zero-filling.
abstract final class StudyStatsAggregator {
  /// Formats a local/calendar [DateTime] into `yyyy-MM-dd`.
  static String formatDate(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Parses a `yyyy-MM-dd` string into a local midnight [DateTime], or `null`.
  static DateTime? parseDate(String raw) {
    final parts = raw.trim().split('-');
    if (parts.length != 3) return null;
    final year = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final day = int.tryParse(parts[2]);
    if (year == null || month == null || day == null) return null;
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    final dt = DateTime(year, month, day);
    if (dt.year != year || dt.month != month || dt.day != day) return null;
    return dt;
  }

  /// Converts raw study [seconds] into whole rounded minutes (`0` when `<= 0`).
  static int secondsToMinutes(int seconds) {
    if (seconds <= 0) return 0;
    return (seconds / 60).round();
  }

  /// Builds a zero-filled 7-day series ending on [now]'s calendar day
  /// (`today - 6 days` through `today`, ascending).
  static List<DailyStudyLog> buildLast7DaysSeries(
    Iterable<DailyStudyLog> rawLogs, {
    DateTime? now,
  }) {
    final base = now ?? DateTime.now();
    final today = DateTime(base.year, base.month, base.day);
    final byDate = _indexLogsByDate(rawLogs);

    return List<DailyStudyLog>.generate(
      7,
      (index) {
        final day = today.subtract(Duration(days: 6 - index));
        final key = formatDate(day);
        return byDate[key] ?? DailyStudyLog(date: key);
      },
      growable: false,
    );
  }

  /// Builds a zero-filled calendar-month series for ([year], [month]) covering
  /// day `1` through the last day of that month (ascending).
  static List<DailyStudyLog> buildMonthSeries(
    Iterable<DailyStudyLog> rawLogs, {
    required int year,
    required int month,
  }) {
    final daysInMonth = DateTime(year, month + 1, 0).day;
    final byDate = _indexLogsByDate(rawLogs);

    return List<DailyStudyLog>.generate(
      daysInMonth,
      (index) {
        final day = DateTime(year, month, index + 1);
        final key = formatDate(day);
        return byDate[key] ?? DailyStudyLog(date: key);
      },
      growable: false,
    );
  }

  /// Returns the 7 calendar dates (`MON`..`SUN`) for the ISO week containing [today].
  static List<DateTime> buildCurrentWeekDays({DateTime? today}) {
    final base = today ?? DateTime.now();
    final day = DateTime(base.year, base.month, base.day);
    final monday = day.subtract(Duration(days: day.weekday - DateTime.monday));
    return List<DateTime>.generate(
      7,
      (index) => DateTime(monday.year, monday.month, monday.day + index),
      growable: false,
    );
  }

  /// Computes consecutive checked-in days ending at [today] (or yesterday if
  /// not yet checked in today).
  static int computeConsecutiveCheckInStreak(
    Iterable<String> checkedInDates, {
    DateTime? today,
  }) {
    final checkedSet = <String>{
      for (final raw in checkedInDates)
        if (raw.trim().isNotEmpty) raw.trim(),
    };
    if (checkedSet.isEmpty) return 0;

    final base = today ?? DateTime.now();
    var cursor = DateTime(base.year, base.month, base.day);
    if (!checkedSet.contains(formatDate(cursor))) {
      cursor = cursor.subtract(const Duration(days: 1));
    }

    var streak = 0;
    while (checkedSet.contains(formatDate(cursor))) {
      streak++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return streak;
  }

  /// Computes cumulative learned words while honoring historical `word_progress`
  /// rows so upgrading to `daily_study_logs` never resets a user's lifetime count.
  static int computeCumulativeLearnedWords({
    required int historicalLearnedWordCount,
    required int dailyStudyLogLearnSum,
  }) {
    return math.max(
      math.max(0, historicalLearnedWordCount),
      math.max(0, dailyStudyLogLearnSum),
    );
  }

  static Map<String, DailyStudyLog> _indexLogsByDate(
    Iterable<DailyStudyLog> rawLogs,
  ) {
    final byDate = <String, DailyStudyLog>{};
    for (final log in rawLogs) {
      final key = log.date.trim();
      if (key.isEmpty) continue;
      final existing = byDate[key];
      if (existing == null) {
        byDate[key] = DailyStudyLog(
          date: key,
          learnCount: math.max(0, log.learnCount),
          reviewCount: math.max(0, log.reviewCount),
          durationSeconds: math.max(0, log.durationSeconds),
        );
      } else {
        byDate[key] = DailyStudyLog(
          date: key,
          learnCount: existing.learnCount + math.max(0, log.learnCount),
          reviewCount: existing.reviewCount + math.max(0, log.reviewCount),
          durationSeconds:
              existing.durationSeconds + math.max(0, log.durationSeconds),
        );
      }
    }
    return byDate;
  }
}
