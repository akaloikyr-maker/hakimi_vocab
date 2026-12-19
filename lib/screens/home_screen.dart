import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../models/user_data_models.dart';
import '../services/audio_manager.dart';
import '../services/vocab_repository.dart';
import '../theme/app_theme.dart';
import '../utils/app_haptics.dart';
import '../widgets/immersive_home_view.dart';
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

  static const List<VoiceLine> tsundereVoiceLines = [
    VoiceLine(
      id: 'home_01',
      text: '哼，才不是特意在等你呢，今天的词量可别想偷懒！',
    ),
    VoiceLine(
      id: 'home_02',
      text: '盯——昨天背过的词还记得几个？快点 Review 吧！',
    ),
    VoiceLine(
      id: 'home_03',
      text: '只是路过顺便提醒你，连签断掉我可不会安慰你哦。',
    ),
    VoiceLine(
      id: 'home_04',
      text: '把今天的新词消灭掉，我就勉为其难夸你一句很厉害。',
    ),
    VoiceLine(
      id: 'home_05',
      text: '别一直戳我啦！有这手速，早多记住五个核心词了！',
    ),
    VoiceLine(
      id: 'home_06',
      text: '星光都亮起来了，不完成 Learn 目标可不许偷偷溜走。',
    ),
    VoiceLine(
      id: 'home_07',
      text: '哼，既然都点亮星芒了，今天也乖乖把词背完吧！',
    ),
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

  String? _precachedThemeId;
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
    final theme = AppThemeScope.of(context);
    if (_precachedThemeId != theme.id) {
      _precachedThemeId = theme.id;
      if (theme.homeTheme.preset != HomeThemePreset.immersiveFullbleed) {
        precacheImage(AssetImage(theme.homeBgOpenPath), context);
        precacheImage(AssetImage(theme.homeBgBlinkPath), context);
      }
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

    final themePack = AppThemeScope.of(context);
    final themeLines = themePack.homeTapVoiceLines;
    final voiceLines =
        themeLines.isNotEmpty ? themeLines : HomeScreen.tsundereVoiceLines;
    var nextIndex = _random.nextInt(voiceLines.length);
    if (nextIndex == _quoteIndex && voiceLines.length > 1) {
      nextIndex = (_quoteIndex + 1) % voiceLines.length;
    }
    final selectedLine = voiceLines[nextIndex];
    unawaited(
      AudioManager.instance.playVoiceLine(
        selectedLine.id,
        fallbackPack: themePack,
      ),
    );

    setState(() {
      _quoteIndex = nextIndex;
      _activeQuote = selectedLine.text;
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
    final theme = AppThemeScope.of(context);
    final total = theme.planPraiseTemplates.length;
    if (total == 0) {
      return '「$display」已完成！';
    }
    var nextIndex = _random.nextInt(total);
    if (nextIndex == _praiseQuoteIndex && total > 1) {
      nextIndex = (_praiseQuoteIndex + 1) % total;
    }
    _praiseQuoteIndex = nextIndex;
    return theme.formatPlanPraise(display, nextIndex);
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
    final theme = AppThemeScope.of(context);
    if (_loading) {
      return ColoredBox(
        color: theme.homeBackdropBase,
        child: Center(
          child: CircularProgressIndicator(
            strokeWidth: 2.2,
            color: theme.accentPrimary,
          ),
        ),
      );
    }

    if (_errorMessage != null || _data == null) {
      return ColoredBox(
        color: theme.homeBackdropBase,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _errorMessage ?? '暂时无法读取学习数据',
                  style: TextStyle(
                    color: theme.textSecondary,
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
    if (theme.homeTheme.preset == HomeThemePreset.immersiveFullbleed) {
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
        child: ColoredBox(
          key: const Key('home_root_backdrop'),
          color: theme.homeBackdropBase,
          child: ImmersiveHomeView(
            theme: ThemeFourModules(
              coreElements: theme.coreElements,
              homeTheme: theme.homeTheme,
              studyWidget: theme.studyWidget,
              checkinAnimation: theme.checkinAnimation,
            ),
            homeTheme: theme.homeTheme,
            coreElements: theme.coreElements,
            fallbackHeroImagePath:
                ThemeImageLoader.isAssetPath(theme.homeBgOpenPath)
                    ? theme.homeBgOpenPath
                    : HomeScreen.homeBgOpenAsset,
            todayCompleted: data.todayLog.newCount,
            dailyTarget: data.dailyNewGoal,
            streakDays: data.checkedInStreak,
            isCheckedInToday: data.isCheckedInToday,
            mascotBubbleText: _bubbleVisible ? _activeQuote : null,
            learnTitle: 'Learn',
            learnSubtitle: '今日待学 ${data.remainingNewTarget} 词',
            reviewTitle: 'Review',
            reviewSubtitle: '今日待复习 ${data.effectiveDueReviewCount} 词',
            planSubtitle: data.activePlan?.content,
            accentColor: theme.accentSoft,
            onTapLearn: _openLearnScreen,
            onTapReview: _openReviewScreen,
            onTapCheckin: () => widget.onReplayUnboxing(data.isCheckedInToday),
            onTapBadge: () => widget.onReplayUnboxing(data.isCheckedInToday),
            onTapPlanDetail: _openPlanEditor,
            onTapMascot: _handleCatTap,
          ),
        ),
      );
    }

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
            key: const Key('home_root_backdrop'),
            color: theme.homeBackdropBase,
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
                            theme.homeBgOpenPath,
                            key: const Key('home_bg_open_image'),
                            fit: bgFit,
                            alignment: bgAlignment,
                            gaplessPlayback: true,
                            filterQuality: FilterQuality.medium,
                            errorBuilder: (context, error, stackTrace) {
                              return ColoredBox(color: theme.homeBackdropBase);
                            },
                          ),
                          Opacity(
                            key: const Key('home_bg_blink_opacity'),
                            opacity: _isBlinking ? 1.0 : 0.0,
                            child: Image.asset(
                              theme.homeBgBlinkPath,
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

                if (theme.homeArtworkTint != null)
                  IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: const Alignment(-0.45, 0.65),
                          radius: 1.15,
                          colors: [
                            theme.homeArtworkTint!,
                            theme.homeArtworkTint!.withValues(alpha: 0.03),
                            Colors.transparent,
                          ],
                          stops: const [0.0, 0.55, 1.0],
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
                            accentColor: theme.accentSoft,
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
                        accentColor: theme.accentSoft,
                        tintColors: theme.homeLearnCardTints,
                        borderColor: theme.homeLearnCardBorder,
                        onTap: _openLearnScreen,
                      ),
                      const SizedBox(height: 14),
                      _FrostedActionCard(
                        key: const Key('home_review_card'),
                        title: 'Review',
                        count: data.effectiveDueReviewCount,
                        countLabel: '今日待复习',
                        accentColor: theme.accentSecondary,
                        tintColors: theme.homeReviewCardTints,
                        borderColor: theme.homeReviewCardBorder,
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
    final theme = AppThemeScope.of(context);
    return Container(
      key: const Key('home_checkin_stats_pill'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: theme.homeStatsPillBg.withValues(alpha: 0.62),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(
          color: theme.accentSoft.withValues(alpha: 0.20),
          width: 0.9,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '已签 $totalDays',
            style: TextStyle(
              color: theme.textPrimary.withValues(alpha: 0.88),
              fontSize: 12,
              fontWeight: FontWeight.w500,
              letterSpacing: 0.3,
            ),
          ),
          Container(
            width: 1,
            height: 10,
            margin: const EdgeInsets.symmetric(horizontal: 9),
            color: theme.accentSoft.withValues(alpha: 0.28),
          ),
          Text(
            '连签 $streakDays',
            style: TextStyle(
              color: theme.accentSoft.withValues(alpha: 0.92),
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
    final theme = AppThemeScope.of(context);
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
                            color: theme.textSecondary.withValues(alpha: 0.92),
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
                            color: theme.textSecondary.withValues(alpha: 0.85),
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
                          color: theme.accentSoft.withValues(alpha: 0.56),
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
    final theme = AppThemeScope.of(context);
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
                theme.homeBubbleTints[0].withValues(alpha: 0.78),
                theme.homeBubbleTints[1].withValues(alpha: 0.70),
              ],
            ),
            border: Border.all(
              color: theme.accentSoft.withValues(alpha: 0.34),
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
                      color: theme.textPrimary.withValues(alpha: 0.94),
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
    required this.accentColor,
  });

  final Offset center;
  final double progress;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    final eased = Curves.easeOutCubic.transform(progress.clamp(0.0, 1.0));
    final fade = (1.0 - progress).clamp(0.0, 1.0);

    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = (1.8 * fade).clamp(0.4, 1.8)
      ..color = accentColor.withValues(alpha: 0.55 * fade);
    canvas.drawCircle(center, 10.0 + eased * 32.0, ringPaint);

    final starPath = buildGeminiFourPointStarPath(
      Offset(center.dx, center.dy - eased * 14.0),
      5.5 * (1.0 - 0.3 * progress),
    );
    canvas.drawPath(
      starPath,
      Paint()..color = accentColor.withValues(alpha: 0.85 * fade),
    );
  }

  @override
  bool shouldRepaint(covariant _CatTapStarRipplePainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.center != center ||
        oldDelegate.accentColor != accentColor;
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
    final theme = AppThemeScope.of(context);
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
            theme: theme,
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
    required this.theme,
  }) : super(repaint: animation);

  final Animation<double> animation;
  final LearningActivityLevel level;
  final AppThemePack theme;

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
            theme.accentSecondary.withValues(alpha: 0.28),
            theme.accentPrimary.withValues(alpha: 0.36),
            theme.accentSecondary.withValues(alpha: 0.26),
          ],
        ).createShader(rect);
      canvas.drawPath(secondaryPath, secondaryGlow);

      final secondaryCore = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.95
        ..strokeCap = StrokeCap.round
        ..color = theme.accentSecondary.withValues(alpha: 0.44);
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

    // Layer A: Soft blurred ambient glow ribbon.
    final (glowColors, glowWidth, glowSigma) = switch (level) {
      LearningActivityLevel.calm => (
          [
            theme.waveCalmGlowColors[0].withValues(alpha: 0.34),
            theme.waveCalmGlowColors[1].withValues(alpha: 0.38),
            theme.waveCalmGlowColors[2].withValues(alpha: 0.30),
          ],
          3.4,
          5.5,
        ),
      LearningActivityLevel.active => (
          [
            theme.waveActiveGlowColors[0].withValues(alpha: 0.50),
            theme.waveActiveGlowColors[1].withValues(alpha: 0.58),
            theme.waveActiveGlowColors[2].withValues(alpha: 0.48),
          ],
          4.0,
          6.0,
        ),
      LearningActivityLevel.energetic => (
          [
            theme.waveEnergeticGlowColors[0].withValues(alpha: 0.64),
            theme.waveEnergeticGlowColors[1].withValues(alpha: 0.72),
            theme.waveEnergeticGlowColors[2].withValues(alpha: 0.62),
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

    // Layer B: Ultra-fine luminous core line.
    final (coreColors, coreWidth) = switch (level) {
      LearningActivityLevel.calm => (
          [
            theme.waveCalmCoreColors[0].withValues(alpha: 0.50),
            theme.waveCalmCoreColors[1].withValues(alpha: 0.62),
            theme.waveCalmCoreColors[2].withValues(alpha: 0.46),
          ],
          1.15,
        ),
      LearningActivityLevel.active => (
          [
            theme.waveActiveCoreColors[0].withValues(alpha: 0.78),
            theme.waveActiveCoreColors[1].withValues(alpha: 0.88),
            theme.waveActiveCoreColors[2].withValues(alpha: 0.76),
          ],
          1.3,
        ),
      LearningActivityLevel.energetic => (
          [
            theme.waveEnergeticCoreColors[0].withValues(alpha: 0.90),
            theme.waveEnergeticCoreColors[1].withValues(alpha: 0.96),
            theme.waveEnergeticCoreColors[2].withValues(alpha: 0.88),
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
          ? theme.accentSecondary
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
    return oldDelegate.level != level ||
        oldDelegate.animation != animation ||
        oldDelegate.theme.id != theme.id;
  }
}

class _HeartbeatPreviewBadge extends StatelessWidget {
  const _HeartbeatPreviewBadge({required this.level});

  final LearningActivityLevel level;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    final accent = switch (level) {
      LearningActivityLevel.calm => theme.textSecondary,
      LearningActivityLevel.active => theme.accentSoft,
      LearningActivityLevel.energetic => theme.accentSecondary,
    };
    return Container(
      key: const Key('home_heartbeat_preview_badge'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: theme.homeStatsPillBg.withValues(alpha: 0.78),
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
    final theme = AppThemeScope.of(context);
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
                    theme.homeDrawerTints[0]
                        .withValues(alpha: lerpDouble(0.46, 0.40, t)!),
                    theme.homeDrawerTints[1]
                        .withValues(alpha: lerpDouble(0.28, 0.24, t)!),
                  ],
                ),
                border: Border.all(
                  color: theme.accentSoft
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
                                              color: theme.accentSoft,
                                              boxShadow: [
                                                BoxShadow(
                                                  color: theme.accentPrimary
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
                                              color: theme.textSecondary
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
                                          color: theme.accentSoft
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
                                        color: theme.accentSoft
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
                          color: theme.accentSoft.withValues(alpha: 0.14 * t),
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
                                                color: theme.textSecondary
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
                                                      color: theme.textSecondary
                                                          .withValues(
                                                            alpha: 0.56,
                                                          ),
                                                    ),
                                                    const SizedBox(width: 3),
                                                    Text(
                                                      '足迹 >',
                                                      style: TextStyle(
                                                        color: theme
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
                                                        color: theme.textPrimary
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
                                                  color: theme.textSecondary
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
                  // Thin glowing accent border anchored flush to the left screen edge.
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
                              theme.accentSoft.withValues(alpha: 0.90),
                              theme.accentPrimary.withValues(alpha: 0.34),
                            ],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: theme.accentPrimary.withValues(alpha: 0.52),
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
    final theme = AppThemeScope.of(context);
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
                painter: _HollowFourPointStarPainter(
                  progress: p,
                  theme: theme,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _HollowFourPointStarPainter extends CustomPainter {
  const _HollowFourPointStarPainter({
    required this.progress,
    required this.theme,
  });

  final double progress;
  final AppThemePack theme;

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
            theme.accentTertiary.withValues(alpha: glowAlpha),
            theme.accentPrimary.withValues(alpha: glowAlpha * 0.6),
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
            theme.accentSecondary.withValues(alpha: fillAlpha),
            theme.accentSoft.withValues(alpha: fillAlpha),
            theme.accentTertiary.withValues(alpha: fillAlpha),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawPath(starPath, fillPaint);
    }

    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.35
      ..strokeJoin = StrokeJoin.round
      ..color = Color.lerp(
        theme.accentSoft.withValues(alpha: 0.85),
        theme.accentTertiary,
        progress,
      )!;
    canvas.drawPath(starPath, strokePaint);
  }

  @override
  bool shouldRepaint(covariant _HollowFourPointStarPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.theme.id != theme.id;
  }
}

class _PlanArchivedUndoBanner extends StatelessWidget {
  const _PlanArchivedUndoBanner({required this.onUndo});

  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return Container(
      key: const Key('home_plan_undo_banner'),
      padding: const EdgeInsets.fromLTRB(14, 9, 8, 9),
      decoration: BoxDecoration(
        color: theme.surfaceElevated.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: theme.borderHighlight,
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
          Expanded(
            child: Text(
              '目标已封存',
              style: TextStyle(
                color: theme.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          TextButton(
            key: const Key('home_plan_undo_btn'),
            onPressed: onUndo,
            style: TextButton.styleFrom(
              foregroundColor: theme.accentSoft,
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
    final theme = AppThemeScope.of(context);
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final bottomPadding = MediaQuery.paddingOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: viewInsets.bottom),
      child: Container(
        decoration: BoxDecoration(
          color: theme.bgDeep.withValues(alpha: 0.98),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          border: Border(
            top: BorderSide(color: theme.borderHighlight, width: 1),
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
                  color: theme.textMuted.withValues(alpha: 0.45),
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
                  style: TextStyle(
                    color: theme.textPrimary,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(null),
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    Icons.close_rounded,
                    color: theme.textSecondary,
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
              style: TextStyle(
                color: theme.textPrimary,
                fontSize: 15,
                height: 1.4,
              ),
              decoration: InputDecoration(
                hintText: '例如：本周攻克四级高频 200 词',
                hintStyle: TextStyle(
                  color: theme.textMuted,
                  fontSize: 14,
                ),
                counterStyle: TextStyle(
                  color: theme.textMuted,
                  fontSize: 11,
                ),
                filled: true,
                fillColor: theme.surfaceCard,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 15,
                  vertical: 13,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: theme.borderSubtle),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: theme.borderSubtle),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(
                    color: theme.accentPrimary,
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
                      foregroundColor: theme.textMuted,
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
                    foregroundColor: theme.textSecondary,
                  ),
                  child: const Text('取消'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const Key('plan_editor_save_btn'),
                  onPressed: _submit,
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.accentPrimary,
                    foregroundColor: theme.onAccentPrimary,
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
