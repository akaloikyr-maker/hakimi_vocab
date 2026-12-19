import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'study_companion_widget.dart';

/// Lightweight backwards-compatible proxy for the Learn / Review / focused
/// practice companion widget.
///
/// Preserves the exact public class name, constructor signature, and widget
/// keys of [SleepingCatWidget] while delegating all rendering, idle motion,
/// dual-source image loading, and voice interaction to [StudyCompanionWidget].
class SleepingCatWidget extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return StudyCompanionWidget(
      width: width,
      height: height,
      enableIdleMotion: enableIdleBreathing,
      reactDuration: hissDuration,
      cooldownDuration: cooldownDuration,
      onReactTriggered: onHissTriggered,
      onPlayReactEffect: onPlayHissEffect,
      onPlayVoiceLine: onPlayVoiceLine,
      tapTargetKey: tapTargetKey,
      imageKey: imageKey,
      bubbleKey: bubbleKey,
    );
  }
}
