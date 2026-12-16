import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Restrained dark starry-sky color tokens for HakimiVocab.
abstract final class HakimiColors {
  static const Color bgVoid = Color(0xFF070912);
  static const Color bgDeep = Color(0xFF0C1020);
  static const Color bgIndigo = Color(0xFF14132A);

  static const Color surfaceCard = Color(0xFF13172B);
  static const Color surfaceElevated = Color(0xFF1A1F38);
  static const Color surfaceGlass = Color(0xCC13172B);

  static const Color primaryPurple = Color(0xFFA78BFA);
  static const Color deepPurple = Color(0xFF7C5CFF);
  static const Color softLavender = Color(0xFFC4B5FD);
  static const Color starCyan = Color(0xFF7DD3FC);
  static const Color starGold = Color(0xFFFDE68A);

  static const Color textPrimary = Color(0xFFF3F4FA);
  static const Color textSecondary = Color(0xFF9AA3C2);
  static const Color textMuted = Color(0xFF636B8C);

  static const Color borderSubtle = Color(0x1EC4B5FD);
  static const Color borderHighlight = Color(0x40A78BFA);

  static const Color successMint = Color(0xFF6EE7B7);
  static const Color warmAmber = Color(0xFFFBBF24);
}

/// Centralized Material 3 theme for HakimiVocab.
abstract final class HakimiTheme {
  static ThemeData get darkTheme {
    final base = ThemeData.dark(useMaterial3: true);
    const colorScheme = ColorScheme.dark(
      primary: HakimiColors.primaryPurple,
      onPrimary: Color(0xFF120C29),
      secondary: HakimiColors.starCyan,
      onSecondary: Color(0xFF061A26),
      tertiary: HakimiColors.starGold,
      surface: HakimiColors.surfaceCard,
      onSurface: HakimiColors.textPrimary,
      outline: HakimiColors.borderSubtle,
    );

    return base.copyWith(
      colorScheme: colorScheme,
      scaffoldBackgroundColor: HakimiColors.bgVoid,
      canvasColor: HakimiColors.bgDeep,
      dividerColor: HakimiColors.borderSubtle,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        foregroundColor: HakimiColors.textPrimary,
        titleTextStyle: TextStyle(
          color: HakimiColors.textPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.2,
        ),
      ),
      textTheme: base.textTheme.apply(
        bodyColor: HakimiColors.textPrimary,
        displayColor: HakimiColors.textPrimary,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: HakimiColors.surfaceElevated,
        contentTextStyle: const TextStyle(
          color: HakimiColors.textPrimary,
          fontSize: 13,
        ),
        behavior: SnackBarBehavior.floating,
        insetPadding: const EdgeInsets.fromLTRB(20, 0, 20, 88),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: HakimiColors.borderSubtle),
        ),
      ),
    );
  }

  /// Soft ambient halo color adapted by time of day and check-in / study state.
  static Color ambientPrimaryGlow({
    required DateTime now,
    required bool isCheckedIn,
  }) {
    final hour = now.hour;
    if (isCheckedIn) {
      // Subtle celestial amethyst-gold warmth after daily check-in.
      return const Color(0xFF8B5CF6).withValues(alpha: 0.22);
    }
    if (hour >= 5 && hour < 11) {
      // Dawn indigo-cyan whisper.
      return const Color(0xFF60A5FA).withValues(alpha: 0.16);
    }
    if (hour >= 11 && hour < 17) {
      // Clear zenith violet-blue.
      return const Color(0xFF818CF8).withValues(alpha: 0.15);
    }
    if (hour >= 17 && hour < 21) {
      // Twilight orchid glow.
      return const Color(0xFFA855F7).withValues(alpha: 0.18);
    }
    // Deep midnight amethyst.
    return const Color(0xFF6D28D9).withValues(alpha: 0.18);
  }

  static Color ambientSecondaryGlow({
    required DateTime now,
    required bool isCheckedIn,
  }) {
    if (isCheckedIn) {
      return HakimiColors.starCyan.withValues(alpha: 0.12);
    }
    final hour = now.hour;
    if (hour >= 17 && hour < 21) {
      return const Color(0xFFF472B6).withValues(alpha: 0.08);
    }
    return HakimiColors.starCyan.withValues(alpha: 0.09);
  }
}

/// Deep starry-night backdrop with restrained ambient aura that subtly shifts
/// with time of day and check-in state.
class StarryNightBackground extends StatelessWidget {
  const StarryNightBackground({
    super.key,
    required this.child,
    this.isCheckedIn = false,
    this.now,
  });

  final Widget child;
  final bool isCheckedIn;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final currentTime = now ?? DateTime.now();
    final primaryGlow = HakimiTheme.ambientPrimaryGlow(
      now: currentTime,
      isCheckedIn: isCheckedIn,
    );
    final secondaryGlow = HakimiTheme.ambientSecondaryGlow(
      now: currentTime,
      isCheckedIn: isCheckedIn,
    );

    return Stack(
      children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  HakimiColors.bgVoid,
                  HakimiColors.bgDeep,
                  HakimiColors.bgIndigo,
                ],
                stops: [0.0, 0.52, 1.0],
              ),
            ),
          ),
        ),
        // Upper-right soft ambient nebula glow.
        Positioned(
          top: -110,
          right: -70,
          child: IgnorePointer(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 900),
              curve: Curves.easeOutCubic,
              width: 300,
              height: 300,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    primaryGlow,
                    primaryGlow.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
          ),
        ),
        // Lower-left subtle cyan/starlight counterbalance glow.
        Positioned(
          bottom: -120,
          left: -90,
          child: IgnorePointer(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 900),
              curve: Curves.easeOutCubic,
              width: 280,
              height: 280,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    secondaryGlow,
                    secondaryGlow.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
          ),
        ),
        // Delicate static star field (very low density for calm minimalism).
        const Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: _MinimalStarFieldPainter(),
            ),
          ),
        ),
        Positioned.fill(child: child),
      ],
    );
  }
}

class _MinimalStarFieldPainter extends CustomPainter {
  const _MinimalStarFieldPainter();

  static const List<(double, double, double, double)> _stars = [
    (0.11, 0.08, 1.1, 0.35),
    (0.24, 0.14, 0.9, 0.22),
    (0.42, 0.06, 1.3, 0.42),
    (0.67, 0.10, 1.0, 0.30),
    (0.84, 0.17, 1.4, 0.48),
    (0.92, 0.07, 0.9, 0.25),
    (0.16, 0.31, 0.8, 0.20),
    (0.76, 0.29, 1.1, 0.30),
    (0.08, 0.52, 1.0, 0.24),
    (0.89, 0.48, 1.2, 0.32),
    (0.30, 0.72, 0.9, 0.18),
    (0.72, 0.81, 1.1, 0.26),
    (0.18, 0.88, 1.2, 0.28),
    (0.88, 0.90, 0.9, 0.22),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..style = PaintingStyle.fill;
    for (final (nx, ny, radius, opacity) in _stars) {
      paint.color = HakimiColors.softLavender.withValues(alpha: opacity);
      canvas.drawCircle(
        Offset(size.width * nx, size.height * ny),
        radius,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Clean translucent glass card surface used across HakimiVocab.
class StarryGlassCard extends StatelessWidget {
  const StarryGlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.borderRadius = 24,
    this.highlighted = false,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final bool highlighted;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(borderRadius);
    final decoration = BoxDecoration(
      borderRadius: radius,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: highlighted
            ? [
                HakimiColors.surfaceElevated.withValues(alpha: 0.92),
                HakimiColors.surfaceCard.withValues(alpha: 0.86),
              ]
            : [
                HakimiColors.surfaceCard.withValues(alpha: 0.88),
                HakimiColors.bgDeep.withValues(alpha: 0.76),
              ],
      ),
      border: Border.all(
        color: highlighted
            ? HakimiColors.borderHighlight
            : HakimiColors.borderSubtle,
        width: 1,
      ),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.26),
          blurRadius: 24,
          offset: const Offset(0, 10),
        ),
      ],
    );

    if (onTap == null) {
      return Container(
        decoration: decoration,
        padding: padding,
        child: child,
      );
    }

    return Material(
      color: Colors.transparent,
      borderRadius: radius,
      child: Ink(
        decoration: decoration,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          splashColor: HakimiColors.primaryPurple.withValues(alpha: 0.12),
          highlightColor: HakimiColors.primaryPurple.withValues(alpha: 0.06),
          child: Padding(
            padding: padding,
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Shared exact coordinate anchor for the top-left Gemini starlight badge
/// across both the fullscreen unboxing ceremony and the minimalist home screen,
/// guaranteeing zero-jump alignment when the flying comet lights the icon.
abstract final class GeminiBadgeAnchor {
  static const double left = 12.0;
  static const double topOffset = 8.0;
  static const double hitSize = 44.0;
  static const double iconSize = 30.0;

  static Offset center(double topSafePadding) => Offset(
        left + hitSize / 2,
        topSafePadding + topOffset + hitSize / 2,
      );
}

/// Shared 7-color prismatic starlight palette for Gemini stars and trails.
abstract final class GeminiPrismaticPalette {
  static const List<Color> spectrum = [
    Color(0xFF38BDF8), // Starlight cyan
    Color(0xFF60A5FA), // Sky sapphire
    Color(0xFF818CF8), // Periwinkle indigo
    Color(0xFFA78BFA), // Mystic amethyst
    Color(0xFFF472B6), // Starlight rose
    Color(0xFFFDE68A), // Celestial gold
    Color(0xFF5EEAD4), // Aurora mint
  ];
}

/// Builds a sleek 4-point Gemini star [Path] centered at [center].
Path buildGeminiFourPointStarPath(Offset center, double outerRadius) {
  final inner = outerRadius * 0.14;
  return Path()
    ..moveTo(center.dx, center.dy - outerRadius)
    ..quadraticBezierTo(
      center.dx + inner,
      center.dy - inner,
      center.dx + outerRadius,
      center.dy,
    )
    ..quadraticBezierTo(
      center.dx + inner,
      center.dy + inner,
      center.dx,
      center.dy + outerRadius,
    )
    ..quadraticBezierTo(
      center.dx - inner,
      center.dy + inner,
      center.dx - outerRadius,
      center.dy,
    )
    ..quadraticBezierTo(
      center.dx - inner,
      center.dy - inner,
      center.dx,
      center.dy - outerRadius,
    )
    ..close();
}

/// Luminous 4-point Gemini starlight emblem used across check-in and badges.
class GeminiStarEmblem extends StatelessWidget {
  const GeminiStarEmblem({
    super.key,
    this.size = 28,
    this.glowIntensity = 1.0,
    this.active = true,
  });

  final double size;
  final double glowIntensity;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _GeminiStarPainter(
          glowIntensity: glowIntensity,
          active: active,
        ),
      ),
    );
  }
}

class _GeminiStarPainter extends CustomPainter {
  const _GeminiStarPainter({
    required this.glowIntensity,
    required this.active,
  });

  final double glowIntensity;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = math.min(size.width, size.height) * 0.46;

    if (active && glowIntensity > 0) {
      final outerGlow = Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFF8B5CF6)
                .withValues(alpha: (0.48 * glowIntensity).clamp(0.0, 0.8)),
            const Color(0xFF38BDF8)
                .withValues(alpha: (0.24 * glowIntensity).clamp(0.0, 0.5)),
            const Color(0xFFF472B6)
                .withValues(alpha: (0.10 * glowIntensity).clamp(0.0, 0.25)),
            Colors.transparent,
          ],
          stops: const [0.0, 0.45, 0.72, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: r * 1.65));
      canvas.drawCircle(center, r * 1.65, outerGlow);
    }

    final path = buildGeminiFourPointStarPath(center, r);
    final starPaint = Paint()
      ..style = PaintingStyle.fill
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: active
            ? const [
                Color(0xFF38BDF8),
                Color(0xFF8B5CF6),
                Color(0xFFF472B6),
                Color(0xFFFDE68A),
              ]
            : const [
                Color(0xFF707484),
                Color(0xFF4A4D5A),
              ],
      ).createShader(Rect.fromCircle(center: center, radius: r));

    canvas.drawPath(path, starPaint);

    if (active) {
      // Crisp luminous prismatic core sparkle.
      final corePath = buildGeminiFourPointStarPath(center, r * 0.52);
      final corePaint = Paint()
        ..style = PaintingStyle.fill
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: 0.92),
            Colors.white.withValues(alpha: 0.18),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: r * 0.52));
      canvas.drawPath(corePath, corePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _GeminiStarPainter oldDelegate) {
    return oldDelegate.glowIntensity != glowIntensity ||
        oldDelegate.active != active;
  }
}
