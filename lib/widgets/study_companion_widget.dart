import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../services/audio_manager.dart';
import '../theme/app_theme.dart';
import '../utils/app_haptics.dart';

/// Theme-aware study companion widget mounted in the upper-right whitespace of
/// Learn, Review, and focused practice cards.
///
/// Reads [AppThemePack.studyWidget] (`StudyWidgetConfig`) from the active theme:
/// - Dual-source loads `idleImagePath` and `reactImagePath` via
///   [ThemeImageLoader], gracefully falling back to the theme's default
///   sleeping/hissing companion artwork if unset or unreadable.
/// - Supports [StudyWidgetMotion.breathe] (gentle bottom-anchored scale),
///   [StudyWidgetMotion.float] (gentle vertical levitation), and
///   [StudyWidgetMotion.none] (static).
/// - Preserves the compact footprint, zero extra vertical layout cost,
///   tap-to-react sprite swap, speech bubble, and paired [VoiceLine] audio
///   playback of the original sleeping-cat widget.
class StudyCompanionWidget extends StatefulWidget {
  const StudyCompanionWidget({
    super.key,
    this.width = 78,
    this.height = 98,
    this.enableIdleMotion,
    this.idleMotionOverride,
    this.reactDuration = const Duration(milliseconds: 1300),
    this.cooldownDuration = const Duration(seconds: 2),
    this.onReactTriggered,
    this.onPlayReactEffect,
    this.onPlayVoiceLine,
    this.tapTargetKey = defaultTapTargetKey,
    this.imageKey = defaultImageKey,
    this.bubbleKey = defaultBubbleKey,
  });

  static const Key defaultTapTargetKey = Key('study_companion_tap_target');
  static const Key defaultImageKey = Key('study_companion_image');
  static const Key defaultBubbleKey = Key('study_companion_bubble');

  static const double _bubbleHeadroom = 28;
  static const Duration _idleCycleDuration = Duration(milliseconds: 2200);
  static const Duration _shakeDuration = Duration(milliseconds: 350);

  final double width;
  final double height;

  /// Overrides automatic idle motion detection. When `null`, idle motion runs
  /// automatically on real devices and pauses under Flutter test bindings to
  /// prevent `pumpAndSettle` loops.
  final bool? enableIdleMotion;

  /// Optional explicit override for [StudyWidgetConfig.idleMotion].
  final StudyWidgetMotion? idleMotionOverride;

  /// Duration before smoothly restoring from reactive state back to idle.
  final Duration reactDuration;

  /// Anti-spam tap cooldown duration.
  final Duration cooldownDuration;

  /// Optional callback invoked whenever a non-cooled-down tap triggers a
  /// reaction.
  final VoidCallback? onReactTriggered;

  /// Optional override for playing the theme pack's fallback reaction SFX.
  final Future<void> Function(AppThemePack pack)? onPlayReactEffect;

  /// Optional override for playing a strictly paired [VoiceLine] clip.
  final Future<void> Function(VoiceLine line, AppThemePack pack)?
      onPlayVoiceLine;

  /// Widget key attached to the tap [GestureDetector].
  final Key tapTargetKey;

  /// Widget key attached to the inner [Image] rendered by [ThemeImage].
  final Key imageKey;

  /// Widget key attached to the active speech bubble.
  final Key bubbleKey;

  @override
  State<StudyCompanionWidget> createState() => _StudyCompanionWidgetState();
}

class _StudyCompanionWidgetState extends State<StudyCompanionWidget>
    with TickerProviderStateMixin {
  late final AnimationController _idleController;
  late final CurvedAnimation _idleCurve;
  late final AnimationController _shakeController;

  Timer? _restoreTimer;
  Timer? _cooldownTimer;

  StudyWidgetMotion _activeMotion = StudyWidgetMotion.breathe;
  bool _didSyncDependencies = false;
  bool _isReacting = false;
  bool _inCooldown = false;
  int _lineCursor = 0;
  String _activeLine = '';

  bool get _shouldAnimateIdleMotion {
    if (_activeMotion == StudyWidgetMotion.none) return false;
    final override = widget.enableIdleMotion;
    if (override != null) return override;
    return !WidgetsBinding.instance.runtimeType.toString().contains('Test');
  }

  @override
  void initState() {
    super.initState();
    _idleController = AnimationController(
      vsync: this,
      duration: StudyCompanionWidget._idleCycleDuration,
    );
    _idleCurve = CurvedAnimation(
      parent: _idleController,
      curve: Curves.easeInOutSine,
    );
    _shakeController = AnimationController(
      vsync: this,
      duration: StudyCompanionWidget._shakeDuration,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final resolvedMotion = widget.idleMotionOverride ??
        AppThemeScope.of(context).studyWidget.idleMotion;
    if (!_didSyncDependencies || _activeMotion != resolvedMotion) {
      _didSyncDependencies = true;
      _activeMotion = resolvedMotion;
      _syncIdleMotionAnimation();
    }
  }

  @override
  void didUpdateWidget(covariant StudyCompanionWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enableIdleMotion != widget.enableIdleMotion ||
        oldWidget.idleMotionOverride != widget.idleMotionOverride) {
      _activeMotion = widget.idleMotionOverride ??
          AppThemeScope.of(context).studyWidget.idleMotion;
      _syncIdleMotionAnimation();
    }
  }

  @override
  void dispose() {
    _restoreTimer?.cancel();
    _cooldownTimer?.cancel();
    _idleCurve.dispose();
    _idleController.dispose();
    _shakeController.dispose();
    super.dispose();
  }

  void _syncIdleMotionAnimation() {
    if (_shouldAnimateIdleMotion && !_isReacting) {
      if (!_idleController.isAnimating) {
        _idleController.repeat(reverse: true);
      }
    } else {
      _idleController.stop();
      _idleController.value = 0.0;
    }
  }

  List<VoiceLine> _resolveVoiceLines(AppThemePack theme) {
    final customQuotes = theme.studyWidget.tapQuotes;
    if (customQuotes != null && customQuotes.isNotEmpty) {
      final result = <VoiceLine>[];
      for (final raw in customQuotes) {
        final text = raw.trim();
        if (text.isEmpty) continue;
        final suffix = (result.length + 1).toString().padLeft(2, '0');
        result.add(VoiceLine(id: 'hiss_$suffix', text: text));
      }
      if (result.isNotEmpty) {
        return result;
      }
    }
    return theme.catHissVoiceLines;
  }

  String _resolveFallbackPath({
    required String activePath,
    required String themeDefaultPath,
    required String builtInDefaultPath,
  }) {
    if (themeDefaultPath.isNotEmpty &&
        themeDefaultPath != activePath &&
        (ThemeImageLoader.isAssetPath(themeDefaultPath) ||
            ThemeImageLoader.localFileExistsSync(themeDefaultPath))) {
      return themeDefaultPath;
    }
    if (builtInDefaultPath.isNotEmpty && builtInDefaultPath != activePath) {
      return builtInDefaultPath;
    }
    return '';
  }

  void _handleTap(AppThemePack theme) {
    if (_inCooldown) return;

    final voiceLines = _resolveVoiceLines(theme);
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
    final playEffect = widget.onPlayReactEffect;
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
    widget.onReactTriggered?.call();

    _idleController.stop();
    _idleController.value = 0.0;
    _shakeController.forward(from: 0.0);

    setState(() {
      _isReacting = true;
      _activeLine = nextLine;
    });

    _restoreTimer?.cancel();
    _restoreTimer = Timer(widget.reactDuration, () {
      if (!mounted) return;
      setState(() {
        _isReacting = false;
        _activeLine = '';
      });
      _syncIdleMotionAnimation();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    final studyWidget = theme.studyWidget;

    final defaultIdlePath = theme.sleepingCatPath.trim();
    final defaultReactPath = theme.hissingCatPath.trim();
    final configuredIdlePath = studyWidget.idleImagePath?.trim() ?? '';
    final configuredReactPath = studyWidget.reactImagePath?.trim() ?? '';

    final idlePath =
        configuredIdlePath.isNotEmpty ? configuredIdlePath : defaultIdlePath;
    if (idlePath.isEmpty) {
      return const SizedBox.shrink();
    }

    final reactPath = configuredReactPath.isNotEmpty
        ? configuredReactPath
        : (defaultReactPath.isNotEmpty ? defaultReactPath : idlePath);
    final activePath = _isReacting ? reactPath : idlePath;
    final fallbackPath = _isReacting
        ? _resolveFallbackPath(
            activePath: activePath,
            themeDefaultPath: defaultReactPath.isNotEmpty
                ? defaultReactPath
                : defaultIdlePath,
            builtInDefaultPath: AppThemePacks.geminiStarry.hissingCatPath,
          )
        : _resolveFallbackPath(
            activePath: activePath,
            themeDefaultPath: defaultIdlePath,
            builtInDefaultPath: AppThemePacks.geminiStarry.sleepingCatPath,
          );

    return SizedBox(
      width: widget.width,
      height: widget.height + StudyCompanionWidget._bubbleHeadroom,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.bottomCenter,
        children: [
          // Minimalist dark speech bubble strictly above the companion so it
          // never collides with card content or built-in left artwork.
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
                child: (_isReacting && _activeLine.isNotEmpty)
                    ? _CompanionSpeechBubble(
                        key: widget.bubbleKey,
                        text: _activeLine,
                      )
                    : const SizedBox.shrink(
                        key: ValueKey<String>('study_companion_bubble_empty'),
                      ),
              ),
            ),
          ),
          // Companion artwork anchored at bottomCenter so the base stays
          // planted during breathing and never shifts layout bounds.
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: widget.height,
            child: GestureDetector(
              key: widget.tapTargetKey,
              behavior: HitTestBehavior.opaque,
              onTap: () => _handleTap(theme),
              child: AnimatedBuilder(
                animation: Listenable.merge([
                  _idleController,
                  _shakeController,
                ]),
                builder: (context, child) {
                  final shakeT = _shakeController.value;
                  final shakeDx = _isReacting && shakeT > 0.0 && shakeT < 1.0
                      ? math.sin(shakeT * math.pi * 6) * (1.0 - shakeT) * 4.5
                      : 0.0;
                  final idleT = (!_isReacting && _shouldAnimateIdleMotion)
                      ? _idleCurve.value
                      : 0.0;
                  final floatDy = _activeMotion == StudyWidgetMotion.float
                      ? -4.0 * idleT
                      : 0.0;
                  final breathScale =
                      _activeMotion == StudyWidgetMotion.breathe
                          ? 1.0 + 0.02 * idleT
                          : 1.0;

                  return Transform.translate(
                    offset: Offset(shakeDx, floatDy),
                    child: Transform.scale(
                      alignment: Alignment.bottomCenter,
                      scale: breathScale,
                      child: child,
                    ),
                  );
                },
                child: ThemeImageLoader.build(
                  path: activePath,
                  imageKey: widget.imageKey,
                  fallbackAssetPath:
                      fallbackPath.isNotEmpty ? fallbackPath : null,
                  width: widget.width,
                  height: widget.height,
                  fit: BoxFit.contain,
                  alignment: Alignment.bottomCenter,
                  gaplessPlayback: true,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Minimalist dark translucent pill bubble displayed directly above the
/// study companion.
class _CompanionSpeechBubble extends StatelessWidget {
  const _CompanionSpeechBubble({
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
