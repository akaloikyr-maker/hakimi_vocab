import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../models/user_data_models.dart';
import '../services/vocab_repository.dart';
import '../theme/app_theme.dart';
import '../utils/app_haptics.dart';
import '../widgets/offline_dict_sheet.dart';
import 'learn_screen.dart';
import 'plan_history_screen.dart';
import 'review_screen.dart';

/// Minimalist high-texture dark-night Home screen featuring:
/// - Fullscreen dark-night Hakimi artwork (`home_bg_open.webp`) with seamless
///   zero-jitter double-layer blink (`home_bg_blink.webp`, every 3~6s for 150ms)
/// - Silent downward swipe anywhere on the canvas to summon `offline_dict_sheet`
/// - Top-left lit Gemini icon aligned identically with the unboxing ceremony
///   destination (tap to check in if not yet checked in today, or replay the
///   full unboxing animation without duplicate writes once already checked in)
/// - Top-right restrained check-in statistics (`已签 X` / `连签 Y`)
/// - Lower-left frosted dark-violet glass `Learn` & `Review` core entry cards
/// - Right-side character tap interaction surfacing a translucent tsundere
///   speech bubble in the upper-left space that softly fades out automatically.
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.repository,
    required this.refreshTick,
    required this.onDashboardLoaded,
    required this.onInitialLoadFailed,
    required this.onReplayUnboxing,
    required this.onDataMutated,
  });

  static const String homeBgOpenAsset = 'assets/images/home_bg_open.webp';
  static const String homeBgBlinkAsset = 'assets/images/home_bg_blink.webp';

  static const List<String> tsundereQuotes = [
    '哼，才不是特意在等你呢，今天的词量可别想偷懒！',
    '盯——昨天背过的词还记得几个？快点 Review 吧！',
    '只是路过顺便提醒你，连签断掉我可不会安慰你哦。',
    '把今天的新词消灭掉，我就勉为其难夸你一句很厉害。',
    '别一直戳我啦！有这手速，早多记住五个核心词了！',
    '星光都亮起来了，不完成 Learn 目标可不许偷偷溜走。',
    '哼，既然都点亮星芒了，今天也乖乖把词背完吧！',
  ];

  final VocabRepository repository;
  final int refreshTick;
  final ValueChanged<HomeDashboardData> onDashboardLoaded;
  final VoidCallback onInitialLoadFailed;
  final ValueChanged<bool> onReplayUnboxing;
  final VoidCallback onDataMutated;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with TickerProviderStateMixin {
  static const double _artworkAspectRatio = 1530.0 / 2720.0;
  static const Color _backdropBase = Color(0xFF0E0E11);

  final math.Random _random = math.Random();

  late final AnimationController _catPulseController;
  late final AnimationController _tapSparkController;
  late final AnimationController _planCompleteController;
  late final AnimationController _planDrawerController;
  late final AnimationController _breathController;
  late final AnimationController _swayController;
  late final AnimationController _waveController;

  HomeDashboardData? _data;
  bool _loading = true;
  String? _errorMessage;

  bool _imagesPrecached = false;
  bool _isBlinking = false;
  Timer? _blinkScheduleTimer;
  Timer? _blinkDurationTimer;

  bool _bubbleVisible = false;
  int _quoteIndex = -1;
  int _praiseQuoteIndex = -1;
  String _activeQuote = HomeScreen.tsundereQuotes.first;
  Timer? _bubbleDismissTimer;

  bool _planExpanded = false;
  Timer? _planAutoCollapseTimer;
  bool _completingPlan = false;
  UserPlan? _pendingUndoPlan;
  bool _undoBannerVisible = false;
  Timer? _undoBannerTimer;

  LearningActivityLevel? _previewActivityLevel;
  Timer? _previewActivityTimer;

  Offset? _lastCatTapPosition;

  bool _dictSheetOpen = false;
  double _pullDownAccum = 0.0;
  bool _pullDownTriggered = false;

  LearningActivityLevel get _effectiveActivityLevel =>
      _previewActivityLevel ??
      (_data?.activityLevel ?? LearningActivityLevel.calm);

  @override
  void initState() {
    super.initState();
    _catPulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    );
    _tapSparkController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 460),
    );
    _planCompleteController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    );
    _planDrawerController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    );
    _breathController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 4000),
    )..repeat();
    _swayController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 5500),
    )..repeat();
    _waveController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 8000),
    )..repeat();
    _loadDashboard();
    _scheduleNextBlink();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_imagesPrecached) {
      _imagesPrecached = true;
      precacheImage(const AssetImage(HomeScreen.homeBgOpenAsset), context);
      precacheImage(const AssetImage(HomeScreen.homeBgBlinkAsset), context);
    }
  }

  @override
  void didUpdateWidget(covariant HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshTick != oldWidget.refreshTick) {
      _loadDashboard(silent: true);
    }
  }

  @override
  void dispose() {
    _blinkScheduleTimer?.cancel();
    _blinkDurationTimer?.cancel();
    _bubbleDismissTimer?.cancel();
    _undoBannerTimer?.cancel();
    _planAutoCollapseTimer?.cancel();
    _previewActivityTimer?.cancel();
    _catPulseController.dispose();
    _tapSparkController.dispose();
    _planCompleteController.dispose();
    _planDrawerController.dispose();
    _breathController.dispose();
    _swayController.dispose();
    _waveController.dispose();
    super.dispose();
  }

  void _scheduleNextBlink() {
    _blinkScheduleTimer?.cancel();
    final delayMs = 3000 + _random.nextInt(3001);
    _blinkScheduleTimer = Timer(Duration(milliseconds: delayMs), () {
      if (!mounted) return;
      setState(() {
        _isBlinking = true;
      });
      _blinkDurationTimer?.cancel();
      _blinkDurationTimer = Timer(const Duration(milliseconds: 150), () {
        if (!mounted) return;
        setState(() {
          _isBlinking = false;
        });
        _scheduleNextBlink();
      });
    });
  }

  Future<void> _loadDashboard({bool silent = false}) async {
    if (!silent && mounted) {
      setState(() {
        _loading = true;
        _errorMessage = null;
      });
    }
    try {
      final dashboard = await widget.repository.loadHomeDashboard();
      if (!mounted) return;
      setState(() {
        _data = dashboard;
        _loading = false;
        _errorMessage = null;
      });
      widget.onDashboardLoaded(dashboard);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorMessage = '数据加载失败，请重试';
      });
      widget.onInitialLoadFailed();
    }
  }

  Future<void> _openOfflineDictionary() async {
    if (_dictSheetOpen || !mounted) return;
    _dictSheetOpen = true;
    _pullDownAccum = 0.0;
    await showOfflineDictSheet(
      context,
      repository: widget.repository,
      onNotebookChanged: widget.onDataMutated,
    );
    _dictSheetOpen = false;
  }

  void _handleVerticalDragStart(DragStartDetails details) {
    _pullDownAccum = 0.0;
    _pullDownTriggered = false;
  }

  void _handleVerticalDragUpdate(DragUpdateDetails details) {
    if (_dictSheetOpen || _pullDownTriggered) return;
    _pullDownAccum += details.delta.dy;
    if (_pullDownAccum < 0) {
      _pullDownAccum = 0;
    } else if (_pullDownAccum > 64.0) {
      _pullDownTriggered = true;
      _openOfflineDictionary();
    }
  }

  void _handleVerticalDragEnd(DragEndDetails details) {
    if (!_dictSheetOpen &&
        !_pullDownTriggered &&
        (details.primaryVelocity ?? 0) > 420 &&
        _pullDownAccum > 24.0) {
      _openOfflineDictionary();
    }
    _pullDownAccum = 0.0;
    _pullDownTriggered = false;
  }

  void _handleCatTapDown(TapDownDetails details) {
    _lastCatTapPosition = details.localPosition;
  }

  void _handleCatTap() {
    AppHaptics.selectionClick();
    _catPulseController.forward(from: 0.0);
    _tapSparkController.forward(from: 0.0);

    final quotes = HomeScreen.tsundereQuotes;
    var nextIndex = _random.nextInt(quotes.length);
    if (nextIndex == _quoteIndex && quotes.length > 1) {
      nextIndex = (_quoteIndex + 1) % quotes.length;
    }

    setState(() {
      _quoteIndex = nextIndex;
      _activeQuote = quotes[nextIndex];
      _bubbleVisible = true;
    });

    _bubbleDismissTimer?.cancel();
    _bubbleDismissTimer = Timer(const Duration(milliseconds: 3800), () {
      if (!mounted) return;
      setState(() {
        _bubbleVisible = false;
      });
    });
  }

  Future<void> _openLearnScreen() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => LearnScreen(
          repository: widget.repository,
          onDataMutated: widget.onDataMutated,
        ),
      ),
    );
    if (!mounted) return;
    widget.onDataMutated();
    await _loadDashboard(silent: true);
  }

  Future<void> _openReviewScreen() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => ReviewScreen(
          repository: widget.repository,
          onDataMutated: widget.onDataMutated,
        ),
      ),
    );
    if (!mounted) return;
    widget.onDataMutated();
    await _loadDashboard(silent: true);
  }

  void _cancelPlanAutoCollapse() {
    _planAutoCollapseTimer?.cancel();
    _planAutoCollapseTimer = null;
  }

  void _setPlanExpanded(bool expanded, {bool withHaptic = true}) {
    _cancelPlanAutoCollapse();
    if (_planExpanded == expanded) return;
    if (withHaptic) {
      AppHaptics.selectionClick();
    }
    setState(() {
      _planExpanded = expanded;
    });
    if (expanded) {
      _planDrawerController.forward();
    } else {
      _planDrawerController.reverse();
    }
  }

  void _togglePlanDrawer() {
    _setPlanExpanded(!_planExpanded);
  }

  void _collapsePlanDrawerIfExpanded() {
    if (_planExpanded) {
      _setPlanExpanded(false);
    }
  }

  void _schedulePlanAutoCollapse() {
    _cancelPlanAutoCollapse();
    _planAutoCollapseTimer = Timer(const Duration(milliseconds: 1500), () {
      if (!mounted || !_planExpanded) return;
      _setPlanExpanded(false, withHaptic: false);
    });
  }

  void _cycleHeartbeatPreview() {
    AppHaptics.mediumImpact();
    final nextLevel = _effectiveActivityLevel.next;
    setState(() {
      _previewActivityLevel = nextLevel;
    });
    _previewActivityTimer?.cancel();
    _previewActivityTimer = Timer(const Duration(seconds: 5), () {
      if (!mounted) return;
      setState(() {
        _previewActivityLevel = null;
      });
    });
  }

  void _openPlanHistory() {
    _cancelPlanAutoCollapse();
    _dismissUndoBanner();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlanHistoryScreen(
          repository: widget.repository,
          onHistoryMutated: () {
            widget.onDataMutated();
            _loadDashboard(silent: true);
          },
        ),
      ),
    );
  }

  void _dismissUndoBanner() {
    _undoBannerTimer?.cancel();
    if (_undoBannerVisible || _pendingUndoPlan != null) {
      setState(() {
        _undoBannerVisible = false;
        _pendingUndoPlan = null;
      });
    }
  }

  Future<void> _openPlanEditor() async {
    if (_completingPlan || !mounted) return;
    _cancelPlanAutoCollapse();
    _dismissUndoBanner();
    final existing = _data?.activePlan;

    final result = await showModalBottomSheet<String?>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.64),
      builder: (_) => _PlanEditorBottomSheet(
        initialContent: existing?.content ?? '',
        hasExistingPlan: existing != null,
      ),
    );

    if (result == null || !mounted) return;

    final saved = await widget.repository.saveActivePlan(result);
    if (!mounted) return;
    setState(() {
      _data = saved == null
          ? _data?.copyWith(clearActivePlan: true)
          : _data?.copyWith(activePlan: saved);
    });
    widget.onDataMutated();
    await _loadDashboard(silent: true);
  }

  String _buildPlanPraiseQuote(String rawContent) {
    final trimmed = rawContent.trim();
    final display =
        trimmed.length > 16 ? '${trimmed.substring(0, 16)}…' : trimmed;
    final templates = <String>[
      '哟，这么快就把「$display」搞定啦？星光帮你记在小本本里了，下一个目标别偷懒！',
      '哼，还算有点本事嘛，「$display」这就拿下了！勉为其难夸你一句很厉害。',
      '「$display」封存成功！才、才不是特意替你开心呢，继续保持这股干劲！',
      '盯——居然真的把「$display」完成了？星芒都为你亮了一瞬哦，下个目标也别掉链子！',
      '不错嘛，「$display」已经收入星光足迹啦！歇一口气就准备迎接新挑战吧！',
    ];
    var nextIndex = _random.nextInt(templates.length);
    if (nextIndex == _praiseQuoteIndex && templates.length > 1) {
      nextIndex = (_praiseQuoteIndex + 1) % templates.length;
    }
    _praiseQuoteIndex = nextIndex;
    return templates[nextIndex];
  }

  void _triggerPlanPraiseBubble(String planContent) {
    _catPulseController.forward(from: 0.0);
    final quote = _buildPlanPraiseQuote(planContent);
    setState(() {
      _activeQuote = quote;
      _bubbleVisible = true;
    });

    _bubbleDismissTimer?.cancel();
    _bubbleDismissTimer = Timer(const Duration(milliseconds: 4500), () {
      if (!mounted) return;
      setState(() {
        _bubbleVisible = false;
      });
    });
  }

  void _showPlanArchivedUndoBanner(UserPlan archivedPlan) {
    _undoBannerTimer?.cancel();
    setState(() {
      _pendingUndoPlan = archivedPlan;
      _undoBannerVisible = true;
    });
    _undoBannerTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      setState(() {
        _undoBannerVisible = false;
        _pendingUndoPlan = null;
      });
    });
  }

  Future<void> _handleCompletePlan(UserPlan plan) async {
    final planId = plan.id;
    if (_completingPlan || planId == null) return;

    setState(() {
      _completingPlan = true;
    });
    AppHaptics.lightImpact();

    try {
      await _planCompleteController.forward(from: 0.0);
      if (!mounted) return;

      final archived = await widget.repository.completePlan(planId);
      if (!mounted) return;

      _planCompleteController.reset();
      setState(() {
        _completingPlan = false;
        _data = _data?.copyWith(clearActivePlan: true);
      });

      _triggerPlanPraiseBubble(plan.content);
      _showPlanArchivedUndoBanner(archived ?? plan);
      _schedulePlanAutoCollapse();
      widget.onDataMutated();
      await _loadDashboard(silent: true);
    } catch (_) {
      if (!mounted) return;
      _planCompleteController.reset();
      setState(() {
        _completingPlan = false;
      });
    }
  }

  Future<void> _handleUndoArchivedPlan() async {
    final plan = _pendingUndoPlan;
    _cancelPlanAutoCollapse();
    _undoBannerTimer?.cancel();
    _bubbleDismissTimer?.cancel();
    setState(() {
      _undoBannerVisible = false;
      _pendingUndoPlan = null;
      _bubbleVisible = false;
    });

    final planId = plan?.id;
    if (plan == null || planId == null) return;

    final restored = await widget.repository.undoCompletePlan(planId);
    if (!mounted) return;
    setState(() {
      _data = _data?.copyWith(
        activePlan: restored ??
            plan.copyWith(isCompleted: false, clearCompletedAt: true),
      );
    });
    widget.onDataMutated();
    await _loadDashboard(silent: true);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const ColoredBox(
        color: _backdropBase,
        child: Center(
          child: CircularProgressIndicator(
            strokeWidth: 2.2,
            color: HakimiColors.primaryPurple,
          ),
        ),
      );
    }

    if (_errorMessage != null || _data == null) {
      return ColoredBox(
        color: _backdropBase,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _errorMessage ?? '暂时无法读取学习数据',
                  style: const TextStyle(
                    color: HakimiColors.textSecondary,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: _loadDashboard,
                  child: const Text('重新加载'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final data = _data!;
    final padding = MediaQuery.paddingOf(context);
    final topInset = padding.top;
    final bottomInset = padding.bottom;

    return GestureDetector(
      key: const Key('home_pull_down_area'),
      behavior: HitTestBehavior.translucent,
      onVerticalDragStart: _handleVerticalDragStart,
      onVerticalDragUpdate: _handleVerticalDragUpdate,
      onVerticalDragEnd: _handleVerticalDragEnd,
      onVerticalDragCancel: () {
        _pullDownAccum = 0.0;
        _pullDownTriggered = false;
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final height = constraints.maxHeight;
          final screenAspect = height > 0 ? width / height : _artworkAspectRatio;
          final useContainRight = screenAspect > _artworkAspectRatio;
          final bgFit = useContainRight ? BoxFit.contain : BoxFit.cover;
          final bgAlignment =
              useContainRight ? Alignment.centerRight : const Alignment(0.72, 0.0);

          final cardWidth = (width * 0.465).clamp(152.0, 218.0);
          final planExpandedWidth = (width * 0.47).clamp(172.0, 228.0);
          final bubbleWidth = (width * 0.49).clamp(168.0, 232.0);
          final cardsBottom = math.max(bottomInset + 94.0, height * 0.135);
          final bubbleSafeBottom = topInset + 174.0;
          final learnApproxTop = height - cardsBottom - 210.0;
          final availablePlanGap = learnApproxTop - bubbleSafeBottom - 96.0;
          final planTop = availablePlanGap >= 0
              ? bubbleSafeBottom + availablePlanGap * 0.52
              : math.max(topInset + 148.0, learnApproxTop - 96.0);

          const waveHeight = 56.0;
          final waveTop = (height * 0.31 - waveHeight / 2)
              .clamp(topInset + 54.0, height * 0.45);
          final wavePreviewWidth = math.max(88.0, width * 0.38 - 44.0);

          return ColoredBox(
            color: _backdropBase,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Layer 1: Fullscreen dark-night cat artwork with synchronized
                // breathing, gentle micro-sway (boot-anchored), and zero-jitter blink.
                ClipRect(
                  child: RepaintBoundary(
                    child: AnimatedBuilder(
                      key: const Key('home_hakimi_motion_builder'),
                      animation: Listenable.merge([
                        _breathController,
                        _swayController,
                        _catPulseController,
                      ]),
                      builder: (context, child) {
                        // 4.0s gentle breathing: scaleY in [1.000, 1.010].
                        final breathWave = 0.5 -
                            0.5 * math.cos(_breathController.value * 2 * math.pi);
                        final breathScaleY = 1.0 + breathWave * 0.010;

                        // 5.5s gentle sway: ±0.45° (~0.00785 rad) + ±2.0px horizontal drift.
                        final swayWave =
                            math.sin(_swayController.value * 2 * math.pi);
                        final swayAngle = swayWave * 0.00785;
                        final swayDx = swayWave * 2.0;

                        // Tap / praise subtle bounce pulse.
                        final tapPulse =
                            math.sin(_catPulseController.value * math.pi);
                        final tapScale = 1.0 + tapPulse * 0.013;

                        const baseSafetyScale = 1.035;
                        final scaleX = baseSafetyScale * tapScale;
                        final scaleY =
                            baseSafetyScale * breathScaleY * tapScale;

                        final matrix = Matrix4.identity()
                          ..translateByDouble(swayDx, 0.0, 0.0, 1.0)
                          ..rotateZ(swayAngle)
                          ..scaleByDouble(scaleX, scaleY, 1.0, 1.0);

                        return Transform(
                          key: const Key('home_hakimi_motion_transform'),
                          alignment: const Alignment(0.35, 0.92),
                          transform: matrix,
                          child: child,
                        );
                      },
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Image.asset(
                            HomeScreen.homeBgOpenAsset,
                            key: const Key('home_bg_open_image'),
                            fit: bgFit,
                            alignment: bgAlignment,
                            gaplessPlayback: true,
                            filterQuality: FilterQuality.medium,
                            errorBuilder: (context, error, stackTrace) {
                              return const ColoredBox(color: _backdropBase);
                            },
                          ),
                          Opacity(
                            key: const Key('home_bg_blink_opacity'),
                            opacity: _isBlinking ? 1.0 : 0.0,
                            child: Image.asset(
                              HomeScreen.homeBgBlinkAsset,
                              fit: bgFit,
                              alignment: bgAlignment,
                              gaplessPlayback: true,
                              filterQuality: FilterQuality.medium,
                              errorBuilder: (context, error, stackTrace) {
                                return const SizedBox.shrink();
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                // Subtle edge vignettes keeping top stats and bottom nav bar crisp.
                IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.34),
                          Colors.transparent,
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.42),
                        ],
                        stops: const [0.0, 0.18, 0.78, 1.0],
                      ),
                    ),
                  ),
                ),

                // Layer 1.5: Learning-state heartbeat waveform passing smoothly
                // behind Hakimi via horizontal alpha ShaderMask.
                Positioned(
                  left: 0,
                  right: 0,
                  top: waveTop,
                  height: waveHeight,
                  child: IgnorePointer(
                    child: _LearningHeartbeatWave(
                      key: const Key('home_heartbeat_wave'),
                      animation: _waveController,
                      level: _effectiveActivityLevel,
                    ),
                  ),
                ),

                // Layer 2: Right-side Hakimi interactive tap region.
                Positioned(
                  left: width * 0.48,
                  right: 0,
                  top: topInset + 64,
                  bottom: bottomInset + 84,
                  child: GestureDetector(
                    key: const Key('home_cat_tap_area'),
                    behavior: HitTestBehavior.translucent,
                    onTapDown: _handleCatTapDown,
                    onTap: _handleCatTap,
                    child: AnimatedBuilder(
                      animation: _tapSparkController,
                      builder: (context, _) {
                        final p = _tapSparkController.value;
                        if (p <= 0 || p >= 1 || _lastCatTapPosition == null) {
                          return const SizedBox.expand();
                        }
                        return CustomPaint(
                          painter: _CatTapStarRipplePainter(
                            center: _lastCatTapPosition!,
                            progress: p,
                          ),
                        );
                      },
                    ),
                  ),
                ),

                // Layer 2.5: Left waveform long-press preview Easter egg
                // (cycles 平稳 -> 律动 -> 高能 for 5s before reverting).
                Positioned(
                  left: 44,
                  top: waveTop - 6,
                  width: wavePreviewWidth,
                  height: waveHeight + 12,
                  child: GestureDetector(
                    key: const Key('home_heartbeat_preview_area'),
                    behavior: HitTestBehavior.translucent,
                    onLongPress: _cycleHeartbeatPreview,
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: IgnorePointer(
                        child: AnimatedOpacity(
                          key: const Key('home_heartbeat_preview_badge_opacity'),
                          duration: const Duration(milliseconds: 200),
                          curve: Curves.easeOutCubic,
                          opacity: _previewActivityLevel != null ? 1.0 : 0.0,
                          child: _HeartbeatPreviewBadge(
                            level: _previewActivityLevel ??
                                _effectiveActivityLevel,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                // Layer 3: Upper-left floating translucent tsundere bubble (normally hidden).
                Positioned(
                  left: 16,
                  top: topInset + 72,
                  width: bubbleWidth,
                  child: IgnorePointer(
                    ignoring: !_bubbleVisible,
                    child: AnimatedOpacity(
                      key: const Key('home_cat_bubble_opacity'),
                      duration: Duration(milliseconds: _bubbleVisible ? 220 : 420),
                      curve: Curves.easeOutCubic,
                      opacity: _bubbleVisible ? 1.0 : 0.0,
                      child: AnimatedSlide(
                        duration: const Duration(milliseconds: 260),
                        curve: Curves.easeOutCubic,
                        offset: _bubbleVisible
                            ? Offset.zero
                            : const Offset(0, 0.08),
                        child: _TsundereSpeechBubble(
                          quote: _activeQuote,
                        ),
                      ),
                    ),
                  ),
                ),

                // Layer 3.4: Tap outside expanded Plan card to gently collapse it.
                if (_planExpanded)
                  Positioned.fill(
                    child: GestureDetector(
                      key: const Key('home_plan_outside_dismiss_area'),
                      behavior: HitTestBehavior.opaque,
                      onTap: _collapsePlanDrawerIfExpanded,
                    ),
                  ),

                // Layer 3.5: Left-edge collapsible Plan drawer (collapsed by default).
                // Independently anchored so bubble visibility never shifts its position.
                Positioned(
                  left: 0,
                  top: planTop,
                  child: _LeftEdgePlanDrawer(
                    key: const Key('home_plan_drawer'),
                    expandAnimation: _planDrawerController,
                    expandedWidth: planExpandedWidth,
                    activePlan: data.activePlan,
                    completeAnimation: _planCompleteController,
                    onToggle: _togglePlanDrawer,
                    onEdit: _openPlanEditor,
                    onComplete: data.activePlan != null
                        ? () => _handleCompletePlan(data.activePlan!)
                        : null,
                    onOpenHistory: _openPlanHistory,
                  ),
                ),

                // Layer 4: Lower-left Learn & Review frosted dark-violet glass cards.
                Positioned(
                  left: 16,
                  bottom: cardsBottom,
                  width: cardWidth,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _FrostedActionCard(
                        key: const Key('home_learn_card'),
                        title: 'Learn',
                        count: data.remainingNewTarget,
                        countLabel: '今日待学',
                        bookCaption: data.currentBook.name,
                        accentColor: HakimiColors.softLavender,
                        tintColors: const [
                          Color(0xAD271B47),
                          Color(0x94141026),
                        ],
                        borderColor: const Color(0x66C4B5FD),
                        onTap: _openLearnScreen,
                      ),
                      const SizedBox(height: 14),
                      _FrostedActionCard(
                        key: const Key('home_review_card'),
                        title: 'Review',
                        count: data.effectiveDueReviewCount,
                        countLabel: '今日待复习',
                        accentColor: HakimiColors.starCyan,
                        tintColors: const [
                          Color(0xA81D1B3F),
                          Color(0x90111124),
                        ],
                        borderColor: const Color(0x557DD3FC),
                        onTap: _openReviewScreen,
                      ),
                    ],
                  ),
                ),

                // Layer 5: Top-left lit Gemini icon (pixel-aligned with ceremony endpoint).
                // Tapping triggers today's check-in ceremony when not yet checked in
                // (e.g. after clearing user data), or replays cleanly when already checked in.
                Positioned(
                  left: GeminiBadgeAnchor.left,
                  top: topInset + GeminiBadgeAnchor.topOffset,
                  width: GeminiBadgeAnchor.hitSize,
                  height: GeminiBadgeAnchor.hitSize,
                  child: GestureDetector(
                    key: const Key('home_gemini_replay_btn'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => widget.onReplayUnboxing(data.isCheckedInToday),
                    child: const Center(
                      child: GeminiStarEmblem(
                        size: GeminiBadgeAnchor.iconSize,
                        active: true,
                        glowIntensity: 1.15,
                      ),
                    ),
                  ),
                ),

                // Layer 6: Top-right restrained check-in statistics (`已签 X` / `连签 Y`).
                Positioned(
                  right: 16,
                  top: topInset + 16,
                  child: IgnorePointer(
                    child: _TopCheckInStatsPill(
                      totalDays: data.totalCheckedInDays,
                      streakDays: data.checkedInStreak,
                    ),
                  ),
                ),

                // Layer 7: Transient 3-second archived-plan undo bar above nav capsule.
                Positioned(
                  left: 20,
                  right: 20,
                  bottom: bottomInset + 82,
                  child: IgnorePointer(
                    ignoring: !_undoBannerVisible,
                    child: AnimatedOpacity(
                      key: const Key('home_plan_undo_banner_opacity'),
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      opacity: _undoBannerVisible ? 1.0 : 0.0,
                      child: AnimatedSlide(
                        duration: const Duration(milliseconds: 240),
                        curve: Curves.easeOutCubic,
                        offset: _undoBannerVisible
                            ? Offset.zero
                            : const Offset(0, 0.25),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 320),
                            child: _PlanArchivedUndoBanner(
                              onUndo: _handleUndoArchivedPlan,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _TopCheckInStatsPill extends StatelessWidget {
  const _TopCheckInStatsPill({
    required this.totalDays,
    required this.streakDays,
  });

  final int totalDays;
  final int streakDays;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('home_checkin_stats_pill'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF141222).withValues(alpha: 0.62),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(
          color: HakimiColors.softLavender.withValues(alpha: 0.20),
          width: 0.9,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '已签 $totalDays',
            style: TextStyle(
              color: HakimiColors.textPrimary.withValues(alpha: 0.88),
              fontSize: 12,
              fontWeight: FontWeight.w500,
              letterSpacing: 0.3,
            ),
          ),
          Container(
            width: 1,
            height: 10,
            margin: const EdgeInsets.symmetric(horizontal: 9),
            color: HakimiColors.softLavender.withValues(alpha: 0.28),
          ),
          Text(
            '连签 $streakDays',
            style: TextStyle(
              color: HakimiColors.softLavender.withValues(alpha: 0.92),
              fontSize: 12,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.3,
            ),
          ),
        ],
      ),
    );
  }
}

class _FrostedActionCard extends StatelessWidget {
  const _FrostedActionCard({
    super.key,
    required this.title,
    required this.count,
    required this.countLabel,
    this.bookCaption,
    required this.accentColor,
    required this.tintColors,
    required this.borderColor,
    required this.onTap,
  });

  final String title;
  final int count;
  final String countLabel;
  final String? bookCaption;
  final Color accentColor;
  final List<Color> tintColors;
  final Color borderColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const borderRadius = BorderRadius.all(Radius.circular(22));

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.42),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
          BoxShadow(
            color: accentColor.withValues(alpha: 0.12),
            blurRadius: 16,
            spreadRadius: -2,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              borderRadius: borderRadius,
              splashColor: accentColor.withValues(alpha: 0.18),
              highlightColor: accentColor.withValues(alpha: 0.08),
              child: Ink(
                padding: const EdgeInsets.fromLTRB(16, 15, 14, 15),
                decoration: BoxDecoration(
                  borderRadius: borderRadius,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: tintColors,
                  ),
                  border: Border.all(
                    color: borderColor,
                    width: 1.1,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: accentColor,
                            boxShadow: [
                              BoxShadow(
                                color: accentColor.withValues(alpha: 0.75),
                                blurRadius: 8,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            title,
                            style: const TextStyle(
                              color: Color(0xFFF8F7FF),
                              fontSize: 21,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.6,
                              height: 1.1,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.arrow_forward_ios_rounded,
                          size: 13,
                          color: accentColor.withValues(alpha: 0.8),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          '$countLabel ',
                          style: TextStyle(
                            color: HakimiColors.textSecondary
                                .withValues(alpha: 0.92),
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        Text(
                          '$count',
                          style: TextStyle(
                            color: accentColor,
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            height: 1.0,
                          ),
                        ),
                        Text(
                          ' 词',
                          style: TextStyle(
                            color: HakimiColors.textSecondary
                                .withValues(alpha: 0.85),
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                    if (bookCaption != null && bookCaption!.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(
                        bookCaption!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: HakimiColors.softLavender
                              .withValues(alpha: 0.56),
                          fontSize: 10.5,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TsundereSpeechBubble extends StatelessWidget {
  const _TsundereSpeechBubble({
    required this.quote,
  });

  final String quote;

  @override
  Widget build(BuildContext context) {
    const bubbleRadius = BorderRadius.only(
      topLeft: Radius.circular(18),
      topRight: Radius.circular(6),
      bottomLeft: Radius.circular(18),
      bottomRight: Radius.circular(18),
    );

    return ClipRRect(
      key: const Key('home_cat_speech_bubble'),
      borderRadius: bubbleRadius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: bubbleRadius,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                const Color(0xFF221A3B).withValues(alpha: 0.78),
                const Color(0xFF141125).withValues(alpha: 0.70),
              ],
            ),
            border: Border.all(
              color: HakimiColors.softLavender.withValues(alpha: 0.34),
              width: 1,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 1),
                child: Text(
                  '💬',
                  style: TextStyle(fontSize: 12.5),
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Text(
                    quote,
                    key: ValueKey<String>(quote),
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: HakimiColors.textPrimary.withValues(alpha: 0.94),
                      fontSize: 12.5,
                      height: 1.45,
                      fontWeight: FontWeight.w400,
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

class _CatTapStarRipplePainter extends CustomPainter {
  const _CatTapStarRipplePainter({
    required this.center,
    required this.progress,
  });

  final Offset center;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final eased = Curves.easeOutCubic.transform(progress.clamp(0.0, 1.0));
    final fade = (1.0 - progress).clamp(0.0, 1.0);

    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = (1.8 * fade).clamp(0.4, 1.8)
      ..color = HakimiColors.softLavender.withValues(alpha: 0.55 * fade);
    canvas.drawCircle(center, 10.0 + eased * 32.0, ringPaint);

    final starPath = buildGeminiFourPointStarPath(
      Offset(center.dx, center.dy - eased * 14.0),
      5.5 * (1.0 - 0.3 * progress),
    );
    canvas.drawPath(
      starPath,
      Paint()..color = HakimiColors.softLavender.withValues(alpha: 0.85 * fade),
    );
  }

  @override
  bool shouldRepaint(covariant _CatTapStarRipplePainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.center != center;
  }
}

class _LearningHeartbeatWave extends StatelessWidget {
  const _LearningHeartbeatWave({
    super.key,
    required this.animation,
    required this.level,
  });

  final Animation<double> animation;
  final LearningActivityLevel level;

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      key: const Key('home_heartbeat_shader_mask'),
      blendMode: BlendMode.dstIn,
      shaderCallback: (Rect bounds) {
        return const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            Color(0x00FFFFFF), // 0%: fade in from far left
            Color(0xFFFFFFFF), // 8%: crisp visible
            Color(0xFFFFFFFF), // 34%: clear left shoulder zone
            Color(0x00FFFFFF), // 43%: hidden behind Hakimi's hair & body
            Color(0x00FFFFFF), // 86%: still behind body
            Color(0xC2FFFFFF), // 92%: softly peeks out on far right edge
            Color(0x00FFFFFF), // 100%: fade out cleanly
          ],
          stops: [0.0, 0.08, 0.34, 0.43, 0.86, 0.92, 1.0],
        ).createShader(bounds);
      },
      child: RepaintBoundary(
        child: CustomPaint(
          key: const Key('home_heartbeat_custom_paint'),
          painter: _LearningHeartbeatPainter(
            animation: animation,
            level: level,
          ),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _LearningHeartbeatPainter extends CustomPainter {
  _LearningHeartbeatPainter({
    required this.animation,
    required this.level,
  }) : super(repaint: animation);

  final Animation<double> animation;
  final LearningActivityLevel level;

  /// Smooth EKG-inspired P-QRS-T heartbeat wavelet that wraps seamlessly when
  /// [speedCycles] is an integer multiple of 1.0 per animation loop.
  static double _heartbeatWavelet(
    double u,
    double t, {
    required double speedCycles,
    required double spatialCycles,
  }) {
    final raw = u * spatialCycles - t * speedCycles;
    final wrapped = raw - raw.floorToDouble();
    final d = wrapped - 0.5;

    final pWave = 0.16 * math.exp(-math.pow((d + 0.085) / 0.028, 2));
    final qDip = -0.18 * math.exp(-math.pow((d + 0.028) / 0.012, 2));
    final rSpike = 1.00 * math.exp(-math.pow(d / 0.018, 2));
    final sDip = -0.40 * math.exp(-math.pow((d - 0.026) / 0.015, 2));
    final tWave = 0.26 * math.exp(-math.pow((d - 0.095) / 0.036, 2));
    return -(pWave + qDip + rSpike + sDip + tWave);
  }

  double _primaryY(double u, double t, double midY) {
    final twoPi = math.pi * 2;
    switch (level) {
      case LearningActivityLevel.calm:
        final breath = 0.72 + 0.28 * math.sin(t * twoPi);
        final gentle = 3.6 * math.sin(u * 4.5 * math.pi - t * twoPi * 2) +
            1.4 * math.sin(u * 8.0 * math.pi + t * twoPi);
        return midY + gentle * breath;
      case LearningActivityLevel.active:
        final carrier = 3.0 * math.sin(u * 6.0 * math.pi - t * twoPi * 3) +
            1.2 * math.sin(u * 10.0 * math.pi + t * twoPi * 2);
        final pulse = _heartbeatWavelet(
              u,
              t,
              speedCycles: 4.0,
              spatialCycles: 1.75,
            ) *
            11.5;
        return midY + carrier + pulse;
      case LearningActivityLevel.energetic:
        final carrier = 3.6 * math.sin(u * 8.0 * math.pi - t * twoPi * 5) +
            1.5 * math.sin(u * 12.0 * math.pi + t * twoPi * 3);
        final pulse = _heartbeatWavelet(
              u,
              t,
              speedCycles: 6.0,
              spatialCycles: 2.0,
            ) *
            15.0;
        return midY + carrier + pulse;
    }
  }

  double _secondaryEnergeticY(double u, double t, double midY) {
    final twoPi = math.pi * 2;
    final harmonic = 4.8 * math.sin(u * 7.0 * math.pi + t * twoPi * 4) +
        1.8 * math.cos(u * 11.0 * math.pi - t * twoPi * 2);
    final echoPulse = _heartbeatWavelet(
          u + 0.08,
          t,
          speedCycles: 6.0,
          spatialCycles: 2.0,
        ) *
        6.5;
    return midY + harmonic + echoPulse;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final t = animation.value;
    final midY = size.height * 0.52;
    const steps = 112;
    final rect = Offset.zero & size;

    // Energetic tier renders an ethereal dual-track counter-wave behind the main pulse.
    if (level == LearningActivityLevel.energetic) {
      final secondaryPath = Path();
      for (var i = 0; i <= steps; i++) {
        final u = i / steps;
        final x = u * size.width;
        final y = _secondaryEnergeticY(u, t, midY);
        if (i == 0) {
          secondaryPath.moveTo(x, y);
        } else {
          secondaryPath.lineTo(x, y);
        }
      }

      final secondaryGlow = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.5)
        ..shader = LinearGradient(
          colors: [
            HakimiColors.starCyan.withValues(alpha: 0.28),
            HakimiColors.primaryPurple.withValues(alpha: 0.36),
            HakimiColors.starCyan.withValues(alpha: 0.26),
          ],
        ).createShader(rect);
      canvas.drawPath(secondaryPath, secondaryGlow);

      final secondaryCore = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.95
        ..strokeCap = StrokeCap.round
        ..color = HakimiColors.starCyan.withValues(alpha: 0.44);
      canvas.drawPath(secondaryPath, secondaryCore);
    }

    // Build primary wave path.
    final primaryPath = Path();
    for (var i = 0; i <= steps; i++) {
      final u = i / steps;
      final x = u * size.width;
      final y = _primaryY(u, t, midY);
      if (i == 0) {
        primaryPath.moveTo(x, y);
      } else {
        primaryPath.lineTo(x, y);
      }
    }

    // Layer A: Soft blurred violet-blue ambient glow ribbon.
    final (glowColors, glowWidth, glowSigma) = switch (level) {
      LearningActivityLevel.calm => (
          [
            const Color(0xFF5B4B9E).withValues(alpha: 0.34),
            const Color(0xFF7C5CFF).withValues(alpha: 0.38),
            const Color(0xFF4F46A5).withValues(alpha: 0.30),
          ],
          3.4,
          5.5,
        ),
      LearningActivityLevel.active => (
          [
            const Color(0xFF7C5CFF).withValues(alpha: 0.50),
            const Color(0xFF818CF8).withValues(alpha: 0.58),
            const Color(0xFF60A5FA).withValues(alpha: 0.48),
          ],
          4.0,
          6.0,
        ),
      LearningActivityLevel.energetic => (
          [
            const Color(0xFF8B5CF6).withValues(alpha: 0.64),
            const Color(0xFF38BDF8).withValues(alpha: 0.72),
            const Color(0xFFC4B5FD).withValues(alpha: 0.62),
          ],
          4.6,
          6.8,
        ),
    };

    final glowPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = glowWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, glowSigma)
      ..shader = LinearGradient(colors: glowColors).createShader(rect);
    canvas.drawPath(primaryPath, glowPaint);

    // Layer B: Ultra-fine starlight-white / pale-violet luminous core line.
    final (coreColors, coreWidth) = switch (level) {
      LearningActivityLevel.calm => (
          [
            const Color(0xFF9F8FE8).withValues(alpha: 0.50),
            const Color(0xFFD8CCFF).withValues(alpha: 0.62),
            const Color(0xFF93C5FD).withValues(alpha: 0.46),
          ],
          1.15,
        ),
      LearningActivityLevel.active => (
          [
            const Color(0xFFC4B5FD).withValues(alpha: 0.78),
            const Color(0xFFF5F3FF).withValues(alpha: 0.88),
            const Color(0xFFBAE6FD).withValues(alpha: 0.76),
          ],
          1.3,
        ),
      LearningActivityLevel.energetic => (
          [
            const Color(0xFFE0F2FE).withValues(alpha: 0.90),
            const Color(0xFFFFFFFF).withValues(alpha: 0.96),
            const Color(0xFF7DD3FC).withValues(alpha: 0.88),
          ],
          1.45,
        ),
    };

    final corePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = coreWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..shader = LinearGradient(colors: coreColors).createShader(rect);
    canvas.drawPath(primaryPath, corePaint);

    // Subtle crest stardust motes (2~4 delicate twinkling starlight specks).
    final dustAnchors = switch (level) {
      LearningActivityLevel.calm => const [0.16, 0.29],
      LearningActivityLevel.active => const [0.13, 0.24, 0.32],
      LearningActivityLevel.energetic => const [0.11, 0.19, 0.27, 0.33],
    };

    for (var i = 0; i < dustAnchors.length; i++) {
      final u = dustAnchors[i];
      final x = u * size.width;
      final y = _primaryY(u, t, midY);
      final crestBoost = ((midY - y) / 14.0).clamp(0.0, 1.0);
      final twinkle = 0.45 +
          0.55 * math.sin(t * math.pi * 2 * (2 + i) + i * 1.7);
      final baseAlpha = switch (level) {
        LearningActivityLevel.calm => 0.32,
        LearningActivityLevel.active => 0.50,
        LearningActivityLevel.energetic => 0.68,
      };
      final alpha = (baseAlpha * twinkle + crestBoost * 0.28).clamp(0.0, 0.96);
      final radius = switch (level) {
        LearningActivityLevel.calm => 1.15,
        LearningActivityLevel.active => 1.35 + crestBoost * 0.45,
        LearningActivityLevel.energetic => 1.55 + crestBoost * 0.65,
      };

      final moteColor = level == LearningActivityLevel.energetic && i.isEven
          ? HakimiColors.starCyan
          : const Color(0xFFF5F3FF);

      canvas.drawCircle(
        Offset(x, y),
        radius * 2.4,
        Paint()
          ..color = moteColor.withValues(alpha: alpha * 0.35)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.0),
      );
      canvas.drawCircle(
        Offset(x, y),
        radius,
        Paint()..color = moteColor.withValues(alpha: alpha),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LearningHeartbeatPainter oldDelegate) {
    return oldDelegate.level != level || oldDelegate.animation != animation;
  }
}

class _HeartbeatPreviewBadge extends StatelessWidget {
  const _HeartbeatPreviewBadge({required this.level});

  final LearningActivityLevel level;

  @override
  Widget build(BuildContext context) {
    final accent = switch (level) {
      LearningActivityLevel.calm => HakimiColors.textSecondary,
      LearningActivityLevel.active => HakimiColors.softLavender,
      LearningActivityLevel.energetic => HakimiColors.starCyan,
    };
    return Container(
      key: const Key('home_heartbeat_preview_badge'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFF141126).withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(
          color: accent.withValues(alpha: 0.36),
          width: 0.8,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 4.5,
            height: 4.5,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: accent,
              boxShadow: [
                BoxShadow(
                  color: accent.withValues(alpha: 0.75),
                  blurRadius: 5,
                ),
              ],
            ),
          ),
          const SizedBox(width: 5),
          Text(
            '音波 · ${level.label}',
            style: TextStyle(
              color: accent.withValues(alpha: 0.94),
              fontSize: 10,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.3,
            ),
          ),
        ],
      ),
    );
  }
}

class _LeftEdgePlanDrawer extends StatelessWidget {
  const _LeftEdgePlanDrawer({
    super.key,
    required this.expandAnimation,
    required this.expandedWidth,
    required this.activePlan,
    required this.completeAnimation,
    required this.onToggle,
    required this.onEdit,
    required this.onComplete,
    required this.onOpenHistory,
  });

  static const double _collapsedHandleWidth = 36.0;
  static const double _expandedHandleWidth = 26.0;
  static const double _minDrawerHeight = 92.0;

  final Animation<double> expandAnimation;
  final double expandedWidth;
  final UserPlan? activePlan;
  final Animation<double> completeAnimation;
  final VoidCallback onToggle;
  final VoidCallback onEdit;
  final VoidCallback? onComplete;
  final VoidCallback onOpenHistory;

  @override
  Widget build(BuildContext context) {
    final hasPlan = activePlan != null && activePlan!.content.trim().isNotEmpty;
    const drawerRadius = BorderRadius.only(
      topRight: Radius.circular(14),
      bottomRight: Radius.circular(14),
    );

    return AnimatedBuilder(
      animation: expandAnimation,
      builder: (context, _) {
        final rawT = expandAnimation.value.clamp(0.0, 1.0);
        final t = Curves.easeOutCubic.transform(rawT);
        final handleWidth =
            lerpDouble(_collapsedHandleWidth, _expandedHandleWidth, t)!;
        final collapsedVisualOpacity = (1.0 - t * 2.2).clamp(0.0, 1.0);
        final expandedContentOpacity = ((t - 0.10) / 0.90).clamp(0.0, 1.0);
        final contentPanelWidth =
            math.max(124.0, expandedWidth - _expandedHandleWidth - 1.0);
        final showExpandedContent = t > 0.005;

        return ClipRRect(
          borderRadius: drawerRadius,
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: drawerRadius,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    const Color(0xFF191430)
                        .withValues(alpha: lerpDouble(0.46, 0.40, t)!),
                    const Color(0xFF0E0E15)
                        .withValues(alpha: lerpDouble(0.28, 0.24, t)!),
                  ],
                ),
                border: Border.all(
                  color: HakimiColors.softLavender
                      .withValues(alpha: lerpDouble(0.14, 0.10, t)!),
                  width: 0.8,
                ),
              ),
              child: Stack(
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      // Left-edge drawer handle: vertical PLAN + `>` when collapsed,
                      // sleek `<` collapse tab when expanded.
                      GestureDetector(
                        key: const Key('home_plan_drawer_handle'),
                        behavior: HitTestBehavior.opaque,
                        onTap: onToggle,
                        child: SizedBox(
                          width: handleWidth,
                          height: _minDrawerHeight,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              if (collapsedVisualOpacity > 0.01)
                                Opacity(
                                  opacity: collapsedVisualOpacity,
                                  child: Padding(
                                    padding: const EdgeInsets.only(left: 2),
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (hasPlan) ...[
                                          Container(
                                            key: const Key(
                                              'home_plan_active_dot',
                                            ),
                                            width: 5.5,
                                            height: 5.5,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: HakimiColors.softLavender,
                                              boxShadow: [
                                                BoxShadow(
                                                  color: HakimiColors
                                                      .primaryPurple
                                                      .withValues(alpha: 0.85),
                                                  blurRadius: 6,
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(height: 5),
                                        ],
                                        for (final ch in const [
                                          'P',
                                          'L',
                                          'A',
                                          'N',
                                        ])
                                          Text(
                                            ch,
                                            style: TextStyle(
                                              color: HakimiColors.textSecondary
                                                  .withValues(alpha: 0.78),
                                              fontSize: 9.2,
                                              fontWeight: FontWeight.w600,
                                              height: 1.06,
                                            ),
                                          ),
                                        const SizedBox(height: 3),
                                        Icon(
                                          Icons.chevron_right_rounded,
                                          size: 13,
                                          color: HakimiColors.softLavender
                                              .withValues(alpha: 0.76),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              if (expandedContentOpacity > 0.01)
                                Opacity(
                                  opacity: expandedContentOpacity,
                                  child: Padding(
                                    padding: const EdgeInsets.only(left: 2),
                                    child: Transform.rotate(
                                      angle: math.pi * t,
                                      child: Icon(
                                        Icons.chevron_right_rounded,
                                        size: 15,
                                        color: HakimiColors.softLavender
                                            .withValues(alpha: 0.78),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      if (showExpandedContent) ...[
                        Container(
                          width: 0.8,
                          height: 58,
                          color: HakimiColors.softLavender
                              .withValues(alpha: 0.14 * t),
                        ),
                        ClipRect(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            widthFactor: t,
                            child: Opacity(
                              opacity: expandedContentOpacity,
                              child: SizedBox(
                                key: const Key('home_plan_card'),
                                width: contentPanelWidth,
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    minHeight: _minDrawerHeight,
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      10,
                                      10,
                                      11,
                                      10,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        // Top meta header: `PLAN` on left, faint `足迹 >` on right.
                                        Row(
                                          children: [
                                            Text(
                                              'PLAN',
                                              style: TextStyle(
                                                color: HakimiColors
                                                    .textSecondary
                                                    .withValues(alpha: 0.68),
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w600,
                                                letterSpacing: 1.6,
                                              ),
                                            ),
                                            const Spacer(),
                                            GestureDetector(
                                              key: const Key(
                                                'home_plan_history_btn',
                                              ),
                                              behavior: HitTestBehavior.opaque,
                                              onTap: onOpenHistory,
                                              child: Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 2,
                                                  vertical: 2,
                                                ),
                                                child: Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    Icon(
                                                      Icons
                                                          .auto_awesome_outlined,
                                                      size: 10.5,
                                                      color: HakimiColors
                                                          .textSecondary
                                                          .withValues(
                                                            alpha: 0.56,
                                                          ),
                                                    ),
                                                    const SizedBox(width: 3),
                                                    Text(
                                                      '足迹 >',
                                                      style: TextStyle(
                                                        color: HakimiColors
                                                            .textSecondary
                                                            .withValues(
                                                              alpha: 0.62,
                                                            ),
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.w500,
                                                        letterSpacing: 0.2,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 8),
                                        // Active single target + hollow 4-point star completion button,
                                        // or quiet placeholder when empty.
                                        if (hasPlan)
                                          Row(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              _HollowFourPointStarButton(
                                                key: const Key(
                                                  'home_plan_complete_btn',
                                                ),
                                                animation: completeAnimation,
                                                onTap: onComplete,
                                              ),
                                              const SizedBox(width: 6),
                                              Expanded(
                                                child: GestureDetector(
                                                  key: const Key(
                                                    'home_plan_content_tap',
                                                  ),
                                                  behavior:
                                                      HitTestBehavior.opaque,
                                                  onTap: onEdit,
                                                  child: Padding(
                                                    padding:
                                                        const EdgeInsets.only(
                                                      top: 1,
                                                    ),
                                                    child: Text(
                                                      activePlan!.content,
                                                      maxLines: 2,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        color: HakimiColors
                                                            .textPrimary
                                                            .withValues(
                                                              alpha: 0.94,
                                                            ),
                                                        fontSize: 13.5,
                                                        fontWeight:
                                                            FontWeight.w500,
                                                        height: 1.4,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          )
                                        else
                                          GestureDetector(
                                            key: const Key(
                                              'home_plan_content_tap',
                                            ),
                                            behavior: HitTestBehavior.opaque,
                                            onTap: onEdit,
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                vertical: 2,
                                              ),
                                              child: Text(
                                                '+ 写下此刻的短期目标...',
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: HakimiColors
                                                      .textSecondary
                                                      .withValues(alpha: 0.48),
                                                  fontSize: 12.5,
                                                  height: 1.4,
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
                        ),
                      ],
                    ],
                  ),
                  // Thin glowing violet accent border anchored flush to the left screen edge.
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: 2.2,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              HakimiColors.softLavender
                                  .withValues(alpha: 0.90),
                              HakimiColors.primaryPurple
                                  .withValues(alpha: 0.34),
                            ],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: HakimiColors.primaryPurple
                                  .withValues(alpha: 0.52),
                              blurRadius: 8,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _HollowFourPointStarButton extends StatelessWidget {
  const _HollowFourPointStarButton({
    super.key,
    required this.animation,
    required this.onTap,
  });

  final Animation<double> animation;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: 24,
        height: 24,
        child: AnimatedBuilder(
          animation: animation,
          builder: (context, _) {
            final p = animation.value.clamp(0.0, 1.0);
            final scale = 1.0 + math.sin(p * math.pi) * 0.34;
            return Transform.scale(
              scale: scale,
              child: CustomPaint(
                painter: _HollowFourPointStarPainter(progress: p),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _HollowFourPointStarPainter extends CustomPainter {
  const _HollowFourPointStarPainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) * 0.40;

    if (progress > 0) {
      final glowAlpha = (math.sin(progress * math.pi) * 0.65).clamp(0.0, 0.7);
      final glowRadius = radius * (1.5 + progress * 0.9);
      final glowPaint = Paint()
        ..shader = RadialGradient(
          colors: [
            HakimiColors.starGold.withValues(alpha: glowAlpha),
            HakimiColors.primaryPurple.withValues(alpha: glowAlpha * 0.6),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: center, radius: glowRadius));
      canvas.drawCircle(center, glowRadius, glowPaint);
    }

    final starPath = buildGeminiFourPointStarPath(center, radius);

    if (progress > 0) {
      final fillAlpha = Curves.easeOut.transform(progress);
      final fillPaint = Paint()
        ..style = PaintingStyle.fill
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            HakimiColors.starCyan.withValues(alpha: fillAlpha),
            HakimiColors.softLavender.withValues(alpha: fillAlpha),
            HakimiColors.starGold.withValues(alpha: fillAlpha),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawPath(starPath, fillPaint);
    }

    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.35
      ..strokeJoin = StrokeJoin.round
      ..color = Color.lerp(
        HakimiColors.softLavender.withValues(alpha: 0.85),
        HakimiColors.starGold,
        progress,
      )!;
    canvas.drawPath(starPath, strokePaint);
  }

  @override
  bool shouldRepaint(covariant _HollowFourPointStarPainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}

class _PlanArchivedUndoBanner extends StatelessWidget {
  const _PlanArchivedUndoBanner({required this.onUndo});

  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('home_plan_undo_banner'),
      padding: const EdgeInsets.fromLTRB(14, 9, 8, 9),
      decoration: BoxDecoration(
        color: HakimiColors.surfaceElevated.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: HakimiColors.borderHighlight,
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const GeminiStarEmblem(size: 15, glowIntensity: 0.85),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              '目标已封存',
              style: TextStyle(
                color: HakimiColors.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          TextButton(
            key: const Key('home_plan_undo_btn'),
            onPressed: onUndo,
            style: TextButton.styleFrom(
              foregroundColor: HakimiColors.softLavender,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text(
              '撤销',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PlanEditorBottomSheet extends StatefulWidget {
  const _PlanEditorBottomSheet({
    required this.initialContent,
    required this.hasExistingPlan,
  });

  final String initialContent;
  final bool hasExistingPlan;

  @override
  State<_PlanEditorBottomSheet> createState() => _PlanEditorBottomSheetState();
}

class _PlanEditorBottomSheetState extends State<_PlanEditorBottomSheet> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialContent);
    _controller.selection = TextSelection.collapsed(
      offset: _controller.text.length,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _controller.text.trim();
    if (trimmed.isEmpty && !widget.hasExistingPlan) {
      Navigator.of(context).pop(null);
      return;
    }
    Navigator.of(context).pop(trimmed);
  }

  @override
  Widget build(BuildContext context) {
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final bottomPadding = MediaQuery.paddingOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: viewInsets.bottom),
      child: Container(
        decoration: BoxDecoration(
          color: HakimiColors.bgDeep.withValues(alpha: 0.98),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          border: const Border(
            top: BorderSide(color: HakimiColors.borderHighlight, width: 1),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.56),
              blurRadius: 32,
              offset: const Offset(0, -10),
            ),
          ],
        ),
        padding: EdgeInsets.fromLTRB(20, 12, 20, 16 + bottomPadding),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: HakimiColors.textMuted.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                const GeminiStarEmblem(size: 16, glowIntensity: 0.8),
                const SizedBox(width: 8),
                Text(
                  widget.hasExistingPlan ? '编辑短期目标' : '写下此刻的短期目标',
                  style: const TextStyle(
                    color: HakimiColors.textPrimary,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(null),
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(
                    Icons.close_rounded,
                    color: HakimiColors.textSecondary,
                    size: 20,
                  ),
                  tooltip: '关闭',
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('plan_editor_input'),
              controller: _controller,
              autofocus: true,
              maxLength: 60,
              minLines: 1,
              maxLines: 2,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              style: const TextStyle(
                color: HakimiColors.textPrimary,
                fontSize: 15,
                height: 1.4,
              ),
              decoration: InputDecoration(
                hintText: '例如：本周攻克四级高频 200 词',
                hintStyle: const TextStyle(
                  color: HakimiColors.textMuted,
                  fontSize: 14,
                ),
                counterStyle: const TextStyle(
                  color: HakimiColors.textMuted,
                  fontSize: 11,
                ),
                filled: true,
                fillColor: HakimiColors.surfaceCard,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 15,
                  vertical: 13,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: const BorderSide(
                    color: HakimiColors.borderSubtle,
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: const BorderSide(
                    color: HakimiColors.borderSubtle,
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: const BorderSide(
                    color: HakimiColors.primaryPurple,
                    width: 1.2,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                if (widget.hasExistingPlan)
                  TextButton(
                    key: const Key('plan_editor_clear_btn'),
                    onPressed: () => Navigator.of(context).pop(''),
                    style: TextButton.styleFrom(
                      foregroundColor: HakimiColors.textMuted,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 10,
                      ),
                    ),
                    child: const Text(
                      '清空目标',
                      style: TextStyle(fontSize: 13),
                    ),
                  ),
                const Spacer(),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(null),
                  style: TextButton.styleFrom(
                    foregroundColor: HakimiColors.textSecondary,
                  ),
                  child: const Text('取消'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const Key('plan_editor_save_btn'),
                  onPressed: _submit,
                  style: FilledButton.styleFrom(
                    backgroundColor: HakimiColors.primaryPurple,
                    foregroundColor: const Color(0xFF120C29),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text(
                    '保存',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
