import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models/user_data_models.dart';
import '../services/study_stats_service.dart';
import '../services/vocab_repository.dart';
import '../theme/app_theme.dart';
import '../utils/app_haptics.dart';

/// Viewing period toggle for each chart card on [StatsOverviewScreen].
enum _StatsRangeMode {
  week('最近一周'),
  month('按月查看');

  const _StatsRangeMode(this.label);

  final String label;
}

/// Dual-chart study statistics overview page (`概览`):
/// 1. Word input volume (`单词输入量`): native [CustomPainter] rounded dual-color
///    stacked bar chart (learn + review) with tap-to-inspect day details.
/// 2. Study duration (`学习时长`): native [CustomPainter] minimalist line + dot
///    chart with direct minute labels and glowing selected point.
class StatsOverviewScreen extends StatefulWidget {
  const StatsOverviewScreen({
    super.key,
    required this.repository,
    this.now,
  });

  final VocabRepository repository;
  final DateTime? now;

  @override
  State<StatsOverviewScreen> createState() => _StatsOverviewScreenState();
}

class _StatsOverviewScreenState extends State<StatsOverviewScreen> {
  bool _loading = true;
  bool _refreshing = false;

  _StatsRangeMode _wordRange = _StatsRangeMode.week;
  _StatsRangeMode _durationRange = _StatsRangeMode.week;

  late DateTime _today;
  late DateTime _wordMonth;
  late DateTime _durationMonth;

  List<DailyStudyLog> _weekLogs = const [];
  List<DailyStudyLog> _wordMonthLogs = const [];
  List<DailyStudyLog> _durationMonthLogs = const [];

  int _selectedWordIndex = 6;
  int _selectedDurationIndex = 6;

  @override
  void initState() {
    super.initState();
    final base = widget.now ?? DateTime.now();
    _today = DateTime(base.year, base.month, base.day);
    _wordMonth = DateTime(_today.year, _today.month);
    _durationMonth = DateTime(_today.year, _today.month);
    _loadAllData();
  }

  String get _todayStr => StudyStatsAggregator.formatDate(_today);

  bool _canStepForwardMonth(DateTime month) {
    return month.year < _today.year ||
        (month.year == _today.year && month.month < _today.month);
  }

  Future<List<DailyStudyLog>> _fetchLogsRange(
    DateTime start,
    DateTime end,
  ) async {
    final analytics = widget.repository.analytics;
    if (analytics == null) return const [];
    try {
      return await analytics.getDailyStudyLogsRange(
        StudyStatsAggregator.formatDate(start),
        StudyStatsAggregator.formatDate(end),
      );
    } catch (_) {
      return const [];
    }
  }

  Future<List<DailyStudyLog>> _loadMonthSeries(DateTime month) async {
    final start = DateTime(month.year, month.month, 1);
    final end = DateTime(month.year, month.month + 1, 0);
    final raw = await _fetchLogsRange(start, end);
    return StudyStatsAggregator.buildMonthSeries(
      raw,
      year: month.year,
      month: month.month,
    );
  }

  int _defaultSelectedIndexForMonth(List<DailyStudyLog> series) {
    if (series.isEmpty) return 0;
    final todayIdx = series.indexWhere((log) => log.date == _todayStr);
    if (todayIdx >= 0) return todayIdx;
    return series.length - 1;
  }

  Future<void> _loadAllData({bool isRefresh = false}) async {
    if (isRefresh) {
      setState(() => _refreshing = true);
    } else {
      setState(() => _loading = true);
    }

    final base = widget.now ?? DateTime.now();
    _today = DateTime(base.year, base.month, base.day);

    final weekStart = _today.subtract(const Duration(days: 6));
    final rawWeek = await _fetchLogsRange(weekStart, _today);
    final weekSeries = StudyStatsAggregator.buildLast7DaysSeries(
      rawWeek,
      now: _today,
    );

    final wordMonthSeries = await _loadMonthSeries(_wordMonth);
    final durationMonthSeries = (_durationMonth.year == _wordMonth.year &&
            _durationMonth.month == _wordMonth.month)
        ? wordMonthSeries
        : await _loadMonthSeries(_durationMonth);

    if (!mounted) return;
    setState(() {
      _weekLogs = weekSeries;
      _wordMonthLogs = wordMonthSeries;
      _durationMonthLogs = durationMonthSeries;

      final activeWordSeries = _activeWordLogs;
      if (_selectedWordIndex < 0 ||
          _selectedWordIndex >= activeWordSeries.length) {
        _selectedWordIndex = _wordRange == _StatsRangeMode.week
            ? math.max(0, activeWordSeries.length - 1)
            : _defaultSelectedIndexForMonth(activeWordSeries);
      } else if (!isRefresh) {
        _selectedWordIndex = _wordRange == _StatsRangeMode.week
            ? math.max(0, activeWordSeries.length - 1)
            : _defaultSelectedIndexForMonth(activeWordSeries);
      }

      final activeDurationSeries = _activeDurationLogs;
      if (_selectedDurationIndex < 0 ||
          _selectedDurationIndex >= activeDurationSeries.length) {
        _selectedDurationIndex = _durationRange == _StatsRangeMode.week
            ? math.max(0, activeDurationSeries.length - 1)
            : _defaultSelectedIndexForMonth(activeDurationSeries);
      } else if (!isRefresh) {
        _selectedDurationIndex = _durationRange == _StatsRangeMode.week
            ? math.max(0, activeDurationSeries.length - 1)
            : _defaultSelectedIndexForMonth(activeDurationSeries);
      }

      _loading = false;
      _refreshing = false;
    });
  }

  List<DailyStudyLog> get _activeWordLogs =>
      _wordRange == _StatsRangeMode.week ? _weekLogs : _wordMonthLogs;

  List<DailyStudyLog> get _activeDurationLogs =>
      _durationRange == _StatsRangeMode.week ? _weekLogs : _durationMonthLogs;

  void _setWordRange(_StatsRangeMode mode) {
    if (_wordRange == mode) return;
    AppHaptics.selectionClick();
    setState(() {
      _wordRange = mode;
      final series = _activeWordLogs;
      _selectedWordIndex = mode == _StatsRangeMode.week
          ? math.max(0, series.length - 1)
          : _defaultSelectedIndexForMonth(series);
    });
  }

  void _setDurationRange(_StatsRangeMode mode) {
    if (_durationRange == mode) return;
    AppHaptics.selectionClick();
    setState(() {
      _durationRange = mode;
      final series = _activeDurationLogs;
      _selectedDurationIndex = mode == _StatsRangeMode.week
          ? math.max(0, series.length - 1)
          : _defaultSelectedIndexForMonth(series);
    });
  }

  Future<void> _stepWordMonth(int deltaMonths) async {
    final target = DateTime(_wordMonth.year, _wordMonth.month + deltaMonths);
    if (deltaMonths > 0 && !_canStepForwardMonth(_wordMonth)) return;
    AppHaptics.selectionClick();
    final series = await _loadMonthSeries(target);
    if (!mounted) return;
    setState(() {
      _wordMonth = target;
      _wordMonthLogs = series;
      _selectedWordIndex = _defaultSelectedIndexForMonth(series);
    });
  }

  Future<void> _stepDurationMonth(int deltaMonths) async {
    final target =
        DateTime(_durationMonth.year, _durationMonth.month + deltaMonths);
    if (deltaMonths > 0 && !_canStepForwardMonth(_durationMonth)) return;
    AppHaptics.selectionClick();
    final series = await _loadMonthSeries(target);
    if (!mounted) return;
    setState(() {
      _durationMonth = target;
      _durationMonthLogs = series;
      _selectedDurationIndex = _defaultSelectedIndexForMonth(series);
    });
  }

  String _formatDateLabel(String dateStr) {
    if (dateStr == _todayStr) return '今日';
    final parsed = StudyStatsAggregator.parseDate(dateStr);
    if (parsed == null) return dateStr;
    return '${parsed.month}月${parsed.day}日';
  }

  Color _learnColor(AppThemePack theme) =>
      theme.isDefault ? theme.warningColor : theme.accentPrimary;

  Color _reviewColor(AppThemePack theme) =>
      theme.isDefault ? theme.accentPrimary : theme.accentSecondary;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      key: const Key('stats_overview_screen'),
      backgroundColor: theme.bgVoid,
      body: StarryNightBackground(
        isCheckedIn: true,
        child: SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 6, 8, 4),
                    child: Row(
                      children: [
                        IconButton(
                          key: const Key('stats_overview_back_btn'),
                          onPressed: () => Navigator.of(context).pop(),
                          icon: Icon(
                            Icons.arrow_back_ios_new_rounded,
                            size: 19,
                            color: theme.textPrimary,
                          ),
                          tooltip: '返回',
                        ),
                        Expanded(
                          child: Text(
                            '概览',
                            style: TextStyle(
                              color: theme.textPrimary,
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        IconButton(
                          key: const Key('stats_overview_refresh_btn'),
                          onPressed: _refreshing
                              ? null
                              : () {
                                  AppHaptics.selectionClick();
                                  _loadAllData(isRefresh: true);
                                },
                          tooltip: '刷新数据',
                          icon: _refreshing
                              ? SizedBox(
                                  width: 17,
                                  height: 17,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: theme.accentPrimary,
                                  ),
                                )
                              : Icon(
                                  Icons.refresh_rounded,
                                  size: 21,
                                  color: theme.textSecondary,
                                ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: _loading
                        ? Center(
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: theme.accentPrimary,
                            ),
                          )
                        : SingleChildScrollView(
                            key: const Key('stats_overview_scroll_view'),
                            padding:
                                EdgeInsets.fromLTRB(20, 8, 20, 32 + bottomInset),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _buildWordInputCard(theme),
                                const SizedBox(height: 16),
                                _buildDurationCard(theme),
                              ],
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWordInputCard(AppThemePack theme) {
    final logs = _activeWordLogs;
    final safeIdx = logs.isEmpty
        ? 0
        : _selectedWordIndex.clamp(0, logs.length - 1);
    final selected =
        logs.isEmpty ? DailyStudyLog(date: _todayStr) : logs[safeIdx];
    final learnColor = _learnColor(theme);
    final reviewColor = _reviewColor(theme);

    return StarryGlassCard(
      key: const Key('stats_word_input_chart_card'),
      highlighted: true,
      borderRadius: 24,
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                '单词输入量',
                style: TextStyle(
                  color: theme.textPrimary,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              _ChartLegendDot(color: learnColor, label: '学习'),
              const SizedBox(width: 12),
              _ChartLegendDot(color: reviewColor, label: '复习'),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              _RangeSegmentedToggle(
                weekKey: const Key('word_chart_tab_week'),
                monthKey: const Key('word_chart_tab_month'),
                selected: _wordRange,
                onChanged: _setWordRange,
              ),
              const Spacer(),
              if (_wordRange == _StatsRangeMode.month)
                _CompactMonthStepper(
                  month: _wordMonth,
                  canStepForward: _canStepForwardMonth(_wordMonth),
                  onPrev: () => _stepWordMonth(-1),
                  onNext: () => _stepWordMonth(1),
                ),
            ],
          ),
          const SizedBox(height: 18),
          _InteractiveChartViewport(
            itemCount: logs.length,
            isMonthly: _wordRange == _StatsRangeMode.month,
            height: 184,
            onSelectIndex: (index) {
              if (index == _selectedWordIndex) return;
              AppHaptics.selectionClick();
              setState(() => _selectedWordIndex = index);
            },
            painterBuilder: (_) => _StackedWordBarChartPainter(
              logs: logs,
              selectedIndex: safeIdx,
              learnColor: learnColor,
              reviewColor: reviewColor,
              railColor: theme.textMuted.withValues(alpha: 0.16),
              selectedRailColor: theme.accentSoft.withValues(alpha: 0.28),
              labelColor: theme.textMuted,
              selectedLabelColor: theme.textPrimary,
              todayDateStr: _todayStr,
              isMonthly: _wordRange == _StatsRangeMode.month,
            ),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              color: theme.bgDeep.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: theme.borderSubtle),
            ),
            child: Row(
              children: [
                Text(
                  _formatDateLabel(selected.date),
                  key: const Key('word_chart_selected_date'),
                  style: TextStyle(
                    color: theme.textSecondary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                _MetricDotValue(
                  dotColor: learnColor,
                  textKey: const Key('word_chart_selected_learn'),
                  text: '当日学习 ${selected.learnCount} 词',
                ),
                const SizedBox(width: 14),
                _MetricDotValue(
                  dotColor: reviewColor,
                  textKey: const Key('word_chart_selected_review'),
                  text: '当日复习 ${selected.reviewCount} 词',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDurationCard(AppThemePack theme) {
    final logs = _activeDurationLogs;
    final safeIdx = logs.isEmpty
        ? 0
        : _selectedDurationIndex.clamp(0, logs.length - 1);
    final selected =
        logs.isEmpty ? DailyStudyLog(date: _todayStr) : logs[safeIdx];
    final lineColor = theme.accentSecondary;
    final dotColor = theme.accentPrimary;

    return StarryGlassCard(
      key: const Key('stats_duration_chart_card'),
      highlighted: true,
      borderRadius: 24,
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                '学习时长',
                style: TextStyle(
                  color: theme.textPrimary,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '分钟',
                style: TextStyle(
                  color: theme.textMuted,
                  fontSize: 12,
                ),
              ),
              const Spacer(),
              _ChartLegendDot(color: dotColor, label: '前景专注'),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              _RangeSegmentedToggle(
                weekKey: const Key('duration_chart_tab_week'),
                monthKey: const Key('duration_chart_tab_month'),
                selected: _durationRange,
                onChanged: _setDurationRange,
              ),
              const Spacer(),
              if (_durationRange == _StatsRangeMode.month)
                _CompactMonthStepper(
                  month: _durationMonth,
                  canStepForward: _canStepForwardMonth(_durationMonth),
                  onPrev: () => _stepDurationMonth(-1),
                  onNext: () => _stepDurationMonth(1),
                ),
            ],
          ),
          const SizedBox(height: 18),
          _InteractiveChartViewport(
            itemCount: logs.length,
            isMonthly: _durationRange == _StatsRangeMode.month,
            height: 184,
            onSelectIndex: (index) {
              if (index == _selectedDurationIndex) return;
              AppHaptics.selectionClick();
              setState(() => _selectedDurationIndex = index);
            },
            painterBuilder: (_) => _DurationLineChartPainter(
              logs: logs,
              selectedIndex: safeIdx,
              lineColor: lineColor,
              dotColor: dotColor,
              dotInnerRingColor: theme.surfaceCard,
              railColor: theme.textMuted.withValues(alpha: 0.16),
              selectedRailColor: theme.accentSoft.withValues(alpha: 0.28),
              valueColor: theme.textSecondary,
              selectedValueColor: theme.textPrimary,
              labelColor: theme.textMuted,
              selectedLabelColor: theme.textPrimary,
              todayDateStr: _todayStr,
              isMonthly: _durationRange == _StatsRangeMode.month,
            ),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              color: theme.bgDeep.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: theme.borderSubtle),
            ),
            child: Row(
              children: [
                Text(
                  _formatDateLabel(selected.date),
                  key: const Key('duration_chart_selected_date'),
                  style: TextStyle(
                    color: theme.textSecondary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                _MetricDotValue(
                  dotColor: dotColor,
                  textKey: const Key('duration_chart_selected_value'),
                  text: '当日学习时长 ${selected.durationMinutes} 分钟',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ChartLegendDot extends StatelessWidget {
  const _ChartLegendDot({
    required this.color,
    required this.label,
  });

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color,
          ),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(
            color: theme.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

class _MetricDotValue extends StatelessWidget {
  const _MetricDotValue({
    required this.dotColor,
    required this.text,
    this.textKey,
  });

  final Color dotColor;
  final String text;
  final Key? textKey;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: dotColor,
          ),
        ),
        const SizedBox(width: 6),
        Text(
          text,
          key: textKey,
          style: TextStyle(
            color: theme.textPrimary,
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _RangeSegmentedToggle extends StatelessWidget {
  const _RangeSegmentedToggle({
    required this.weekKey,
    required this.monthKey,
    required this.selected,
    required this.onChanged,
  });

  final Key weekKey;
  final Key monthKey;
  final _StatsRangeMode selected;
  final ValueChanged<_StatsRangeMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: theme.bgDeep.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildTab(weekKey, _StatsRangeMode.week, theme),
          _buildTab(monthKey, _StatsRangeMode.month, theme),
        ],
      ),
    );
  }

  Widget _buildTab(Key key, _StatsRangeMode mode, AppThemePack theme) {
    final active = selected == mode;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: key,
        onTap: () => onChanged(mode),
        borderRadius: BorderRadius.circular(8),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
          decoration: BoxDecoration(
            color: active
                ? theme.accentPrimary.withValues(alpha: 0.22)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            mode.label,
            style: TextStyle(
              color: active ? theme.textPrimary : theme.textMuted,
              fontSize: 12,
              fontWeight: active ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

class _CompactMonthStepper extends StatelessWidget {
  const _CompactMonthStepper({
    required this.month,
    required this.canStepForward,
    required this.onPrev,
    required this.onNext,
  });

  final DateTime month;
  final bool canStepForward;
  final VoidCallback onPrev;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: onPrev,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Icon(
              Icons.chevron_left_rounded,
              size: 18,
              color: theme.textSecondary,
            ),
          ),
        ),
        Text(
          '${month.year}年${month.month}月',
          style: TextStyle(
            color: theme.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        InkWell(
          onTap: canStepForward ? onNext : null,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: canStepForward
                  ? theme.textSecondary
                  : theme.textMuted.withValues(alpha: 0.35),
            ),
          ),
        ),
      ],
    );
  }
}

/// Interactive chart host supporting full-width weekly layout and smooth
/// horizontal scrolling for monthly series with exact column hit-testing.
class _InteractiveChartViewport extends StatelessWidget {
  const _InteractiveChartViewport({
    required this.itemCount,
    required this.isMonthly,
    required this.height,
    required this.onSelectIndex,
    required this.painterBuilder,
  });

  final int itemCount;
  final bool isMonthly;
  final double height;
  final ValueChanged<int> onSelectIndex;
  final CustomPainter Function(double canvasWidth) painterBuilder;

  static const double _monthlyMinColWidth = 26.0;

  @override
  Widget build(BuildContext context) {
    if (itemCount <= 0) {
      return SizedBox(height: height);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final viewportWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 320.0;
        final canvasWidth = isMonthly
            ? math.max(viewportWidth, itemCount * _monthlyMinColWidth)
            : viewportWidth;

        void handleTap(Offset localPosition) {
          final colWidth = canvasWidth / itemCount;
          if (colWidth <= 0) return;
          final idx = (localPosition.dx / colWidth).floor().clamp(
                0,
                itemCount - 1,
              );
          onSelectIndex(idx);
        }

        final chart = GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (details) => handleTap(details.localPosition),
          child: SizedBox(
            width: canvasWidth,
            height: height,
            child: CustomPaint(
              painter: painterBuilder(canvasWidth),
            ),
          ),
        );

        if (!isMonthly || canvasWidth <= viewportWidth + 0.5) {
          return chart;
        }

        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          child: chart,
        );
      },
    );
  }
}

class _StackedWordBarChartPainter extends CustomPainter {
  const _StackedWordBarChartPainter({
    required this.logs,
    required this.selectedIndex,
    required this.learnColor,
    required this.reviewColor,
    required this.railColor,
    required this.selectedRailColor,
    required this.labelColor,
    required this.selectedLabelColor,
    required this.todayDateStr,
    required this.isMonthly,
  });

  final List<DailyStudyLog> logs;
  final int selectedIndex;
  final Color learnColor;
  final Color reviewColor;
  final Color railColor;
  final Color selectedRailColor;
  final Color labelColor;
  final Color selectedLabelColor;
  final String todayDateStr;
  final bool isMonthly;

  @override
  void paint(Canvas canvas, Size size) {
    if (logs.isEmpty || size.width <= 0 || size.height <= 0) return;

    const topPadding = 12.0;
    const bottomAxisHeight = 26.0;
    final plotBottom = math.max(topPadding + 10.0, size.height - bottomAxisHeight);
    final plotHeight = plotBottom - topPadding;

    final colWidth = size.width / logs.length;
    final barWidth = isMonthly
        ? math.min(10.0, colWidth * 0.44)
        : math.min(15.0, colWidth * 0.34);
    final railWidth = isMonthly ? 2.0 : 2.5;
    final barRadius = Radius.circular(barWidth / 2);

    var maxTotal = 0;
    for (final log in logs) {
      if (log.totalWordCount > maxTotal) {
        maxTotal = log.totalWordCount;
      }
    }
    final scaleMax = maxTotal <= 0 ? 1.0 : maxTotal * 1.12;

    final railPaint = Paint()..style = PaintingStyle.fill;
    final learnPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = learnColor;
    final reviewPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = reviewColor;

    for (var i = 0; i < logs.length; i++) {
      final log = logs[i];
      final isSelected = i == selectedIndex;
      final cx = (i + 0.5) * colWidth;

      // Minimalist vertical background rail.
      railPaint.color = isSelected ? selectedRailColor : railColor;
      final railRect = RRect.fromRectAndRadius(
        Rect.fromLTRB(
          cx - railWidth / 2,
          topPadding,
          cx + railWidth / 2,
          plotBottom,
        ),
        Radius.circular(railWidth / 2),
      );
      canvas.drawRRect(railRect, railPaint);

      final total = log.totalWordCount;
      if (total > 0) {
        final rawBarHeight = (total / scaleMax) * plotHeight;
        final totalBarHeight = rawBarHeight.clamp(8.0, plotHeight);
        final barTop = plotBottom - totalBarHeight;
        final fullBarRect = Rect.fromLTRB(
          cx - barWidth / 2,
          barTop,
          cx + barWidth / 2,
          plotBottom,
        );
        final fullBarRRect = RRect.fromRectAndRadius(fullBarRect, barRadius);

        canvas.save();
        canvas.clipRRect(fullBarRRect);

        if (log.learnCount > 0 && log.reviewCount > 0) {
          final learnFrac = log.learnCount / total;
          final learnH = (totalBarHeight * learnFrac).clamp(
            4.0,
            totalBarHeight - 4.0,
          );
          final splitY = plotBottom - learnH;

          // Bottom segment: learn.
          canvas.drawRect(
            Rect.fromLTRB(
              fullBarRect.left,
              splitY,
              fullBarRect.right,
              plotBottom,
            ),
            learnPaint,
          );
          // Top segment: review.
          canvas.drawRect(
            Rect.fromLTRB(
              fullBarRect.left,
              barTop,
              fullBarRect.right,
              splitY,
            ),
            reviewPaint,
          );
        } else if (log.learnCount > 0) {
          canvas.drawRect(fullBarRect, learnPaint);
        } else {
          canvas.drawRect(fullBarRect, reviewPaint);
        }

        canvas.restore();

        if (isSelected) {
          final ringPaint = Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2
            ..color = selectedLabelColor.withValues(alpha: 0.45);
          canvas.drawRRect(fullBarRRect.inflate(1.2), ringPaint);
        }
      }

      // X-axis date label.
      final label = _formatAxisLabel(log.date);
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            color: isSelected ? selectedLabelColor : labelColor,
            fontSize: isMonthly ? 10.0 : 11.0,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(cx - tp.width / 2, plotBottom + 8),
      );
    }
  }

  String _formatAxisLabel(String dateStr) {
    if (dateStr == todayDateStr) {
      return isMonthly ? '今' : '今日';
    }
    final dt = StudyStatsAggregator.parseDate(dateStr);
    if (dt == null) return '';
    if (isMonthly) {
      return '${dt.day}';
    }
    return '${dt.month}/${dt.day}';
  }

  @override
  bool shouldRepaint(covariant _StackedWordBarChartPainter oldDelegate) {
    return oldDelegate.logs != logs ||
        oldDelegate.selectedIndex != selectedIndex ||
        oldDelegate.learnColor != learnColor ||
        oldDelegate.reviewColor != reviewColor ||
        oldDelegate.railColor != railColor ||
        oldDelegate.selectedRailColor != selectedRailColor ||
        oldDelegate.labelColor != labelColor ||
        oldDelegate.selectedLabelColor != selectedLabelColor ||
        oldDelegate.todayDateStr != todayDateStr ||
        oldDelegate.isMonthly != isMonthly;
  }
}

class _DurationLineChartPainter extends CustomPainter {
  const _DurationLineChartPainter({
    required this.logs,
    required this.selectedIndex,
    required this.lineColor,
    required this.dotColor,
    required this.dotInnerRingColor,
    required this.railColor,
    required this.selectedRailColor,
    required this.valueColor,
    required this.selectedValueColor,
    required this.labelColor,
    required this.selectedLabelColor,
    required this.todayDateStr,
    required this.isMonthly,
  });

  final List<DailyStudyLog> logs;
  final int selectedIndex;
  final Color lineColor;
  final Color dotColor;
  final Color dotInnerRingColor;
  final Color railColor;
  final Color selectedRailColor;
  final Color valueColor;
  final Color selectedValueColor;
  final Color labelColor;
  final Color selectedLabelColor;
  final String todayDateStr;
  final bool isMonthly;

  @override
  void paint(Canvas canvas, Size size) {
    if (logs.isEmpty || size.width <= 0 || size.height <= 0) return;

    const topPadding = 26.0;
    const bottomAxisHeight = 26.0;
    final plotBottom = math.max(topPadding + 12.0, size.height - bottomAxisHeight);
    final plotHeight = plotBottom - topPadding;

    final colWidth = size.width / logs.length;
    final railWidth = isMonthly ? 1.5 : 2.0;

    var maxMinutes = 0;
    for (final log in logs) {
      if (log.durationMinutes > maxMinutes) {
        maxMinutes = log.durationMinutes;
      }
    }
    final scaleMax = maxMinutes <= 0 ? 1.0 : maxMinutes * 1.15;

    final railPaint = Paint()..style = PaintingStyle.fill;
    final points = <Offset>[];

    for (var i = 0; i < logs.length; i++) {
      final cx = (i + 0.5) * colWidth;
      final isSelected = i == selectedIndex;

      railPaint.color = isSelected ? selectedRailColor : railColor;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(
            cx - railWidth / 2,
            topPadding,
            cx + railWidth / 2,
            plotBottom,
          ),
          Radius.circular(railWidth / 2),
        ),
        railPaint,
      );

      final minutes = logs[i].durationMinutes;
      final yRatio = maxMinutes <= 0 ? 0.0 : (minutes / scaleMax).clamp(0.0, 1.0);
      final py = plotBottom - yRatio * plotHeight;
      points.add(Offset(cx, py));
    }

    // Subtle translucent area fill beneath polyline.
    if (points.length >= 2) {
      final areaPath = Path()..moveTo(points.first.dx, plotBottom);
      for (final pt in points) {
        areaPath.lineTo(pt.dx, pt.dy);
      }
      areaPath
        ..lineTo(points.last.dx, plotBottom)
        ..close();

      final areaPaint = Paint()
        ..style = PaintingStyle.fill
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            lineColor.withValues(alpha: 0.22),
            lineColor.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromLTRB(0, topPadding, size.width, plotBottom));
      canvas.drawPath(areaPath, areaPaint);

      // Soft polyline connecting points.
      final linePath = Path()..moveTo(points.first.dx, points.first.dy);
      for (var i = 1; i < points.length; i++) {
        linePath.lineTo(points[i].dx, points[i].dy);
      }
      final linePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = lineColor.withValues(alpha: 0.88);
      canvas.drawPath(linePath, linePaint);
    }

    // Dots, minute labels above dots, and x-axis date labels.
    final dotFillPaint = Paint()..style = PaintingStyle.fill;
    final dotRingPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = dotInnerRingColor;

    for (var i = 0; i < logs.length; i++) {
      final log = logs[i];
      final pt = points[i];
      final isSelected = i == selectedIndex;

      if (isSelected) {
        // Outer glow halo for selected point.
        canvas.drawCircle(
          pt,
          10.5,
          Paint()
            ..style = PaintingStyle.fill
            ..color = dotColor.withValues(alpha: 0.22),
        );
        canvas.drawCircle(
          pt,
          6.8,
          Paint()
            ..style = PaintingStyle.fill
            ..color = dotColor.withValues(alpha: 0.36),
        );
      }

      final radius = isSelected ? 4.8 : (isMonthly ? 3.2 : 3.8);
      dotFillPaint.color = isSelected ? dotColor : lineColor;
      canvas.drawCircle(pt, radius, dotFillPaint);
      canvas.drawCircle(pt, radius, dotRingPaint);

      // Direct minute annotation above dot.
      final minutesText = '${log.durationMinutes}';
      final valuePainter = TextPainter(
        text: TextSpan(
          text: minutesText,
          style: TextStyle(
            color: isSelected ? selectedValueColor : valueColor,
            fontSize: isSelected ? 11.5 : (isMonthly ? 9.5 : 10.5),
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final labelY = math.max(2.0, pt.dy - radius - valuePainter.height - 4);
      valuePainter.paint(
        canvas,
        Offset(pt.dx - valuePainter.width / 2, labelY),
      );

      // X-axis date label.
      final axisLabel = _formatAxisLabel(log.date);
      final axisPainter = TextPainter(
        text: TextSpan(
          text: axisLabel,
          style: TextStyle(
            color: isSelected ? selectedLabelColor : labelColor,
            fontSize: isMonthly ? 10.0 : 11.0,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      axisPainter.paint(
        canvas,
        Offset(pt.dx - axisPainter.width / 2, plotBottom + 8),
      );
    }
  }

  String _formatAxisLabel(String dateStr) {
    if (dateStr == todayDateStr) {
      return isMonthly ? '今' : '今日';
    }
    final dt = StudyStatsAggregator.parseDate(dateStr);
    if (dt == null) return '';
    if (isMonthly) {
      return '${dt.day}';
    }
    return '${dt.month}/${dt.day}';
  }

  @override
  bool shouldRepaint(covariant _DurationLineChartPainter oldDelegate) {
    return oldDelegate.logs != logs ||
        oldDelegate.selectedIndex != selectedIndex ||
        oldDelegate.lineColor != lineColor ||
        oldDelegate.dotColor != dotColor ||
        oldDelegate.dotInnerRingColor != dotInnerRingColor ||
        oldDelegate.railColor != railColor ||
        oldDelegate.selectedRailColor != selectedRailColor ||
        oldDelegate.valueColor != valueColor ||
        oldDelegate.selectedValueColor != selectedValueColor ||
        oldDelegate.labelColor != labelColor ||
        oldDelegate.selectedLabelColor != selectedLabelColor ||
        oldDelegate.todayDateStr != todayDateStr ||
        oldDelegate.isMonthly != isMonthly;
  }
}
