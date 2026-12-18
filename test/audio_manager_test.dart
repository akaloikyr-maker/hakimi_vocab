import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hakimi_vocab/services/audio_manager.dart';
import 'package:hakimi_vocab/theme/app_theme_pack.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

class _FakeAssetBundle extends CachingAssetBundle {
  _FakeAssetBundle(this._assets);

  final Map<String, Uint8List> _assets;
  final Map<String, int> loadCounts = <String, int>{};

  @override
  Future<ByteData> load(String key) async {
    loadCounts[key] = (loadCounts[key] ?? 0) + 1;
    final bytes = _assets[key];
    if (bytes == null) {
      throw FlutterError('Unable to load asset: "$key".');
    }
    return ByteData.sublistView(bytes);
  }
}

void main() {
  late Directory tempRoot;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('hakimi_audio_test_');
  });

  tearDown(() async {
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  group('AudioManager.playWordAudio — cache hit', () {
    test('plays cached local MP3 directly without issuing network requests', () async {
      final cacheDir = Directory(
        p.join(tempRoot.path, AudioManager.cacheSubDirName),
      );
      await cacheDir.create(recursive: true);

      final usFile = File(p.join(cacheDir.path, 'resilient_us.mp3'));
      final ukFile = File(p.join(cacheDir.path, 'resilient_uk.mp3'));
      await usFile.writeAsBytes(Uint8List.fromList(List<int>.filled(1024, 0x41)));
      await ukFile.writeAsBytes(Uint8List.fromList(List<int>.filled(1024, 0x42)));

      var networkRequests = 0;
      final playedPaths = <String>[];
      final ttsCalls = <(String, String)>[];

      final client = MockClient((request) async {
        networkRequests++;
        return http.Response('unexpected', 500);
      });

      final manager = AudioManager(
        httpClient: client,
        cacheDirectoryProvider: () async => tempRoot,
        playFileOverride: (file) async {
          playedPaths.add(file.path);
          return true;
        },
        ttsSpeakOverride: (text, {String language = 'en-US'}) async {
          ttsCalls.add((text, language));
          return true;
        },
        ttsStopOverride: () async {},
      );

      final usResult = await manager.playWordAudio('Resilient!', isUs: true);
      final ukResult = await manager.playWordAudio('resilient', isUs: false);

      expect(usResult, WordAudioPlaybackSource.cache);
      expect(ukResult, WordAudioPlaybackSource.cache);
      expect(networkRequests, 0);
      expect(playedPaths, [usFile.path, ukFile.path]);
      expect(ttsCalls, isEmpty);

      await manager.dispose();
    });
  });

  group('AudioManager.playWordAudio — cache miss & atomic write', () {
    test('fetches US/UK MP3 from Youdao, atomically persists to cache, and plays', () async {
      final requestedUris = <Uri>[];
      final playedPaths = <String>[];
      final ttsCalls = <(String, String)>[];
      final fakeMp3Bytes = Uint8List.fromList(
        List<int>.generate(1024, (i) => (i + 7) % 256),
      );

      final client = MockClient((request) async {
        requestedUris.add(request.url);
        return http.Response.bytes(fakeMp3Bytes, 200);
      });

      final manager = AudioManager(
        httpClient: client,
        cacheDirectoryProvider: () async => tempRoot,
        playFileOverride: (file) async {
          playedPaths.add(file.path);
          return true;
        },
        ttsSpeakOverride: (text, {String language = 'en-US'}) async {
          ttsCalls.add((text, language));
          return true;
        },
        ttsStopOverride: () async {},
      );

      final firstUs = await manager.playWordAudio('Well-Known', isUs: true);
      final firstUk = await manager.playWordAudio('abandon', isUs: false);

      expect(firstUs, WordAudioPlaybackSource.network);
      expect(firstUk, WordAudioPlaybackSource.network);
      expect(requestedUris, [
        Uri.parse('https://dict.youdao.com/dictvoice?audio=Well-Known&type=2'),
        Uri.parse('https://dict.youdao.com/dictvoice?audio=abandon&type=1'),
      ]);

      final cacheDir = Directory(
        p.join(tempRoot.path, AudioManager.cacheSubDirName),
      );
      final usFile = File(p.join(cacheDir.path, 'well_known_us.mp3'));
      final ukFile = File(p.join(cacheDir.path, 'abandon_uk.mp3'));

      expect(await usFile.exists(), isTrue);
      expect(await ukFile.exists(), isTrue);
      expect(await usFile.readAsBytes(), fakeMp3Bytes);
      expect(await ukFile.readAsBytes(), fakeMp3Bytes);

      // Verify atomic rename left zero stray .tmp files behind.
      final entries = await cacheDir.list().toList();
      expect(
        entries.where((e) => e.path.endsWith('.tmp')),
        isEmpty,
      );

      expect(playedPaths, [usFile.path, ukFile.path]);
      expect(ttsCalls, isEmpty);

      // Subsequent call hits disk cache without another HTTP request.
      final secondUs = await manager.playWordAudio('well-known', isUs: true);
      expect(secondUs, WordAudioPlaybackSource.cache);
      expect(requestedUris.length, 2);

      await manager.dispose();
    });

    test('rapid consecutive taps cancel superseded in-flight request via token', () async {
      final slowCompleter = Completer<http.Response>();
      final playedPaths = <String>[];
      final ttsCalls = <(String, String)>[];
      final validBytes = Uint8List.fromList(List<int>.filled(800, 0x55));

      final client = MockClient((request) async {
        if (request.url.queryParameters['audio'] == 'first') {
          return slowCompleter.future;
        }
        return http.Response.bytes(validBytes, 200);
      });

      final manager = AudioManager(
        httpClient: client,
        cacheDirectoryProvider: () async => tempRoot,
        playFileOverride: (file) async {
          playedPaths.add(file.path);
          return true;
        },
        ttsSpeakOverride: (text, {String language = 'en-US'}) async {
          ttsCalls.add((text, language));
          return true;
        },
        ttsStopOverride: () async {},
      );

      final firstFuture = manager.playWordAudio('first', isUs: true);
      final secondResult = await manager.playWordAudio('second', isUs: false);
      slowCompleter.complete(http.Response.bytes(validBytes, 200));
      final firstResult = await firstFuture;

      expect(secondResult, WordAudioPlaybackSource.network);
      expect(firstResult, WordAudioPlaybackSource.cancelled);
      expect(playedPaths.length, 1);
      expect(p.basename(playedPaths.single), 'second_uk.mp3');
      expect(ttsCalls, isEmpty);

      await manager.dispose();
    });
  });

  group('AudioManager.playWordAudio — offline / timeout / invalid data fallback to TTS', () {
    test('falls back to TTS on SocketException (offline)', () async {
      final ttsCalls = <(String, String)>[];
      final client = MockClient((_) async {
        throw const SocketException('Network is unreachable');
      });

      final manager = AudioManager(
        httpClient: client,
        cacheDirectoryProvider: () async => tempRoot,
        playFileOverride: (_) async => true,
        ttsSpeakOverride: (text, {String language = 'en-US'}) async {
          ttsCalls.add((text, language));
          return true;
        },
        ttsStopOverride: () async {},
      );

      final result = await manager.playWordAudio('serendipity', isUs: true);

      expect(result, WordAudioPlaybackSource.ttsFallback);
      expect(ttsCalls, [('serendipity', 'en-US')]);

      final cacheFile = File(
        p.join(tempRoot.path, AudioManager.cacheSubDirName, 'serendipity_us.mp3'),
      );
      expect(await cacheFile.exists(), isFalse);

      await manager.dispose();
    });

    test('falls back to TTS with UK accent on request timeout', () async {
      final ttsCalls = <(String, String)>[];
      final client = MockClient((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 120));
        return http.Response.bytes(Uint8List(1024), 200);
      });

      final manager = AudioManager(
        httpClient: client,
        cacheDirectoryProvider: () async => tempRoot,
        requestTimeout: const Duration(milliseconds: 30),
        playFileOverride: (_) async => true,
        ttsSpeakOverride: (text, {String language = 'en-US'}) async {
          ttsCalls.add((text, language));
          return true;
        },
        ttsStopOverride: () async {},
      );

      final result = await manager.playWordAudio('eloquent', isUs: false);

      expect(result, WordAudioPlaybackSource.ttsFallback);
      expect(ttsCalls, [('eloquent', 'en-GB')]);

      await manager.dispose();
    });

    test('falls back to TTS on non-200 HTTP status or payload <= 512 bytes', () async {
      final ttsCalls = <(String, String)>[];
      final client = MockClient((request) async {
        final audio = request.url.queryParameters['audio'];
        if (audio == 'notfound') {
          return http.Response('Not Found', 404);
        }
        // Exactly 512 bytes is invalid (must be strictly > 512 bytes).
        return http.Response.bytes(Uint8List(512), 200);
      });

      final manager = AudioManager(
        httpClient: client,
        cacheDirectoryProvider: () async => tempRoot,
        playFileOverride: (_) async => true,
        ttsSpeakOverride: (text, {String language = 'en-US'}) async {
          ttsCalls.add((text, language));
          return true;
        },
        ttsStopOverride: () async {},
      );

      final r404 = await manager.playWordAudio('notfound', isUs: true);
      final rTiny = await manager.playWordAudio('tiny', isUs: false);

      expect(r404, WordAudioPlaybackSource.ttsFallback);
      expect(rTiny, WordAudioPlaybackSource.ttsFallback);
      expect(ttsCalls, [
        ('notfound', 'en-US'),
        ('tiny', 'en-GB'),
      ]);

      final tinyFile = File(
        p.join(tempRoot.path, AudioManager.cacheSubDirName, 'tiny_uk.mp3'),
      );
      expect(await tinyFile.exists(), isFalse);

      await manager.dispose();
    });

    test('falls back to TTS when local player fails on cached file', () async {
      final cacheDir = Directory(
        p.join(tempRoot.path, AudioManager.cacheSubDirName),
      );
      await cacheDir.create(recursive: true);
      final cached = File(p.join(cacheDir.path, 'broken_us.mp3'));
      await cached.writeAsBytes(Uint8List(1024));

      final ttsCalls = <(String, String)>[];
      final manager = AudioManager(
        httpClient: MockClient((_) async => http.Response('unused', 500)),
        cacheDirectoryProvider: () async => tempRoot,
        playFileOverride: (_) async => throw StateError('decoder failed'),
        ttsSpeakOverride: (text, {String language = 'en-US'}) async {
          ttsCalls.add((text, language));
          return true;
        },
        ttsStopOverride: () async {},
      );

      final result = await manager.playWordAudio('broken', isUs: true);

      expect(result, WordAudioPlaybackSource.ttsFallback);
      expect(ttsCalls, [('broken', 'en-US')]);

      await manager.dispose();
    });
  });

  group('AudioManager short sound effects — silent skip & caching', () {
    test('silently skips missing hiss.mp3 and meow.mp3 without throwing and caches probe', () async {
      final bundle = _FakeAssetBundle(const <String, Uint8List>{});
      final playedAssets = <String>[];

      final manager = AudioManager(
        assetBundle: bundle,
        playAssetOverride: (path) async {
          playedAssets.add(path);
          return true;
        },
      );

      // Missing files should silently return false without throwing.
      expect(
        await manager.playHissEffect(AppThemePacks.geminiStarry),
        isFalse,
      );
      expect(
        await manager.playHomeTapEffect(AppThemePacks.geminiStarry),
        isFalse,
      );
      expect(await manager.playAssetEffect(null), isFalse);
      expect(await manager.playAssetEffect('   '), isFalse);

      // Second invocation must reuse in-memory cache rather than re-probing bundle.
      expect(
        await manager.playHissEffect(AppThemePacks.geminiStarry),
        isFalse,
      );
      expect(
        await manager.playHomeTapEffect(AppThemePacks.geminiStarry),
        isFalse,
      );

      expect(playedAssets, isEmpty);
      expect(bundle.loadCounts[AppThemePacks.geminiStarry.hissAudioPath], 1);
      expect(bundle.loadCounts[AppThemePacks.geminiStarry.homeTapAudioPath], 1);

      await manager.dispose();
    });

    test('plays bundled hiss.mp3 and meow.mp3 when assets exist', () async {
      final bundle = _FakeAssetBundle(<String, Uint8List>{
        AppThemePacks.geminiStarry.hissAudioPath:
            Uint8List.fromList(List<int>.filled(64, 1)),
        AppThemePacks.geminiStarry.homeTapAudioPath:
            Uint8List.fromList(List<int>.filled(64, 2)),
      });
      final playedAssets = <String>[];

      final manager = AudioManager(
        assetBundle: bundle,
        playAssetOverride: (path) async {
          playedAssets.add(path);
          return true;
        },
      );

      expect(
        await manager.playHissEffect(AppThemePacks.geminiStarry),
        isTrue,
      );
      expect(
        await manager.playHomeTapEffect(AppThemePacks.geminiStarry),
        isTrue,
      );

      expect(playedAssets, [
        AppThemePacks.geminiStarry.hissAudioPath,
        AppThemePacks.geminiStarry.homeTapAudioPath,
      ]);

      await manager.dispose();
    });
  });
}
