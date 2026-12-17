import 'package:flutter/services.dart';

import '../models/user_data_models.dart';

/// Centralized haptic feedback controller synchronized with the user's
/// persisted `hapticEnabled` preference (disabled by default).
abstract final class AppHaptics {
  static bool _enabled = UserPreferences.defaultHapticEnabled;

  /// Current in-memory haptic feedback switch state.
  static bool get enabled => _enabled;

  /// Updates the in-memory haptic switch state to match persisted preferences.
  static void setEnabled(bool enabled) {
    _enabled = enabled;
  }

  /// Triggers a light haptic impact only when [enabled] is `true`.
  static Future<void> lightImpact() async {
    if (!_enabled) return;
    await HapticFeedback.lightImpact();
  }

  /// Triggers a medium haptic impact only when [enabled] is `true`.
  static Future<void> mediumImpact() async {
    if (!_enabled) return;
    await HapticFeedback.mediumImpact();
  }

  /// Triggers a heavy haptic impact only when [enabled] is `true`.
  static Future<void> heavyImpact() async {
    if (!_enabled) return;
    await HapticFeedback.heavyImpact();
  }

  /// Triggers a subtle selection click only when [enabled] is `true`.
  static Future<void> selectionClick() async {
    if (!_enabled) return;
    await HapticFeedback.selectionClick();
  }

  /// Triggers a standard vibration only when [enabled] is `true`.
  static Future<void> vibrate() async {
    if (!_enabled) return;
    await HapticFeedback.vibrate();
  }
}
