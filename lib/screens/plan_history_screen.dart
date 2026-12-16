import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/user_data_models.dart';
import '../services/vocab_repository.dart';
import '../theme/app_theme.dart';

/// Minimalist dark-starry archive screen ("星光足迹") presenting completed
/// short-term plans in reverse chronological timeline order with swipe-to-delete.
class PlanHistoryScreen extends StatefulWidget {
  const PlanHistoryScreen({
    super.key,
    required this.repository,
    this.onHistoryMutated,
  });

  final VocabRepository repository;
  final VoidCallback? onHistoryMutated;

  @override
  State<PlanHistoryScreen> createState() => _PlanHistoryScreenState();
}

class _PlanHistoryScreenState extends State<PlanHistoryScreen> {
  List<UserPlan> _plans = const [];
  bool _loading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadPlans();
  }

  Future<void> _loadPlans({bool silent = false}) async {
    if (!silent && mounted) {
      setState(() {
        _loading = true;
        _errorMessage = null;
      });
    }
    try {
      final items = await widget.repository.getCompletedPlans();
      if (!mounted) return;
      setState(() {
        _plans = items;
        _loading = false;
        _errorMessage = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorMessage = '足迹加载失败，请重试';
      });
    }
  }

  Future<void> _handleDeletePlan(UserPlan plan) async {
    HapticFeedback.selectionClick();
    setState(() {
      _plans = _plans
          .where((item) => item.id != plan.id)
          .toList(growable: false);
    });

    final planId = plan.id;
    if (planId == null) return;

    try {
      await widget.repository.deleteCompletedPlan(planId);
      widget.onHistoryMutated?.call();
    } catch (_) {
      if (!mounted) return;
      await _loadPlans(silent: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: HakimiColors.bgVoid,
      body: StarryNightBackground(
        isCheckedIn: true,
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildTopBar(context),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
                    child: _AchievementSummaryCard(count: _plans.length),
                  ),
                  if (!_loading && _errorMessage == null && _plans.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(22, 0, 22, 8),
                      child: Row(
                        children: [
                          Text(
                            '完成时间轴',
                            style: TextStyle(
                              color: HakimiColors.textSecondary
                                  .withValues(alpha: 0.8),
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              letterSpacing: 0.4,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '左滑删除单条记录',
                            style: TextStyle(
                              color: HakimiColors.textMuted
                                  .withValues(alpha: 0.78),
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  Expanded(child: _buildBody()),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 16, 6),
      child: Row(
        children: [
          IconButton(
            key: const Key('plan_history_back_btn'),
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(
              Icons.arrow_back_ios_new_rounded,
              size: 19,
              color: HakimiColors.textPrimary,
            ),
            tooltip: '返回',
          ),
          const SizedBox(width: 2),
          const GeminiStarEmblem(size: 18, glowIntensity: 0.9),
          const SizedBox(width: 8),
          const Text(
            '星光足迹',
            style: TextStyle(
              color: HakimiColors.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.3,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            'PLAN ARCHIVE',
            style: TextStyle(
              color: HakimiColors.textMuted.withValues(alpha: 0.8),
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.2,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(
          strokeWidth: 2.2,
          color: HakimiColors.primaryPurple,
        ),
      );
    }

    if (_errorMessage != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _errorMessage!,
              style: const TextStyle(
                color: HakimiColors.textSecondary,
                fontSize: 13.5,
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _loadPlans,
              child: const Text('重新加载'),
            ),
          ],
        ),
      );
    }

    if (_plans.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 24),
          child: Column(
            key: const Key('plan_history_empty_state'),
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: HakimiColors.surfaceCard.withValues(alpha: 0.72),
                  border: Border.all(
                    color: HakimiColors.borderSubtle,
                  ),
                ),
                child: const Center(
                  child: GeminiStarEmblem(
                    size: 28,
                    active: false,
                    glowIntensity: 0,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                '星光足迹尚未点亮',
                style: TextStyle(
                  color: HakimiColors.textPrimary,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '在主页写下此刻的短期目标，点亮星标封存后，\n每一份坚持都会在这里汇成星轨。',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: HakimiColors.textMuted.withValues(alpha: 0.92),
                  fontSize: 12.5,
                  height: 1.6,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
      itemCount: _plans.length,
      itemBuilder: (context, index) {
        final plan = _plans[index];
        final isFirst = index == 0;
        final isLast = index == _plans.length - 1;
        return _TimelinePlanRow(
          plan: plan,
          isFirst: isFirst,
          isLast: isLast,
          onDismissed: () => _handleDeletePlan(plan),
        );
      },
    );
  }
}

class _AchievementSummaryCard extends StatelessWidget {
  const _AchievementSummaryCard({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return StarryGlassCard(
      highlighted: true,
      borderRadius: 22,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: HakimiColors.primaryPurple.withValues(alpha: 0.14),
              border: Border.all(
                color: HakimiColors.softLavender.withValues(alpha: 0.34),
              ),
            ),
            child: const Center(
              child: GeminiStarEmblem(size: 22, glowIntensity: 1.0),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '累计达成 $count 项',
                  key: const Key('plan_history_total_count'),
                  style: const TextStyle(
                    color: HakimiColors.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  count > 0
                      ? '每一颗封存的星标，都是兑现给自己的约定'
                      : '专注当下唯一目标，从第一颗星标开始',
                  style: const TextStyle(
                    color: HakimiColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TimelinePlanRow extends StatelessWidget {
  const _TimelinePlanRow({
    required this.plan,
    required this.isFirst,
    required this.isLast,
    required this.onDismissed,
  });

  final UserPlan plan;
  final bool isFirst;
  final bool isLast;
  final VoidCallback onDismissed;

  @override
  Widget build(BuildContext context) {
    final sameDay = plan.isSameDayCompleted;
    final badgeAccent =
        sameDay ? HakimiColors.starCyan : HakimiColors.softLavender;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Left starry timeline rail.
          SizedBox(
            width: 24,
            child: Column(
              children: [
                Container(
                  width: 1.2,
                  height: 18,
                  color: isFirst
                      ? Colors.transparent
                      : HakimiColors.softLavender.withValues(alpha: 0.22),
                ),
                const GeminiStarEmblem(size: 13, glowIntensity: 0.72),
                Expanded(
                  child: Container(
                    width: 1.2,
                    color: isLast
                        ? Colors.transparent
                        : HakimiColors.softLavender.withValues(alpha: 0.18),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          // Right swipe-to-delete goal card.
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Dismissible(
                key: Key(
                  'plan_history_item_${plan.id ?? plan.createdAt.microsecondsSinceEpoch}',
                ),
                direction: DismissDirection.endToStart,
                onDismissed: (_) => onDismissed(),
                background: Container(
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  decoration: BoxDecoration(
                    color: const Color(0xFF3A1624).withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: const Color(0xFFF43F5E).withValues(alpha: 0.42),
                    ),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.delete_outline_rounded,
                        color: Color(0xFFFDA4AF),
                        size: 18,
                      ),
                      SizedBox(width: 6),
                      Text(
                        '删除',
                        style: TextStyle(
                          color: Color(0xFFFDA4AF),
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(15, 13, 15, 13),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        HakimiColors.surfaceCard.withValues(alpha: 0.88),
                        HakimiColors.bgDeep.withValues(alpha: 0.76),
                      ],
                    ),
                    border: Border.all(
                      color: HakimiColors.borderSubtle,
                      width: 1,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        plan.content,
                        style: const TextStyle(
                          color: HakimiColors.textPrimary,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w500,
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Icon(
                            Icons.schedule_rounded,
                            size: 13,
                            color: HakimiColors.textMuted
                                .withValues(alpha: 0.88),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            plan.formattedCompletedAt,
                            style: const TextStyle(
                              color: HakimiColors.textMuted,
                              fontSize: 11.5,
                              letterSpacing: 0.2,
                            ),
                          ),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: badgeAccent.withValues(alpha: 0.13),
                              borderRadius: BorderRadius.circular(99),
                              border: Border.all(
                                color: badgeAccent.withValues(alpha: 0.34),
                                width: 0.8,
                              ),
                            ),
                            child: Text(
                              plan.durationLabel,
                              style: TextStyle(
                                color: badgeAccent,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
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
