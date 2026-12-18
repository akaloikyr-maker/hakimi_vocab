import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Visual variant for the 5 bundled Hakimi character sprites in `assets/images/`.
enum HakimiSpriteVariant {
  idle,
  edgePeek,
  boxPeek,
  boxStar,
  boxCheer,
}

/// Asset slot for Hakimi artwork in `assets/images/`.
/// Falls back gracefully via `errorBuilder` to a minimalist purple cat-ear
/// starlight emblem if an image asset fails to load.
class HakimiAvatarSlot extends StatelessWidget {
  const HakimiAvatarSlot({
    super.key,
    this.variant = HakimiSpriteVariant.idle,
    this.size = 96,
    this.width,
    this.height,
    this.fit = BoxFit.contain,
    this.alignment = Alignment.center,
  });

  static const String idleAssetPath = 'assets/images/hakimi_idle.png';
  static const String edgePeekAssetPath = 'assets/images/hakimi_edge_peek.png';
  static const String boxPeekAssetPath = 'assets/images/hakimi_box_peek.png';
  static const String boxStarAssetPath = 'assets/images/hakimi_box_star.png';
  static const String boxCheerAssetPath = 'assets/images/hakimi_box_cheer.png';

  final HakimiSpriteVariant variant;
  final double size;
  final double? width;
  final double? height;
  final BoxFit fit;
  final Alignment alignment;

  static String assetPathFor(
    HakimiSpriteVariant variant, {
    AppThemePack? theme,
  }) {
    final pack = theme ?? AppThemePacks.geminiStarry;
    return switch (variant) {
      HakimiSpriteVariant.idle => pack.mascotIdlePath,
      HakimiSpriteVariant.edgePeek => pack.mascotEdgePeekPath,
      HakimiSpriteVariant.boxPeek => pack.mascotBoxPeekPath,
      HakimiSpriteVariant.boxStar => pack.mascotBoxStarPath,
      HakimiSpriteVariant.boxCheer => pack.mascotBoxCheerPath,
    };
  }

  String get assetPath => assetPathFor(variant);

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    final resolvedPath = assetPathFor(variant, theme: theme);
    final resolvedWidth = width ?? size;
    final resolvedHeight = height ?? size;
    final fallbackSize = math.min(resolvedWidth, resolvedHeight);

    return SizedBox(
      width: resolvedWidth,
      height: resolvedHeight,
      child: Image.asset(
        resolvedPath,
        width: resolvedWidth,
        height: resolvedHeight,
        fit: fit,
        alignment: alignment,
        errorBuilder: (context, error, stackTrace) {
          return Center(
            child: _MinimalCatEarStarBadge(
              size: fallbackSize,
              holdingStar: variant == HakimiSpriteVariant.boxStar ||
                  variant == HakimiSpriteVariant.boxCheer,
            ),
          );
        },
      ),
    );
  }
}

/// Minimalist geometric fallback emblem shown only if a PNG asset cannot be loaded.
class _MinimalCatEarStarBadge extends StatelessWidget {
  const _MinimalCatEarStarBadge({
    required this.size,
    required this.holdingStar,
  });

  final double size;
  final bool holdingStar;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size.square(size),
            painter: _CatEarEmblemPainter(
              holdingStar: holdingStar,
              theme: theme,
            ),
          ),
          Padding(
            padding: EdgeInsets.only(top: size * 0.08),
            child: GeminiStarEmblem(
              size: size * (holdingStar ? 0.44 : 0.36),
              glowIntensity: holdingStar ? 1.3 : 0.95,
            ),
          ),
        ],
      ),
    );
  }
}

class _CatEarEmblemPainter extends CustomPainter {
  const _CatEarEmblemPainter({
    required this.holdingStar,
    required this.theme,
  });

  final bool holdingStar;
  final AppThemePack theme;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final center = Offset(w * 0.5, h * 0.56);
    final radius = w * 0.38;

    final haloPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          (holdingStar ? theme.accentSecondary : theme.accentPrimary)
              .withValues(alpha: 0.24),
          Colors.transparent,
        ],
      ).createShader(Rect.fromCircle(center: center, radius: radius * 1.4));
    canvas.drawCircle(center, radius * 1.4, haloPaint);

    final earFill = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          theme.surfaceElevated,
          theme.bgIndigo,
        ],
      ).createShader(Rect.fromLTWH(0, 0, w, h));

    final earStroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = theme.accentSoft.withValues(alpha: 0.55);

    final leftEar = Path()
      ..moveTo(w * 0.20, h * 0.42)
      ..lineTo(w * 0.22, h * 0.12)
      ..lineTo(w * 0.42, h * 0.28)
      ..close();

    final rightEar = Path()
      ..moveTo(w * 0.80, h * 0.42)
      ..lineTo(w * 0.78, h * 0.12)
      ..lineTo(w * 0.58, h * 0.28)
      ..close();

    canvas.drawPath(leftEar, earFill);
    canvas.drawPath(rightEar, earFill);
    canvas.drawPath(leftEar, earStroke);
    canvas.drawPath(rightEar, earStroke);

    final innerEarPaint = Paint()
      ..color = theme.accentPrimary.withValues(alpha: 0.35);

    final leftInner = Path()
      ..moveTo(w * 0.24, h * 0.36)
      ..lineTo(w * 0.25, h * 0.20)
      ..lineTo(w * 0.36, h * 0.30)
      ..close();

    final rightInner = Path()
      ..moveTo(w * 0.76, h * 0.36)
      ..lineTo(w * 0.75, h * 0.20)
      ..lineTo(w * 0.64, h * 0.30)
      ..close();

    canvas.drawPath(leftInner, innerEarPaint);
    canvas.drawPath(rightInner, innerEarPaint);

    final bodyPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          theme.surfaceElevated,
          theme.surfaceCard,
        ],
      ).createShader(Rect.fromCircle(center: center, radius: radius));

    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = (holdingStar ? theme.accentSecondary : theme.accentSoft)
          .withValues(alpha: 0.65);

    canvas.drawCircle(center, radius, bodyPaint);
    canvas.drawCircle(center, radius, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _CatEarEmblemPainter oldDelegate) {
    return oldDelegate.holdingStar != holdingStar ||
        oldDelegate.theme.id != theme.id;
  }
}

/// Interactive Hakimi mascot row using `assets/images/hakimi_idle.png` as the
/// permanent standing sprite, with breathing idle motion, Q-elastic tap jump,
/// and a translucent tsundere dialogue bubble.
class HakimiMascot extends StatefulWidget {
  const HakimiMascot({
    super.key,
    this.externalQuote,
    this.externalQuoteVersion = 0,
    this.isCheckedIn = false,
  });

  /// Optional quote pushed from parent (e.g. after daily check-in).
  final String? externalQuote;

  /// Increment this counter to replay the bounce animation with [externalQuote].
  final int externalQuoteVersion;

  /// Adjusts subtle status dot color when checked in today.
  final bool isCheckedIn;

  static const List<String> tsundereQuotes = [
    '哼，才不是特意在等你背单词呢，今天的词量可别想偷懒！',
    '盯——昨天刚背的词还记得几个？快点开始吧！',
    '只是路过顺便提醒你，连胜断掉我可不会安慰你哦。',
    '把今天的新词消灭掉，我就勉为其难夸你一句很厉害。',
    '别一直戳我啦！有这手速，早多记住五个核心词了！',
    '离线词库我都帮你守好了，下滑随时就能秒查，够贴心吧？',
    '星光都亮起来了，不背完今日目标不许偷偷溜走。',
  ];

  static const List<String> checkInPraiseQuotes = [
    '勉强算你今天准时报道啦！这枚星芒徽章好好收着，不许偷懒！',
    '哼，还算有自觉嘛……星芒签收成功，今天也要乖乖背词哦！',
    '才、才没有很期待你来拆箱呢！连胜又加一天，继续保持！',
  ];

  @override
  State<HakimiMascot> createState() => _HakimiMascotState();
}

class _HakimiMascotState extends State<HakimiMascot>
    with TickerProviderStateMixin {
  late final AnimationController _idleController;
  late final AnimationController _jumpController;
  final math.Random _random = math.Random();

  int _quoteIndex = 0;
  String? _overrideQuote;

  @override
  void initState() {
    super.initState();
    _idleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    )..repeat(reverse: true);

    _jumpController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );

    _overrideQuote = widget.externalQuote;
  }

  @override
  void didUpdateWidget(covariant HakimiMascot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.externalQuoteVersion != oldWidget.externalQuoteVersion &&
        widget.externalQuote != null) {
      setState(() {
        _overrideQuote = widget.externalQuote;
      });
      _triggerBounce();
    }
  }

  @override
  void dispose() {
    _idleController.dispose();
    _jumpController.dispose();
    super.dispose();
  }

  void _triggerBounce() {
    _jumpController.forward(from: 0.0);
  }

  void _handleMascotTap() {
    _triggerBounce();
    setState(() {
      _overrideQuote = null;
      final total = HakimiMascot.tsundereQuotes.length;
      if (total > 1) {
        var next = _random.nextInt(total);
        if (next == _quoteIndex) {
          next = (_quoteIndex + 1) % total;
        }
        _quoteIndex = next;
      }
    });
  }

  String get _activeQuote =>
      _overrideQuote ?? HakimiMascot.tsundereQuotes[_quoteIndex];

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        GestureDetector(
          key: const Key('hakimi_mascot_tap_target'),
          onTap: _handleMascotTap,
          behavior: HitTestBehavior.opaque,
          child: AnimatedBuilder(
            animation: Listenable.merge([_idleController, _jumpController]),
            builder: (context, child) {
              final breathOffset =
                  math.sin(_idleController.value * math.pi) * -4.0;

              final t = _jumpController.value;
              double jumpY = 0;
              double scaleX = 1.0;
              double scaleY = 1.0;

              if (t > 0 && t < 1) {
                if (t < 0.22) {
                  // Pre-jump elastic squash.
                  final p = t / 0.22;
                  scaleX = 1.0 + 0.10 * p;
                  scaleY = 1.0 - 0.12 * p;
                  jumpY = 2.5 * p;
                } else if (t < 0.62) {
                  // Upward Q-elastic spring jump.
                  final p = Curves.easeOutBack.transform((t - 0.22) / 0.40);
                  jumpY = -18.0 * p;
                  scaleX = 0.94 + 0.06 * p;
                  scaleY = 1.08 - 0.08 * p;
                } else {
                  // Smooth cushioned landing.
                  final p = Curves.easeOut.transform((t - 0.62) / 0.38);
                  jumpY = -18.0 * (1.0 - p);
                  final rebound = math.sin(p * math.pi) * 0.06;
                  scaleX = 1.0 + rebound;
                  scaleY = 1.0 - rebound;
                }
              }

              return Transform.translate(
                offset: Offset(0, breathOffset + jumpY),
                child: Transform.scale(
                  scaleX: scaleX,
                  scaleY: scaleY,
                  alignment: Alignment.bottomCenter,
                  child: child,
                ),
              );
            },
            child: Stack(
              alignment: Alignment.bottomCenter,
              children: [
                // Soft ambient aura behind the standing sprite.
                Container(
                  width: 82,
                  height: 82,
                  margin: const EdgeInsets.only(bottom: 18),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        theme.accentPrimary.withValues(alpha: 0.22),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
                const HakimiAvatarSlot(
                  variant: HakimiSpriteVariant.idle,
                  width: 92,
                  height: 146,
                  alignment: Alignment.bottomCenter,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: GestureDetector(
            onTap: _handleMascotTap,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
              decoration: BoxDecoration(
                color: theme.surfaceCard.withValues(alpha: 0.8),
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(8),
                  topRight: Radius.circular(18),
                  bottomLeft: Radius.circular(18),
                  bottomRight: Radius.circular(18),
                ),
                border: Border.all(
                  color: theme.borderSubtle,
                  width: 1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Text(
                        theme.companionName,
                        style: TextStyle(
                          color: theme.accentSoft.withValues(alpha: 0.95),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.6,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        width: 4,
                        height: 4,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: widget.isCheckedIn
                              ? theme.accentSecondary
                              : theme.accentPrimary.withValues(alpha: 0.7),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '轻触互动',
                        style: TextStyle(
                          color: theme.textMuted.withValues(alpha: 0.85),
                          fontSize: 10.5,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 240),
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: child,
                    ),
                    child: Text(
                      _activeQuote,
                      key: ValueKey<String>(_activeQuote),
                      style: TextStyle(
                        color: theme.textPrimary,
                        fontSize: 13.5,
                        height: 1.48,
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
  }
}
