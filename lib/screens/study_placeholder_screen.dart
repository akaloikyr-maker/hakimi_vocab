import 'package:material_ui/material_ui.dart';

import '../models/vocab_models.dart';
import '../theme/app_theme.dart';
import '../widgets/hakimi_mascot.dart';

/// Placeholder screen for Stage 4's three-stage study session flow.
/// Provides a clean transition from the Home CTA button and returns cleanly.
class StudyPlaceholderScreen extends StatelessWidget {
  const StudyPlaceholderScreen({
    super.key,
    required this.book,
    required this.dueReviewCount,
    required this.dailyNewGoal,
    required this.todayNewCount,
  });

  final VocabBook book;
  final int dueReviewCount;
  final int dailyNewGoal;
  final int todayNewCount;

  @override
  Widget build(BuildContext context) {
    final remainingNew = (dailyNewGoal - todayNewCount).clamp(0, dailyNewGoal);

    return Scaffold(
      backgroundColor: HakimiColors.bgVoid,
      body: StarryNightBackground(
        isCheckedIn: true,
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 16, 4),
                child: Row(
                  children: [
                    IconButton(
                      key: const Key('study_placeholder_back_btn'),
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(
                        Icons.arrow_back_ios_new_rounded,
                        size: 19,
                        color: HakimiColors.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        book.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: HakimiColors.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 20,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: StarryGlassCard(
                        highlighted: true,
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const HakimiAvatarSlot(
                              variant: HakimiSpriteVariant.boxStar,
                              width: 96,
                              height: 118,
                            ),
                            const SizedBox(height: 16),
                            const Text(
                              '今日背词旅程已就绪',
                              style: TextStyle(
                                color: HakimiColors.textPrimary,
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              '阶段 4 将在此接入 FSRS 调度与三阶段闯关背词流程（初识认知 → 音义强化 → 拼写巩固）。',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: HakimiColors.textSecondary,
                                fontSize: 13.5,
                                height: 1.55,
                              ),
                            ),
                            const SizedBox(height: 20),
                            Row(
                              children: [
                                Expanded(
                                  child: _PreviewMetric(
                                    label: '待复习',
                                    value: '$dueReviewCount',
                                    accent: HakimiColors.starCyan,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: _PreviewMetric(
                                    label: '待学新词',
                                    value: '$remainingNew',
                                    accent: HakimiColors.softLavender,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 22),
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                onPressed: () => Navigator.of(context).pop(),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: HakimiColors.softLavender,
                                  side: const BorderSide(
                                    color: HakimiColors.borderHighlight,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 14,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.arrow_back_rounded,
                                  size: 18,
                                ),
                                label: const Text(
                                  '返回主页',
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PreviewMetric extends StatelessWidget {
  const _PreviewMetric({
    required this.label,
    required this.value,
    required this.accent,
  });

  final String label;
  final String value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
      decoration: BoxDecoration(
        color: HakimiColors.bgDeep.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: HakimiColors.borderSubtle),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              color: accent,
              fontSize: 22,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: const TextStyle(
              color: HakimiColors.textMuted,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}
