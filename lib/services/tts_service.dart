import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';

/// Offline text-to-speech helper for English vocabulary pronunciation.
/// Safely handles missing platform channels so tests and unsupported environments
/// degrade gracefully without throwing.
class TtsService {
  TtsService._();

  static final TtsService instance = TtsService._();

  final FlutterTts _tts = FlutterTts();
  bool _configured = false;

  Future<void> _ensureConfigured() async {
    if (_configured) return;
    try {
      await _tts.setLanguage('en-US');
      await _tts.setSpeechRate(0.46);
      await _tts.setPitch(1.0);
      await _tts.setVolume(1.0);
      _configured = true;
    } on MissingPluginException {
      // Ignored in headless / widget-test environments.
    } on PlatformException {
      // Ignored if TTS engine is unavailable on device.
    }
  }

  /// Speaks [text] using the device's offline TTS engine.
  /// Returns `true` if the command was dispatched successfully.
  Future<bool> speak(String text, {String language = 'en-US'}) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return false;
    try {
      await _ensureConfigured();
      await _tts.stop();
      await _tts.setLanguage(language);
      await _tts.speak(trimmed);
      return true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> stop() async {
    try {
      await _tts.stop();
    } on MissingPluginException {
      // Ignored.
    } on PlatformException {
      // Ignored.
    }
  }
}
