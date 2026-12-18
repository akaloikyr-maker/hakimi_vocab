import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../services/audio_manager.dart';
import '../theme/app_theme.dart';
import '../utils/app_haptics.dart';

/// Interactive sleeping-cat-on-cat-tree companion widget mounted in the upper-right
/// whitespace of all Learn (Stage 1–3) and Review (Stage 1–3) quiz cards.
///
/// - Idle sleeping state displays [AppThemePack.sleepingCatPath] with a subtle
///   `1.0 -> 1.02` bottom-anchored breathing animation on real devices (paused by
///   default under Flutter test bindings to prevent `pumpAndSettle` loops).
/// - Tapping triggers haptic feedback, [AudioManager.playHissEffect], seamless
///   transition to [AppThemePack.hissingCatPath], a ~350ms horizontal micro-shake,
///   and a minimalist dark speech bubble directly above the cat showing a line
///   from [AppThemePack.catHissLines].
/// - Automatically restores sleeping state after ~1.3s and enforces a 2s tap
///   cooldown.
class SleepingCatWidget extends StatefulWidget {
  const SleepingCatWidget({
    super.key,
    this.width = 78,
    this.height = 98,
    this.enableIdleBreathing,
    this.hissDuration = const Duration(milliseconds: 1300),
    this.cooldownDuration = const Duration(seconds: 2),
    this.onHissTriggered,
    this.onPlayHissEffect,
    this.onPlayVoiceLine,
  });

  static const Key tapTargetKey = Key('sleeping_cat_tap_target');
  static const Key imageKey = Key('sleeping_cat_image');
  static const Key bubbleKey = Key('sleeping_cat_hiss_bubble');

  static const double _bubbleHeadroom = 28;
  static const Duration _breathingCycleDuration = Duration(milliseconds: 2200);
  static const Duration _shakeDuration = Duration(milliseconds: 350);

  final double width;
  final double height;

  /// Overrides automatic idle breathing detection. When `null`, breathing runs
  /// automatically on real devices and pauses under Flutter test bindings.
  final bool? enableIdleBreathing;

  /// Duration before smoothly restoring from hissing back to sleeping.
  final Duration hissDuration;

  /// Anti-spam tap cooldown duration.
  final Duration cooldownDuration;

  /// Optional callback invoked whenever a non-cooled-down tap triggers hissing.
  final VoidCallback? onHissTriggered;

  /// Optional override for playing the theme pack's hiss sound effect.
  final Future<void> Function(AppThemePack pack)? onPlayHissEffect;

  /// Optional override for playing a strictly paired [VoiceLine] clip.
  final Future<void> Function(VoiceLine line, AppThemePack pack)?
      onPlayVoiceLine;

  @override
  State<SleepingCatWidget> createState() => _SleepingCatWidgetState();
}

class _SleepingCatWidgetState extends State<SleepingCatWidget>
    with TickerProviderStateMixin {
  late final AnimationController _breathController;
  late final CurvedAnimation _breathCurve;
  late final AnimationController _shakeController;

  Timer? _restoreTimer;
  Timer? _cooldownTimer;

  bool _isHissing = false;
  bool _inCooldown = false;
  int _lineCursor = 0;
  String _activeLine = '';

  bool get _shouldAnimateIdleBreathing {
    final override = widget.enableIdleBreathing;
    if (override != null) return override;
    return !WidgetsBinding.instance.runtimeType.toString().contains('Test');
  }

  @override
  void initState() {
    super.initState();
    _breathController = AnimationController(
      vsync: this,
      duration: SleepingCatWidget._breathingCycleDuration,
    );
    _breathCurve = CurvedAnimation(
      parent: _breathController,
      curve: Curves.easeInOutSine,
    );
    _shakeController = AnimationController(
      vsync: this,
      duration: SleepingCatWidget._shakeDuration,
    );
    _syncBreathingAnimation();
  }

  @override
  void didUpdateWidget(covariant SleepingCatWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enableIdleBreathing != widget.enableIdleBreathing) {
      _syncBreathingAnimation();
    }
  }

  @override
  void dispose() {
    _restoreTimer?.cancel();
    _cooldownTimer?.cancel();
    _breathCurve.dispose();
    _breathController.dispose();
    _shakeController.dispose();
    super.dispose();
  }

  void _syncBreathingAnimation() {
    if (_shouldAnimateIdleBreathing && !_isHissing) {
      if (!_breathController.isAnimating) {
        _breathController.repeat(reverse: true);
      }
    } else {
      _breathController.stop();
      _breathController.value = 0.0;
    }
  }

  void _handleTap(AppThemePack theme) {
    if (_inCooldown) return;

    final voiceLines = theme.catHissVoiceLines;
    final VoiceLine? selectedLine = voiceLines.isEmpty
        ? null
        : voiceLines[_lineCursor % voiceLines.length];
    final nextLine = selectedLine?.text.trim() ?? '';
    _lineCursor++;

    _inCooldown = true;
    _cooldownTimer?.cancel();
    _cooldownTimer = Timer(widget.cooldownDuration, () {
      _inCooldown = false;
    });

    AppHaptics.selectionClick();
    final playVoice = widget.onPlayVoiceLine;
    final playEffect = widget.onPlayHissEffect;
    if (playVoice != null && selectedLine != null) {
      unawaited(playVoice(selectedLine, theme));
    } else if (playEffect != null) {
      unawaited(playEffect(theme));
    } else if (selectedLine != null) {
      unawaited(
        AudioManager.instance.playVoiceLine(
          selectedLine.id,
          fallbackPack: theme,
        ),
      );
    } else {
      unawaited(AudioManager.instance.playHissEffect(theme));
    }
    widget.onHissTriggered?.call();

    _breathController.stop();
    _breathController.value = 0.0;
    _shakeController.forward(from: 0.0);

    setState(() {
      _isHissing = true;
      _activeLine = nextLine;
    });

    _restoreTimer?.cancel();
    _restoreTimer = Timer(widget.hissDuration, () {
      if (!mounted) return;
      setState(() {
        _isHissing = false;
        _activeLine = '';
      });
      _syncBreathingAnimation();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    final sleepingPath = theme.sleepingCatPath.trim();
    if (sleepingPath.isEmpty) {
      return const SizedBox.shrink();
    }
    final hissingPath = theme.hissingCatPath.trim();
    final activePath =
        (_isHissing && hissingPath.isNotEmpty) ? hissingPath : sleepingPath;

    return SizedBox(
      width: widget.width,
      height: widget.height + SleepingCatWidget._bubbleHeadroom,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.bottomCenter,
        children: [
          // Minimalist dark speech bubble strictly above the cat's head so it
          // avoids the built-in "哈—!" artwork on the left of cat_tree_hiss.png.
          Positioned(
            bottom: widget.height + 4,
            right: 0,
            child: IgnorePointer(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: ScaleTransition(
                    alignment: Alignment.bottomRight,
                    scale: Tween<double>(begin: 0.88, end: 1.0).animate(
                      animation,
                    ),
                    child: child,
                  ),
                ),
                child: (_isHissing && _activeLine.isNotEmpty)
                    ? _CatHissSpeechBubble(
                        key: SleepingCatWidget.bubbleKey,
                        text: _activeLine,
                      )
                    : const SizedBox.shrink(
                        key: ValueKey<String>('sleeping_cat_bubble_empty'),
                      ),
              ),
            ),
          ),
          // Cat tree artwork anchored at bottomCenter so the wooden base stays
          // planted during breathing and never jumps vertically on state switch.
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: widget.height,
            child: GestureDetector(
              key: SleepingCatWidget.tapTargetKey,
              behavior: HitTestBehavior.opaque,
              onTap: () => _handleTap(theme),
              child: AnimatedBuilder(
                animation: Listenable.merge([
                  _breathController,
                  _shakeController,
                ]),
                builder: (context, child) {
                  final shakeT = _shakeController.value;
                  final shakeDx = _isHissing && shakeT > 0.0 && shakeT < 1.0
                      ? math.sin(shakeT * math.pi * 6) * (1.0 - shakeT) * 4.5
                      : 0.0;
                  final breathScale =
                      (!_isHissing && _shouldAnimateIdleBreathing)
                          ? 1.0 + 0.02 * _breathCurve.value
                          : 1.0;

                  return Transform.translate(
                    offset: Offset(shakeDx, 0),
                    child: Transform.scale(
                      alignment: Alignment.bottomCenter,
                      scale: breathScale,
                      child: child,
                    ),
                  );
                },
                child: Image.asset(
                  activePath,
                  key: SleepingCatWidget.imageKey,
                  width: widget.width,
                  height: widget.height,
                  fit: BoxFit.contain,
                  alignment: Alignment.bottomCenter,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Minimalist dark translucent pill bubble displayed directly above the cat.
class _CatHissSpeechBubble extends StatelessWidget {
  const _CatHissSpeechBubble({
    super.key,
    required this.text,
  });

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 154),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
        decoration: BoxDecoration(
          color: theme.surfaceElevated.withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: theme.borderHighlight.withValues(alpha: 0.65),
            width: 0.9,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.36),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Text(
          text,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: theme.textPrimary,
            fontSize: 11,
            fontWeight: FontWeight.w600,
            height: 1.2,
            letterSpacing: 0.15,
          ),
        ),
      ),
    );
  }
}
