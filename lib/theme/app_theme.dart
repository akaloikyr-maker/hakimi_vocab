import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'app_theme_pack.dart';

export 'app_theme_pack.dart';
export 'theme_image_loader.dart';
export 'voice_pack.dart';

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
  static ThemeData get darkTheme => darkThemeFor(AppThemePacks.geminiStarry);

  static ThemeData darkThemeFor(AppThemePack pack) {
    final base = ThemeData.dark(useMaterial3: true);
    final colorScheme = ColorScheme.dark(
      primary: pack.accentPrimary,
      onPrimary: pack.onAccentPrimary,
      secondary: pack.accentSecondary,
      onSecondary: pack.onAccentSecondary,
      tertiary: pack.accentTertiary,
      surface: pack.surfaceCard,
      onSurface: pack.textPrimary,
      outline: pack.borderSubtle,
    );

    return base.copyWith(
      colorScheme: colorScheme,
      scaffoldBackgroundColor: pack.bgVoid,
      canvasColor: pack.bgDeep,
      dividerColor: pack.borderSubtle,
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        foregroundColor: pack.textPrimary,
        titleTextStyle: TextStyle(
          color: pack.textPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.2,
        ),
      ),
      textTheme: base.textTheme.apply(
        bodyColor: pack.textPrimary,
        displayColor: pack.textPrimary,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: pack.surfaceElevated,
        contentTextStyle: TextStyle(
          color: pack.textPrimary,
          fontSize: 13,
        ),
        behavior: SnackBarBehavior.floating,
        insetPadding: const EdgeInsets.fromLTRB(20, 0, 20, 88),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: pack.borderSubtle),
        ),
      ),
    );
  }

  /// Soft ambient halo color adapted by time of day and check-in / study state.
  static Color ambientPrimaryGlow({
    required DateTime now,
    required bool isCheckedIn,
    AppThemePack pack = AppThemePacks.geminiStarry,
  }) {
    final hour = now.hour;
    if (isCheckedIn) {
      return pack.ambientCheckedInGlow.withValues(alpha: 0.22);
    }
    if (hour >= 5 && hour < 11) {
      return pack.ambientDawnGlow.withValues(alpha: 0.16);
    }
    if (hour >= 11 && hour < 17) {
      return pack.ambientNoonGlow.withValues(alpha: 0.15);
    }
    if (hour >= 17 && hour < 21) {
      return pack.ambientTwilightGlow.withValues(alpha: 0.18);
    }
    return pack.ambientMidnightGlow.withValues(alpha: 0.18);
  }

  static Color ambientSecondaryGlow({
    required DateTime now,
    required bool isCheckedIn,
    AppThemePack pack = AppThemePacks.geminiStarry,
  }) {
    if (isCheckedIn) {
      return pack.accentSecondary.withValues(alpha: 0.12);
    }
    final hour = now.hour;
    if (hour >= 17 && hour < 21) {
      return pack.ambientTwilightSecondaryGlow.withValues(alpha: 0.08);
    }
    return pack.accentSecondary.withValues(alpha: 0.09);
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
    final theme = AppThemeScope.of(context);
    final currentTime = now ?? DateTime.now();
    final primaryGlow = HakimiTheme.ambientPrimaryGlow(
      now: currentTime,
      isCheckedIn: isCheckedIn,
      pack: theme,
    );
    final secondaryGlow = HakimiTheme.ambientSecondaryGlow(
      now: currentTime,
      isCheckedIn: isCheckedIn,
      pack: theme,
    );

    return Stack(
      children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  theme.bgVoid,
                  theme.bgDeep,
                  theme.bgIndigo,
                ],
                stops: const [0.0, 0.52, 1.0],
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
        // Lower-left subtle starlight counterbalance glow.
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
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: _MinimalStarFieldPainter(starColor: theme.starFieldColor),
            ),
          ),
        ),
        Positioned.fill(child: child),
      ],
    );
  }
}

class _MinimalStarFieldPainter extends CustomPainter {
  const _MinimalStarFieldPainter({required this.starColor});

  final Color starColor;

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
      paint.color = starColor.withValues(alpha: opacity);
      canvas.drawCircle(
        Offset(size.width * nx, size.height * ny),
        radius,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MinimalStarFieldPainter oldDelegate) {
    return oldDelegate.starColor != starColor;
  }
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
    final theme = AppThemeScope.of(context);
    final radius = BorderRadius.circular(borderRadius);
    final decoration = BoxDecoration(
      borderRadius: radius,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: highlighted
            ? [
                theme.surfaceElevated.withValues(alpha: 0.92),
                theme.surfaceCard.withValues(alpha: 0.86),
              ]
            : [
                theme.surfaceCard.withValues(alpha: 0.88),
                theme.bgDeep.withValues(alpha: 0.76),
              ],
      ),
      border: Border.all(
        color: highlighted ? theme.borderHighlight : theme.borderSubtle,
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
          splashColor: theme.accentPrimary.withValues(alpha: 0.12),
          highlightColor: theme.accentPrimary.withValues(alpha: 0.06),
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
    final theme = AppThemeScope.of(context);
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _GeminiStarPainter(
          glowIntensity: glowIntensity,
          active: active,
          starColors: theme.starEmblemColors,
          glowColors: theme.starEmblemGlowColors,
        ),
      ),
    );
  }
}

class _GeminiStarPainter extends CustomPainter {
  const _GeminiStarPainter({
    required this.glowIntensity,
    required this.active,
    required this.starColors,
    required this.glowColors,
  });

  final double glowIntensity;
  final bool active;
  final List<Color> starColors;
  final List<Color> glowColors;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = math.min(size.width, size.height) * 0.46;

    if (active && glowIntensity > 0) {
      final glow0 = glowColors.isNotEmpty
          ? glowColors[0]
          : const Color(0xFF8B5CF6);
      final glow1 = glowColors.length > 1
          ? glowColors[1]
          : const Color(0xFF38BDF8);
      final glow2 = glowColors.length > 2
          ? glowColors[2]
          : const Color(0xFFF472B6);
      final outerGlow = Paint()
        ..shader = RadialGradient(
          colors: [
            glow0.withValues(alpha: (0.48 * glowIntensity).clamp(0.0, 0.8)),
            glow1.withValues(alpha: (0.24 * glowIntensity).clamp(0.0, 0.5)),
            glow2.withValues(alpha: (0.10 * glowIntensity).clamp(0.0, 0.25)),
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
            ? starColors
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
        oldDelegate.active != active ||
        oldDelegate.starColors != starColors ||
        oldDelegate.glowColors != glowColors;
  }
}
