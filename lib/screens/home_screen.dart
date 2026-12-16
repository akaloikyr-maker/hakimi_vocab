import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/vocab_repository.dart';
import '../theme/app_theme.dart';
import '../widgets/offline_dict_sheet.dart';
import 'study_placeholder_screen.dart';

/// Minimalist high-texture dark-night Home screen featuring:
/// - Fullscreen dark-night Hakimi artwork (`home_bg_open.webp`) with seamless
///   zero-jitter double-layer blink (`home_bg_blink.webp`, every 3~6s for 150ms)
/// - Silent downward swipe anywhere on the canvas to summon `offline_dict_sheet`
/// - Top-left lit Gemini icon aligned identically with the unboxing ceremony
///   destination (tap to replay the full unboxing animation)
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
  final VoidCallback onReplayUnboxing;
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

  HomeDashboardData? _data;
  bool _loading = true;
  String? _errorMessage;

  bool _imagesPrecached = false;
  bool _isBlinking = false;
  Timer? _blinkScheduleTimer;
  Timer? _blinkDurationTimer;

  bool _bubbleVisible = false;
  int _quoteIndex = -1;
  String _activeQuote = HomeScreen.tsundereQuotes.first;
  Timer? _bubbleDismissTimer;

  Offset? _lastCatTapPosition;

  bool _dictSheetOpen = false;
  double _pullDownAccum = 0.0;
  bool _pullDownTriggered = false;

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
    _catPulseController.dispose();
    _tapSparkController.dispose();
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
    HapticFeedback.selectionClick();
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

  void _openStudySession(HomeDashboardData data, StudySessionMode mode) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => StudyPlaceholderScreen(
          book: data.currentBook,
          dueReviewCount: data.dueReviewCount,
          dailyNewGoal: data.dailyNewGoal,
          todayNewCount: data.todayLog.newCount,
          remainingNewCount: data.remainingNewTarget,
          mode: mode,
        ),
      ),
    );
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
          final bubbleWidth = (width * 0.49).clamp(168.0, 232.0);
          final cardsBottom = math.max(bottomInset + 94.0, height * 0.135);

          return ColoredBox(
            color: _backdropBase,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Layer 1: Fullscreen dark-night cat artwork + zero-jitter blink.
                RepaintBoundary(
                  child: AnimatedBuilder(
                    animation: _catPulseController,
                    builder: (context, child) {
                      final pulse = math.sin(_catPulseController.value * math.pi);
                      final scale = 1.0 + pulse * 0.013;
                      return Transform.scale(
                        scale: scale,
                        alignment: const Alignment(0.55, 0.15),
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
                        onTap: () =>
                            _openStudySession(data, StudySessionMode.learn),
                      ),
                      const SizedBox(height: 14),
                      _FrostedActionCard(
                        key: const Key('home_review_card'),
                        title: 'Review',
                        count: data.dueReviewCount,
                        countLabel: '今日待复习',
                        accentColor: HakimiColors.starCyan,
                        tintColors: const [
                          Color(0xA81D1B3F),
                          Color(0x90111124),
                        ],
                        borderColor: const Color(0x557DD3FC),
                        onTap: () =>
                            _openStudySession(data, StudySessionMode.review),
                      ),
                    ],
                  ),
                ),

                // Layer 5: Top-left lit Gemini icon (pixel-aligned with ceremony endpoint).
                Positioned(
                  left: GeminiBadgeAnchor.left,
                  top: topInset + GeminiBadgeAnchor.topOffset,
                  width: GeminiBadgeAnchor.hitSize,
                  height: GeminiBadgeAnchor.hitSize,
                  child: GestureDetector(
                    key: const Key('home_gemini_replay_btn'),
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onReplayUnboxing,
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
