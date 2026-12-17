import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

/// Lightweight fullscreen intro video layer with silent background pre-init,
/// near-end callback (1.8s lead), skip control, and automatic fallback.
class IntroVideoLayer extends StatefulWidget {
  const IntroVideoLayer({
    super.key,
    required this.playing,
    required this.onNearEnd,
    required this.onCompleted,
    required this.onFallback,
    this.assetPath = defaultAssetPath,
    this.nearEndLead = const Duration(milliseconds: 1800),
  });

  static const String defaultAssetPath = 'assets/videos/hakimi_intro.mp4';

  final bool playing;
  final VoidCallback onNearEnd;
  final VoidCallback onCompleted;
  final VoidCallback onFallback;
  final String assetPath;
  final Duration nearEndLead;

  @override
  State<IntroVideoLayer> createState() => _IntroVideoLayerState();
}

class _IntroVideoLayerState extends State<IntroVideoLayer> {
  VideoPlayerController? _controller;
  Size _videoSize = Size.zero;
  bool _initialized = false;
  bool _playbackStarted = false;
  bool _nearEndFired = false;
  bool _completedFired = false;
  bool _fallbackFired = false;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    _preinitialize();
  }

  @override
  void didUpdateWidget(covariant IntroVideoLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.playing && !oldWidget.playing) {
      if (_fallbackFired) {
        return;
      }
      if (_initialized) {
        _startPlayback();
      }
    }
  }

  Future<void> _preinitialize() async {
    try {
      final controller = VideoPlayerController.asset(widget.assetPath);
      _controller = controller;
      controller.addListener(_onVideoTick);
      await controller.initialize();
      if (_disposed || !mounted) return;

      await controller.setVolume(0.0);
      await controller.setLooping(false);
      if (_disposed || !mounted) return;

      setState(() {
        _initialized = true;
        _videoSize = controller.value.size;
      });

      if (widget.playing) {
        await _startPlayback();
      }
    } catch (_) {
      _triggerFallback();
    }
  }

  Future<void> _startPlayback() async {
    final controller = _controller;
    if (controller == null ||
        !_initialized ||
        _playbackStarted ||
        _completedFired ||
        _fallbackFired ||
        _disposed) {
      return;
    }
    _playbackStarted = true;
    try {
      await controller.play();
    } catch (_) {
      _triggerFallback();
    }
  }

  void _onVideoTick() {
    final controller = _controller;
    if (controller == null || _disposed || _fallbackFired || _completedFired) {
      return;
    }
    final value = controller.value;
    if (value.hasError) {
      _triggerFallback();
      return;
    }
    if (!value.isInitialized) return;

    if (_videoSize.isEmpty && !value.size.isEmpty && mounted) {
      setState(() {
        _videoSize = value.size;
      });
    }
    if (!_playbackStarted) return;

    final duration = value.duration;
    if (duration <= Duration.zero) return;

    final remaining = duration - value.position;
    if (!_nearEndFired && remaining <= widget.nearEndLead) {
      _nearEndFired = true;
      widget.onNearEnd();
    }

    final reachedEnd = value.isCompleted ||
        (value.position > Duration.zero &&
            remaining <= const Duration(milliseconds: 100));
    if (reachedEnd) {
      _completedFired = true;
      if (!_nearEndFired) {
        _nearEndFired = true;
        widget.onNearEnd();
      }
      widget.onCompleted();
    }
  }

  void _handleSkip() {
    if (_completedFired || _fallbackFired || _disposed) return;
    _completedFired = true;
    final controller = _controller;
    if (controller != null && controller.value.isInitialized) {
      try {
        controller.pause().catchError((Object _) {});
      } catch (_) {}
    }
    widget.onCompleted();
  }

  void _triggerFallback() {
    if (_fallbackFired || _disposed) return;
    _fallbackFired = true;
    Future<void>.microtask(() {
      if (!_disposed && mounted) {
        widget.onFallback();
      }
    });
  }

  @override
  void dispose() {
    _disposed = true;
    final controller = _controller;
    _controller = null;
    if (controller != null) {
      try {
        controller.removeListener(_onVideoTick);
        controller.dispose().catchError((Object _) {});
      } catch (_) {}
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.playing) {
      return const SizedBox.shrink();
    }

    final controller = _controller;
    final renderSize =
        _videoSize.isEmpty ? const Size(1080, 1920) : _videoSize;
    final topInset = MediaQuery.paddingOf(context).top;

    return ColoredBox(
      key: const Key('intro_video_layer'),
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_initialized && controller != null)
            Positioned.fill(
              child: ClipRect(
                child: FittedBox(
                  fit: BoxFit.cover,
                  child: SizedBox(
                    width: renderSize.width,
                    height: renderSize.height,
                    child: VideoPlayer(controller),
                  ),
                ),
              ),
            ),
          Positioned(
            top: topInset + 14,
            right: 18,
            child: GestureDetector(
              key: const Key('intro_video_skip_btn'),
              onTap: _handleSkip,
              behavior: HitTestBehavior.opaque,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.42),
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.24),
                    width: 1,
                  ),
                ),
                child: Text(
                  '跳过',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.88),
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 1.0,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
