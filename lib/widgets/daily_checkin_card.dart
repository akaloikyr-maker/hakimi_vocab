import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models/user_data_models.dart';
import '../theme/app_theme.dart';
import 'hakimi_mascot.dart';

enum _CheckinAnimStage {
  idleBox,
  boxPeek,
  boxStar,
  checkedCheer,
}

/// Daily parcel unboxing + Gemini Starlight check-in card powered by the three
/// Hakimi box sprites:
/// - Unchecked tap -> transitions to `hakimi_box_peek.png` peeking out
/// - Then springs into `hakimi_box_star.png` holding the Gemini Star with
///   stardust particles, persists today's check-in to `daily_logs`, and pushes
///   a tsundere praise quote to the Home mascot
/// - Checked-in / replay tap -> displays `hakimi_box_cheer.png` celebration
///   pose and replays a joyful cheer bounce + stardust shimmer without
///   writing duplicate records.
class DailyCheckinCard extends StatefulWidget {
  const DailyCheckinCard({
    super.key,
    required this.isCheckedIn,
    required this.streakDays,
    required this.onCheckIn,
    this.onReplayInteraction,
  });

  final bool isCheckedIn;
  final int streakDays;
  final Future<CheckInResult?> Function() onCheckIn;
  final VoidCallback? onReplayInteraction;

  @override
  State<DailyCheckinCard> createState() => _DailyCheckinCardState();
}

class _DailyCheckinCardState extends State<DailyCheckinCard>
    with TickerProviderStateMixin {
  late final AnimationController _wobbleController;
  late final AnimationController _stageBounceController;
  late final AnimationController _pulseController;

  _CheckinAnimStage _stage = _CheckinAnimStage.idleBox;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _stage = widget.isCheckedIn
        ? _CheckinAnimStage.checkedCheer
        : _CheckinAnimStage.idleBox;

    _wobbleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat();

    _stageBounceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 680),
    );

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 820),
    );
  }

  @override
  void didUpdateWidget(covariant DailyCheckinCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_submitting) {
      if (widget.isCheckedIn && _stage == _CheckinAnimStage.idleBox) {
        _stage = _CheckinAnimStage.checkedCheer;
      } else if (!widget.isCheckedIn &&
          _stage == _CheckinAnimStage.checkedCheer) {
        _stage = _CheckinAnimStage.idleBox;
      }
    }
  }

  @override
  void dispose() {
    _wobbleController.dispose();
    _stageBounceController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  Future<void> _handleTap() async {
    if (_submitting) return;

    if (widget.isCheckedIn && _stage == _CheckinAnimStage.checkedCheer) {
      _pulseController.forward(from: 0.0);
      widget.onReplayInteraction?.call();
      return;
    }

    setState(() {
      _submitting = true;
      _stage = _CheckinAnimStage.boxPeek;
    });
    _stageBounceController.forward(from: 0.0);

    // Phase 1: Hakimi peeks out of the opened parcel (`hakimi_box_peek.png`).
    final checkInFuture = widget.onCheckIn();
    await Future<void>.delayed(const Duration(milliseconds: 520));
    if (!mounted) return;

    // Phase 2: Springs upward into `hakimi_box_star.png` holding Gemini Star.
    setState(() {
      _stage = _CheckinAnimStage.boxStar;
    });
    _stageBounceController.forward(from: 0.0);
    _pulseController.forward(from: 0.0);

    await Future.wait<Object?>([
      checkInFuture,
      Future<void>.delayed(const Duration(milliseconds: 1100)),
    ]);
    if (!mounted) return;

    // Phase 3: Settles into checked-in celebration pose (`hakimi_box_cheer.png`).
    setState(() {
      _stage = _CheckinAnimStage.checkedCheer;
      _submitting = false;
    });
    _pulseController.forward(from: 0.0);
  }

  @override
  Widget build(BuildContext context) {
    final highlighted =
        widget.isCheckedIn || _stage != _CheckinAnimStage.idleBox;

    return StarryGlassCard(
      key: const Key('daily_checkin_card'),
      highlighted: highlighted,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      borderRadius: 22,
      onTap: _handleTap,
      child: AnimatedSize(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
        child: switch (_stage) {
          _CheckinAnimStage.idleBox => _buildIdleBoxRow(),
          _CheckinAnimStage.boxPeek => _buildUnboxingStageRow(
              variant: HakimiSpriteVariant.boxPeek,
              badgeText: '探头中',
              title: '纸箱动了一下…',
              subtitle: '哈基米悄悄探出小脑袋，准备递出今日星芒！',
              showParticles: false,
            ),
          _CheckinAnimStage.boxStar => _buildUnboxingStageRow(
              variant: HakimiSpriteVariant.boxStar,
              badgeText: '签收星芒',
              title: 'Gemini 星芒已送达！',
              subtitle: '哈基米从纸箱里跃出，抱出今日闪耀星芒徽章',
              showParticles: true,
            ),
          _CheckinAnimStage.checkedCheer => _buildCheckedCheerRow(),
        },
      ),
    );
  }

  Widget _buildIdleBoxRow() {
    return AnimatedBuilder(
      animation: _wobbleController,
      builder: (context, _) {
        final phase = _wobbleController.value;
        final idleAngle =
            phase < 0.28 ? math.sin(phase / 0.28 * math.pi * 4) * 0.065 : 0.0;

        return Row(
          children: [
            SizedBox(
              width: 74,
              height: 66,
              child: Center(
                child: Transform.rotate(
                  angle: idleAngle,
                  child: const SizedBox(
                    width: 60,
                    height: 48,
                    child: CustomPaint(
                      painter: _ClosedParcelBoxPainter(),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const Text(
                        '神秘快递纸箱',
                        style: TextStyle(
                          color: HakimiColors.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: HakimiColors.primaryPurple
                              .withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: const Text(
                          '待签到',
                          style: TextStyle(
                            color: HakimiColors.softLavender,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    widget.streakDays > 0
                        ? '轻触拆箱签收今日星芒 · 当前已连续 ${widget.streakDays} 天'
                        : '轻触拆开纸箱，领取今日 Gemini 星芒徽章',
                    style: const TextStyle(
                      color: HakimiColors.textSecondary,
                      fontSize: 12.5,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              color: HakimiColors.softLavender.withValues(alpha: 0.7),
              size: 22,
            ),
          ],
        );
      },
    );
  }

  Widget _buildUnboxingStageRow({
    required HakimiSpriteVariant variant,
    required String badgeText,
    required String title,
    required String subtitle,
    required bool showParticles,
  }) {
    return AnimatedBuilder(
      animation: Listenable.merge([_stageBounceController, _pulseController]),
      builder: (context, _) {
        final bounce =
            Curves.easeOutBack.transform(_stageBounceController.value);
        final scale = 0.72 + 0.28 * bounce;
        final lift = (1.0 - bounce) * 14.0;
        final particleProgress = _pulseController.value;

        return Row(
          children: [
            SizedBox(
              width: 84,
              height: 98,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  if (showParticles && particleProgress > 0)
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _StardustBurstPainter(
                          progress: particleProgress,
                        ),
                      ),
                    ),
                  Transform.translate(
                    offset: Offset(0, lift),
                    child: Transform.scale(
                      scale: scale,
                      alignment: Alignment.bottomCenter,
                      child: HakimiAvatarSlot(
                        key: Key('checkin_sprite_${variant.name}'),
                        variant: variant,
                        width: 84,
                        height: 98,
                        alignment: Alignment.bottomCenter,
                      ),
                    ),
                  ),
                  if (showParticles)
                    Positioned(
                      right: -4,
                      top: 0,
                      child: Transform.scale(
                        scale: bounce.clamp(0.0, 1.3),
                        child: const GeminiStarEmblem(
                          size: 22,
                          glowIntensity: 1.4,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: HakimiColors.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: (showParticles
                                  ? HakimiColors.starCyan
                                  : HakimiColors.primaryPurple)
                              .withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          badgeText,
                          style: TextStyle(
                            color: showParticles
                                ? HakimiColors.starCyan
                                : HakimiColors.softLavender,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: HakimiColors.textSecondary,
                      fontSize: 12.5,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildCheckedCheerRow() {
    return AnimatedBuilder(
      animation: _pulseController,
      builder: (context, _) {
        final p = _pulseController.value;
        final cheerWave = p > 0 && p < 1 ? math.sin(p * math.pi) : 0.0;

        return Row(
          children: [
            SizedBox(
              width: 62,
              height: 80,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  if (p > 0 && p < 1)
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _StardustBurstPainter(
                          progress: p,
                          compact: true,
                        ),
                      ),
                    ),
                  Transform.translate(
                    offset: Offset(0, -8.0 * cheerWave),
                    child: Transform.scale(
                      scale: 1.0 + 0.09 * cheerWave,
                      alignment: Alignment.bottomCenter,
                      child: const HakimiAvatarSlot(
                        key: Key('checkin_sprite_boxCheer'),
                        variant: HakimiSpriteVariant.boxCheer,
                        width: 62,
                        height: 80,
                        alignment: Alignment.bottomCenter,
                      ),
                    ),
                  ),
                  Positioned(
                    right: -6,
                    top: -2,
                    child: Transform.scale(
                      scale: 1.0 + 0.25 * cheerWave,
                      child: GeminiStarEmblem(
                        size: 20,
                        glowIntensity: 1.0 + 0.8 * cheerWave,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '今日已打卡 · 连续 ${widget.streakDays} 天',
                    style: const TextStyle(
                      color: HakimiColors.textPrimary,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.2,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Gemini 星芒已点亮 · 轻触重播庆祝星尘',
                    style: TextStyle(
                      color: HakimiColors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: HakimiColors.starCyan.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(99),
                border: Border.all(
                  color: HakimiColors.starCyan.withValues(alpha: 0.35),
                ),
              ),
              child: const Text(
                '已点亮',
                style: TextStyle(
                  color: HakimiColors.starCyan,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ClosedParcelBoxPainter extends CustomPainter {
  const _ClosedParcelBoxPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final bodyRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.10, h * 0.26, w * 0.80, h * 0.70),
      const Radius.circular(8),
    );

    final bodyPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFFA88362),
          Color(0xFF75553E),
        ],
      ).createShader(bodyRect.outerRect);

    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = const Color(0xFFDDC0A1).withValues(alpha: 0.58);

    canvas.drawRRect(bodyRect, bodyPaint);
    canvas.drawRRect(bodyRect, borderPaint);

    // Top closed parcel lid lip.
    final lidRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.06, h * 0.16, w * 0.88, h * 0.18),
      const Radius.circular(5),
    );
    canvas.drawRRect(lidRect, Paint()..color = const Color(0xFFBC9470));
    canvas.drawRRect(lidRect, borderPaint);

    // Violet sealing tape down the center.
    final tapePaint = Paint()
      ..color = HakimiColors.primaryPurple.withValues(alpha: 0.82);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.44, h * 0.16, w * 0.12, h * 0.80),
        const Radius.circular(2),
      ),
      tapePaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _StardustBurstPainter extends CustomPainter {
  const _StardustBurstPainter({
    required this.progress,
    this.compact = false,
  });

  final double progress;
  final bool compact;

  @override
  void paint(Canvas canvas, Size size) {
    final center =
        Offset(size.width * 0.5, size.height * (compact ? 0.48 : 0.42));
    final maxRadius = compact ? size.width * 0.74 : size.width * 0.72;
    final eased = Curves.easeOutCubic.transform(progress.clamp(0.0, 1.0));
    final alpha = (1.0 - progress).clamp(0.0, 1.0);

    const colors = [
      HakimiColors.softLavender,
      HakimiColors.starCyan,
      HakimiColors.starGold,
      Colors.white,
    ];

    final particleCount = compact ? 8 : 12;
    for (var i = 0; i < particleCount; i++) {
      final angle = (i / particleCount) * math.pi * 2 - math.pi / 2;
      final distFactor = (i.isEven ? 1.0 : 0.72) * eased;
      final offset = Offset(
        center.dx + math.cos(angle) * maxRadius * distFactor,
        center.dy + math.sin(angle) * maxRadius * distFactor,
      );
      final dotRadius = (i.isEven ? 2.6 : 1.8) * (1.0 - 0.35 * progress);
      final paint = Paint()
        ..color = colors[i % colors.length].withValues(alpha: alpha * 0.92);
      canvas.drawCircle(offset, dotRadius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _StardustBurstPainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.compact != compact;
  }
}
