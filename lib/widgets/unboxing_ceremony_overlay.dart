import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'intro_video_layer.dart';

/// Fullscreen 4-stage parcel unboxing check-in ceremony overlay:
/// 1. Idle dark curtain: dim charcoal backdrop, sparse floating prismatic
///    4-point Gemini sparklets, unlit grey top-left Gemini icon, breathing and
///    intermittently charging closed parcel (`assets/images/box_closed.png`).
/// 2. Box burst & glow: tapping the parcel ignites its front Gemini mark,
///    launches `assets/images/hakimi_box_star.png` elastically out of the box
///    holding the Gemini star, and expands a soft starlight-lavender veil
///    (`#F5F2FF`) across the full screen, leaving only the luminous main star
///    and the unlit grey top-left Gemini icon.
/// 3. Rainbow comet ignition & brand hold: the main star transforms into a
///    7-color trailing comet flying along a quadratic Bezier arc to strike and
///    illuminate the top-left Gemini icon while `GeminiEL` (`GeminiMagic` font,
///    purple-black tech-magic metallic glow) and `@1Kyr0.` fade in at center.
/// 4. Silky exit: persists today's check-in (when not replaying) and smoothly
///    fades away to reveal the minimalist home screen underneath.
class UnboxingCeremonyOverlay extends StatefulWidget {
  const UnboxingCeremonyOverlay({
    super.key,
    required this.isReplay,
    required this.onCommitCheckIn,
    required this.onCompleted,
    this.enableVideo = true,
  });

  static const String closedBoxAsset = 'assets/images/box_closed.png';
  static const String boxStarAsset = 'assets/images/hakimi_box_star.png';
  static const Color softVeilColor = Color(0xFFF5F2FF);

  /// When `true`, replays the full 4-stage animation without writing a
  /// duplicate check-in entry into `user_data.db`.
  final bool isReplay;

  /// Invoked once right before the exit fade when [isReplay] is `false`.
  final Future<void> Function() onCommitCheckIn;

  /// Invoked when the entire ceremony completes and the overlay can unmount.
  final VoidCallback onCompleted;

  /// When `true` (default), cuts into fullscreen [IntroVideoLayer] playback
  /// after the tap burst; falls back to the pure-code starlight ceremony when
  /// `false` or if video initialization/playback fails.
  final bool enableVideo;

  @override
  State<UnboxingCeremonyOverlay> createState() =>
      _UnboxingCeremonyOverlayState();
}

class _UnboxingCeremonyOverlayState extends State<UnboxingCeremonyOverlay>
    with TickerProviderStateMixin {
  late final AnimationController _idleController;
  late final AnimationController _ceremonyController;
  late final AnimationController _videoBurstController;
  late final AnimationController _videoFinaleController;
  late final AnimationController _videoExitController;

  bool _started = false;
  bool _ignitionHapticFired = false;
  bool _checkInTriggered = false;
  bool _completionDispatched = false;
  bool _assetsPrecached = false;
  bool _videoFallback = false;
  bool _videoPlaying = false;
  bool _videoFinaleStarted = false;
  bool _videoExiting = false;
  Future<void>? _commitFuture;

  bool get _useVideo => widget.enableVideo && !_videoFallback;

  @override
  void initState() {
    super.initState();
    _idleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3600),
    )..repeat();

    _ceremonyController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3600),
    )
      ..addListener(_handleCeremonyTick)
      ..addStatusListener(_handleCeremonyStatus);

    _videoBurstController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
    )..addListener(_handleVideoBurstTick);

    _videoFinaleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1550),
    )..addListener(_handleVideoFinaleTick);

    _videoExitController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    )..addStatusListener(_handleVideoExitStatus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_assetsPrecached) {
      _assetsPrecached = true;
      precacheImage(
        const AssetImage(UnboxingCeremonyOverlay.closedBoxAsset),
        context,
      );
      precacheImage(
        const AssetImage(UnboxingCeremonyOverlay.boxStarAsset),
        context,
      );
    }
  }

  @override
  void dispose() {
    _idleController.dispose();
    _ceremonyController
      ..removeListener(_handleCeremonyTick)
      ..removeStatusListener(_handleCeremonyStatus)
      ..dispose();
    _videoBurstController
      ..removeListener(_handleVideoBurstTick)
      ..dispose();
    _videoFinaleController
      ..removeListener(_handleVideoFinaleTick)
      ..dispose();
    _videoExitController
      ..removeStatusListener(_handleVideoExitStatus)
      ..dispose();
    super.dispose();
  }

  void _triggerCheckInOnce() {
    if (_checkInTriggered) return;
    _checkInTriggered = true;
    if (!widget.isReplay) {
      _commitFuture = widget.onCommitCheckIn();
    }
  }

  Future<void> _finishAndNotifyCompleted() async {
    if (_completionDispatched) return;
    _completionDispatched = true;
    _triggerCheckInOnce();

    try {
      await _commitFuture;
    } catch (_) {
      // Allow UI to continue cleanly even if storage throws unexpectedly.
    }

    if (mounted) {
      widget.onCompleted();
    }
  }

  void _startCeremony() {
    if (_started) return;
    HapticFeedback.mediumImpact();
    setState(() {
      _started = true;
    });
    if (_useVideo) {
      _videoBurstController.forward(from: 0.0);
    } else {
      _ceremonyController.forward(from: 0.0);
    }
  }

  void _handleCeremonyTick() {
    final t = _ceremonyController.value;

    // Stop idle particle loop once fully hidden behind the soft whiteout veil.
    if (t >= 0.40 && _idleController.isAnimating) {
      _idleController.stop();
    }

    if (!_ignitionHapticFired && t >= 0.63) {
      _ignitionHapticFired = true;
      HapticFeedback.lightImpact();
    }

    if (!_checkInTriggered && t >= 0.80) {
      _triggerCheckInOnce();
    }
  }

  Future<void> _handleCeremonyStatus(AnimationStatus status) async {
    if (status != AnimationStatus.completed) return;
    await _finishAndNotifyCompleted();
  }

  void _handleVideoBurstTick() {
    if (!_useVideo) return;
    final p = _videoBurstController.value;
    if (!_videoPlaying && p >= 0.30 && mounted) {
      setState(() {
        _videoPlaying = true;
      });
    }
    if (p >= 0.85 && _idleController.isAnimating) {
      _idleController.stop();
    }
  }

  void _handleVideoNearEnd() {
    if (!_useVideo || _videoFinaleStarted || _videoExiting || !mounted) return;
    setState(() {
      _videoFinaleStarted = true;
    });
    _videoFinaleController.forward(from: 0.0);
  }

  void _handleVideoFinaleTick() {
    if (!_useVideo || _ignitionHapticFired) return;
    final finaleT = 0.40 + _videoFinaleController.value * 0.43;
    if (finaleT >= 0.63) {
      _ignitionHapticFired = true;
      HapticFeedback.lightImpact();
    }
  }

  void _handleVideoCompleted() {
    if (!_useVideo || _videoExiting || _completionDispatched || !mounted) {
      return;
    }
    _videoExiting = true;
    _triggerCheckInOnce();
    _videoExitController.forward(from: 0.0);
  }

  Future<void> _handleVideoExitStatus(AnimationStatus status) async {
    if (status != AnimationStatus.completed) return;
    await _finishAndNotifyCompleted();
  }

  void _handleVideoFallback() {
    if (_videoFallback || _videoExiting || _completionDispatched || !mounted) {
      return;
    }
    _videoBurstController.stop();
    _videoFinaleController.stop();
    setState(() {
      _videoFallback = true;
      _videoPlaying = false;
      _videoFinaleStarted = false;
    });
    if (_started &&
        !_ceremonyController.isAnimating &&
        _ceremonyController.status != AnimationStatus.completed) {
      if (!_idleController.isAnimating) {
        _idleController.repeat();
      }
      _ceremonyController.forward(from: 0.0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;

    return Material(
      key: const Key('unboxing_ceremony_overlay'),
      color: Colors.transparent,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = Size(constraints.maxWidth, constraints.maxHeight);
          final screenCenter = Offset(size.width * 0.5, size.height * 0.5);
          final boxCanvasSize = math.min(size.width * 0.78, 320.0);
          // In `box_closed.png` (2048x2048), the opaque parcel spans y=[40%, 90.5%]
          // (center ~65.2%) and its front Gemini star sits at ~77.5%.
          final boxVerticalShift = -0.152 * boxCanvasSize;
          final emblemCenter = Offset(
            screenCenter.dx,
            screenCenter.dy + 0.123 * boxCanvasSize,
          );

          final hakimiWidth = math.min(size.width * 0.72, 290.0);
          final hakimiHeight = hakimiWidth * (768.0 / 576.0);
          // Hero Gemini star lifted above center where Hakimi holds the star.
          final heroStarOrigin = Offset(
            screenCenter.dx - hakimiWidth * 0.05,
            screenCenter.dy - hakimiHeight * 0.13,
          );
          final badgeCenter = GeminiBadgeAnchor.center(topInset);

          return AnimatedBuilder(
            animation: Listenable.merge([
              _idleController,
              _ceremonyController,
              _videoBurstController,
              _videoFinaleController,
              _videoExitController,
            ]),
            builder: (context, _) {
              final idle = _idleController.value;
              final useVideo = _useVideo;
              final t = !useVideo && _started ? _ceremonyController.value : 0.0;
              final burst =
                  useVideo && _started ? _videoBurstController.value : 0.0;
              final finaleT = useVideo && _videoFinaleStarted
                  ? 0.40 + _videoFinaleController.value * 0.43
                  : 0.0;
              final activeFinaleT = useVideo ? finaleT : t;

              // Stage 4 exit fade (pure-code: t 0.82 -> 1.00; video: 400ms).
              final exitProgress = useVideo
                  ? Curves.easeInOutCubic.transform(_videoExitController.value)
                  : (t <= 0.82
                      ? 0.0
                      : Curves.easeInOutCubic.transform(
                          ((t - 0.82) / 0.18).clamp(0.0, 1.0),
                        ));
              final overlayOpacity = (1.0 - exitProgress).clamp(0.0, 1.0);

              // Fullscreen video reveal after initial purple-white burst.
              final videoOpacity = !useVideo || !_videoPlaying
                  ? 0.0
                  : Curves.easeOutCubic.transform(
                      ((burst - 0.30) / 0.55).clamp(0.0, 1.0),
                    );

              // Stage 2 whiteout veil opacity (pure-code mode only).
              final veilOpacity = useVideo || t <= 0.23
                  ? 0.0
                  : Curves.easeInOutCubic.transform(
                      ((t - 0.23) / 0.15).clamp(0.0, 1.0),
                    );

              // Stage 1 dark stage fades cleanly once covered by veil or video.
              final darkStageVisible =
                  useVideo ? videoOpacity < 0.995 : veilOpacity < 0.995;

              final boxT = useVideo
                  ? (burst / 0.65).clamp(0.0, 1.0) * 0.16
                  : t;

              final painterT = !useVideo
                  ? t
                  : (!_started
                      ? 0.0
                      : (_videoFinaleStarted
                          ? finaleT
                          : (burst < 1.0 ? burst * 0.25 : 0.30)));

              // Top-left Gemini badge ignition at activeFinaleT >= 0.63.
              final badgeLit = activeFinaleT >= 0.63;
              double badgeScale = 1.0;
              double badgeGlow = badgeLit ? 1.25 : 0.0;
              if (activeFinaleT >= 0.63 && activeFinaleT <= 0.78) {
                final p = ((activeFinaleT - 0.63) / 0.15).clamp(0.0, 1.0);
                badgeScale = 1.0 + math.sin(p * math.pi) * 0.38;
                badgeGlow = 1.25 + math.sin(p * math.pi) * 0.95;
              }

              // Brand title `GeminiEL` + `@1Kyr0.` reveal (0.48 -> 0.64) and hold.
              final brandReveal = activeFinaleT <= 0.48
                  ? 0.0
                  : Curves.easeOutCubic.transform(
                      ((activeFinaleT - 0.48) / 0.16).clamp(0.0, 1.0),
                    );
              final brandSheen = activeFinaleT <= 0.56
                  ? 0.0
                  : ((activeFinaleT - 0.56) / 0.24).clamp(0.0, 1.0);
              final brandOpacity = (brandReveal * overlayOpacity).clamp(0.0, 1.0);

              return Opacity(
                opacity: overlayOpacity,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // Fullscreen hit shield preventing stray taps/swipes from
                    // leaking through to HomeScreen or the bottom nav bar.
                    const Positioned.fill(
                      child: Listener(
                        behavior: HitTestBehavior.opaque,
                      ),
                    ),
                    // Layer 1: Stage 1 & 2 dim charcoal curtain + ambient Gemini sparklets.
                    if (darkStageVisible) ...[
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: RadialGradient(
                            center: Alignment(0.0, 0.05),
                            radius: 1.05,
                            colors: [
                              Color(0xFF1C1C24),
                              Color(0xFF121218),
                              Color(0xFF0A0A0E),
                            ],
                            stops: [0.0, 0.55, 1.0],
                          ),
                        ),
                      ),
                      RepaintBoundary(
                        child: IgnorePointer(
                          child: CustomPaint(
                            size: size,
                            painter: _AmbientGeminiSparkletsPainter(
                              phase: idle,
                              boxCenter: screenCenter,
                              boxRadius: boxCanvasSize * 0.34,
                              fadeMultiplier: (1.0 -
                                      (useVideo ? videoOpacity : veilOpacity))
                                  .clamp(0.0, 1.0),
                            ),
                          ),
                        ),
                      ),
                      // Closed parcel box (Stage 1 idle + Stage 2a initial squash/fade).
                      _buildClosedBoxLayer(
                        idle: idle,
                        t: boxT,
                        boxCanvasSize: boxCanvasSize,
                        boxVerticalShift: boxVerticalShift,
                      ),
                      // Hakimi leaping out holding Gemini Star (pure-code Stage 2b).
                      if (!useVideo && t >= 0.08 && t <= 0.40)
                        _buildHakimiLeapLayer(
                          t: t,
                          width: hakimiWidth,
                          height: hakimiHeight,
                        ),
                    ],

                    // Layer 1.5: Silent pre-initialized fullscreen intro video.
                    if (useVideo)
                      Positioned.fill(
                        child: IgnorePointer(
                          ignoring: !_videoPlaying,
                          child: Opacity(
                            opacity: videoOpacity,
                            child: IntroVideoLayer(
                              playing: _videoPlaying,
                              onNearEnd: _handleVideoNearEnd,
                              onCompleted: _handleVideoCompleted,
                              onFallback: _handleVideoFallback,
                            ),
                          ),
                        ),
                      ),

                    // Layer 2: Soft starlight-lavender full-screen veil (`#F5F2FF`).
                    if (veilOpacity > 0)
                      IgnorePointer(
                        child: Opacity(
                          opacity: veilOpacity,
                          child: const ColoredBox(
                            color: UnboxingCeremonyOverlay.softVeilColor,
                          ),
                        ),
                      ),

                    // Layer 3: Brand title `GeminiEL` + `@1Kyr0.` (Stage 3 & 4).
                    if (brandOpacity > 0.001)
                      IgnorePointer(
                        child: Center(
                          child: Transform.translate(
                            offset: Offset(
                              0,
                              (1.0 - brandReveal) * 12.0 - exitProgress * 10.0,
                            ),
                            child: Transform.scale(
                              scale: 0.94 + 0.06 * brandReveal,
                              child: Opacity(
                                opacity: brandReveal,
                                child: _GeminiBrandFreezeFrame(
                                  sheenProgress: brandSheen,
                                  overVideo: useVideo,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),

                    // Layer 4: Dynamic light burst, expanding starlight, Bezier rainbow
                    // comet trail, and top-left badge ignition burst (RepaintBoundary).
                    RepaintBoundary(
                      child: IgnorePointer(
                        child: CustomPaint(
                          size: size,
                          painter: _CeremonyLightPainter(
                            t: painterT,
                            idlePhase: idle,
                            started: _started,
                            videoMode: useVideo,
                            emblemCenter: emblemCenter,
                            heroStarOrigin: heroStarOrigin,
                            badgeCenter: badgeCenter,
                          ),
                        ),
                      ),
                    ),

                    // Layer 5: Top-left Gemini badge anchored identically to HomeScreen.
                    Positioned(
                      left: GeminiBadgeAnchor.left,
                      top: topInset + GeminiBadgeAnchor.topOffset,
                      width: GeminiBadgeAnchor.hitSize,
                      height: GeminiBadgeAnchor.hitSize,
                      child: IgnorePointer(
                        child: Center(
                          child: Transform.scale(
                            scale: badgeScale,
                            child: GeminiStarEmblem(
                              key: const Key('unboxing_top_gemini_badge'),
                              size: GeminiBadgeAnchor.iconSize,
                              active: badgeLit,
                              glowIntensity: badgeGlow,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildClosedBoxLayer({
    required double idle,
    required double t,
    required double boxCanvasSize,
    required double boxVerticalShift,
  }) {
    if (t >= 0.16) return const SizedBox.shrink();

    // Gentle continuous breathing float.
    final breathWave = math.sin(idle * math.pi * 2);
    double translateY = breathWave * 5.0;
    double scaleX = 1.0 + breathWave * 0.014;
    double scaleY = 1.0 + breathWave * 0.014;
    double angle = 0.0;
    double opacity = 1.0;

    if (!_started) {
      // Intermittent anticipation charge wobble ("呼之欲出").
      if (idle >= 0.62 && idle <= 0.86) {
        final p = (idle - 0.62) / 0.24;
        final damper = math.sin(p * math.pi);
        final osc = math.sin(p * math.pi * 6);
        angle = osc * damper * 0.062;
        final pulse = osc.abs() * damper;
        scaleX += pulse * 0.036;
        scaleY -= pulse * 0.034;
        translateY -= damper * 4.5;
      }
    } else {
      // Stage 2a: crisp anticipation squash then pop-out dissolve.
      if (t < 0.06) {
        final p = Curves.easeOut.transform(t / 0.06);
        scaleX = 1.0 + 0.09 * p;
        scaleY = 1.0 - 0.09 * p;
        translateY = 6.0 * p;
      } else {
        final p = ((t - 0.06) / 0.10).clamp(0.0, 1.0);
        scaleX = 1.09 + 0.16 * p;
        scaleY = 0.91 + 0.22 * p;
        translateY = 6.0 - 16.0 * p;
        opacity = (1.0 - Curves.easeIn.transform(p)).clamp(0.0, 1.0);
      }
    }

    return Center(
      child: Transform.translate(
        offset: Offset(0, boxVerticalShift + translateY),
        child: Transform.rotate(
          angle: angle,
          alignment: const Alignment(0, 0.35),
          child: Transform(
            alignment: const Alignment(0, 0.35),
            transform: Matrix4.diagonal3Values(scaleX, scaleY, 1.0),
            child: Opacity(
              opacity: opacity,
              child: GestureDetector(
                key: const Key('unboxing_box_tap_target'),
                onTap: _startCeremony,
                behavior: HitTestBehavior.opaque,
                child: SizedBox(
                  width: boxCanvasSize,
                  height: boxCanvasSize,
                  child: Image.asset(
                    UnboxingCeremonyOverlay.closedBoxAsset,
                    fit: BoxFit.contain,
                    gaplessPlayback: true,
                    filterQuality: FilterQuality.medium,
                    errorBuilder: (context, error, stackTrace) {
                      return Center(
                        child: Container(
                          width: boxCanvasSize * 0.52,
                          height: boxCanvasSize * 0.44,
                          decoration: BoxDecoration(
                            color: const Color(0xFF9C7A5B),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: const Color(0xFFD6B490),
                              width: 1.5,
                            ),
                          ),
                          child: const Center(
                            child: GeminiStarEmblem(size: 36, active: false),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHakimiLeapLayer({
    required double t,
    required double width,
    required double height,
  }) {
    final enterP = ((t - 0.08) / 0.14).clamp(0.0, 1.0);
    final spring = Curves.easeOutBack.transform(enterP);
    final fadeIn = ((t - 0.08) / 0.05).clamp(0.0, 1.0);
    final fadeOut = t <= 0.28
        ? 1.0
        : (1.0 - ((t - 0.28) / 0.10).clamp(0.0, 1.0));
    final opacity = (fadeIn * fadeOut).clamp(0.0, 1.0);

    final scale = 0.44 + 0.56 * spring;
    final offsetY = (1.0 - spring) * 76.0;

    return IgnorePointer(
      child: Center(
        child: Opacity(
          opacity: opacity,
          child: Transform.translate(
            offset: Offset(0, offsetY),
            child: Transform.scale(
              scale: scale,
              alignment: Alignment.bottomCenter,
              child: SizedBox(
                key: const Key('unboxing_hakimi_star_sprite'),
                width: width,
                height: height,
                child: Image.asset(
                  UnboxingCeremonyOverlay.boxStarAsset,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                  filterQuality: FilterQuality.medium,
                  errorBuilder: (context, error, stackTrace) {
                    return const Center(
                      child: GeminiStarEmblem(size: 72, glowIntensity: 1.8),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Tech-magic brand typography rendered in Stage 3 (`GeminiEL` + `@1Kyr0.`).
class _GeminiBrandFreezeFrame extends StatelessWidget {
  const _GeminiBrandFreezeFrame({
    required this.sheenProgress,
    this.overVideo = false,
  });

  final double sheenProgress;
  final bool overVideo;

  @override
  Widget build(BuildContext context) {
    final sheenCenter = -0.4 + sheenProgress * 1.8;

    const titleBaseStyle = TextStyle(
      fontFamily: 'GeminiMagic',
      fontFamilyFallback: ['serif'],
      fontSize: 44,
      fontWeight: FontWeight.w700,
      letterSpacing: 3.2,
      height: 1.15,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        key: const Key('unboxing_brand_title'),
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // Subtle violet tech-magic outline & soft outer aura.
                Text(
                  'GeminiEL',
                  style: titleBaseStyle.copyWith(
                    foreground: Paint()
                      ..style = PaintingStyle.stroke
                      ..strokeWidth = overVideo ? 2.4 : 2.0
                      ..color = overVideo
                          ? const Color(0xFF1A0B3B).withValues(alpha: 0.65)
                          : const Color(0xFF7C3AED).withValues(alpha: 0.34),
                    shadows: [
                      if (overVideo)
                        Shadow(
                          color: Colors.black.withValues(alpha: 0.55),
                          blurRadius: 18,
                          offset: const Offset(0, 3),
                        ),
                      Shadow(
                        color: const Color(0xFF7C3AED)
                            .withValues(alpha: overVideo ? 0.55 : 0.28),
                        blurRadius: overVideo ? 24 : 20,
                      ),
                      Shadow(
                        color: const Color(0xFF38BDF8)
                            .withValues(alpha: overVideo ? 0.34 : 0.16),
                        blurRadius: 10,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                ),
                // Primary metallic gradient fill with specular sheen.
                ShaderMask(
                  blendMode: BlendMode.srcIn,
                  shaderCallback: (bounds) {
                    final mid = sheenCenter.clamp(0.18, 0.82);
                    final leftStop = (mid - 0.16).clamp(0.02, mid);
                    final rightStop = (mid + 0.16).clamp(mid, 0.98);
                    return LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: overVideo
                          ? const [
                              Color(0xFFF5F3FF),
                              Color(0xFFE9D5FF),
                              Color(0xFFFFFFFF),
                              Color(0xFFC4B5FD),
                              Color(0xFFE0F2FE),
                            ]
                          : const [
                              Color(0xFF0C0618),
                              Color(0xFF281052),
                              Color(0xFF7C3AED),
                              Color(0xFF260E4E),
                              Color(0xFF0D071A),
                            ],
                      stops: [
                        0.0,
                        leftStop,
                        mid,
                        rightStop,
                        1.0,
                      ],
                    ).createShader(bounds);
                  },
                  child: const Text(
                    'GeminiEL',
                    style: titleBaseStyle,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            '@1Kyr0.',
            style: TextStyle(
              color: overVideo
                  ? const Color(0xFFE9D5FF).withValues(alpha: 0.92)
                  : const Color(0xFF3F335C).withValues(alpha: 0.78),
              fontSize: 13,
              fontWeight: FontWeight.w500,
              letterSpacing: 1.6,
              shadows: overVideo
                  ? [
                      Shadow(
                        color: Colors.black.withValues(alpha: 0.62),
                        blurRadius: 8,
                        offset: const Offset(0, 1),
                      ),
                    ]
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}

/// Sparse tiny 7-color 4-point Gemini stars floating across the idle dark
/// curtain and gently orbiting around the closed parcel to highlight it.
class _AmbientGeminiSparkletsPainter extends CustomPainter {
  const _AmbientGeminiSparkletsPainter({
    required this.phase,
    required this.boxCenter,
    required this.boxRadius,
    required this.fadeMultiplier,
  });

  final double phase;
  final Offset boxCenter;
  final double boxRadius;
  final double fadeMultiplier;

  // (nx, ny, radius, speedCycles, phaseOffset, colorIndex)
  static const List<(double, double, double, int, double, int)> _skyStars = [
    (0.12, 0.18, 4.2, 1, 0.08, 0),
    (0.28, 0.12, 3.4, 2, 0.31, 3),
    (0.54, 0.15, 5.0, 1, 0.62, 4),
    (0.82, 0.14, 4.6, 1, 0.19, 5),
    (0.90, 0.27, 3.6, 2, 0.77, 1),
    (0.09, 0.38, 4.8, 1, 0.45, 6),
    (0.22, 0.56, 3.5, 2, 0.84, 2),
    (0.86, 0.49, 4.4, 1, 0.25, 3),
    (0.14, 0.74, 5.2, 1, 0.53, 5),
    (0.32, 0.86, 3.8, 2, 0.11, 0),
    (0.68, 0.84, 4.5, 1, 0.68, 4),
    (0.88, 0.76, 4.0, 2, 0.39, 6),
    (0.46, 0.92, 3.3, 1, 0.90, 1),
    (0.75, 0.32, 3.8, 1, 0.15, 2),
  ];

  // Around-the-box floating halo stars: (angleRad, distFactor, radius, phaseOffset, colorIndex)
  static const List<(double, double, double, double, int)> _boxHaloStars = [
    (-2.55, 1.18, 6.2, 0.05, 0),
    (-1.90, 1.28, 4.8, 0.22, 3),
    (-1.15, 1.20, 7.0, 0.48, 5),
    (-0.42, 1.25, 5.4, 0.71, 4),
    (0.22, 1.32, 4.6, 0.14, 6),
    (0.88, 1.22, 6.0, 0.58, 1),
    (1.62, 1.28, 4.8, 0.83, 2),
    (2.38, 1.20, 5.8, 0.35, 4),
    (2.96, 1.30, 4.4, 0.64, 0),
    (-0.78, 1.48, 4.2, 0.91, 3),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (fadeMultiplier <= 0.001) return;

    final palette = GeminiPrismaticPalette.spectrum;
    final twoPi = math.pi * 2;

    // Subtle soft dark-lavender radial aura right behind the closed parcel.
    final boxAura = Paint()
      ..shader = RadialGradient(
        colors: [
          const Color(0xFF7C3AED).withValues(alpha: 0.14 * fadeMultiplier),
          const Color(0xFF38BDF8).withValues(alpha: 0.05 * fadeMultiplier),
          Colors.transparent,
        ],
        stops: const [0.0, 0.55, 1.0],
      ).createShader(
        Rect.fromCircle(center: boxCenter, radius: boxRadius * 1.9),
      );
    canvas.drawCircle(boxCenter, boxRadius * 1.9, boxAura);

    for (final (nx, ny, r, speed, offset, colorIdx) in _skyStars) {
      final wave = (phase * speed + offset) % 1.0;
      final twinkle = 0.22 + 0.52 * (0.5 + 0.5 * math.sin(wave * twoPi));
      final driftX = math.cos((phase + offset) * twoPi) * 6.0;
      final driftY = math.sin((phase + offset) * twoPi) * 9.0;
      final pos = Offset(size.width * nx + driftX, size.height * ny + driftY);
      _drawPrismaticSparklet(
        canvas,
        pos,
        r * (0.85 + 0.25 * twinkle),
        palette[colorIdx % palette.length],
        twinkle * fadeMultiplier,
      );
    }

    for (final (baseAngle, distFactor, r, offset, colorIdx) in _boxHaloStars) {
      final angle = baseAngle + math.sin((phase + offset) * twoPi) * 0.14;
      final dist =
          boxRadius * distFactor + math.cos((phase + offset) * twoPi) * 7.5;
      final bobY = math.sin((phase * 2 + offset) * twoPi) * 5.0;
      final pos = Offset(
        boxCenter.dx + math.cos(angle) * dist,
        boxCenter.dy + math.sin(angle) * dist * 0.84 + bobY,
      );
      final twinkle =
          0.36 + 0.54 * (0.5 + 0.5 * math.sin((phase * 2 + offset) * twoPi));
      _drawPrismaticSparklet(
        canvas,
        pos,
        r * (0.85 + 0.28 * twinkle),
        palette[colorIdx % palette.length],
        twinkle * fadeMultiplier,
      );
    }
  }

  void _drawPrismaticSparklet(
    Canvas canvas,
    Offset center,
    double radius,
    Color color,
    double alpha,
  ) {
    final clampedAlpha = alpha.clamp(0.0, 1.0);
    if (clampedAlpha <= 0.01) return;

    final haloPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          color.withValues(alpha: clampedAlpha * 0.55),
          color.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: radius * 2.2));
    canvas.drawCircle(center, radius * 2.2, haloPaint);

    final starPath = buildGeminiFourPointStarPath(center, radius);
    canvas.drawPath(
      starPath,
      Paint()..color = color.withValues(alpha: clampedAlpha * 0.92),
    );
    canvas.drawPath(
      buildGeminiFourPointStarPath(center, radius * 0.48),
      Paint()..color = Colors.white.withValues(alpha: clampedAlpha * 0.85),
    );
  }

  @override
  bool shouldRepaint(covariant _AmbientGeminiSparkletsPainter oldDelegate) {
    return oldDelegate.phase != phase ||
        oldDelegate.fadeMultiplier != fadeMultiplier ||
        oldDelegate.boxCenter != boxCenter;
  }
}

/// Paints the idle emblem pulse, Stage 2 box burst & expanding hero star,
/// Stage 3 quadratic-Bezier rainbow comet trail, and top-left ignition ring.
class _CeremonyLightPainter extends CustomPainter {
  const _CeremonyLightPainter({
    required this.t,
    required this.idlePhase,
    required this.started,
    required this.videoMode,
    required this.emblemCenter,
    required this.heroStarOrigin,
    required this.badgeCenter,
  });

  final double t;
  final double idlePhase;
  final bool started;
  final bool videoMode;
  final Offset emblemCenter;
  final Offset heroStarOrigin;
  final Offset badgeCenter;

  Offset _quadraticBezier(Offset p0, Offset p1, Offset p2, double u) {
    final inv = 1.0 - u;
    return Offset(
      inv * inv * p0.dx + 2 * inv * u * p1.dx + u * u * p2.dx,
      inv * inv * p0.dy + 2 * inv * u * p1.dy + u * u * p2.dy,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    // Stage 1: subtle pulsing starlight whisper on the closed box's Gemini mark.
    if (!started) {
      var glowAlpha = 0.16 + 0.14 * (0.5 + 0.5 * math.sin(idlePhase * math.pi * 2));
      if (idlePhase >= 0.62 && idlePhase <= 0.86) {
        final p = (idlePhase - 0.62) / 0.24;
        glowAlpha += math.sin(p * math.pi) * 0.34;
      }
      final breathY = math.sin(idlePhase * math.pi * 2) * 5.0;
      final markPos = Offset(emblemCenter.dx, emblemCenter.dy + breathY);
      final glowPaint = Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFFC4B5FD).withValues(alpha: glowAlpha),
            const Color(0xFF38BDF8).withValues(alpha: glowAlpha * 0.45),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: markPos, radius: 42));
      canvas.drawCircle(markPos, 42, glowPaint);
      return;
    }

    // Stage 2a: intense ignition burst right on the box's front Gemini mark (t: 0.00 -> 0.24).
    if (t < 0.26) {
      final burstP = (t / 0.24).clamp(0.0, 1.0);
      final eased = Curves.easeOutCubic.transform(burstP);
      final fade = (1.0 - burstP).clamp(0.0, 1.0);

      final burstRadius = 24.0 + eased * 180.0;
      final burstGlow = Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: 0.95 * fade),
            const Color(0xFFC4B5FD).withValues(alpha: 0.72 * fade),
            const Color(0xFF38BDF8).withValues(alpha: 0.35 * fade),
            Colors.transparent,
          ],
          stops: const [0.0, 0.28, 0.62, 1.0],
        ).createShader(
          Rect.fromCircle(center: emblemCenter, radius: burstRadius),
        );
      canvas.drawCircle(emblemCenter, burstRadius, burstGlow);

      // Shockwave halo ring.
      final ringPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (3.5 * fade).clamp(0.5, 3.5)
        ..color = const Color(0xFFE9D5FF).withValues(alpha: 0.68 * fade);
      canvas.drawCircle(emblemCenter, 18.0 + eased * 140.0, ringPaint);
    }

    // Stage 2b & 2c: glowing main Gemini star rising & expanding soft radial whiteout (pure-code mode only).
    if (!videoMode && t >= 0.06 && t < 0.40) {
      final riseP = Curves.easeOutCubic.transform(((t - 0.06) / 0.18).clamp(0.0, 1.0));
      final starPos = Offset.lerp(emblemCenter, heroStarOrigin, riseP)!;

      // Soft expanding radial wash of `#F5F2FF` ahead of full veil coverage.
      if (t >= 0.18) {
        final bloomP = Curves.easeInCubic.transform(((t - 0.18) / 0.20).clamp(0.0, 1.0));
        final maxDiag = math.sqrt(size.width * size.width + size.height * size.height);
        final bloomRadius = 48.0 + bloomP * maxDiag * 0.95;
        final washPaint = Paint()
          ..shader = RadialGradient(
            colors: [
              UnboxingCeremonyOverlay.softVeilColor.withValues(
                alpha: (0.96 * bloomP).clamp(0.0, 1.0),
              ),
              UnboxingCeremonyOverlay.softVeilColor.withValues(
                alpha: (0.68 * bloomP).clamp(0.0, 0.85),
              ),
              Colors.transparent,
            ],
            stops: const [0.0, 0.58, 1.0],
          ).createShader(Rect.fromCircle(center: starPos, radius: bloomRadius));
        canvas.drawCircle(starPos, bloomRadius, washPaint);
      }

      // Main luminous star swelling then settling smoothly for launch.
      final swellP = ((t - 0.10) / 0.26).clamp(0.0, 1.0);
      final settleP = ((t - 0.34) / 0.06).clamp(0.0, 1.0);
      final starRadius =
          (22.0 + math.sin(swellP * math.pi) * 34.0) * (1.0 - 0.18 * settleP) +
              12.0 * settleP;
      final haloScale =
          (2.8 + math.sin(swellP * math.pi) * 1.4) * (1.0 - settleP) +
              2.3 * settleP;
      _drawHeroPrismaticStar(
        canvas,
        starPos,
        starRadius,
        rotation: (t - 0.06) * 0.65,
        haloScale: haloScale,
      );
    }

    // Stage 3a: 7-color rainbow comet flying along quadratic Bezier to top-left badge (t: 0.40 -> 0.72).
    if (t >= 0.40 && t <= 0.73) {
      final p0 = heroStarOrigin;
      final p2 = badgeCenter;
      final p1 = Offset(
        size.width * 0.80,
        p2.dy + (p0.dy - p2.dy) * 0.26,
      );

      final headU = Curves.easeInOutCubic.transform(
        ((t - 0.40) / 0.24).clamp(0.0, 1.0),
      );
      final tailCatchup = t <= 0.64
          ? 0.0
          : Curves.easeOutCubic.transform(((t - 0.64) / 0.09).clamp(0.0, 1.0));
      final tailStart = math.max(0.0, headU - 0.40 * (1.0 - tailCatchup));
      final trailFade = (1.0 - tailCatchup).clamp(0.0, 1.0);

      if (headU > tailStart && trailFade > 0.01) {
        _drawRainbowCometTrail(
          canvas,
          p0: p0,
          p1: p1,
          p2: p2,
          startU: tailStart,
          endU: headU,
          fade: trailFade,
        );
      }

      // Comet head star shrinks gracefully right into the top-left badge.
      if (t <= 0.65) {
        final headPos = _quadraticBezier(p0, p1, p2, headU);
        final headRadius = 30.0 * (1.0 - headU) + 14.0 * headU;
        const stage2EndRotation = 0.34 * 0.65;
        _drawHeroPrismaticStar(
          canvas,
          headPos,
          headRadius,
          rotation: stage2EndRotation + headU * math.pi * 1.25,
          haloScale: 2.3 - 0.6 * headU,
        );
      }
    }

    // Stage 3b: Precision top-left badge ignition ring & prismatic sparklets (t: 0.63 -> 0.82).
    if (t >= 0.63 && t <= 0.82) {
      final p = ((t - 0.63) / 0.19).clamp(0.0, 1.0);
      final eased = Curves.easeOutCubic.transform(p);
      final fade = (1.0 - p).clamp(0.0, 1.0);
      final palette = GeminiPrismaticPalette.spectrum;

      // Soft prismatic impact flash.
      final impactFlash = Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: 0.9 * fade),
            const Color(0xFFA78BFA).withValues(alpha: 0.55 * fade),
            const Color(0xFF38BDF8).withValues(alpha: 0.25 * fade),
            Colors.transparent,
          ],
        ).createShader(
          Rect.fromCircle(center: badgeCenter, radius: 18.0 + eased * 54.0),
        );
      canvas.drawCircle(badgeCenter, 18.0 + eased * 54.0, impactFlash);

      // Expanding ring.
      final ringPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (2.6 * fade).clamp(0.4, 2.6)
        ..color = const Color(0xFF8B5CF6).withValues(alpha: 0.62 * fade);
      canvas.drawCircle(badgeCenter, 12.0 + eased * 44.0, ringPaint);

      // 8 tiny prismatic 4-point Gemini sparklets radiating out.
      for (var i = 0; i < 8; i++) {
        final angle = (i / 8) * math.pi * 2 + 0.25;
        final dist = 12.0 + eased * (i.isEven ? 42.0 : 30.0);
        final pos = Offset(
          badgeCenter.dx + math.cos(angle) * dist,
          badgeCenter.dy + math.sin(angle) * dist,
        );
        final sparkR = (i.isEven ? 5.2 : 3.8) * (1.0 - 0.35 * p);
        final color = palette[i % palette.length];
        canvas.drawPath(
          buildGeminiFourPointStarPath(pos, sparkR),
          Paint()..color = color.withValues(alpha: 0.9 * fade),
        );
      }
    }
  }

  void _drawRainbowCometTrail(
    Canvas canvas, {
    required Offset p0,
    required Offset p1,
    required Offset p2,
    required double startU,
    required double endU,
    required double fade,
  }) {
    const segments = 26;
    final palette = GeminiPrismaticPalette.spectrum;
    final span = endU - startU;
    if (span <= 0.0001) return;

    Offset prev = _quadraticBezier(p0, p1, p2, startU);
    for (var i = 1; i <= segments; i++) {
      final frac = i / segments;
      final u = startU + span * frac;
      final curr = _quadraticBezier(p0, p1, p2, u);

      // Map segment fraction smoothly across the 7-color prismatic spectrum.
      final colorPos = frac * (palette.length - 1);
      final idxA = colorPos.floor().clamp(0, palette.length - 1);
      final idxB = (idxA + 1).clamp(0, palette.length - 1);
      final segColor = Color.lerp(palette[idxA], palette[idxB], colorPos - idxA)!;

      final taper = math.pow(frac, 1.35).toDouble();
      final alpha = (taper * fade).clamp(0.0, 1.0);

      // Outer wide soft prismatic aura stroke.
      final glowPaint = Paint()
        ..color = segColor.withValues(alpha: alpha * 0.32)
        ..strokeWidth = 2.0 + taper * 16.0
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      canvas.drawLine(prev, curr, glowPaint);

      // Mid saturated rainbow ribbon stroke.
      final midPaint = Paint()
        ..color = segColor.withValues(alpha: alpha * 0.85)
        ..strokeWidth = 1.2 + taper * 7.0
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      canvas.drawLine(prev, curr, midPaint);

      // Luminous white core filament near head.
      if (frac > 0.35) {
        final corePaint = Paint()
          ..color = Colors.white.withValues(alpha: alpha * 0.88)
          ..strokeWidth = 0.8 + taper * 2.8
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke;
        canvas.drawLine(prev, curr, corePaint);
      }

      // Shed tiny 4-point prismatic micro-stars along the trail.
      if (i % 4 == 0 && frac > 0.18 && frac < 0.94) {
        final side = i.isEven ? 1.0 : -1.0;
        final tangent = curr - prev;
        final len = tangent.distance;
        if (len > 0.1) {
          final normal = Offset(-tangent.dy / len, tangent.dx / len);
          final scatterOffset = normal * (side * (6.0 + (1.0 - frac) * 14.0));
          final sparkPos = curr + scatterOffset;
          final sparkSize = (2.6 + frac * 3.8) * fade;
          canvas.drawPath(
            buildGeminiFourPointStarPath(sparkPos, sparkSize),
            Paint()..color = segColor.withValues(alpha: alpha * 0.92),
          );
        }
      }

      prev = curr;
    }
  }

  void _drawHeroPrismaticStar(
    Canvas canvas,
    Offset center,
    double radius, {
    required double rotation,
    required double haloScale,
  }) {
    final haloPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          Colors.white.withValues(alpha: 0.92),
          const Color(0xFFA78BFA).withValues(alpha: 0.56),
          const Color(0xFF38BDF8).withValues(alpha: 0.28),
          const Color(0xFFF472B6).withValues(alpha: 0.14),
          Colors.transparent,
        ],
        stops: const [0.0, 0.30, 0.56, 0.78, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: radius * haloScale));
    canvas.drawCircle(center, radius * haloScale, haloPaint);

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(rotation);

    final starPath = buildGeminiFourPointStarPath(Offset.zero, radius);
    final starPaint = Paint()
      ..shader = const SweepGradient(
        colors: [
          Color(0xFF38BDF8),
          Color(0xFF8B5CF6),
          Color(0xFFF472B6),
          Color(0xFFFDE68A),
          Color(0xFF5EEAD4),
          Color(0xFF38BDF8),
        ],
      ).createShader(Rect.fromCircle(center: Offset.zero, radius: radius));
    canvas.drawPath(starPath, starPaint);

    final corePath = buildGeminiFourPointStarPath(Offset.zero, radius * 0.62);
    canvas.drawPath(
      corePath,
      Paint()..color = Colors.white.withValues(alpha: 0.94),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CeremonyLightPainter oldDelegate) {
    return oldDelegate.t != t ||
        oldDelegate.idlePhase != idlePhase ||
        oldDelegate.started != started ||
        oldDelegate.videoMode != videoMode ||
        oldDelegate.emblemCenter != emblemCenter ||
        oldDelegate.heroStarOrigin != heroStarOrigin ||
        oldDelegate.badgeCenter != badgeCenter;
  }
}
