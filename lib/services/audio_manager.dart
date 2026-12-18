import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

import '../theme/app_theme_pack.dart';
import '../theme/voice_pack.dart';
import 'tts_service.dart';
import 'voice_pack_manager.dart';

/// Describes how a [AudioManager.playWordAudio] request was fulfilled.
enum WordAudioPlaybackSource {
  /// Played directly from an existing local disk cache MP3 file.
  cache,

  /// Downloaded from the online pronunciation API, persisted to cache, and played.
  network,

  /// Seamlessly fell back to offline [TtsService] due to offline/timeout/error.
  ttsFallback,

  /// Superseded by a newer [AudioManager.playWordAudio] call before playback.
  cancelled,

  /// Ignored because the input text was blank.
  ignored,
}

typedef CacheDirectoryProvider = Future<Directory> Function();
typedef LocalAudioFilePlayer = Future<bool> Function(File file);
typedef TtsSpeakHandler = Future<bool> Function(
  String text, {
  String language,
});
typedef TtsStopHandler = Future<void> Function();
typedef AssetEffectPlayer = Future<bool> Function(String assetPath);

/// Unified audio manager providing:
/// 1. Real-human US/UK word pronunciation via online fetch + atomic local disk
///    cache (`word_audio_cache/<safe_word>_<us|uk>.mp3`), with automatic silent
///    fallback to offline [TtsService] whenever offline, timed out, or errored.
/// 2. Lightweight asset sound-effect playback (`playAssetEffect`,
///    `playHissEffect`, `playHomeTapEffect`) that safely checks bundle presence
///    with an in-memory cache and silently skips missing audio assets.
class AudioManager {
  AudioManager({
    http.Client? httpClient,
    CacheDirectoryProvider? cacheDirectoryProvider,
    LocalAudioFilePlayer? playFileOverride,
    LocalAudioFilePlayer? playVoiceFileOverride,
    TtsSpeakHandler? ttsSpeakOverride,
    TtsStopHandler? ttsStopOverride,
    AssetBundle? assetBundle,
    AssetEffectPlayer? playAssetOverride,
    VoicePackManager? voicePackManager,
    Duration requestTimeout = defaultRequestTimeout,
  })  : _injectedHttpClient = httpClient,
        _cacheDirectoryProvider =
            cacheDirectoryProvider ?? getTemporaryDirectory,
        _filePlayerOverride = playFileOverride,
        _voiceFilePlayerOverride = playVoiceFileOverride,
        _ttsSpeakHandler = ttsSpeakOverride ?? TtsService.instance.speak,
        _ttsStopHandler = ttsStopOverride ?? TtsService.instance.stop,
        _assetBundle = assetBundle ?? rootBundle,
        _assetPlayerOverride = playAssetOverride,
        _voicePackManager = voicePackManager ?? VoicePackManager.instance,
        _fetchTimeout = requestTimeout;

  static final AudioManager instance = AudioManager();

  static const String cacheSubDirName = 'word_audio_cache';
  static const int minValidAudioBytes = 512;
  static const Duration defaultRequestTimeout = Duration(seconds: 3);
  static const int _maxConcurrentEffects = 4;

  final http.Client? _injectedHttpClient;
  final CacheDirectoryProvider _cacheDirectoryProvider;
  final LocalAudioFilePlayer? _filePlayerOverride;
  final LocalAudioFilePlayer? _voiceFilePlayerOverride;
  final TtsSpeakHandler _ttsSpeakHandler;
  final TtsStopHandler _ttsStopHandler;
  final AssetBundle _assetBundle;
  final AssetEffectPlayer? _assetPlayerOverride;
  final VoicePackManager _voicePackManager;
  final Duration _fetchTimeout;

  // Word pronunciation playback state (isolated from short SFX & voice lines).
  int _wordPlaybackToken = 0;
  http.Client? _activeWordHttpClient;
  VideoPlayerController? _wordController;
  VoidCallback? _wordControllerListener;
  Timer? _wordSafetyTimer;

  // Short sound-effect & character voice line state (independent from word audio).
  final Map<String, bool> _assetAvailabilityCache = <String, bool>{};
  final List<_ActiveEffectHandle> _activeEffects = <_ActiveEffectHandle>[];
  int _voiceLineToken = 0;
  _ActiveEffectHandle? _activeVoiceLineHandle;

  /// Maps a TTS language tag (e.g. `'en-US'`, `'en-GB'`) to `isUs`.
  static bool isUsFromLanguage(String language) {
    final normalized = language.trim().toLowerCase();
    if (normalized.contains('gb') || normalized.contains('uk')) {
      return false;
    }
    return true;
  }

  /// Normalizes [word] into a filesystem-safe lowercase stem.
  static String sanitizeWord(String word) {
    final cleaned = word
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    if (cleaned.length <= 64) {
      return cleaned;
    }
    final prefix = cleaned.substring(0, 48).replaceAll(RegExp(r'_+$'), '');
    final hash = _fnv1aHex(word.trim().toLowerCase());
    return '${prefix}_$hash';
  }

  /// Builds the cache file name (`<safe_word>_<us|uk>.mp3`), or empty string
  /// when [word] contains no ASCII alphanumeric characters.
  static String buildCacheFileName(String word, {bool isUs = true}) {
    final safeWord = sanitizeWord(word);
    if (safeWord.isEmpty) return '';
    return '${safeWord}_${isUs ? 'us' : 'uk'}.mp3';
  }

  /// Builds the Youdao pronunciation endpoint URI (`type=2` US, `type=1` UK).
  static Uri buildVoiceUri(String word, {bool isUs = true}) {
    final encoded = Uri.encodeComponent(word.trim());
    final type = isUs ? 2 : 1;
    return Uri.parse(
      'https://dict.youdao.com/dictvoice?audio=$encoded&type=$type',
    );
  }

  /// Plays real-human pronunciation for [word] in US (`isUs: true`) or UK
  /// (`isUs: false`) accent, using disk cache first, online fetch second, and
  /// seamless offline [TtsService] fallback on any failure.
  Future<WordAudioPlaybackSource> playWordAudio(
    String word, {
    bool isUs = true,
  }) async {
    final trimmed = word.trim();
    if (trimmed.isEmpty) {
      return WordAudioPlaybackSource.ignored;
    }

    final token = ++_wordPlaybackToken;
    final ttsLanguage = isUs ? 'en-US' : 'en-GB';

    _cancelActiveWordHttpClient();
    await _disposeWordController();
    await _stopTtsSafely();
    if (!_isCurrentWordToken(token)) {
      return WordAudioPlaybackSource.cancelled;
    }

    final fileName = buildCacheFileName(trimmed, isUs: isUs);
    if (fileName.isEmpty) {
      return _fallbackToTts(trimmed, ttsLanguage, token);
    }

    File? cacheFile;
    Directory? cacheDir;
    try {
      final baseDir = await _cacheDirectoryProvider();
      if (!_isCurrentWordToken(token)) {
        return WordAudioPlaybackSource.cancelled;
      }
      cacheDir = Directory(p.join(baseDir.path, cacheSubDirName));
      cacheFile = File(p.join(cacheDir.path, fileName));
    } catch (_) {
      return _fallbackToTts(trimmed, ttsLanguage, token);
    }

    // 1. Cache hit: play directly from local disk without hitting network.
    var cacheHit = false;
    try {
      cacheHit = await cacheFile.exists() && await cacheFile.length() > 0;
    } catch (_) {
      cacheHit = false;
    }
    if (!_isCurrentWordToken(token)) {
      return WordAudioPlaybackSource.cancelled;
    }
    if (cacheHit) {
      final played = await _playLocalFile(cacheFile, token);
      if (!_isCurrentWordToken(token)) {
        return WordAudioPlaybackSource.cancelled;
      }
      if (played) {
        return WordAudioPlaybackSource.cache;
      }
      return _fallbackToTts(trimmed, ttsLanguage, token);
    }

    // 2. Cache miss: fetch from Youdao with 3s timeout, validate >512B, write atomically.
    final bytes = await _fetchVoiceBytes(trimmed, isUs: isUs, token: token);
    if (!_isCurrentWordToken(token)) {
      return WordAudioPlaybackSource.cancelled;
    }
    if (bytes == null) {
      return _fallbackToTts(trimmed, ttsLanguage, token);
    }

    final saved = await _writeAtomically(
      cacheDir: cacheDir,
      targetFile: cacheFile,
      bytes: bytes,
      token: token,
    );
    if (!_isCurrentWordToken(token)) {
      return WordAudioPlaybackSource.cancelled;
    }
    if (!saved) {
      return _fallbackToTts(trimmed, ttsLanguage, token);
    }

    final played = await _playLocalFile(cacheFile, token);
    if (!_isCurrentWordToken(token)) {
      return WordAudioPlaybackSource.cancelled;
    }
    if (played) {
      return WordAudioPlaybackSource.network;
    }
    return _fallbackToTts(trimmed, ttsLanguage, token);
  }

  /// Checks whether [assetPath] exists in the Flutter asset bundle, caching
  /// the result in memory to avoid repeated bundle lookups.
  Future<bool> hasAsset(String? assetPath) async {
    final normalized = assetPath?.trim() ?? '';
    if (normalized.isEmpty) return false;

    final cached = _assetAvailabilityCache[normalized];
    if (cached != null) return cached;

    var exists = false;
    try {
      final data = await _assetBundle.load(normalized);
      exists = data.lengthInBytes > 0;
    } catch (_) {
      exists = false;
    }
    _assetAvailabilityCache[normalized] = exists;
    return exists;
  }

  /// Plays a short bundled sound effect at [assetPath] using an isolated
  /// [VideoPlayerController.asset] that auto-disposes after completion.
  /// Silently returns `false` without throwing or logging if the asset is absent.
  Future<bool> playAssetEffect(String? assetPath) async {
    final normalized = assetPath?.trim() ?? '';
    if (normalized.isEmpty) return false;

    final exists = await hasAsset(normalized);
    if (!exists) return false;

    final override = _assetPlayerOverride;
    if (override != null) {
      try {
        return await override(normalized);
      } catch (_) {
        return false;
      }
    }

    return _playAssetWithVideoPlayer(normalized);
  }

  /// Convenience wrapper playing the active theme pack's hissing effect.
  Future<bool> playHissEffect(AppThemePack pack) {
    return playAssetEffect(pack.hissAudioPath);
  }

  /// Convenience wrapper playing the active theme pack's home tap effect.
  Future<bool> playHomeTapEffect(AppThemePack pack) {
    return playAssetEffect(pack.homeTapAudioPath);
  }

  /// Plays a character voice line bound 1:1 to [voiceId] (e.g. `'home_01'`,
  /// `'hiss_01'`, `'cheer_01'`).
  ///
  /// 1. Looks up `<voiceId>.mp3` / `.wav` / `.m4a` in the active [VoicePackManager]
  ///    pack directory and plays it with an isolated auto-disposing
  ///    [VideoPlayerController.file].
  /// 2. On miss (or silent default pack), if [voiceId] starts with `hiss_` or
  ///    `home_` and [fallbackPack] is provided, silently falls back to the
  ///    theme pack's short asset SFX.
  /// 3. Never throws when audio is absent; silently returns `false`.
  Future<bool> playVoiceLine(
    String voiceId, {
    AppThemePack? fallbackPack,
  }) async {
    final normalizedId = voiceId.trim().toLowerCase();
    if (normalizedId.isEmpty) return false;

    final localFile = await _voicePackManager.resolveVoiceFile(normalizedId);
    if (localFile != null) {
      final played = await _playVoiceLineFile(localFile);
      if (played) return true;
    }

    if (fallbackPack != null) {
      if (normalizedId.startsWith('hiss_')) {
        return playHissEffect(fallbackPack);
      }
      if (normalizedId.startsWith('home_')) {
        return playHomeTapEffect(fallbackPack);
      }
    }
    return false;
  }

  /// Previews the specified [packId] by playing its first available audio clip
  /// (or the active theme's short home-tap SFX for [VoicePacks.defaultSilentId]).
  Future<bool> previewVoicePack(
    String packId, {
    AppThemePack? fallbackPack,
  }) async {
    final normalized = packId.trim();
    if (normalized.isEmpty || normalized == VoicePacks.defaultSilentId) {
      if (fallbackPack != null) {
        return playHomeTapEffect(fallbackPack);
      }
      return false;
    }

    final firstAudio = await _voicePackManager.findFirstAvailableAudioFile(
      normalized,
    );
    if (firstAudio == null) return false;
    return _playVoiceLineFile(firstAudio);
  }

  /// Stops any currently playing character voice line without affecting word audio.
  Future<void> stopVoiceLine() async {
    _voiceLineToken++;
    final active = _activeVoiceLineHandle;
    _activeVoiceLineHandle = null;
    if (active != null) {
      await active.releaseImmediate();
    }
  }

  /// Stops any active word pronunciation request/player without affecting SFX.
  Future<void> stopWordAudio() async {
    _wordPlaybackToken++;
    _cancelActiveWordHttpClient();
    await _disposeWordController();
    await _stopTtsSafely();
  }

  /// Releases all active audio controllers and cancels pending requests.
  Future<void> dispose() async {
    await stopWordAudio();
    await stopVoiceLine();
    final effects = List<_ActiveEffectHandle>.of(_activeEffects);
    _activeEffects.clear();
    for (final handle in effects) {
      await handle.releaseImmediate();
    }
  }

  /// Clears the in-memory asset existence cache (intended for unit tests).
  @visibleForTesting
  void clearAssetAvailabilityCache() {
    _assetAvailabilityCache.clear();
  }

  bool _isCurrentWordToken(int token) => token == _wordPlaybackToken;

  void _cancelActiveWordHttpClient() {
    final client = _activeWordHttpClient;
    _activeWordHttpClient = null;
    if (client != null) {
      try {
        client.close();
      } catch (_) {
        // Ignore close errors.
      }
    }
  }

  Future<Uint8List?> _fetchVoiceBytes(
    String word, {
    required bool isUs,
    required int token,
  }) async {
    final uri = buildVoiceUri(word, isUs: isUs);
    final injected = _injectedHttpClient;
    final client = injected ?? http.Client();
    if (injected == null) {
      _activeWordHttpClient = client;
    }

    try {
      final response = await client.get(uri).timeout(_fetchTimeout);
      if (!_isCurrentWordToken(token)) return null;
      if (response.statusCode != 200) return null;
      final bytes = response.bodyBytes;
      if (bytes.length <= minValidAudioBytes) return null;
      return bytes;
    } catch (_) {
      return null;
    } finally {
      if (injected == null) {
        if (identical(_activeWordHttpClient, client)) {
          _activeWordHttpClient = null;
        }
        try {
          client.close();
        } catch (_) {
          // Ignore close errors.
        }
      }
    }
  }

  Future<bool> _writeAtomically({
    required Directory cacheDir,
    required File targetFile,
    required Uint8List bytes,
    required int token,
  }) async {
    final tmpFile = File('${targetFile.path}.$token.tmp');
    try {
      await cacheDir.create(recursive: true);
      await tmpFile.writeAsBytes(bytes, flush: true);
      await tmpFile.rename(targetFile.path);
      return true;
    } catch (_) {
      await _safeDeleteFile(tmpFile);
      return false;
    }
  }

  Future<bool> _playLocalFile(File file, int token) async {
    final override = _filePlayerOverride;
    if (override != null) {
      try {
        return await override(file);
      } catch (_) {
        return false;
      }
    }
    return _playFileWithVideoPlayer(file, token);
  }

  Future<bool> _playFileWithVideoPlayer(File file, int token) async {
    VideoPlayerController? controller;
    try {
      controller = VideoPlayerController.file(
        file,
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
      await controller.initialize();
      if (!_isCurrentWordToken(token)) {
        await _disposeControllerSafely(controller);
        return false;
      }

      await controller.setLooping(false);
      await controller.setVolume(1.0);
      if (!_isCurrentWordToken(token)) {
        await _disposeControllerSafely(controller);
        return false;
      }

      final activeController = controller;
      void onTick() {
        if (!identical(_wordController, activeController)) return;
        final value = activeController.value;
        if (value.hasError ||
            value.isCompleted ||
            (value.isInitialized &&
                value.duration > Duration.zero &&
                value.position >= value.duration)) {
          _detachAndScheduleWordControllerDispose(activeController);
        }
      }

      _wordController = activeController;
      _wordControllerListener = onTick;
      activeController.addListener(onTick);

      final duration = activeController.value.duration;
      final maxLifetime =
          (duration > Duration.zero ? duration : const Duration(seconds: 6)) +
              const Duration(seconds: 2);
      _wordSafetyTimer?.cancel();
      _wordSafetyTimer = Timer(maxLifetime, () {
        if (identical(_wordController, activeController)) {
          _detachAndScheduleWordControllerDispose(activeController);
        }
      });

      await activeController.play();
      if (!_isCurrentWordToken(token)) {
        if (identical(_wordController, activeController)) {
          await _disposeWordController();
        }
        return false;
      }
      return true;
    } catch (_) {
      if (controller != null) {
        if (identical(_wordController, controller)) {
          await _disposeWordController();
        } else {
          await _disposeControllerSafely(controller);
        }
      }
      return false;
    }
  }

  void _detachAndScheduleWordControllerDispose(
    VideoPlayerController controller,
  ) {
    if (!identical(_wordController, controller)) return;
    final listener = _wordControllerListener;
    _wordController = null;
    _wordControllerListener = null;
    _wordSafetyTimer?.cancel();
    _wordSafetyTimer = null;

    if (listener != null) {
      try {
        controller.removeListener(listener);
      } catch (_) {
        // Ignore listener removal errors.
      }
    }
    Future<void>.microtask(() => _disposeControllerSafely(controller));
  }

  Future<void> _disposeWordController() async {
    final controller = _wordController;
    final listener = _wordControllerListener;
    _wordController = null;
    _wordControllerListener = null;
    _wordSafetyTimer?.cancel();
    _wordSafetyTimer = null;

    if (controller != null) {
      if (listener != null) {
        try {
          controller.removeListener(listener);
        } catch (_) {
          // Ignore listener removal errors.
        }
      }
      await _disposeControllerSafely(controller);
    }
  }

  Future<bool> _playVoiceLineFile(File file) async {
    final token = ++_voiceLineToken;
    final previous = _activeVoiceLineHandle;
    _activeVoiceLineHandle = null;
    if (previous != null) {
      await previous.releaseImmediate();
    }
    if (token != _voiceLineToken) return false;

    final override = _voiceFilePlayerOverride;
    if (override != null) {
      try {
        return await override(file);
      } catch (_) {
        return false;
      }
    }

    VideoPlayerController? controller;
    _ActiveEffectHandle? handle;
    try {
      controller = VideoPlayerController.file(
        file,
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
      await controller.initialize();
      if (token != _voiceLineToken) {
        await _disposeControllerSafely(controller);
        return false;
      }

      await controller.setLooping(false);
      await controller.setVolume(1.0);
      if (token != _voiceLineToken) {
        await _disposeControllerSafely(controller);
        return false;
      }

      final activeController = controller;
      handle = _ActiveEffectHandle(
        controller: activeController,
        onRemoved: (item) {
          if (identical(_activeVoiceLineHandle, item)) {
            _activeVoiceLineHandle = null;
          }
        },
      );
      _activeVoiceLineHandle = handle;
      handle.attachCompletionLifecycle(
        defaultFallbackDuration: const Duration(seconds: 12),
      );

      await activeController.play();
      if (token != _voiceLineToken) {
        if (identical(_activeVoiceLineHandle, handle)) {
          _activeVoiceLineHandle = null;
        }
        await handle.releaseImmediate();
        return false;
      }
      return true;
    } catch (_) {
      if (handle != null) {
        await handle.releaseImmediate();
      } else if (controller != null) {
        await _disposeControllerSafely(controller);
      }
      return false;
    }
  }

  Future<bool> _playAssetWithVideoPlayer(String assetPath) async {
    while (_activeEffects.length >= _maxConcurrentEffects) {
      final oldest = _activeEffects.removeAt(0);
      unawaited(oldest.releaseImmediate());
    }

    VideoPlayerController? controller;
    _ActiveEffectHandle? handle;
    try {
      controller = VideoPlayerController.asset(
        assetPath,
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
      await controller.initialize();
      await controller.setLooping(false);
      await controller.setVolume(1.0);

      final activeController = controller;
      handle = _ActiveEffectHandle(
        controller: activeController,
        onRemoved: (item) => _activeEffects.remove(item),
      );
      _activeEffects.add(handle);
      handle.attachCompletionLifecycle();

      await activeController.play();
      return true;
    } catch (_) {
      if (handle != null) {
        await handle.releaseImmediate();
      } else if (controller != null) {
        await _disposeControllerSafely(controller);
      }
      return false;
    }
  }

  Future<WordAudioPlaybackSource> _fallbackToTts(
    String text,
    String language,
    int token,
  ) async {
    if (!_isCurrentWordToken(token)) {
      return WordAudioPlaybackSource.cancelled;
    }
    try {
      await _ttsSpeakHandler(text, language: language);
    } catch (_) {
      // Silently ignore TTS plugin errors in unsupported environments.
    }
    if (!_isCurrentWordToken(token)) {
      return WordAudioPlaybackSource.cancelled;
    }
    return WordAudioPlaybackSource.ttsFallback;
  }

  Future<void> _stopTtsSafely() async {
    try {
      await _ttsStopHandler();
    } catch (_) {
      // Ignore TTS stop errors in headless/test environments.
    }
  }

  static Future<void> _disposeControllerSafely(
    VideoPlayerController controller,
  ) async {
    try {
      await controller.dispose();
    } catch (_) {
      // Ignore disposal errors from already-torn-down platform controllers.
    }
  }

  static Future<void> _safeDeleteFile(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Best-effort cleanup only.
    }
  }

  static String _fnv1aHex(String input) {
    var hash = 0x811c9dc5;
    for (final unit in input.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }
}

/// Manages auto-disposal lifecycle for a single isolated asset SFX controller.
class _ActiveEffectHandle {
  _ActiveEffectHandle({
    required this.controller,
    required this.onRemoved,
  });

  final VideoPlayerController controller;
  final void Function(_ActiveEffectHandle handle) onRemoved;

  VoidCallback? _listener;
  Timer? _safetyTimer;
  bool _released = false;

  void attachCompletionLifecycle({
    Duration defaultFallbackDuration = const Duration(seconds: 5),
  }) {
    void onTick() {
      if (_released) return;
      final value = controller.value;
      if (value.hasError ||
          value.isCompleted ||
          (value.isInitialized &&
              value.duration > Duration.zero &&
              value.position >= value.duration)) {
        _scheduleRelease();
      }
    }

    _listener = onTick;
    controller.addListener(onTick);

    final duration = controller.value.duration;
    final maxLifetime =
        (duration > Duration.zero ? duration : defaultFallbackDuration) +
            const Duration(seconds: 2);
    _safetyTimer = Timer(maxLifetime, _scheduleRelease);
  }

  void _scheduleRelease() {
    if (_released) return;
    _released = true;
    _detachSync();
    Future<void>.microtask(
      () => AudioManager._disposeControllerSafely(controller),
    );
  }

  Future<void> releaseImmediate() async {
    if (_released) return;
    _released = true;
    _detachSync();
    await AudioManager._disposeControllerSafely(controller);
  }

  void _detachSync() {
    _safetyTimer?.cancel();
    _safetyTimer = null;
    final listener = _listener;
    _listener = null;
    if (listener != null) {
      try {
        controller.removeListener(listener);
      } catch (_) {
        // Ignore listener detach errors.
      }
    }
    onRemoved(this);
  }
}
