import 'package:material_ui/material_ui.dart';

import '../services/vocab_repository.dart';
import '../theme/app_theme.dart';
import '../widgets/hakimi_mascot.dart';
import 'plan_history_screen.dart';

/// Minimalist profile overview screen displaying check-in streaks, word mastery
/// statistics, offline dictionary metadata, daily new-word goal selector, and
/// reserved extension slots for upcoming stages.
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
  static const List<int> _goalPresets = [10, 20, 30, 50];

  ProfileOverviewData? _overview;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadOverview();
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
      if (!mounted) return;
      setState(() {
        _overview = data;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _selectDailyGoal(int goal) async {
    await widget.repository.updateDailyNewGoal(goal);
    await _loadOverview(silent: true);
    widget.onGoalUpdated();
  }

  Future<void> _openPlanHistory() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlanHistoryScreen(
          repository: widget.repository,
          onHistoryMutated: () {
            _loadOverview(silent: true);
            widget.onGoalUpdated();
          },
        ),
      ),
    );
    if (!mounted) return;
    await _loadOverview(silent: true);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(
          strokeWidth: 2.2,
          color: HakimiColors.primaryPurple,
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

    final stats = data.userStats;
    final meta = data.metadata;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 124),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                '我的星穹档案',
                style: TextStyle(
                  color: HakimiColors.textPrimary,
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 18),
              // Summary identity & streak banner.
              StarryGlassCard(
                highlighted: true,
                padding: const EdgeInsets.all(20),
                child: Row(
                  children: [
                    HakimiAvatarSlot(
                      variant: stats.checkedInStreak > 0
                          ? HakimiSpriteVariant.boxCheer
                          : HakimiSpriteVariant.idle,
                      width: 58,
                      height: 76,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Hakimi 学习者',
                            style: TextStyle(
                              color: HakimiColors.textPrimary,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            data.currentBook != null
                                ? '当前在学：${data.currentBook!.name}'
                                : '离线词库已就绪',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: HakimiColors.textSecondary,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const GeminiStarEmblem(size: 16, glowIntensity: 0.9),
                            const SizedBox(width: 5),
                            Text(
                              '${stats.checkedInStreak} 天',
                              style: const TextStyle(
                                color: HakimiColors.starGold,
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        const Text(
                          '连续打卡',
                          style: TextStyle(
                            color: HakimiColors.textMuted,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              // Study statistics grid.
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 1.75,
                children: [
                  _ProfileStatCard(
                    label: '累计打卡',
                    value: '${stats.totalCheckedInDays}',
                    suffix: '天',
                    accent: HakimiColors.starGold,
                  ),
                  _ProfileStatCard(
                    label: '累计已掌握',
                    value: '${stats.totalCompletedCount}',
                    suffix: '词',
                    accent: HakimiColors.successMint,
                  ),
                  _ProfileStatCard(
                    label: '正在学习',
                    value: '${stats.learningCount}',
                    suffix: '词',
                    accent: HakimiColors.starCyan,
                  ),
                  _ProfileStatCard(
                    label: '生词本收藏',
                    value: '${stats.notebookCount}',
                    suffix: '词',
                    accent: HakimiColors.softLavender,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              // Dedicated entry to completed short-term plans ("星光足迹").
              StarryGlassCard(
                key: const Key('profile_plan_history_card'),
                highlighted: true,
                borderRadius: 22,
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 16,
                ),
                onTap: _openPlanHistory,
                child: Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color:
                            HakimiColors.primaryPurple.withValues(alpha: 0.14),
                        border: Border.all(
                          color:
                              HakimiColors.softLavender.withValues(alpha: 0.34),
                        ),
                      ),
                      child: const Center(
                        child: GeminiStarEmblem(size: 20, glowIntensity: 0.95),
                      ),
                    ),
                    const SizedBox(width: 14),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '星光足迹 · 已完成 Plan',
                            style: TextStyle(
                              color: HakimiColors.textPrimary,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            '回顾每一次专注兑现的短期目标',
                            style: TextStyle(
                              color: HakimiColors.textMuted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      key: const Key('profile_plan_history_count'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color:
                            HakimiColors.primaryPurple.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(
                          color:
                              HakimiColors.softLavender.withValues(alpha: 0.38),
                          width: 0.9,
                        ),
                      ),
                      child: Text(
                        '累计 ${data.completedPlanCount} 项',
                        style: const TextStyle(
                          color: HakimiColors.softLavender,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      Icons.arrow_forward_ios_rounded,
                      size: 13,
                      color: HakimiColors.softLavender.withValues(alpha: 0.72),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              // Daily new-word target setting.
              StarryGlassCard(
                padding: const EdgeInsets.all(18),
                borderRadius: 22,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Text(
                          '每日新词目标',
                          style: TextStyle(
                            color: HakimiColors.textPrimary,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Spacer(),
                        Text(
                          '实时同步主页',
                          style: TextStyle(
                            color: HakimiColors.textMuted,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: _goalPresets.map((preset) {
                        final selected = data.dailyNewGoal == preset;
                        return ChoiceChip(
                          label: Text('$preset 词 / 天'),
                          selected: selected,
                          showCheckmark: false,
                          onSelected: (_) => _selectDailyGoal(preset),
                          labelStyle: TextStyle(
                            color: selected
                                ? HakimiColors.textPrimary
                                : HakimiColors.textSecondary,
                            fontSize: 12.5,
                            fontWeight:
                                selected ? FontWeight.w600 : FontWeight.w400,
                          ),
                          backgroundColor: HakimiColors.bgDeep,
                          selectedColor: HakimiColors.primaryPurple
                              .withValues(alpha: 0.25),
                          side: BorderSide(
                            color: selected
                                ? HakimiColors.borderHighlight
                                : HakimiColors.borderSubtle,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        );
                      }).toList(growable: false),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              // Offline database overview card.
              StarryGlassCard(
                padding: const EdgeInsets.all(18),
                borderRadius: 22,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '离线词库信息',
                      style: TextStyle(
                        color: HakimiColors.textPrimary,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _InfoRow(
                      label: '本地总词条',
                      value: '${meta.totalWords} 词',
                    ),
                    const SizedBox(height: 8),
                    _InfoRow(
                      label: '内置词书',
                      value: '${meta.totalBooks} 本',
                    ),
                    const SizedBox(height: 8),
                    _InfoRow(
                      label: '词库架构版本',
                      value: 'v${meta.schemaVersion} · 双库分离',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              // Reserved extension slots for subsequent stages.
              StarryGlassCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 8,
                ),
                borderRadius: 22,
                child: Column(
                  children: const [
                    _ReservedSlotRow(
                      icon: Icons.bookmark_border_rounded,
                      title: '我的生词本与自建词卡',
                      tag: '即将上线',
                    ),
                    Divider(height: 1, color: HakimiColors.borderSubtle),
                    _ReservedSlotRow(
                      icon: Icons.calendar_month_outlined,
                      title: '星芒打卡日历与学习热力图',
                      tag: '即将上线',
                    ),
                    Divider(height: 1, color: HakimiColors.borderSubtle),
                    _ReservedSlotRow(
                      icon: Icons.backup_outlined,
                      title: '学习记录导出与本地备份',
                      tag: '即将上线',
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileStatCard extends StatelessWidget {
  const _ProfileStatCard({
    required this.label,
    required this.value,
    required this.suffix,
    required this.accent,
  });

  final String label;
  final String value;
  final String suffix;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return StarryGlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      borderRadius: 20,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: HakimiColors.textMuted,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                value,
                style: TextStyle(
                  color: accent,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 4),
              Text(
                suffix,
                style: const TextStyle(
                  color: HakimiColors.textMuted,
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

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          label,
          style: const TextStyle(
            color: HakimiColors.textSecondary,
            fontSize: 13,
          ),
        ),
        const Spacer(),
        Text(
          value,
          style: const TextStyle(
            color: HakimiColors.textPrimary,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

class _ReservedSlotRow extends StatelessWidget {
  const _ReservedSlotRow({
    required this.icon,
    required this.title,
    required this.tag,
  });

  final IconData icon;
  final String title;
  final String tag;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        children: [
          Icon(icon, size: 19, color: HakimiColors.softLavender),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                color: HakimiColors.textSecondary,
                fontSize: 13.5,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: HakimiColors.bgDeep.withValues(alpha: 0.75),
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: HakimiColors.borderSubtle),
            ),
            child: Text(
              tag,
              style: const TextStyle(
                color: HakimiColors.textMuted,
                fontSize: 10.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
