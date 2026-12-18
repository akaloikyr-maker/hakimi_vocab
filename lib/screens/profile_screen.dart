import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/study_stats_service.dart';
import '../services/vocab_repository.dart';
import '../services/voice_pack_manager.dart';
import '../theme/app_theme.dart';
import '../utils/app_haptics.dart';
import 'focused_wordbook_screen.dart';
import 'settings_screen.dart';
import 'stats_overview_screen.dart';

/// Computes the estimated completion date label for the active wordbook
/// based on [remainingUnlearned] words and [dailyNewGoal] words per day.
String formatEstimatedFinishDate({
  required int remainingUnlearned,
  required int dailyNewGoal,
  DateTime? now,
}) {
  if (remainingUnlearned <= 0) {
    return '当前词书已学完';
  }
  final safeDaily = dailyNewGoal <= 0 ? 1 : dailyNewGoal;
  final daysNeeded = (remainingUnlearned / safeDaily).ceil();
  final base = now ?? DateTime.now();
  final today = DateTime(base.year, base.month, base.day);
  final finishDate = today.add(Duration(days: daysNeeded));
  return '${finishDate.year}年${finishDate.month}月${finishDate.day}日 学完';
}

/// Minimalist 3-card dark study dashboard ("我的"):
/// 1. Study plan card (active wordbook progress, remaining days, daily goal
///    adjuster, and quick entries for Starred & Stubborn wordbooks).
/// 2. Statistics overview card (2×2 today/lifetime word & duration grid,
///    tappable to open [StatsOverviewScreen]).
/// 3. Weekly check-in calendar strip (`MON..SUN`, tappable to open the full
///    monthly check-in calendar sheet).
///
/// All low-frequency preferences, appearance/voice packs, backups, update
/// checks, and danger actions live in [SettingsScreen] via the top-right ⚙ icon.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.repository,
    required this.refreshTick,
    required this.onGoalUpdated,
  });

  final VocabRepository repository;
  final int refreshTick;
  final VoidCallback onGoalUpdated;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  ProfileOverviewData? _overview;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadOverview();
    unawaited(VoicePackManager.instance.initialize());
  }

  @override
  void didUpdateWidget(covariant ProfileScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshTick != oldWidget.refreshTick) {
      _loadOverview(silent: true);
    }
  }

  Future<void> _loadOverview({bool silent = false}) async {
    if (!silent && mounted) {
      setState(() => _loading = true);
    }
    try {
      final data = await widget.repository.loadProfileOverview();
      AppHaptics.setEnabled(data.hapticEnabled);
      if (!mounted) return;
      AppThemeScope.controllerOf(context).selectById(data.themePackId);
      setState(() {
        _overview = data;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _openSettings() async {
    AppHaptics.selectionClick();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(
          repository: widget.repository,
          onSettingsMutated: () {
            _loadOverview(silent: true);
            widget.onGoalUpdated();
          },
        ),
      ),
    );
    if (!mounted) return;
    await _loadOverview(silent: true);
  }

  Future<void> _openStudyPlanSheet(ProfileOverviewData data) async {
    AppHaptics.selectionClick();
    final result = await showModalBottomSheet<
        ({int dailyNewGoal, int dailyReviewCap})>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.68),
      builder: (_) => _StudyPlanPickerSheet(
        initialDailyNewGoal: data.dailyNewGoal,
        initialDailyReviewCap: data.dailyReviewCap,
        remainingUnlearned: data.remainingUnlearnedInCurrentBook,
        currentBookName: data.currentBook?.name,
      ),
    );
    if (result == null || !mounted) return;

    await widget.repository.updateStudyPlanGoals(
      dailyNewGoal: result.dailyNewGoal,
      dailyReviewCap: result.dailyReviewCap,
    );
    if (!mounted) return;
    await _loadOverview(silent: true);
    widget.onGoalUpdated();
  }

  Future<void> _openStatsOverview() async {
    AppHaptics.selectionClick();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => StatsOverviewScreen(
          repository: widget.repository,
        ),
      ),
    );
    if (!mounted) return;
    await _loadOverview(silent: true);
  }

  Future<void> _openFocusedWordbook(FocusedWordbookMode mode) async {
    AppHaptics.selectionClick();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FocusedWordbookScreen(
          mode: mode,
          repository: widget.repository,
          onDataMutated: () {
            _loadOverview(silent: true);
            widget.onGoalUpdated();
          },
        ),
      ),
    );
    if (!mounted) return;
    await _loadOverview(silent: true);
  }

  Future<void> _openMonthlyCheckInSheet(ProfileOverviewData data) async {
    AppHaptics.selectionClick();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.68),
      builder: (_) => _MonthlyCheckInCalendarSheet(
        repository: widget.repository,
        streakDays: data.userStats.checkedInStreak,
        totalCheckedInDays: data.userStats.totalCheckedInDays,
        initialCheckedInDates: data.currentWeekCheckedInDates,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    if (_loading) {
      return Center(
        child: CircularProgressIndicator(
          strokeWidth: 2.2,
          color: theme.accentPrimary,
        ),
      );
    }

    final data = _overview;
    if (data == null) {
      return Center(
        child: FilledButton(
          onPressed: _loadOverview,
          child: const Text('重新加载统计'),
        ),
      );
    }

    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return SingleChildScrollView(
      key: const Key('profile_scroll_view'),
      padding: EdgeInsets.fromLTRB(20, 12, 20, 132 + bottomInset),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Top bar: concise title + Settings gear button.
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '我的',
                          style: TextStyle(
                            color: theme.textPrimary,
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.2,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          data.nickname,
                          key: const Key('profile_nickname_text'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: theme.textMuted,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      key: const Key('profile_settings_btn'),
                      onTap: _openSettings,
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: theme.surfaceCard.withValues(alpha: 0.85),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: theme.borderSubtle),
                        ),
                        child: Icon(
                          Icons.settings_outlined,
                          size: 20,
                          color: theme.textPrimary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // ===============================================================
              // Card 1: Study Plan + Starred / Stubborn Quick Entries
              // ===============================================================
              _buildPlanCard(data, theme),
              const SizedBox(height: 14),

              // ===============================================================
              // Card 2: Statistics Overview (2x2 Grid -> StatsOverviewScreen)
              // ===============================================================
              _buildStatsOverviewCard(data, theme),
              const SizedBox(height: 14),

              // ===============================================================
              // Card 3: Weekly Check-in Strip (-> Monthly Calendar Sheet)
              // ===============================================================
              _buildCheckInWeekCard(data, theme),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPlanCard(ProfileOverviewData data, AppThemePack theme) {
    final bookName = data.currentBook?.name ?? '当前词书';
    final learned = data.learnedInCurrentBook;
    final total = data.totalWordsInCurrentBook;
    final progressRatio = total <= 0 ? 0.0 : (learned / total).clamp(0.0, 1.0);
    final remainingDays = data.estimatedRemainingDays;
    final remainingText = remainingDays > 0 ? '预计剩余 $remainingDays 天' : '当前词书已学完';

    return StarryGlassCard(
      key: const Key('profile_study_plan_card'),
      highlighted: true,
      borderRadius: 24,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 16,
                decoration: BoxDecoration(
                  color: theme.accentPrimary,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  bookName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: theme.textPrimary,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '已学习 $learned / $total',
                key: const Key('profile_plan_progress_text'),
                style: TextStyle(
                  color: theme.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Rounded dark progress bar.
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: Container(
              height: 7,
              color: theme.bgDeep.withValues(alpha: 0.9),
              child: Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: progressRatio > 0
                      ? math.max(0.03, progressRatio)
                      : 0.0,
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(99),
                      gradient: LinearGradient(
                        colors: [
                          theme.accentPrimary,
                          theme.accentSecondary,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(
                Icons.schedule_rounded,
                size: 14,
                color: theme.textMuted,
              ),
              const SizedBox(width: 5),
              Text(
                remainingText,
                key: const Key('profile_remaining_days_text'),
                style: TextStyle(
                  color: theme.textSecondary,
                  fontSize: 12.5,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const Spacer(),
              Material(
                color: Colors.transparent,
                child: InkWell(
                  key: const Key('profile_adjust_plan_btn'),
                  onTap: () => _openStudyPlanSheet(data),
                  borderRadius: BorderRadius.circular(10),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '每日新学 ${data.dailyNewGoal} 词',
                          style: TextStyle(
                            color: theme.textSecondary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Text(
                            '|',
                            style: TextStyle(
                              color: theme.borderHighlight,
                              fontSize: 12,
                            ),
                          ),
                        ),
                        Text(
                          '调整',
                          style: TextStyle(
                            color: theme.accentSoft,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Divider(height: 1, color: theme.borderSubtle),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _QuickWordbookPill(
                  pillKey: const Key('profile_starred_words_btn'),
                  icon: Icons.star_rounded,
                  iconColor: theme.accentTertiary,
                  label: '星标生词',
                  count: data.effectiveStarredWordCount,
                  onTap: () =>
                      _openFocusedWordbook(FocusedWordbookMode.starred),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _QuickWordbookPill(
                  pillKey: const Key('profile_stubborn_words_btn'),
                  icon: Icons.local_fire_department_rounded,
                  iconColor: theme.dangerColor,
                  label: '顽固错词',
                  count: data.stubbornWordCount,
                  onTap: () =>
                      _openFocusedWordbook(FocusedWordbookMode.stubborn),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatsOverviewCard(ProfileOverviewData data, AppThemePack theme) {
    return StarryGlassCard(
      key: const Key('profile_stats_overview_card'),
      highlighted: true,
      borderRadius: 24,
      padding: const EdgeInsets.all(18),
      onTap: _openStatsOverview,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                '统计概览',
                style: TextStyle(
                  color: theme.textPrimary,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: theme.textSecondary,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _OverviewMetricCell(
                  cellKey: const Key('profile_metric_today_words'),
                  icon: Icons.bolt_rounded,
                  iconColor: theme.accentPrimary,
                  label: '今日学习&复习',
                  value: '${data.todayTotalWords}',
                  unit: '词',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _OverviewMetricCell(
                  cellKey: const Key('profile_metric_total_words'),
                  icon: Icons.auto_stories_outlined,
                  iconColor: theme.accentSecondary,
                  label: '累计学习',
                  value: '${data.effectiveTotalLearnedWords}',
                  unit: '词',
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _OverviewMetricCell(
                  cellKey: const Key('profile_metric_today_duration'),
                  icon: Icons.timer_outlined,
                  iconColor: theme.accentTertiary,
                  label: '今日时长',
                  value: '${data.todayDurationMinutes}',
                  unit: '分钟',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _OverviewMetricCell(
                  cellKey: const Key('profile_metric_total_duration'),
                  icon: Icons.hourglass_bottom_rounded,
                  iconColor: theme.successColor,
                  label: '累计时长',
                  value: '${data.totalDurationMinutes}',
                  unit: '分钟',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCheckInWeekCard(ProfileOverviewData data, AppThemePack theme) {
    final now = DateTime.now();
    final todayStr = StudyStatsAggregator.formatDate(now);
    final weekDays = StudyStatsAggregator.buildCurrentWeekDays(today: now);
    const weekdayLabels = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
    final checkedSet = data.currentWeekCheckedInDates;

    return StarryGlassCard(
      key: const Key('profile_checkin_calendar_card'),
      highlighted: false,
      borderRadius: 24,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      onTap: () => _openMonthlyCheckInSheet(data),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                '签到日历',
                style: TextStyle(
                  color: theme.textPrimary,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Text(
                '连续签到 ${data.userStats.checkedInStreak} 天',
                key: const Key('profile_streak_days_text'),
                style: TextStyle(
                  color: theme.accentSoft,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 2),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: theme.textSecondary,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: List<Widget>.generate(7, (index) {
              final day = weekDays[index];
              final dateStr = StudyStatsAggregator.formatDate(day);
              final isToday = dateStr == todayStr;
              final isCheckedIn = checkedSet.contains(dateStr);

              return Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      weekdayLabels[index],
                      style: TextStyle(
                        color: isToday ? theme.accentSoft : theme.textMuted,
                        fontSize: 10.5,
                        fontWeight:
                            isToday ? FontWeight.w700 : FontWeight.w600,
                        letterSpacing: 0.4,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      width: 32,
                      height: 32,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: isCheckedIn
                            ? theme.accentPrimary
                            : (isToday
                                ? theme.accentPrimary.withValues(alpha: 0.14)
                                : Colors.transparent),
                        border: isToday && !isCheckedIn
                            ? Border.all(
                                color: theme.accentPrimary
                                    .withValues(alpha: 0.72),
                                width: 1.3,
                              )
                            : null,
                        boxShadow: isCheckedIn && isToday
                            ? [
                                BoxShadow(
                                  color: theme.accentPrimary
                                      .withValues(alpha: 0.42),
                                  blurRadius: 10,
                                ),
                              ]
                            : null,
                      ),
                      child: Text(
                        isToday ? '今' : '${day.day}',
                        style: TextStyle(
                          color: isCheckedIn
                              ? theme.onAccentPrimary
                              : (isToday
                                  ? theme.accentSoft
                                  : theme.textSecondary),
                          fontSize: isToday ? 13 : 12.5,
                          fontWeight: (isCheckedIn || isToday)
                              ? FontWeight.w700
                              : FontWeight.w500,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}

class _QuickWordbookPill extends StatelessWidget {
  const _QuickWordbookPill({
    required this.pillKey,
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.count,
    required this.onTap,
  });

  final Key pillKey;
  final IconData icon;
  final Color iconColor;
  final String label;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: pillKey,
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: theme.bgDeep.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: theme.borderSubtle),
          ),
          child: Row(
            children: [
              Icon(icon, size: 16, color: iconColor),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: theme.textPrimary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                '$count',
                style: TextStyle(
                  color: theme.accentSoft,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 2),
              Icon(
                Icons.chevron_right_rounded,
                size: 15,
                color: theme.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OverviewMetricCell extends StatelessWidget {
  const _OverviewMetricCell({
    required this.cellKey,
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
    required this.unit,
  });

  final Key cellKey;
  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return Container(
      key: cellKey,
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
      decoration: BoxDecoration(
        color: theme.bgDeep.withValues(alpha: 0.68),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: iconColor.withValues(alpha: 0.9)),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: theme.textMuted,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                value,
                style: TextStyle(
                  color: theme.textPrimary,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  height: 1.0,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 4),
              Text(
                unit,
                style: TextStyle(
                  color: theme.textMuted,
                  fontSize: 11.5,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Minimalist full-month check-in calendar sheet supporting historical month
/// navigation (`< YYYY年M月 >`) and highlighting all checked-in dates + today.
class _MonthlyCheckInCalendarSheet extends StatefulWidget {
  const _MonthlyCheckInCalendarSheet({
    required this.repository,
    required this.streakDays,
    required this.totalCheckedInDays,
    required this.initialCheckedInDates,
  });

  final VocabRepository repository;
  final int streakDays;
  final int totalCheckedInDays;
  final Set<String> initialCheckedInDates;

  @override
  State<_MonthlyCheckInCalendarSheet> createState() =>
      _MonthlyCheckInCalendarSheetState();
}

class _MonthlyCheckInCalendarSheetState
    extends State<_MonthlyCheckInCalendarSheet> {
  late DateTime _today;
  late DateTime _displayedMonth;
  Set<String> _checkedInDates = <String>{};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _today = DateTime(now.year, now.month, now.day);
    _displayedMonth = DateTime(_today.year, _today.month);
    _checkedInDates = Set<String>.of(widget.initialCheckedInDates);
    _loadMonth(_displayedMonth);
  }

  bool get _canGoNextMonth =>
      _displayedMonth.year < _today.year ||
      (_displayedMonth.year == _today.year &&
          _displayedMonth.month < _today.month);

  Future<void> _loadMonth(DateTime month) async {
    setState(() => _loading = true);
    final start = DateTime(month.year, month.month, 1);
    final end = DateTime(month.year, month.month + 1, 0);
    final analytics = widget.repository.analytics;
    Set<String> dates = widget.initialCheckedInDates;
    if (analytics != null) {
      try {
        dates = await analytics.getCheckedInDatesInRange(
          StudyStatsAggregator.formatDate(start),
          StudyStatsAggregator.formatDate(end),
        );
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _displayedMonth = month;
      _checkedInDates = dates;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final todayStr = StudyStatsAggregator.formatDate(_today);
    const weekdayHeaders = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];

    final firstDay = DateTime(_displayedMonth.year, _displayedMonth.month, 1);
    final daysInMonth =
        DateTime(_displayedMonth.year, _displayedMonth.month + 1, 0).day;
    final leadingBlanks = firstDay.weekday - DateTime.monday;
    final totalCells = leadingBlanks + daysInMonth;
    final rowCount = (totalCells / 7).ceil();

    final monthCheckedCount = _checkedInDates.where((date) {
      final parsed = StudyStatsAggregator.parseDate(date);
      return parsed != null &&
          parsed.year == _displayedMonth.year &&
          parsed.month == _displayedMonth.month;
    }).length;

    return Container(
      key: const Key('monthly_checkin_calendar_sheet'),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            theme.surfaceElevated,
            theme.bgDeep,
          ],
        ),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(
          top: BorderSide(
            color: theme.borderHighlight.withValues(alpha: 0.72),
            width: 1,
          ),
        ),
      ),
      padding: EdgeInsets.fromLTRB(20, 12, 20, 22 + bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: theme.textMuted.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              const GeminiStarEmblem(size: 16, glowIntensity: 0.85),
              const SizedBox(width: 8),
              Text(
                '签到日历',
                style: TextStyle(
                  color: theme.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Text(
                '连续 ${widget.streakDays} 天 · 累计 ${widget.totalCheckedInDays} 天',
                style: TextStyle(
                  color: theme.accentSoft,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          // Month switcher row.
          Row(
            children: [
              IconButton(
                key: const Key('calendar_prev_month_btn'),
                onPressed: () {
                  AppHaptics.selectionClick();
                  _loadMonth(
                    DateTime(_displayedMonth.year, _displayedMonth.month - 1),
                  );
                },
                icon: Icon(
                  Icons.chevron_left_rounded,
                  color: theme.textPrimary,
                ),
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                padding: EdgeInsets.zero,
              ),
              Expanded(
                child: Column(
                  children: [
                    Text(
                      '${_displayedMonth.year}年${_displayedMonth.month}月',
                      key: const Key('calendar_month_title'),
                      style: TextStyle(
                        color: theme.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '本月已签到 $monthCheckedCount 天',
                      style: TextStyle(
                        color: theme.textMuted,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: const Key('calendar_next_month_btn'),
                onPressed: _canGoNextMonth
                    ? () {
                        AppHaptics.selectionClick();
                        _loadMonth(
                          DateTime(
                            _displayedMonth.year,
                            _displayedMonth.month + 1,
                          ),
                        );
                      }
                    : null,
                icon: Icon(
                  Icons.chevron_right_rounded,
                  color: _canGoNextMonth
                      ? theme.textPrimary
                      : theme.textMuted.withValues(alpha: 0.35),
                ),
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                padding: EdgeInsets.zero,
              ),
            ],
          ),
          const SizedBox(height: 14),
          // Weekday headers.
          Row(
            children: [
              for (final label in weekdayHeaders)
                Expanded(
                  child: Center(
                    child: Text(
                      label,
                      style: TextStyle(
                        color: theme.textMuted,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          // Calendar grid.
          if (_loading)
            SizedBox(
              height: 210,
              child: Center(
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: theme.accentPrimary,
                ),
              ),
            )
          else
            Column(
              children: List<Widget>.generate(rowCount, (row) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: List<Widget>.generate(7, (col) {
                      final cellIdx = row * 7 + col;
                      final dayNum = cellIdx - leadingBlanks + 1;
                      if (dayNum < 1 || dayNum > daysInMonth) {
                        return const Expanded(child: SizedBox(height: 34));
                      }

                      final date = DateTime(
                        _displayedMonth.year,
                        _displayedMonth.month,
                        dayNum,
                      );
                      final dateStr = StudyStatsAggregator.formatDate(date);
                      final isToday = dateStr == todayStr;
                      final isCheckedIn = _checkedInDates.contains(dateStr);
                      final isFuture = date.isAfter(_today);

                      return Expanded(
                        child: Center(
                          child: Container(
                            width: 34,
                            height: 34,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isCheckedIn
                                  ? theme.accentPrimary
                                  : (isToday
                                      ? theme.accentPrimary
                                          .withValues(alpha: 0.14)
                                      : Colors.transparent),
                              border: isToday && !isCheckedIn
                                  ? Border.all(
                                      color: theme.accentPrimary
                                          .withValues(alpha: 0.72),
                                      width: 1.3,
                                    )
                                  : null,
                            ),
                            child: Text(
                              isToday ? '今' : '$dayNum',
                              style: TextStyle(
                                color: isCheckedIn
                                    ? theme.onAccentPrimary
                                    : (isToday
                                        ? theme.accentSoft
                                        : (isFuture
                                            ? theme.textMuted
                                                .withValues(alpha: 0.42)
                                            : theme.textSecondary)),
                                fontSize: isToday ? 13 : 12.5,
                                fontWeight: (isCheckedIn || isToday)
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                );
              }),
            ),
        ],
      ),
    );
  }
}

class _CustomNumberDialog extends StatefulWidget {
  const _CustomNumberDialog({
    required this.title,
    required this.subtitle,
    required this.min,
    required this.max,
    this.initialValue,
  });

  final String title;
  final String subtitle;
  final int min;
  final int max;
  final int? initialValue;

  @override
  State<_CustomNumberDialog> createState() => _CustomNumberDialogState();
}

class _CustomNumberDialogState extends State<_CustomNumberDialog> {
  late final TextEditingController _controller;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.initialValue != null ? '${widget.initialValue}' : '',
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final parsed = int.tryParse(_controller.text.trim());
    if (parsed == null || parsed < widget.min || parsed > widget.max) {
      setState(() {
        _errorText = '请输入 ${widget.min} ~ ${widget.max} 之间的正整数';
      });
      return;
    }
    Navigator.of(context).pop(parsed);
  }

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28),
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        decoration: BoxDecoration(
          color: theme.surfaceElevated,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: theme.borderHighlight),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.52),
              blurRadius: 28,
              offset: const Offset(0, 14),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.title,
              style: TextStyle(
                color: theme.textPrimary,
                fontSize: 16.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              widget.subtitle,
              style: TextStyle(
                color: theme.textSecondary,
                fontSize: 12.5,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const Key('study_plan_custom_number_input'),
              controller: _controller,
              autofocus: true,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onSubmitted: (_) => _submit(),
              onChanged: (_) {
                if (_errorText != null) {
                  setState(() => _errorText = null);
                }
              },
              style: TextStyle(
                color: theme.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
              decoration: InputDecoration(
                hintText: '${widget.min} ~ ${widget.max}',
                hintStyle: TextStyle(color: theme.textMuted),
                suffixText: '词 / 天',
                suffixStyle: TextStyle(
                  color: theme.textMuted,
                  fontSize: 12.5,
                ),
                errorText: _errorText,
                filled: true,
                fillColor: theme.bgDeep,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: theme.borderSubtle),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: theme.borderSubtle),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: theme.accentPrimary),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: TextButton.styleFrom(
                    foregroundColor: theme.textSecondary,
                  ),
                  child: const Text('取消'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const Key('study_plan_custom_number_save_btn'),
                  onPressed: _submit,
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.accentPrimary,
                    foregroundColor: theme.onAccentPrimary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    '确定',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StudyPlanPickerSheet extends StatefulWidget {
  const _StudyPlanPickerSheet({
    required this.initialDailyNewGoal,
    required this.initialDailyReviewCap,
    required this.remainingUnlearned,
    this.currentBookName,
  });

  final int initialDailyNewGoal;
  final int initialDailyReviewCap;
  final int remainingUnlearned;
  final String? currentBookName;

  @override
  State<_StudyPlanPickerSheet> createState() => _StudyPlanPickerSheetState();
}

class _StudyPlanPickerSheetState extends State<_StudyPlanPickerSheet> {
  static final List<int> _newPresets = List<int>.generate(
    20,
    (index) => (index + 1) * 5,
  );
  static final List<int> _reviewPresets = List<int>.generate(
    14,
    (index) => 40 + index * 20,
  );

  static int get _customNewIndex => _newPresets.length;
  static int get _customReviewIndex => _reviewPresets.length;

  late final FixedExtentScrollController _newController;
  late final FixedExtentScrollController _reviewController;

  int _activeTab = 0;
  late int _newIndex;
  late int _reviewIndex;
  int? _customNewGoal;
  int? _customReviewCap;

  @override
  void initState() {
    super.initState();
    if (widget.initialDailyNewGoal > 100) {
      _newIndex = _customNewIndex;
      _customNewGoal = widget.initialDailyNewGoal.clamp(101, 500);
    } else {
      final presetIdx = _newPresets.indexOf(widget.initialDailyNewGoal);
      if (presetIdx != -1) {
        _newIndex = presetIdx;
      } else {
        _newIndex =
            ((widget.initialDailyNewGoal / 5).round() - 1).clamp(0, 19);
      }
    }

    if (widget.initialDailyReviewCap > 300) {
      _reviewIndex = _customReviewIndex;
      _customReviewCap = widget.initialDailyReviewCap.clamp(301, 1000);
    } else {
      final presetIdx = _reviewPresets.indexOf(widget.initialDailyReviewCap);
      if (presetIdx != -1) {
        _reviewIndex = presetIdx;
      } else {
        _reviewIndex =
            (((widget.initialDailyReviewCap - 40) / 20).round()).clamp(0, 13);
      }
    }

    _newController = FixedExtentScrollController(initialItem: _newIndex);
    _reviewController = FixedExtentScrollController(initialItem: _reviewIndex);
  }

  @override
  void dispose() {
    _newController.dispose();
    _reviewController.dispose();
    super.dispose();
  }

  int get _effectiveNewGoal {
    if (_newIndex == _customNewIndex) {
      return _customNewGoal ?? widget.initialDailyNewGoal;
    }
    return _newPresets[_newIndex];
  }

  int get _effectiveReviewCap {
    if (_reviewIndex == _customReviewIndex) {
      return _customReviewCap ?? widget.initialDailyReviewCap;
    }
    return _reviewPresets[_reviewIndex];
  }

  bool get _needsReviewWarning => _effectiveReviewCap < _effectiveNewGoal * 2;

  Future<bool> _promptCustomNewGoal() async {
    final value = await showDialog<int>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.68),
      builder: (_) => _CustomNumberDialog(
        title: '自定义每日新学',
        subtitle: '请输入 101 ~ 500 之间的正整数',
        min: 101,
        max: 500,
        initialValue: _customNewGoal,
      ),
    );
    if (value == null || !mounted) return false;
    setState(() {
      _customNewGoal = value;
      _newIndex = _customNewIndex;
    });
    return true;
  }

  Future<bool> _promptCustomReviewCap() async {
    final value = await showDialog<int>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.68),
      builder: (_) => _CustomNumberDialog(
        title: '自定义每日复习上限',
        subtitle: '请输入 301 ~ 1000 之间的正整数',
        min: 301,
        max: 1000,
        initialValue: _customReviewCap,
      ),
    );
    if (value == null || !mounted) return false;
    setState(() {
      _customReviewCap = value;
      _reviewIndex = _customReviewIndex;
    });
    return true;
  }

  Future<void> _handleConfirm() async {
    if (_newIndex == _customNewIndex && _customNewGoal == null) {
      setState(() => _activeTab = 0);
      final ok = await _promptCustomNewGoal();
      if (!ok || !mounted) return;
    }
    if (_reviewIndex == _customReviewIndex && _customReviewCap == null) {
      setState(() => _activeTab = 1);
      final ok = await _promptCustomReviewCap();
      if (!ok || !mounted) return;
    }

    Navigator.of(context).pop((
      dailyNewGoal: _effectiveNewGoal,
      dailyReviewCap: _effectiveReviewCap,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final finishText = formatEstimatedFinishDate(
      remainingUnlearned: widget.remainingUnlearned,
      dailyNewGoal: _effectiveNewGoal,
    );
    final daysNeeded = widget.remainingUnlearned > 0
        ? (widget.remainingUnlearned / _effectiveNewGoal).ceil()
        : 0;

    final newLabels = [
      for (final preset in _newPresets) '$preset 词',
      _customNewGoal != null ? '自定义 ($_customNewGoal 词)' : '自定义 (>100)',
    ];
    final reviewLabels = [
      for (final preset in _reviewPresets) '$preset 词',
      _customReviewCap != null ? '自定义 ($_customReviewCap 词)' : '自定义 (>300)',
    ];

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            theme.surfaceElevated,
            theme.bgDeep,
          ],
        ),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(
          top: BorderSide(
            color: theme.borderHighlight.withValues(alpha: 0.72),
            width: 1,
          ),
        ),
      ),
      padding: EdgeInsets.fromLTRB(20, 12, 20, 18 + bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: theme.textMuted.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Text(
                '调整学习计划',
                style: TextStyle(
                  color: theme.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                style: TextButton.styleFrom(
                  foregroundColor: theme.textSecondary,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  minimumSize: const Size(0, 34),
                ),
                child: const Text('取消'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: theme.bgVoid.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: theme.borderSubtle),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _SegmentedPlanTab(
                    key: const Key('study_plan_tab_new'),
                    title: '每日新学',
                    valueBadge: _newIndex == _customNewIndex &&
                            _customNewGoal == null
                        ? '>100'
                        : '$_effectiveNewGoal 词',
                    selected: _activeTab == 0,
                    accent: theme.accentSoft,
                    onTap: () => setState(() => _activeTab = 0),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _SegmentedPlanTab(
                    key: const Key('study_plan_tab_review'),
                    title: '每日复习上限',
                    valueBadge: _reviewIndex == _customReviewIndex &&
                            _customReviewCap == null
                        ? '>300'
                        : '$_effectiveReviewCap 词',
                    selected: _activeTab == 1,
                    accent: theme.accentSecondary,
                    onTap: () => setState(() => _activeTab = 1),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          IndexedStack(
            index: _activeTab,
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _DarkWheelPicker(
                    wheelKey: const Key('study_plan_new_wheel'),
                    controller: _newController,
                    labels: newLabels,
                    selectedIndex: _newIndex,
                    accentColor: theme.accentSoft,
                    onSelectedIndexChanged: (index) {
                      AppHaptics.selectionClick();
                      setState(() => _newIndex = index);
                    },
                    onSelectedItemTap: (index) {
                      if (index == _customNewIndex) {
                        _promptCustomNewGoal();
                      }
                    },
                  ),
                  if (_newIndex == _customNewIndex) ...[
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      key: const Key('study_plan_custom_new_btn'),
                      onPressed: _promptCustomNewGoal,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: theme.accentSoft,
                        side: BorderSide(color: theme.borderHighlight),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                      ),
                      icon: const Icon(Icons.edit_outlined, size: 15),
                      label: Text(
                        _customNewGoal != null
                            ? '编辑自定义词数 ($_customNewGoal 词)'
                            : '输入自定义词数 (101~500)',
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color: theme.surfaceCard.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: theme.borderSubtle),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.auto_awesome_rounded,
                          size: 16,
                          color: theme.accentTertiary.withValues(alpha: 0.92),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                finishText,
                                key: const Key('study_plan_sheet_finish_date'),
                                style: TextStyle(
                                  color: theme.textPrimary,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (widget.remainingUnlearned > 0) ...[
                                const SizedBox(height: 2),
                                Text(
                                  '${widget.currentBookName ?? '当前词书'} · 剩余 ${widget.remainingUnlearned} 词（约 $daysNeeded 天）',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: theme.textMuted,
                                    fontSize: 11.5,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _DarkWheelPicker(
                    wheelKey: const Key('study_plan_review_wheel'),
                    controller: _reviewController,
                    labels: reviewLabels,
                    selectedIndex: _reviewIndex,
                    accentColor: theme.accentSecondary,
                    onSelectedIndexChanged: (index) {
                      AppHaptics.selectionClick();
                      setState(() => _reviewIndex = index);
                    },
                    onSelectedItemTap: (index) {
                      if (index == _customReviewIndex) {
                        _promptCustomReviewCap();
                      }
                    },
                  ),
                  if (_reviewIndex == _customReviewIndex) ...[
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      key: const Key('study_plan_custom_review_btn'),
                      onPressed: _promptCustomReviewCap,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: theme.accentSecondary,
                        side: BorderSide(
                          color: theme.accentSecondary.withValues(alpha: 0.45),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                      ),
                      icon: const Icon(Icons.edit_outlined, size: 15),
                      label: Text(
                        _customReviewCap != null
                            ? '编辑自定义上限 ($_customReviewCap 词)'
                            : '输入自定义上限 (301~1000)',
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color: _needsReviewWarning
                          ? theme.warningColor.withValues(alpha: 0.12)
                          : theme.surfaceCard.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: _needsReviewWarning
                            ? theme.warningColor.withValues(alpha: 0.42)
                            : theme.borderSubtle,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          _needsReviewWarning
                              ? Icons.tips_and_updates_outlined
                              : Icons.verified_outlined,
                          size: 16,
                          color: _needsReviewWarning
                              ? theme.warningColor
                              : theme.successColor,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _needsReviewWarning
                                ? '新学较多，建议适当提高复习上限'
                                : '复习上限充足，可稳定承接每日新学 $_effectiveNewGoal 词的记忆巩固',
                            key: _needsReviewWarning
                                ? const Key('study_plan_review_warning')
                                : const Key('study_plan_review_ok'),
                            style: TextStyle(
                              color: _needsReviewWarning
                                  ? theme.warningColor
                                  : theme.textSecondary,
                              fontSize: 12.5,
                              fontWeight: _needsReviewWarning
                                  ? FontWeight.w500
                                  : FontWeight.w400,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 18),
          FilledButton(
            key: const Key('study_plan_confirm_btn'),
            onPressed: _handleConfirm,
            style: FilledButton.styleFrom(
              backgroundColor: theme.accentPrimary,
              foregroundColor: theme.onAccentPrimary,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: const Text(
              '确认',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SegmentedPlanTab extends StatelessWidget {
  const _SegmentedPlanTab({
    super.key,
    required this.title,
    required this.valueBadge,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final String title;
  final String valueBadge;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
        decoration: BoxDecoration(
          color: selected
              ? accent.withValues(alpha: 0.16)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected
                ? accent.withValues(alpha: 0.45)
                : Colors.transparent,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              style: TextStyle(
                color: selected ? theme.textPrimary : theme.textSecondary,
                fontSize: 13,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              valueBadge,
              style: TextStyle(
                color: selected ? accent : theme.textMuted,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DarkWheelPicker extends StatelessWidget {
  const _DarkWheelPicker({
    required this.wheelKey,
    required this.controller,
    required this.labels,
    required this.selectedIndex,
    required this.accentColor,
    required this.onSelectedIndexChanged,
    required this.onSelectedItemTap,
  });

  final Key wheelKey;
  final FixedExtentScrollController controller;
  final List<String> labels;
  final int selectedIndex;
  final Color accentColor;
  final ValueChanged<int> onSelectedIndexChanged;
  final ValueChanged<int> onSelectedItemTap;

  static const double _itemExtent = 44.0;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return Container(
      height: 208,
      decoration: BoxDecoration(
        color: theme.bgVoid.withValues(alpha: 0.56),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          IgnorePointer(
            child: Container(
              height: _itemExtent,
              margin: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: 0.13),
                borderRadius: BorderRadius.circular(13),
                border: Border.all(
                  color: accentColor.withValues(alpha: 0.42),
                  width: 1,
                ),
              ),
            ),
          ),
          ListWheelScrollView.useDelegate(
            key: wheelKey,
            controller: controller,
            itemExtent: _itemExtent,
            diameterRatio: 1.45,
            perspective: 0.0028,
            squeeze: 1.05,
            physics: const FixedExtentScrollPhysics(),
            onSelectedItemChanged: onSelectedIndexChanged,
            childDelegate: ListWheelChildBuilderDelegate(
              childCount: labels.length,
              builder: (context, index) {
                final isSelected = index == selectedIndex;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    if (isSelected) {
                      onSelectedItemTap(index);
                    } else {
                      controller.animateToItem(
                        index,
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                      );
                    }
                  },
                  child: Center(
                    child: Text(
                      labels[index],
                      style: TextStyle(
                        color: isSelected ? theme.textPrimary : theme.textMuted,
                        fontSize: isSelected ? 17.5 : 14.5,
                        fontWeight:
                            isSelected ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 52,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(20)),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      theme.bgVoid.withValues(alpha: 0.88),
                      theme.bgVoid.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            height: 52,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius:
                      const BorderRadius.vertical(bottom: Radius.circular(20)),
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [
                      theme.bgVoid.withValues(alpha: 0.88),
                      theme.bgVoid.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
