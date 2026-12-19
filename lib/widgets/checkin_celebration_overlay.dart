import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Lightweight native Flutter fullscreen celebration overlay displayed upon
/// completing a daily check-in (or when previewing a theme pack's check-in
/// effect in Settings).
///
/// - Automatically fades out after ~1.8s ([defaultDuration]).
/// - Tapping anywhere dismisses immediately.
/// - Renders three pure-[CustomPainter] particle/glow engines driven by
///   [AppThemePack.checkinAnimation]:
///   - [CheckinAnimationPreset.starlightBurst]: converging starlight & illuminated
///     orbital rings.
///   - [CheckinAnimationPreset.warmGlow]: expanding warm-gold ripples & soft
///     floating bokeh sparks.
///   - [CheckinAnimationPreset.fireflyDrift]: ascending bioluminescent cyan-green
///     and warm-gold fireflies spiraling upward.
class CheckinCelebrationOverlay extends StatefulWidget {
  const CheckinCelebrationOverlay({
    super.key,
    required this.theme,
    required this.streakDays,
    this.duration = defaultDuration,
    this.onDismissed,
  });

  static const Duration defaultDuration = Duration(milliseconds: 1800);

  static const Key overlayKey = Key('checkin_celebration_overlay');
  static const Key emblemKey = Key('checkin_celebration_emblem');
  static const Key subtitleKey = Key('checkin_celebration_subtitle');
  static const Key streakKey = Key('checkin_celebration_streak');

  static VoidCallback? _activeDismiss;

  final AppThemePack theme;
  final int streakDays;
  final Duration duration;
  final VoidCallback? onDismissed;

  /// Presents the fullscreen check-in celebration overlay above the root
  /// [Overlay]. Completes once the animation auto-fades out or the user taps
  /// anywhere to dismiss early.
  static Future<void> show(
    BuildContext context, {
    required AppThemePack theme,
    required int streakDays,
    Duration duration = defaultDuration,
  }) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) {
      return Future<void>.value();
    }

    dismissActive();

    final completer = Completer<void>();
    late OverlayEntry entry;

    void finish() {
      if (identical(_activeDismiss, finish)) {
        _activeDismiss = null;
      }
      if (entry.mounted) {
        entry.remove();
      }
      if (!completer.isCompleted) {
        completer.complete();
      }
    }

    entry = OverlayEntry(
      builder: (_) => CheckinCelebrationOverlay(
        theme: theme,
        streakDays: streakDays,
        duration: duration,
        onDismissed: finish,
      ),
    );
    _activeDismiss = finish;
    overlay.insert(entry);
    return completer.future;
  }

  /// Immediately dismisses any currently visible [CheckinCelebrationOverlay].
  static void dismissActive() {
    final dismiss = _activeDismiss;
    _activeDismiss = null;
    dismiss?.call();
  }

  @override
  State<CheckinCelebrationOverlay> createState() =>
      _CheckinCelebrationOverlayState();
}

class _CheckinCelebrationOverlayState extends State<CheckinCelebrationOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final List<_CelebrationParticle> _particles;
  bool _dismissed = false;

  @override
  void initState() {
    super.initState();
    _particles = _generateParticles();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    )
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _dismissNow();
        }
      })
      ..forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _dismissNow() {
    if (_dismissed) return;
    _dismissed = true;
    widget.onDismissed?.call();
  }

  List<_CelebrationParticle> _generateParticles() {
    final rng = math.Random(20260701);
    return List<_CelebrationParticle>.unmodifiable(
      List<_CelebrationParticle>.generate(42, (index) {
        final angle = (index / 42.0) * math.pi * 2.0 +
            (rng.nextDouble() - 0.5) * 0.24;
        return _CelebrationParticle(
          angle: angle,
          radiusFactor: 0.24 + rng.nextDouble() * 0.72,
          size: 2.0 + rng.nextDouble() * 4.2,
          speed: 0.65 + rng.nextDouble() * 0.75,
          phase: rng.nextDouble() * math.pi * 2.0,
          colorIndex: index,
          startX: 0.08 + rng.nextDouble() * 0.84,
          startY: 0.56 + rng.nextDouble() * 0.44,
          swayAmplitude: 14.0 + rng.nextDouble() * 28.0,
          isFourPointStar: index % 3 == 0,
        );
      }),
    );
  }

  List<Color> _resolveParticleColors(
    AppThemePack theme,
    CheckinAnimationConfig config,
  ) {
    if (config.particleColors.isNotEmpty) {
      return config.particleColors;
    }
    switch (config.preset) {
      case CheckinAnimationPreset.starlightBurst:
        if (theme.starEmblemColors.length >= 2) {
          return theme.starEmblemColors;
        }
        return <Color>[
          theme.accentPrimary,
          theme.accentSecondary,
          theme.accentSoft,
          theme.accentTertiary,
        ];
      case CheckinAnimationPreset.warmGlow:
        return <Color>[
          theme.accentPrimary,
          theme.accentSoft,
          theme.accentSecondary,
          theme.accentTertiary,
        ];
      case CheckinAnimationPreset.fireflyDrift:
        return const <Color>[
          Color(0xFF5EEAD4),
          Color(0xFF34D399),
          Color(0xFFFDE68A),
          Color(0xFFA7F3D0),
        ];
    }
  }

  String _resolveSubtitle(CheckinAnimationConfig config) {
    final configured = config.subtitle?.trim();
    if (configured != null && configured.isNotEmpty) {
      return configured;
    }
    switch (config.preset) {
      case CheckinAnimationPreset.starlightBurst:
        return '今日学习打卡已点亮星轨';
      case CheckinAnimationPreset.warmGlow:
        return '今日暖夜打卡已点亮微光';
      case CheckinAnimationPreset.fireflyDrift:
        return '萤火已为你点亮今日足迹';
    }
  }

  String _formatStreakText(int streakDays) {
    if (streakDays <= 0) {
      return '今日打卡已完成';
    }
    return '已连续签到 $streakDays 天';
  }

  double _envelopeOpacity(double t) {
    if (t <= 0.0 || t >= 1.0) return 0.0;
    if (t < 0.14) {
      return Curves.easeOutCubic.transform(t / 0.14);
    }
    if (t > 0.76) {
      return 1.0 - Curves.easeInCubic.transform((t - 0.76) / 0.24);
    }
    return 1.0;
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final config = theme.checkinAnimation;
    final particleColors = _resolveParticleColors(theme, config);
    final subtitle = _resolveSubtitle(config);
    final streakText = _formatStreakText(widget.streakDays);
    final emblemPath = config.centerEmblemPath?.trim();
    final primaryTint = particleColors.first;
    final secondaryTint = particleColors.length > 1
        ? particleColors[1]
        : theme.accentSecondary;

    return Material(
      type: MaterialType.transparency,
      child: GestureDetector(
        key: CheckinCelebrationOverlay.overlayKey,
        behavior: HitTestBehavior.opaque,
        onTap: _dismissNow,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final t = _controller.value;
            final envelope = _envelopeOpacity(t);
            final emblemInT = (t / 0.28).clamp(0.0, 1.0);
            final emblemScale =
                0.70 + 0.30 * Curves.easeOutBack.transform(emblemInT);
            final textInT = ((t - 0.10) / 0.24).clamp(0.0, 1.0);
            final textCurve = Curves.easeOutCubic.transform(textInT);
            final textSlideY = (1.0 - textCurve) * 14.0;
            final textOpacity = (envelope * textCurve).clamp(0.0, 1.0);

            return Stack(
              fit: StackFit.expand,
              children: [
                // Subtle translucent backdrop so particles and emblem remain
                // legible across Home, Study, and Settings screens.
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: theme.bgVoid.withValues(
                      alpha: (0.58 * envelope).clamp(0.0, 1.0),
                    ),
                  ),
                ),
                // Native CustomPainter particle & glow layer.
                CustomPaint(
                  painter: _CheckinCelebrationPainter(
                    progress: t,
                    envelope: envelope,
                    preset: config.preset,
                    colors: particleColors,
                    glowColor: theme.ambientCheckedInGlow,
                    particles: _particles,
                  ),
                ),
                // Center emblem + subtitle + streak pill.
                SafeArea(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Opacity(
                            opacity: envelope.clamp(0.0, 1.0),
                            child: Transform.scale(
                              scale: emblemScale,
                              child: Container(
                                width: 96,
                                height: 96,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: RadialGradient(
                                    colors: [
                                      primaryTint.withValues(alpha: 0.28),
                                      secondaryTint.withValues(alpha: 0.12),
                                      Colors.transparent,
                                    ],
                                    stops: const [0.0, 0.58, 1.0],
                                  ),
                                  border: Border.all(
                                    color: primaryTint.withValues(alpha: 0.45),
                                    width: 1.2,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: primaryTint.withValues(alpha: 0.34),
                                      blurRadius: 28,
                                      spreadRadius: 2,
                                    ),
                                  ],
                                ),
                                alignment: Alignment.center,
                                child: (emblemPath != null &&
                                        emblemPath.isNotEmpty)
                                    ? ClipOval(
                                        child: Padding(
                                          padding: const EdgeInsets.all(14),
                                          child: ThemeImageLoader.build(
                                            path: emblemPath,
                                            imageKey: CheckinCelebrationOverlay
                                                .emblemKey,
                                            width: 64,
                                            height: 64,
                                            fit: BoxFit.contain,
                                            fallbackBuilder: (_) =>
                                                _DefaultStarEmblem(
                                              theme: theme,
                                              colors: particleColors,
                                            ),
                                          ),
                                        ),
                                      )
                                    : _DefaultStarEmblem(
                                        key: CheckinCelebrationOverlay.emblemKey,
                                        theme: theme,
                                        colors: particleColors,
                                      ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 18),
                          Opacity(
                            opacity: textOpacity,
                            child: Transform.translate(
                              offset: Offset(0, textSlideY),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    subtitle,
                                    key: CheckinCelebrationOverlay.subtitleKey,
                                    textAlign: TextAlign.center,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: theme.textPrimary,
                                      fontSize: 17,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.4,
                                      height: 1.35,
                                      shadows: [
                                        Shadow(
                                          color: Colors.black
                                              .withValues(alpha: 0.55),
                                          blurRadius: 12,
                                          offset: const Offset(0, 2),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Container(
                                    key: CheckinCelebrationOverlay.streakKey,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: theme.surfaceElevated
                                          .withValues(alpha: 0.86),
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                        color:
                                            primaryTint.withValues(alpha: 0.55),
                                        width: 1.0,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: primaryTint
                                              .withValues(alpha: 0.22),
                                          blurRadius: 14,
                                        ),
                                      ],
                                    ),
                                    child: Text(
                                      streakText,
                                      style: TextStyle(
                                        color: primaryTint,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.3,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Default themed 4-point star emblem painted when `centerEmblemPath` is not
/// configured or fails to load.
class _DefaultStarEmblem extends StatelessWidget {
  const _DefaultStarEmblem({
    super.key,
    required this.theme,
    required this.colors,
  });

  final AppThemePack theme;
  final List<Color> colors;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(52, 52),
      painter: _StarEmblemPainter(
        colors: colors.length >= 2 ? colors : theme.starEmblemColors,
        glowColor: theme.ambientCheckedInGlow,
      ),
    );
  }
}

class _StarEmblemPainter extends CustomPainter {
  const _StarEmblemPainter({
    required this.colors,
    required this.glowColor,
  });

  final List<Color> colors;
  final Color glowColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final center = Offset(size.width / 2, size.height / 2);
    final outer = math.min(size.width, size.height) * 0.46;
    final inner = outer * 0.28;

    final path = _buildFourPointStarPath(center, outer, inner);

    final glowPaint = Paint()
      ..color = glowColor.withValues(alpha: 0.48)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10);
    canvas.drawPath(path, glowPaint);

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: colors.length >= 2
            ? colors
            : <Color>[colors.first, Colors.white],
      ).createShader(Rect.fromCircle(center: center, radius: outer));
    canvas.drawPath(path, fillPaint);

    final corePaint = Paint()..color = Colors.white.withValues(alpha: 0.85);
    canvas.drawCircle(center, outer * 0.14, corePaint);
  }

  @override
  bool shouldRepaint(covariant _StarEmblemPainter oldDelegate) {
    return oldDelegate.glowColor != glowColor || oldDelegate.colors != colors;
  }
}

class _CelebrationParticle {
  const _CelebrationParticle({
    required this.angle,
    required this.radiusFactor,
    required this.size,
    required this.speed,
    required this.phase,
    required this.colorIndex,
    required this.startX,
    required this.startY,
    required this.swayAmplitude,
    required this.isFourPointStar,
  });

  final double angle;
  final double radiusFactor;
  final double size;
  final double speed;
  final double phase;
  final int colorIndex;
  final double startX;
  final double startY;
  final double swayAmplitude;
  final bool isFourPointStar;
}

class _CheckinCelebrationPainter extends CustomPainter {
  const _CheckinCelebrationPainter({
    required this.progress,
    required this.envelope,
    required this.preset,
    required this.colors,
    required this.glowColor,
    required this.particles,
  });

  final double progress;
  final double envelope;
  final CheckinAnimationPreset preset;
  final List<Color> colors;
  final Color glowColor;
  final List<_CelebrationParticle> particles;

  Color _colorAt(int index) {
    if (colors.isEmpty) return glowColor;
    return colors[index % colors.length];
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || envelope <= 0.001) return;
    switch (preset) {
      case CheckinAnimationPreset.starlightBurst:
        _paintStarlightBurst(canvas, size);
      case CheckinAnimationPreset.warmGlow:
        _paintWarmGlow(canvas, size);
      case CheckinAnimationPreset.fireflyDrift:
        _paintFireflyDrift(canvas, size);
    }
  }

  void _paintStarlightBurst(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.5, size.height * 0.45);
    final maxRadius = math.min(size.width, size.height) * 0.44;
    final burstT = Curves.easeOutCubic.transform(
      ((progress - 0.14) / 0.86).clamp(0.0, 1.0),
    );
    final gatherT = Curves.easeInOutCubic.transform(
      (progress / 0.24).clamp(0.0, 1.0),
    );

    // 1. Central starlight bloom.
    final bloomRadius = maxRadius * (0.45 + 0.55 * burstT);
    final bloomPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          _colorAt(0).withValues(alpha: (0.34 * envelope).clamp(0.0, 1.0)),
          _colorAt(1).withValues(alpha: (0.14 * envelope).clamp(0.0, 1.0)),
          Colors.transparent,
        ],
        stops: const [0.0, 0.52, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: bloomRadius));
    canvas.drawCircle(center, bloomRadius, bloomPaint);

    // 2. Illuminated orbital star rings (星轨点亮).
    for (var ringIndex = 0; ringIndex < 2; ringIndex++) {
      final ringDelay = ringIndex * 0.08;
      final ringT = Curves.easeOutCubic.transform(
        ((progress - ringDelay) / 0.65).clamp(0.0, 1.0),
      );
      if (ringT <= 0.0) continue;

      final rx = maxRadius * (0.42 + ringIndex * 0.24) * (0.76 + 0.24 * ringT);
      final ry = rx * (ringIndex == 0 ? 0.54 : 0.72);
      final tilt = ringIndex == 0 ? -0.32 : 0.28;
      final sweep = math.pi * 2.0 * ringT;
      final startAngle = -math.pi * 0.5 + progress * (ringIndex == 0 ? 1.2 : -0.9);
      final ringColor = _colorAt(ringIndex);

      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(tilt);

      final orbitRect = Rect.fromCenter(
        center: Offset.zero,
        width: rx * 2,
        height: ry * 2,
      );
      final orbitPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = ringIndex == 0 ? 1.6 : 1.15
        ..strokeCap = StrokeCap.round
        ..color = ringColor.withValues(
          alpha: ((0.55 - ringIndex * 0.14) * envelope).clamp(0.0, 1.0),
        );
      canvas.drawArc(orbitRect, startAngle, sweep, false, orbitPaint);

      // Orbiting starlight head dot.
      final headAngle = startAngle + sweep;
      final headOffset = Offset(
        math.cos(headAngle) * rx,
        math.sin(headAngle) * ry,
      );
      final headGlow = Paint()
        ..color = ringColor.withValues(alpha: (0.75 * envelope).clamp(0.0, 1.0))
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
      canvas.drawCircle(headOffset, 3.8, headGlow);
      canvas.drawCircle(
        headOffset,
        2.0,
        Paint()..color = Colors.white.withValues(alpha: (0.95 * envelope).clamp(0.0, 1.0)),
      );
      canvas.restore();
    }

    // 3. Converging-then-bursting starlight particles & 4-point sparkles.
    for (final p in particles) {
      final color = _colorAt(p.colorIndex);
      final twinkle = 0.55 + 0.45 * math.sin(progress * math.pi * 5.0 + p.phase);

      double dist;
      double alpha;
      if (progress < 0.22) {
        // Gentle convergence toward center.
        dist = maxRadius * p.radiusFactor * (1.0 - 0.62 * gatherT);
        alpha = (0.62 * gatherT * envelope).clamp(0.0, 1.0);
      } else {
        // Radiant burst outward with subtle spiral drift.
        final travel = (0.28 + 0.72 * burstT * p.speed).clamp(0.0, 1.25);
        dist = maxRadius * p.radiusFactor * travel;
        alpha = (0.85 * twinkle * envelope * (1.0 - 0.35 * burstT))
            .clamp(0.0, 1.0);
      }

      final angle = p.angle + burstT * 0.22 * (p.colorIndex.isEven ? 1 : -1);
      final pos = Offset(
        center.dx + math.cos(angle) * dist,
        center.dy + math.sin(angle) * dist,
      );

      if (p.isFourPointStar) {
        final starRadius = p.size * (0.9 + 0.5 * twinkle);
        final starPath =
            _buildFourPointStarPath(pos, starRadius, starRadius * 0.28);
        canvas.drawPath(
          starPath,
          Paint()..color = color.withValues(alpha: alpha),
        );
      } else {
        canvas.drawCircle(
          pos,
          p.size * 0.95,
          Paint()
            ..color = color.withValues(alpha: (alpha * 0.42).clamp(0.0, 1.0))
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
        );
        canvas.drawCircle(
          pos,
          p.size * 0.48,
          Paint()..color = color.withValues(alpha: alpha),
        );
      }
    }
  }

  void _paintWarmGlow(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.5, size.height * 0.45);
    final maxRadius = math.min(size.width, size.height) * 0.48;
    final breath = 0.92 + 0.08 * math.sin(progress * math.pi * 2.5);

    // 1. Soft amber lantern core bloom.
    final haloRadius = maxRadius * 0.95 * breath;
    final haloPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          _colorAt(0).withValues(alpha: (0.36 * envelope).clamp(0.0, 1.0)),
          _colorAt(1).withValues(alpha: (0.16 * envelope).clamp(0.0, 1.0)),
          Colors.transparent,
        ],
        stops: const [0.0, 0.50, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: haloRadius));
    canvas.drawCircle(center, haloRadius, haloPaint);

    // 2. Three staggered warm-gold expanding ripples (暖金波纹扩散).
    for (var wave = 0; wave < 3; wave++) {
      final delay = wave * 0.16;
      final localT = ((progress - delay) / 0.78).clamp(0.0, 1.0);
      if (localT <= 0.0 || localT >= 1.0) continue;

      final eased = Curves.easeOutCubic.transform(localT);
      final radius = maxRadius * (0.20 + 0.88 * eased);
      final fade = (1.0 - eased) * envelope;
      final ringColor = _colorAt(wave);

      final glowRing = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (6.5 - 4.0 * eased).clamp(1.2, 6.5)
        ..color = ringColor.withValues(alpha: (0.30 * fade).clamp(0.0, 1.0))
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7);
      canvas.drawCircle(center, radius, glowRing);

      final crispRing = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (2.2 - 1.2 * eased).clamp(0.7, 2.2)
        ..color = ringColor.withValues(alpha: (0.70 * fade).clamp(0.0, 1.0));
      canvas.drawCircle(center, radius, crispRing);
    }

    // 3. Soft warm micro-glimmer particles (柔和微光粒子).
    for (final p in particles) {
      final eased = Curves.easeOutQuad.transform(
        (progress * p.speed).clamp(0.0, 1.0),
      );
      final dist = maxRadius * (0.18 + p.radiusFactor * 0.85 * eased);
      final lift = -22.0 * eased;
      final shimmer = 0.5 + 0.5 * math.sin(progress * math.pi * 4.0 + p.phase);
      final color = _colorAt(p.colorIndex);
      final alpha = (0.76 * shimmer * envelope).clamp(0.0, 1.0);

      final pos = Offset(
        center.dx + math.cos(p.angle) * dist,
        center.dy + math.sin(p.angle) * dist + lift,
      );

      canvas.drawCircle(
        pos,
        p.size * 1.45,
        Paint()
          ..color = color.withValues(alpha: (alpha * 0.34).clamp(0.0, 1.0))
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
      canvas.drawCircle(
        pos,
        p.size * 0.56,
        Paint()..color = color.withValues(alpha: alpha),
      );
    }
  }

  void _paintFireflyDrift(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.5, size.height * 0.45);
    final minDim = math.min(size.width, size.height);

    // 1. Lower bioluminescent rising mist.
    final mistRect = Rect.fromLTWH(0, size.height * 0.28, size.width, size.height * 0.72);
    final mistPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.bottomCenter,
        end: Alignment.topCenter,
        colors: [
          _colorAt(0).withValues(alpha: (0.22 * envelope).clamp(0.0, 1.0)),
          _colorAt(2).withValues(alpha: (0.08 * envelope).clamp(0.0, 1.0)),
          Colors.transparent,
        ],
        stops: const [0.0, 0.48, 1.0],
      ).createShader(mistRect);
    canvas.drawRect(mistRect, mistPaint);

    // 2. Soft central firefly aura ring around emblem.
    final auraRadius = minDim * 0.34;
    final auraPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          _colorAt(0).withValues(alpha: (0.28 * envelope).clamp(0.0, 1.0)),
          _colorAt(2).withValues(alpha: (0.12 * envelope).clamp(0.0, 1.0)),
          Colors.transparent,
        ],
        stops: const [0.0, 0.55, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: auraRadius));
    canvas.drawCircle(center, auraRadius, auraPaint);

    // 3. Ascending cyan-green / warm-yellow fireflies spiraling upward.
    for (final p in particles) {
      final color = _colorAt(p.colorIndex);
      final riseT = Curves.easeOutQuad.transform(
        (progress * (0.72 + 0.48 * p.speed)).clamp(0.0, 1.0),
      );
      final pulse =
          0.42 + 0.58 * (0.5 + 0.5 * math.sin(progress * math.pi * 5.2 + p.phase));

      // Blend rising field fireflies with gentle orbiting swirl near the center.
      final baseX = size.width * p.startX;
      final baseY = size.height * p.startY - size.height * 0.56 * riseT;
      final swayX =
          math.sin(progress * math.pi * 3.0 * p.speed + p.phase) * p.swayAmplitude;
      final pullToCenter = (0.16 + 0.22 * p.radiusFactor) * math.sin(riseT * math.pi);
      final x = baseX + swayX + (center.dx - baseX) * pullToCenter;
      final y = baseY;

      final pos = Offset(x, y);
      final alpha = (0.88 * pulse * envelope).clamp(0.0, 1.0);
      final glowRadius = p.size * (1.5 + 0.65 * pulse);

      // Faint rising luminous tail.
      final tailStart = Offset(x - swayX * 0.12, y + 10.0 * p.speed);
      canvas.drawLine(
        tailStart,
        pos,
        Paint()
          ..color = color.withValues(alpha: (alpha * 0.24).clamp(0.0, 1.0))
          ..strokeWidth = (p.size * 0.42).clamp(0.8, 2.2)
          ..strokeCap = StrokeCap.round,
      );

      // Outer bioluminescent halo.
      canvas.drawCircle(
        pos,
        glowRadius,
        Paint()
          ..color = color.withValues(alpha: (alpha * 0.42).clamp(0.0, 1.0))
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
      );

      // Luminous inner core.
      canvas.drawCircle(
        pos,
        p.size * 0.52,
        Paint()
          ..color = Color.lerp(color, Colors.white, 0.55)!
              .withValues(alpha: alpha),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CheckinCelebrationPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.envelope != envelope ||
        oldDelegate.preset != preset ||
        oldDelegate.glowColor != glowColor ||
        oldDelegate.colors != colors;
  }
}

Path _buildFourPointStarPath(Offset center, double outerRadius, double innerRadius) {
  final path = Path();
  for (var i = 0; i < 8; i++) {
    final radius = i.isEven ? outerRadius : innerRadius;
    final angle = -math.pi / 2 + i * (math.pi / 4);
    final point = Offset(
      center.dx + math.cos(angle) * radius,
      center.dy + math.sin(angle) * radius,
    );
    if (i == 0) {
      path.moveTo(point.dx, point.dy);
    } else {
      path.lineTo(point.dx, point.dy);
    }
  }
  path.close();
  return path;
}
