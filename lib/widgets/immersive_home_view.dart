import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FontFeature, ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../theme/theme_four_modules.dart';
import '../theme/theme_image_loader.dart';

/// Decoupled four-zone full-bleed character artwork home view (`v0.7.0`).
///
/// Layout zones:
/// 1. Full-bleed hero artwork with normalized circular mascot hitbox & speech bubble.
/// 2. Top dual-corner scrim capsules: badge emblem (top-left) & streak/check-in (top-right).
/// 3. Left-middle collapsible frosted-glass `Plan` drawer tab/card.
/// 4. Bottom-middle side-by-side frosted-glass `Learn` & `Review` entry cards.
/// 5. Conditional bottom dark safety gradient scrim reserving navigation bar clearance.
class ImmersiveHomeView extends StatefulWidget {
  const ImmersiveHomeView({
    super.key,
    this.theme = const ThemeFourModules(),
    this.homeTheme,
    this.coreElements,
    this.fallbackHeroImagePath,
    this.todayCompleted = 0,
    this.dailyTarget = 20,
    this.streakDays = 0,
    this.isCheckedInToday = false,
    this.mascotBubbleText,
    this.learnTitle = '学习',
    this.learnSubtitle = '开始今日新词',
    this.reviewTitle = '复习',
    this.reviewSubtitle = '巩固记忆曲线',
    this.planTitle = '今日计划',
    this.planSubtitle,
    this.badgeLabel,
    this.accentColor,
    this.bottomNavClearance = 80.0,
    this.onTapLearn,
    this.onTapReview,
    this.onTapCheckin,
    this.onTapPlanDetail,
    this.onTapMascot,
    this.onTapBadge,
  });

  /// Modular theme container supplying `homeTheme` and `coreElements`.
  final ThemeFourModules theme;

  /// Optional override for [ThemeFourModules.homeTheme].
  final HomeThemeConfig? homeTheme;

  /// Optional override for [ThemeFourModules.coreElements].
  final CoreElementsConfig? coreElements;

  /// Optional fallback hero asset/file path when `homeTheme.heroImagePath` is unset.
  final String? fallbackHeroImagePath;

  /// Words completed today.
  final int todayCompleted;

  /// Target words scheduled for today.
  final int dailyTarget;

  /// Current consecutive check-in streak days.
  final int streakDays;

  /// Whether today's check-in has already been completed.
  final bool isCheckedInToday;

  /// Optional speech bubble line displayed near the character.
  final String? mascotBubbleText;

  /// Primary title for the `Learn` card.
  final String learnTitle;

  /// Subtitle/status text for the `Learn` card.
  final String learnSubtitle;

  /// Primary title for the `Review` card.
  final String reviewTitle;

  /// Subtitle/status text for the `Review` card.
  final String reviewSubtitle;

  /// Header title for the expandable `Plan` card.
  final String planTitle;

  /// Optional custom status line inside the expanded `Plan` card.
  final String? planSubtitle;

  /// Optional text label rendered beside the top-left badge icon.
  final String? badgeLabel;

  /// Optional primary accent color override.
  final Color? accentColor;

  /// Extra bottom height reserved for a floating/translucent navigation bar.
  final double bottomNavClearance;

  /// Triggered when tapping the `Learn` card.
  final VoidCallback? onTapLearn;

  /// Triggered when tapping the `Review` card.
  final VoidCallback? onTapReview;

  /// Triggered when tapping the top-right streak / check-in capsule.
  final VoidCallback? onTapCheckin;

  /// Triggered when tapping the detail action inside the expanded `Plan` card.
  final VoidCallback? onTapPlanDetail;

  /// Triggered when tapping within the normalized mascot hitbox.
  final VoidCallback? onTapMascot;

  /// Optional callback when tapping the top-left badge capsule.
  final VoidCallback? onTapBadge;

  @override
  State<ImmersiveHomeView> createState() => _ImmersiveHomeViewState();
}

class _ImmersiveHomeViewState extends State<ImmersiveHomeView> {
  bool _isPlanExpanded = false;
  String? _internalBubbleText;
  int _internalQuoteCursor = 0;
  Timer? _bubbleTimer;

  HomeThemeConfig get _homeConfig => widget.homeTheme ?? widget.theme.homeTheme;

  CoreElementsConfig get _coreConfig =>
      widget.coreElements ?? widget.theme.coreElements;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _precacheHero();
  }

  @override
  void didUpdateWidget(covariant ImmersiveHomeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldHome = oldWidget.homeTheme ?? oldWidget.theme.homeTheme;
    if (oldHome.heroImagePath != _homeConfig.heroImagePath ||
        oldWidget.fallbackHeroImagePath != widget.fallbackHeroImagePath) {
      _precacheHero();
    }
  }

  @override
  void dispose() {
    _bubbleTimer?.cancel();
    super.dispose();
  }

  void _precacheHero() {
    unawaited(
      ThemeImageLoader.safePrecache(
        _homeConfig.heroImagePath,
        context,
        fallbackAssetPath: widget.fallbackHeroImagePath,
      ),
    );
  }

  void _handleMascotTap() {
    widget.onTapMascot?.call();

    // When no external callback/text drives the bubble, cycle built-in tapQuotes.
    final externalText = widget.mascotBubbleText?.trim() ?? '';
    if (widget.onTapMascot == null && externalText.isEmpty) {
      final quotes = _homeConfig.tapQuotes;
      if (quotes != null && quotes.isNotEmpty) {
        final next = quotes[_internalQuoteCursor % quotes.length];
        _internalQuoteCursor = (_internalQuoteCursor + 1) % quotes.length;
        _bubbleTimer?.cancel();
        setState(() {
          _internalBubbleText = next;
        });
        _bubbleTimer = Timer(const Duration(milliseconds: 3200), () {
          if (!mounted) return;
          setState(() {
            _internalBubbleText = null;
          });
        });
      }
    }
  }

  void _collapsePlan() {
    if (!_isPlanExpanded) return;
    setState(() {
      _isPlanExpanded = false;
    });
  }

  void _togglePlan() {
    setState(() {
      _isPlanExpanded = !_isPlanExpanded;
    });
  }

  Color _resolveLearnAccent(BuildContext context) {
    return _coreConfig.colorForAny(const [
          'learn_accent',
          'learnAccent',
          'primary',
          'accent',
          'brand',
        ]) ??
        widget.accentColor ??
        const Color(0xFF7DD3FC);
  }

  Color _resolveReviewAccent() {
    return _coreConfig.colorForAny(const [
          'review_accent',
          'reviewAccent',
          'secondary',
          'tertiary',
          'review',
        ]) ??
        const Color(0xFFC4B5FD);
  }

  Color _resolveStreakAccent() {
    return _coreConfig.colorForAny(const [
          'checkin_accent',
          'checkinAccent',
          'streak',
          'gold',
          'warning',
        ]) ??
        const Color(0xFFFBBF24);
  }

  Color _resolveGlassBaseColor() {
    final override = _coreConfig.colorForAny(const [
      'glass_surface',
      'glassSurface',
      'card_scrim',
      'cardScrim',
      'scrim',
    ]);
    return override ?? const Color(0xFF101622);
  }

  String? get _effectiveBubbleText {
    final externalText = widget.mascotBubbleText?.trim();
    if (externalText != null && externalText.isNotEmpty) {
      return externalText;
    }
    final internalText = _internalBubbleText?.trim();
    if (internalText != null && internalText.isNotEmpty) {
      return internalText;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final mediaPadding = MediaQuery.paddingOf(context);
    final viewPadding = MediaQuery.viewPaddingOf(context);
    final topInset = mediaPadding.top;
    final bottomReserved = math.max(
      mediaPadding.bottom,
      viewPadding.bottom + math.max(0.0, widget.bottomNavClearance),
    );

    final home = _homeConfig;
    final core = _coreConfig;
    final glassOpacity = core.glassOpacity.clamp(0.0, 1.0);
    final glassBase = _resolveGlassBaseColor();
    final learnAccent = _resolveLearnAccent(context);
    final reviewAccent = _resolveReviewAccent();
    final streakAccent = _resolveStreakAccent();
    final bubbleText = _effectiveBubbleText;

    final heroAlignment = Alignment(
      home.bgAlignmentX.clamp(-1.0, 1.0),
      home.bgAlignmentY.clamp(-1.0, 1.0),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final screenSize = MediaQuery.sizeOf(context);
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : screenSize.width;
        final height = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : screenSize.height;
        final shortestSide = math.max(1.0, math.min(width, height));

        final normX = home.hitboxX.clamp(0.0, 1.0);
        final normY = home.hitboxY.clamp(0.0, 1.0);
        final cx = normX * width;
        final cy = normY * height;
        final hitRadius = (home.hitboxRadius.clamp(0.04, 0.8) * shortestSide)
            .clamp(32.0, math.max(32.0, shortestSide * 0.8));

        final topBarReserved = topInset + 64.0;
        final placeBubbleAbove = (cy - hitRadius * 0.72) >= (topBarReserved + 52.0);
        final bubbleAlignX = placeBubbleAbove
            ? ((normX * 2.0) - 1.0).clamp(-0.85, 0.85)
            : (normX <= 0.55 ? 0.78 : -0.78);
        final bubbleBottom = (height - (cy - hitRadius * 0.68))
            .clamp(
              bottomReserved + 118.0,
              math.max(bottomReserved + 118.0, height - topBarReserved - 44.0),
            )
            .toDouble();
        final bubbleSideTop = (cy - 22.0)
            .clamp(
              topBarReserved + 8.0,
              math.max(topBarReserved + 8.0, height - bottomReserved - 156.0),
            )
            .toDouble();

        final planBottomPadding = math.max(
          0.0,
          math.min(bottomReserved + 112.0, height * 0.44),
        );

        return Stack(
          fit: StackFit.expand,
          children: [
            // 1. Full-bleed hero artwork background.
            Positioned.fill(
              child: ThemeImageLoader.build(
                path: home.heroImagePath,
                fallbackAssetPath: widget.fallbackHeroImagePath,
                fit: BoxFit.cover,
                alignment: heroAlignment,
                width: double.infinity,
                height: double.infinity,
                fallbackBuilder: (ctx) => _DefaultHeroBackdrop(
                  accentColor: learnAccent,
                  secondaryColor: reviewAccent,
                ),
              ),
            ),

            // Subtle top ambient vignette to assist bright-sky legibility.
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: topInset + 84.0,
              child: const IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0x52070A10),
                        Color(0x00070A10),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // 5. Conditional bottom dark safety gradient scrim.
            if (home.showBottomScrim)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: bottomReserved + 184.0,
                child: const IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: [0.0, 0.46, 1.0],
                        colors: [
                          Color(0x00080B12),
                          Color(0x6B080B12),
                          Color(0xCF080B12),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

            // 1b. Normalized circular mascot tap hitbox.
            Positioned(
              left: cx - hitRadius,
              top: cy - hitRadius,
              width: hitRadius * 2.0,
              height: hitRadius * 2.0,
              child: ClipOval(
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Semantics(
                    button: true,
                    label: '角色互动',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _handleMascotTap,
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ),
            ),

            // 1c. Lightweight mascot speech bubble above or beside the character.
            Positioned(
              left: 16.0,
              right: 16.0,
              top: placeBubbleAbove ? null : bubbleSideTop,
              bottom: placeBubbleAbove ? bubbleBottom : null,
              child: IgnorePointer(
                child: Align(
                  alignment: Alignment(
                    bubbleAlignX,
                    placeBubbleAbove ? 1.0 : -1.0,
                  ),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    switchInCurve: Curves.easeOutBack,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, animation) {
                      return FadeTransition(
                        opacity: animation,
                        child: ScaleTransition(
                          scale: Tween<double>(begin: 0.92, end: 1.0)
                              .animate(animation),
                          child: child,
                        ),
                      );
                    },
                    child: bubbleText == null
                        ? const SizedBox.shrink()
                        : _MascotSpeechBubble(
                            key: ValueKey<String>(bubbleText),
                            text: bubbleText,
                            maxWidth: math.min(264.0, math.max(160.0, width - 32.0)),
                            accentColor: learnAccent,
                          ),
                  ),
                ),
              ),
            ),

            // Tap-outside barrier when the left `Plan` drawer card is expanded.
            if (_isPlanExpanded)
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: _collapsePlan,
                  child: const SizedBox.expand(),
                ),
              ),

            // 3. Left-middle collapsible `Plan` tab / frosted-glass card.
            Positioned.fill(
              child: Padding(
                padding: EdgeInsets.only(
                  top: topBarReserved,
                  bottom: planBottomPadding,
                ),
                child: Align(
                  alignment: const Alignment(-1.0, -0.08),
                  child: _ExpandablePlanPanel(
                    isExpanded: _isPlanExpanded,
                    todayCompleted: widget.todayCompleted,
                    dailyTarget: widget.dailyTarget,
                    planTitle: widget.planTitle,
                    planSubtitle: widget.planSubtitle,
                    accentColor: learnAccent,
                    glassBaseColor: glassBase,
                    glassOpacity: glassOpacity,
                    maxExpandedWidth: math.min(
                      284.0,
                      math.max(210.0, width - 32.0),
                    ),
                    onToggle: _togglePlan,
                    onTapDetail: widget.onTapPlanDetail == null
                        ? null
                        : () {
                            _collapsePlan();
                            widget.onTapPlanDetail?.call();
                          },
                  ),
                ),
              ),
            ),

            // 2. Top dual-corner scrim capsules (badge emblem & streak status).
            Positioned(
              top: topInset + 12.0,
              left: 16.0,
              right: 16.0,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Flexible(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _TopBadgeCapsule(
                        badgeIconPath: core.badgeIconPath,
                        badgeLabel: widget.badgeLabel,
                        accentColor: learnAccent,
                        onTap: widget.onTapBadge,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12.0),
                  _TopStreakCapsule(
                    streakDays: widget.streakDays,
                    isCheckedInToday: widget.isCheckedInToday,
                    checkinStampPath: core.checkinStampPath,
                    accentColor: streakAccent,
                    onTap: widget.onTapCheckin,
                  ),
                ],
              ),
            ),

            // 4. Bottom-middle horizontal `Learn` & `Review` glass cards.
            Positioned(
              left: 16.0,
              right: 16.0,
              bottom: bottomReserved + 12.0,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560.0),
                  child: Row(
                    children: [
                      Expanded(
                        child: _GlassPrimaryActionCard(
                          icon: Icons.menu_book_rounded,
                          title: widget.learnTitle,
                          subtitle: widget.learnSubtitle,
                          accentColor: learnAccent,
                          glassBaseColor: glassBase,
                          glassOpacity: glassOpacity,
                          onTap: widget.onTapLearn,
                        ),
                      ),
                      const SizedBox(width: 12.0),
                      Expanded(
                        child: _GlassPrimaryActionCard(
                          icon: Icons.autorenew_rounded,
                          title: widget.reviewTitle,
                          subtitle: widget.reviewSubtitle,
                          accentColor: reviewAccent,
                          glassBaseColor: glassBase,
                          glassOpacity: glassOpacity,
                          onTap: widget.onTapReview,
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
    );
  }
}

/// Top-left badge emblem wrapped in a dark translucent capsule scrim.
class _TopBadgeCapsule extends StatelessWidget {
  const _TopBadgeCapsule({
    required this.badgeIconPath,
    required this.badgeLabel,
    required this.accentColor,
    this.onTap,
  });

  final String? badgeIconPath;
  final String? badgeLabel;
  final Color accentColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final trimmedLabel = badgeLabel?.trim() ?? '';
    final hasLabel = trimmedLabel.isNotEmpty;

    return _DarkCapsuleScrim(
      onTap: onTap,
      padding: EdgeInsets.symmetric(
        horizontal: hasLabel ? 12.0 : 10.0,
        vertical: 8.0,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 24.0,
            height: 24.0,
            child: Center(
              child: ThemeImageLoader.build(
                path: badgeIconPath,
                width: 24.0,
                height: 24.0,
                fit: BoxFit.contain,
                fallbackBuilder: (ctx) => Icon(
                  Icons.auto_awesome_rounded,
                  size: 20.0,
                  color: accentColor,
                ),
              ),
            ),
          ),
          if (hasLabel) ...[
            const SizedBox(width: 8.0),
            Flexible(
              child: Text(
                trimmedLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.2,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Top-right streak & daily check-in status button inside a dark capsule scrim.
class _TopStreakCapsule extends StatelessWidget {
  const _TopStreakCapsule({
    required this.streakDays,
    required this.isCheckedInToday,
    required this.checkinStampPath,
    required this.accentColor,
    this.onTap,
  });

  final int streakDays;
  final bool isCheckedInToday;
  final String? checkinStampPath;
  final Color accentColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final safeStreak = math.max(0, streakDays);
    final statusColor =
        isCheckedInToday ? const Color(0xFF6EE7B7) : accentColor;
    final label = isCheckedInToday
        ? (safeStreak > 0 ? '已签 · $safeStreak 天' : '今日已签')
        : (safeStreak > 0 ? '$safeStreak 天 · 打卡' : '每日打卡');

    return _DarkCapsuleScrim(
      onTap: onTap,
      borderColor: isCheckedInToday
          ? Colors.white.withValues(alpha: 0.22)
          : accentColor.withValues(alpha: 0.45),
      padding: const EdgeInsets.symmetric(horizontal: 13.0, vertical: 8.0),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 20.0,
            height: 20.0,
            child: Center(
              child: isCheckedInToday &&
                      (checkinStampPath?.trim().isNotEmpty ?? false)
                  ? ThemeImageLoader.build(
                      path: checkinStampPath,
                      width: 20.0,
                      height: 20.0,
                      fit: BoxFit.contain,
                      fallbackBuilder: (ctx) => Icon(
                        Icons.check_circle_rounded,
                        size: 18.0,
                        color: statusColor,
                      ),
                    )
                  : Icon(
                      isCheckedInToday
                          ? Icons.check_circle_rounded
                          : Icons.local_fire_department_rounded,
                      size: 18.0,
                      color: statusColor,
                    ),
            ),
          ),
          const SizedBox(width: 6.0),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13.0,
              fontWeight: FontWeight.w600,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// Reusable dark translucent capsule container ensuring readability on bright backgrounds.
class _DarkCapsuleScrim extends StatelessWidget {
  const _DarkCapsuleScrim({
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 12.0, vertical: 8.0),
    this.borderColor,
    this.onTap,
  });

  final Widget child;
  final EdgeInsets padding;
  final Color? borderColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(999.0);
    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10.0, sigmaY: 10.0),
        child: Material(
          color: const Color(0xFF0C1018).withValues(alpha: 0.50),
          shape: StadiumBorder(
            side: BorderSide(
              color: borderColor ?? Colors.white.withValues(alpha: 0.20),
              width: 1.0,
            ),
          ),
          child: InkWell(
            onTap: onTap,
            borderRadius: radius,
            child: Padding(
              padding: padding,
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Lightweight floating speech bubble rendered near the character hitbox.
class _MascotSpeechBubble extends StatelessWidget {
  const _MascotSpeechBubble({
    super.key,
    required this.text,
    required this.maxWidth,
    required this.accentColor,
  });

  final String text;
  final double maxWidth;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(18.0);
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.24),
              blurRadius: 16.0,
              offset: const Offset(0.0, 6.0),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 12.0, sigmaY: 12.0),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xFF0E131D).withValues(alpha: 0.62),
                borderRadius: radius,
                border: Border.all(
                  color: accentColor.withValues(alpha: 0.36),
                  width: 1.0,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14.0,
                  vertical: 9.0,
                ),
                child: Text(
                  text,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13.0,
                    height: 1.35,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Left-edge docked collapsible `Plan` pill that smoothly expands rightward
/// into a frosted-glass daily study plan card.
class _ExpandablePlanPanel extends StatelessWidget {
  const _ExpandablePlanPanel({
    required this.isExpanded,
    required this.todayCompleted,
    required this.dailyTarget,
    required this.planTitle,
    required this.planSubtitle,
    required this.accentColor,
    required this.glassBaseColor,
    required this.glassOpacity,
    required this.maxExpandedWidth,
    required this.onToggle,
    this.onTapDetail,
  });

  final bool isExpanded;
  final int todayCompleted;
  final int dailyTarget;
  final String planTitle;
  final String? planSubtitle;
  final Color accentColor;
  final Color glassBaseColor;
  final double glassOpacity;
  final double maxExpandedWidth;
  final VoidCallback onToggle;
  final VoidCallback? onTapDetail;

  @override
  Widget build(BuildContext context) {
    final safeCompleted = math.max(0, todayCompleted);
    final safeTarget = math.max(0, dailyTarget);
    final progress = safeTarget > 0
        ? (safeCompleted / safeTarget).clamp(0.0, 1.0)
        : (safeCompleted > 0 ? 1.0 : 0.0);
    final isGoalReached = safeTarget > 0 && safeCompleted >= safeTarget;
    final remaining = math.max(0, safeTarget - safeCompleted);
    final resolvedSubtitle = (planSubtitle?.trim().isNotEmpty ?? false)
        ? planSubtitle!.trim()
        : (isGoalReached
            ? '今日学习目标已达成'
            : (safeTarget > 0 ? '还差 $remaining 词完成今日计划' : '点击设置每日学习目标'));

    final borderRadius = isExpanded
        ? const BorderRadius.only(
            topLeft: Radius.circular(18.0),
            bottomLeft: Radius.circular(18.0),
            topRight: Radius.circular(22.0),
            bottomRight: Radius.circular(22.0),
          )
        : const BorderRadius.horizontal(
            right: Radius.circular(24.0),
          );

    final collapsedAlpha = (glassOpacity * 0.85).clamp(0.42, 0.78);
    final surfaceAlpha = isExpanded ? glassOpacity : collapsedAlpha;

    return AnimatedPadding(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutCubic,
      padding: EdgeInsets.only(left: isExpanded ? 12.0 : 0.0),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: borderRadius,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isExpanded ? 0.28 : 0.20),
              blurRadius: isExpanded ? 20.0 : 12.0,
              offset: const Offset(0.0, 6.0),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: borderRadius,
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 14.0, sigmaY: 14.0),
            child: AnimatedSize(
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              alignment: Alignment.centerLeft,
              child: Material(
                color: glassBaseColor.withValues(alpha: surfaceAlpha),
                child: InkWell(
                  onTap: onToggle,
                  borderRadius: borderRadius,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: borderRadius,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.20),
                        width: 1.0,
                      ),
                    ),
                    child: isExpanded
                        ? _buildExpandedContent(
                            safeCompleted: safeCompleted,
                            safeTarget: safeTarget,
                            progress: progress,
                            isGoalReached: isGoalReached,
                            subtitle: resolvedSubtitle,
                          )
                        : _buildCollapsedTab(
                            safeCompleted: safeCompleted,
                            safeTarget: safeTarget,
                            isGoalReached: isGoalReached,
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCollapsedTab({
    required int safeCompleted,
    required int safeTarget,
    required bool isGoalReached,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(11.0, 9.0, 12.0, 9.0),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isGoalReached
                ? Icons.check_circle_rounded
                : Icons.event_note_rounded,
            size: 17.0,
            color: isGoalReached ? const Color(0xFF6EE7B7) : accentColor,
          ),
          const SizedBox(width: 7.0),
          Text(
            '$safeCompleted/$safeTarget',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13.0,
              fontWeight: FontWeight.w700,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 2.0),
          Icon(
            Icons.chevron_right_rounded,
            size: 16.0,
            color: Colors.white.withValues(alpha: 0.72),
          ),
        ],
      ),
    );
  }

  Widget _buildExpandedContent({
    required int safeCompleted,
    required int safeTarget,
    required double progress,
    required bool isGoalReached,
    required String subtitle,
  }) {
    final percentText = '${(progress * 100).round()}%';
    return SizedBox(
      width: maxExpandedWidth,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(15.0, 13.0, 14.0, 13.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.event_note_rounded,
                  size: 18.0,
                  color: accentColor,
                ),
                const SizedBox(width: 7.0),
                Expanded(
                  child: Text(
                    planTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14.0,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7.0,
                    vertical: 2.0,
                  ),
                  decoration: BoxDecoration(
                    color: (isGoalReached
                            ? const Color(0xFF6EE7B7)
                            : accentColor)
                        .withValues(alpha: 0.20),
                    borderRadius: BorderRadius.circular(999.0),
                  ),
                  child: Text(
                    isGoalReached ? '已达标' : percentText,
                    style: TextStyle(
                      color: isGoalReached
                          ? const Color(0xFF6EE7B7)
                          : Colors.white,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(width: 4.0),
                Icon(
                  Icons.chevron_left_rounded,
                  size: 18.0,
                  color: Colors.white.withValues(alpha: 0.72),
                ),
              ],
            ),
            const SizedBox(height: 10.0),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  '$safeCompleted',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22.0,
                    fontWeight: FontWeight.w800,
                    height: 1.05,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  ' / $safeTarget 词',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.74),
                    fontSize: 13.0,
                    fontWeight: FontWeight.w500,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8.0),
            ClipRRect(
              borderRadius: BorderRadius.circular(999.0),
              child: Container(
                height: 6.0,
                width: double.infinity,
                color: Colors.white.withValues(alpha: 0.16),
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: progress,
                  child: Container(
                    decoration: BoxDecoration(
                      color: isGoalReached
                          ? const Color(0xFF6EE7B7)
                          : accentColor,
                      borderRadius: BorderRadius.circular(999.0),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8.0),
            Row(
              children: [
                Expanded(
                  child: Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.76),
                      fontSize: 12.0,
                    ),
                  ),
                ),
                if (onTapDetail != null) ...[
                  const SizedBox(width: 8.0),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onTapDetail,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9.0,
                        vertical: 4.0,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999.0),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.22),
                          width: 0.8,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                            '计划详情',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 2.0),
                          Icon(
                            Icons.arrow_forward_ios_rounded,
                            size: 10.0,
                            color: Colors.white.withValues(alpha: 0.85),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Primary frosted-glass entry card (`Learn` / `Review`) honoring `coreElements.glassOpacity`.
class _GlassPrimaryActionCard extends StatelessWidget {
  const _GlassPrimaryActionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accentColor,
    required this.glassBaseColor,
    required this.glassOpacity,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color accentColor;
  final Color glassBaseColor;
  final double glassOpacity;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(22.0);
    final clampedOpacity = glassOpacity.clamp(0.0, 1.0);
    final needsTextShadow = clampedOpacity < 0.38;
    final textShadows = needsTextShadow
        ? [
            Shadow(
              color: Colors.black.withValues(alpha: 0.65),
              blurRadius: 6.0,
              offset: const Offset(0.0, 1.0),
            ),
          ]
        : null;

    return Container(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.24),
            blurRadius: 18.0,
            offset: const Offset(0.0, 8.0),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16.0, sigmaY: 16.0),
          child: Material(
            color: glassBaseColor.withValues(alpha: clampedOpacity),
            child: InkWell(
              onTap: onTap,
              borderRadius: radius,
              splashColor: accentColor.withValues(alpha: 0.18),
              highlightColor: accentColor.withValues(alpha: 0.08),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.20),
                    width: 1.0,
                  ),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Colors.white.withValues(alpha: 0.08),
                      Colors.white.withValues(alpha: 0.0),
                    ],
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14.0,
                    vertical: 14.0,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 40.0,
                        height: 40.0,
                        decoration: BoxDecoration(
                          color: accentColor.withValues(alpha: 0.20),
                          borderRadius: BorderRadius.circular(13.0),
                          border: Border.all(
                            color: accentColor.withValues(alpha: 0.36),
                            width: 1.0,
                          ),
                        ),
                        child: Icon(
                          icon,
                          size: 21.0,
                          color: accentColor,
                        ),
                      ),
                      const SizedBox(width: 11.0),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 16.0,
                                fontWeight: FontWeight.w700,
                                height: 1.15,
                                shadows: textShadows,
                              ),
                            ),
                            const SizedBox(height: 3.0),
                            Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.78),
                                fontSize: 12.0,
                                fontWeight: FontWeight.w500,
                                height: 1.2,
                                shadows: textShadows,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 4.0),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18.0,
                        color: Colors.white.withValues(alpha: 0.65),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Graceful atmospheric fallback backdrop when no hero artwork file/asset is available.
class _DefaultHeroBackdrop extends StatelessWidget {
  const _DefaultHeroBackdrop({
    required this.accentColor,
    required this.secondaryColor,
  });

  final Color accentColor;
  final Color secondaryColor;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            const Color(0xFF131B2E),
            Color.lerp(const Color(0xFF182238), accentColor, 0.18) ??
                const Color(0xFF182238),
            Color.lerp(const Color(0xFF101522), secondaryColor, 0.14) ??
                const Color(0xFF101522),
          ],
        ),
      ),
    );
  }
}
