import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/audio_manager.dart';
import '../theme/app_theme.dart';
import 'checkin_celebration_overlay.dart';
import 'hakimi_mascot.dart';

/// Session mode displayed on [SessionSummaryView].
enum StudySummaryKind {
  learn,
  review,
}

/// Positive-feedback Hakimi completion summary shown ONLY when a learn or
/// review session finishes. Reuses the real bundled `hakimi_box_cheer.png`
/// artwork via [HakimiAvatarSlot].
class SessionSummaryView extends StatefulWidget {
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
    this.onPlayVoiceLine,
  });

  static const String lastCheckinAnimDatePrefKey =
      'hakimi_last_checkin_anim_date';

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

  /// Optional override for playing the paired cheer [VoiceLine] clip.
  final Future<void> Function(VoiceLine line, AppThemePack pack)?
      onPlayVoiceLine;

  @override
  State<SessionSummaryView> createState() => _SessionSummaryViewState();
}

class _SessionSummaryViewState extends State<SessionSummaryView> {
  static bool _checkingDailyCelebration = false;
  bool _hasPlayedInitialVoice = false;
  bool _hasCheckedCelebration = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_maybeShowDailyCheckinCelebration());
    });
  }

  static String _formatTodayDate(DateTime now) {
    final y = now.year.toString().padLeft(4, '0');
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  Future<void> _maybeShowDailyCheckinCelebration() async {
    if (!mounted || _hasCheckedCelebration || _checkingDailyCelebration) {
      return;
    }
    _hasCheckedCelebration = true;
    _checkingDailyCelebration = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      final today = _formatTodayDate(DateTime.now());
      final lastDate =
          prefs.getString(SessionSummaryView.lastCheckinAnimDatePrefKey);
      if (lastDate == today) return;

      await prefs.setString(
        SessionSummaryView.lastCheckinAnimDatePrefKey,
        today,
      );
      if (!mounted) return;

      final theme = AppThemeScope.of(context);
      unawaited(
        CheckinCelebrationOverlay.show(
          context,
          theme: theme,
          streakDays: widget.streakDays,
        ),
      );
    } catch (_) {
      // Ignore storage errors so session completion UI stays resilient.
    } finally {
      _checkingDailyCelebration = false;
    }
  }

  VoiceLine _resolveVoiceLine(AppThemePack theme) {
    return widget.kind == StudySummaryKind.learn
        ? theme.learnSummaryVoiceLine
        : theme.reviewSummaryVoiceLine;
  }

  void _triggerCheerVoice(VoiceLine line, AppThemePack theme) {
    final override = widget.onPlayVoiceLine;
    if (override != null) {
      unawaited(override(line, theme));
      return;
    }
    unawaited(
      AudioManager.instance.playVoiceLine(
        line.id,
        fallbackPack: theme,
      ),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_hasPlayedInitialVoice) {
      _hasPlayedInitialVoice = true;
      final theme = AppThemeScope.of(context);
      _triggerCheerVoice(_resolveVoiceLine(theme), theme);
    }
  }

  @override
  void didUpdateWidget(covariant SessionSummaryView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.kind != widget.kind) {
      final theme = AppThemeScope.of(context);
      _triggerCheerVoice(_resolveVoiceLine(theme), theme);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    final isLearn = widget.kind == StudySummaryKind.learn;
    final headline = isLearn
        ? theme.learnSummaryHeadline
        : theme.reviewSummaryHeadline;
    final voiceLine = _resolveVoiceLine(theme);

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
              Center(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _triggerCheerVoice(voiceLine, theme),
                  child: const HakimiAvatarSlot(
                    key: Key('summary_hakimi_sprite'),
                    variant: HakimiSpriteVariant.boxCheer,
                    width: 136,
                    height: 152,
                  ),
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
                voiceLine.text,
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
                        value: '${widget.completedCount}',
                        unit: '词',
                        accent: theme.accentSoft,
                      ),
                    ),
                    _VerticalHairline(),
                    Expanded(
                      child: _SummaryStatColumn(
                        key: const Key('summary_stat_slashed'),
                        label: '一键斩词',
                        value: '${widget.slashedCount}',
                        unit: '词',
                        accent: theme.accentSecondary,
                      ),
                    ),
                    _VerticalHairline(),
                    Expanded(
                      child: _SummaryStatColumn(
                        key: const Key('summary_stat_streak'),
                        label: '连续打卡',
                        value: '${widget.streakDays}',
                        unit: '天',
                        accent: theme.accentTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.deferredReviewCount > 0) ...[
                const SizedBox(height: 14),
                Text(
                  '今日上限已达，剩余 ${widget.deferredReviewCount} 词已顺延至明日',
                  key: const Key('summary_deferred_notice'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: theme.textSecondary.withValues(alpha: 0.9),
                    fontSize: 12.5,
                  ),
                ),
              ],
              const SizedBox(height: 28),
              if (widget.onStartSpelling != null &&
                  widget.spellingWordCount > 0) ...[
                FilledButton.icon(
                  key: const Key('summary_spelling_btn'),
                  onPressed: widget.onStartSpelling,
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
                    '拼写巩固本轮单词（${widget.spellingWordCount} 词）',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (widget.onGoToReview != null && widget.dueReviewCount > 0) ...[
                FilledButton(
                  key: const Key('summary_go_review_btn'),
                  onPressed: widget.onGoToReview,
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.accentSecondary,
                    foregroundColor: theme.onAccentSecondary,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: Text(
                    '去复习（${widget.dueReviewCount} 词）',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (widget.onLearnMore != null) ...[
                FilledButton(
                  key: const Key('summary_learn_more_btn'),
                  onPressed: widget.onLearnMore,
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.accentPrimary,
                    foregroundColor: theme.onAccentPrimary,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: Text(
                    '再学一组（+${widget.extraBatchSize} 词）',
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
                onPressed: widget.onReturnHome,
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
