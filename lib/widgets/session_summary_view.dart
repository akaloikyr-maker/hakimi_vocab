import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'hakimi_mascot.dart';

/// Session mode displayed on [SessionSummaryView].
enum StudySummaryKind {
  learn,
  review,
}

/// Positive-feedback Hakimi completion summary shown ONLY when a learn or
/// review session finishes. Reuses the real bundled `hakimi_box_cheer.png`
/// artwork via [HakimiAvatarSlot].
class SessionSummaryView extends StatelessWidget {
  const SessionSummaryView({
    super.key,
    required this.kind,
    required this.completedCount,
    required this.slashedCount,
    required this.streakDays,
    required this.onReturnHome,
    this.deferredReviewCount = 0,
    this.dueReviewCount = 0,
    this.spellingWordCount = 0,
    this.onStartSpelling,
    this.onGoToReview,
    this.onLearnMore,
    this.extraBatchSize = 10,
  });

  final StudySummaryKind kind;
  final int completedCount;
  final int slashedCount;
  final int streakDays;
  final int deferredReviewCount;
  final int dueReviewCount;
  final int spellingWordCount;
  final VoidCallback? onStartSpelling;
  final VoidCallback onReturnHome;
  final VoidCallback? onGoToReview;
  final VoidCallback? onLearnMore;
  final int extraBatchSize;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    final isLearn = kind == StudySummaryKind.learn;
    final headline = isLearn
        ? theme.learnSummaryHeadline
        : theme.reviewSummaryHeadline;
    final quote = isLearn ? theme.learnSummaryQuote : theme.reviewSummaryQuote;

    return Center(
      child: SingleChildScrollView(
        key: const Key('session_summary_view'),
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Center(
                child: HakimiAvatarSlot(
                  key: Key('summary_hakimi_sprite'),
                  variant: HakimiSpriteVariant.boxCheer,
                  width: 136,
                  height: 152,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                headline,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: theme.textPrimary,
                  fontSize: 23,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                quote,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: theme.textSecondary,
                  fontSize: 13.5,
                  height: 1.55,
                ),
              ),
              const SizedBox(height: 26),
              // Single flat metrics container (zero nested boxes inside).
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 18,
                ),
                decoration: BoxDecoration(
                  color: theme.surfaceCard.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.06),
                    width: 0.8,
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _SummaryStatColumn(
                        key: const Key('summary_stat_completed'),
                        label: isLearn ? '本轮学完' : '本轮复习',
                        value: '$completedCount',
                        unit: '词',
                        accent: theme.accentSoft,
                      ),
                    ),
                    _VerticalHairline(),
                    Expanded(
                      child: _SummaryStatColumn(
                        key: const Key('summary_stat_slashed'),
                        label: '一键斩词',
                        value: '$slashedCount',
                        unit: '词',
                        accent: theme.accentSecondary,
                      ),
                    ),
                    _VerticalHairline(),
                    Expanded(
                      child: _SummaryStatColumn(
                        key: const Key('summary_stat_streak'),
                        label: '连续打卡',
                        value: '$streakDays',
                        unit: '天',
                        accent: theme.accentTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              if (deferredReviewCount > 0) ...[
                const SizedBox(height: 14),
                Text(
                  '今日上限已达，剩余 $deferredReviewCount 词已顺延至明日',
                  key: const Key('summary_deferred_notice'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: theme.textSecondary.withValues(alpha: 0.9),
                    fontSize: 12.5,
                  ),
                ),
              ],
              const SizedBox(height: 28),
              if (onStartSpelling != null && spellingWordCount > 0) ...[
                FilledButton.icon(
                  key: const Key('summary_spelling_btn'),
                  onPressed: onStartSpelling,
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.accentTertiary,
                    foregroundColor: theme.onAccentTertiary,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  icon: const Icon(Icons.keyboard_alt_outlined, size: 19),
                  label: Text(
                    '拼写巩固本轮单词（$spellingWordCount 词）',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (onGoToReview != null && dueReviewCount > 0) ...[
                FilledButton(
                  key: const Key('summary_go_review_btn'),
                  onPressed: onGoToReview,
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.accentSecondary,
                    foregroundColor: theme.onAccentSecondary,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: Text(
                    '去复习（$dueReviewCount 词）',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (onLearnMore != null) ...[
                FilledButton(
                  key: const Key('summary_learn_more_btn'),
                  onPressed: onLearnMore,
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.accentPrimary,
                    foregroundColor: theme.onAccentPrimary,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: Text(
                    '再学一组（+$extraBatchSize 词）',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              OutlinedButton(
                key: const Key('summary_home_btn'),
                onPressed: onReturnHome,
                style: OutlinedButton.styleFrom(
                  foregroundColor: theme.textPrimary,
                  side: BorderSide(
                    color: theme.accentSoft.withValues(alpha: 0.35),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: const Text(
                  '返回主页',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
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

class _SummaryStatColumn extends StatelessWidget {
  const _SummaryStatColumn({
    super.key,
    required this.label,
    required this.value,
    required this.unit,
    required this.accent,
  });

  final String label;
  final String value;
  final String unit;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              value,
              style: TextStyle(
                color: accent,
                fontSize: 24,
                fontWeight: FontWeight.w700,
                height: 1.0,
              ),
            ),
            const SizedBox(width: 2),
            Text(
              unit,
              style: TextStyle(
                color: theme.textSecondary,
                fontSize: 12,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: TextStyle(
            color: theme.textMuted,
            fontSize: 12,
          ),
        ),
      ],
    );
  }
}

class _VerticalHairline extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 30,
      color: Colors.white.withValues(alpha: 0.08),
    );
  }
}
