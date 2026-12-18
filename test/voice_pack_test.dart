import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hakimi_vocab/services/audio_manager.dart';
import 'package:hakimi_vocab/services/database_helper.dart';
import 'package:hakimi_vocab/services/voice_pack_manager.dart';
import 'package:hakimi_vocab/theme/app_theme_pack.dart';
import 'package:hakimi_vocab/theme/voice_pack.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAssetBundle extends CachingAssetBundle {
  _FakeAssetBundle(this._assets);

  final Map<String, Uint8List> _assets;

  @override
  Future<ByteData> load(String key) async {
    final bytes = _assets[key];
    if (bytes == null) {
      throw FlutterError('Unable to load asset: "$key".');
    }
    return ByteData.sublistView(bytes);
  }
}

void main() {
  late Directory tempDocsDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tempDocsDir = await Directory.systemTemp.createTemp('hakimi_voice_test_');
  });

  tearDown(() async {
    if (await tempDocsDir.exists()) {
      await tempDocsDir.delete(recursive: true);
    }
  });

  VoicePackManager createManager() {
    return VoicePackManager(
      documentsDirectoryProvider: () async => tempDocsDir,
      prefsProvider: SharedPreferences.getInstance,
    );
  }

  group('VoicePackManager — .hkvpack encode/decode & persistence', () {
    test('unpacks valid .hkvpack, activates pack, persists preference, and survives cache clear', () async {
      final manager = createManager();
      await manager.initialize();

      expect(manager.activePackId, VoicePacks.defaultSilentId);
      expect(manager.packs.length, 1);
      expect(manager.packs.first.isBuiltIn, isTrue);

      final homeBytes = Uint8List.fromList(List<int>.generate(128, (i) => i));
      final hissBytes = Uint8List.fromList(List<int>.generate(96, (i) => 255 - i));
      final archive = VoicePackManager.encodeHkvPack(
        id: 'hakimi_tsundere',
        name: '傲娇哈基米',
        subtitle: 'MiniMax 精修音色',
        files: <String, Uint8List>{
          'home_01.mp3': homeBytes,
          'hiss_02.wav': hissBytes,
        },
      );

      final imported = await manager.importFromHkvPackBytes(archive);
      expect(imported.id, 'hakimi_tsundere');
      expect(imported.name, '傲娇哈基米');
      expect(imported.subtitle, 'MiniMax 精修音色');
      expect(imported.isBuiltIn, isFalse);
      expect(imported.audioCount, 2);
      expect(manager.activePackId, 'hakimi_tsundere');

      final resolvedHome = await manager.resolveVoiceFile('home_01');
      final resolvedHiss = await manager.resolveVoiceFile('hiss_02');
      expect(resolvedHome, isNotNull);
      expect(resolvedHiss, isNotNull);
      expect(await resolvedHome!.readAsBytes(), homeBytes);
      expect(await resolvedHiss!.readAsBytes(), hissBytes);

      final manifestFile = File(
        p.join(imported.directoryPath!, VoicePackManager.manifestFileName),
      );
      expect(await manifestFile.exists(), isTrue);

      // Verify preference persists across clearUserCachePreferences & manager reload.
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('hakimi_temp_checkin_cache', '2026-12-18');
      await DatabaseHelper.clearUserCachePreferences(prefs);
      expect(prefs.containsKey('hakimi_temp_checkin_cache'), isFalse);
      expect(prefs.getString(VoicePackManager.prefVoicePackId), 'hakimi_tsundere');

      final reloaded = createManager();
      await reloaded.initialize();
      expect(reloaded.activePackId, 'hakimi_tsundere');
      expect(reloaded.activePack.name, '傲娇哈基米');
      expect(reloaded.activePack.audioCount, 2);
    });

    test('rejects invalid gzip, unsupported format, or empty audio payload', () async {
      final manager = createManager();
      await manager.initialize();

      await expectLater(
        manager.importFromHkvPackBytes(Uint8List.fromList([1, 2, 3, 4])),
        throwsA(isA<VoicePackImportException>()),
      );

      final wrongFormatGzip = Uint8List.fromList(
        gzip.encode(
          utf8.encode(
            jsonEncode({
              'format': 'unknown_v99',
              'id': 'bad',
              'name': 'Bad Pack',
              'files': {'home_01.mp3': base64Encode([1, 2, 3])},
            }),
          ),
        ),
      );
      await expectLater(
        manager.importFromHkvPackBytes(wrongFormatGzip),
        throwsA(isA<VoicePackImportException>()),
      );

      final emptyFilesGzip = Uint8List.fromList(
        gzip.encode(
          utf8.encode(
            jsonEncode({
              'format': VoicePacks.packFormatV1,
              'id': 'empty',
              'name': 'Empty Pack',
              'files': <String, String>{},
            }),
          ),
        ),
      );
      await expectLater(
        manager.importFromHkvPackBytes(emptyFilesGzip),
        throwsA(isA<VoicePackImportException>()),
      );
    });
  });

  group('VoicePackManager — multi-file import, preview & delete fallback', () {
    test('imports multiple ID-named audio files, prioritizes preview clip, and falls back on delete', () async {
      final manager = createManager();
      await manager.initialize();

      final cheerBytes = Uint8List.fromList(List<int>.filled(64, 0x11));
      final homeBytes = Uint8List.fromList(List<int>.filled(80, 0x22));
      final hissBytes = Uint8List.fromList(List<int>.filled(72, 0x33));

      final imported = await manager.importFromAudioFiles(
        name: '温柔夜读猫',
        files: <VoicePackAudioInput>[
          VoicePackAudioInput(fileName: 'cheer_01.m4a', bytes: cheerBytes),
          VoicePackAudioInput(fileName: 'hiss_01.wav', bytes: hissBytes),
          VoicePackAudioInput(fileName: 'home_01.mp3', bytes: homeBytes),
          // Unsupported extension should be safely skipped.
          VoicePackAudioInput(
            fileName: 'notes.txt',
            bytes: Uint8List.fromList([65, 66]),
          ),
        ],
      );

      expect(imported.audioCount, 3);
      expect(manager.activePackId, imported.id);
      expect(manager.packs.length, 2);

      // Preview prioritizes home_01 over hiss_* and cheer_*.
      final previewFile = await manager.findFirstAvailableAudioFile(imported.id);
      expect(previewFile, isNotNull);
      expect(p.basename(previewFile!.path), 'home_01.mp3');

      // Built-in default_silent cannot be deleted.
      expect(await manager.deletePack(VoicePacks.defaultSilentId), isFalse);

      // Deleting the active local pack removes files and falls back to default_silent.
      final packDir = Directory(imported.directoryPath!);
      expect(await packDir.exists(), isTrue);

      final deleted = await manager.deletePack(imported.id);
      expect(deleted, isTrue);
      expect(await packDir.exists(), isFalse);
      expect(manager.activePackId, VoicePacks.defaultSilentId);
      expect(manager.packs.length, 1);

      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString(VoicePackManager.prefVoicePackId),
        VoicePacks.defaultSilentId,
      );
    });
  });

  group('AudioManager.playVoiceLine — 1:1 playback & silent fallback', () {
    test('plays matching local voice clip and silently falls back when missing', () async {
      final voiceManager = createManager();
      await voiceManager.initialize();

      final archive = VoicePackManager.encodeHkvPack(
        id: 'partial_pack',
        name: '局部配音包',
        files: <String, Uint8List>{
          'home_01.mp3': Uint8List.fromList(List<int>.filled(100, 0x7A)),
          'cheer_01.m4a': Uint8List.fromList(List<int>.filled(100, 0x7B)),
        },
      );
      await voiceManager.importFromHkvPackBytes(archive);

      final bundleWithSfx = _FakeAssetBundle(<String, Uint8List>{
        AppThemePacks.geminiStarry.hissAudioPath:
            Uint8List.fromList(List<int>.filled(32, 1)),
        AppThemePacks.geminiStarry.homeTapAudioPath:
            Uint8List.fromList(List<int>.filled(32, 2)),
      });

      final playedVoiceFiles = <String>[];
      final playedAssets = <String>[];

      final audioManager = AudioManager(
        voicePackManager: voiceManager,
        assetBundle: bundleWithSfx,
        playVoiceFileOverride: (file) async {
          playedVoiceFiles.add(p.basename(file.path));
          return true;
        },
        playAssetOverride: (assetPath) async {
          playedAssets.add(assetPath);
          return true;
        },
      );

      // Exact hit on local voice pack clips.
      expect(
        await audioManager.playVoiceLine(
          'home_01',
          fallbackPack: AppThemePacks.geminiStarry,
        ),
        isTrue,
      );
      expect(
        await audioManager.playVoiceLine(
          'cheer_01',
          fallbackPack: AppThemePacks.geminiStarry,
        ),
        isTrue,
      );
      expect(playedVoiceFiles, ['home_01.mp3', 'cheer_01.m4a']);
      expect(playedAssets, isEmpty);

      // Missing hiss_01 and home_02 fall back to theme SFX assets.
      expect(
        await audioManager.playVoiceLine(
          'hiss_01',
          fallbackPack: AppThemePacks.geminiStarry,
        ),
        isTrue,
      );
      expect(
        await audioManager.playVoiceLine(
          'home_02',
          fallbackPack: AppThemePacks.geminiStarry,
        ),
        isTrue,
      );
      expect(playedAssets, [
        AppThemePacks.geminiStarry.hissAudioPath,
        AppThemePacks.geminiStarry.homeTapAudioPath,
      ]);

      // Missing cheer_02 has no fallback SFX and silently returns false.
      expect(
        await audioManager.playVoiceLine(
          'cheer_02',
          fallbackPack: AppThemePacks.geminiStarry,
        ),
        isFalse,
      );

      // Preview plays first available clip in local pack.
      expect(
        await audioManager.previewVoicePack(
          'partial_pack',
          fallbackPack: AppThemePacks.geminiStarry,
        ),
        isTrue,
      );
      expect(playedVoiceFiles.last, 'home_01.mp3');

      await audioManager.dispose();
    });

    test('silently skips missing voice clips and missing fallback assets without throwing', () async {
      final voiceManager = createManager();
      await voiceManager.initialize();

      final emptyBundle = _FakeAssetBundle(const <String, Uint8List>{});
      final audioManager = AudioManager(
        voicePackManager: voiceManager,
        assetBundle: emptyBundle,
        playVoiceFileOverride: (_) async => true,
        playAssetOverride: (_) async => true,
      );

      expect(
        await audioManager.playVoiceLine(
          'home_01',
          fallbackPack: AppThemePacks.geminiStarry,
        ),
        isFalse,
      );
      expect(
        await audioManager.playVoiceLine(
          'hiss_01',
          fallbackPack: AppThemePacks.geminiStarry,
        ),
        isFalse,
      );
      expect(
        await audioManager.playVoiceLine(
          'cheer_01',
          fallbackPack: AppThemePacks.geminiStarry,
        ),
        isFalse,
      );

      await audioManager.dispose();
    });
  });

  group('AppThemePack 1:1 VoiceLine mapping', () {
    test('binds home_01..07, hiss_01..05, and cheer_01..02 stably', () {
      const pack = AppThemePacks.geminiStarry;

      expect(pack.homeTapVoiceLines.length, 7);
      expect(pack.homeTapVoiceLines.first.id, 'home_01');
      expect(pack.homeTapVoiceLines.last.id, 'home_07');
      expect(pack.homeTapVoiceLines.first.text, pack.homeTapQuotes.first);

      expect(pack.catHissVoiceLines.length, 5);
      expect(pack.catHissVoiceLines.first.id, 'hiss_01');
      expect(pack.catHissVoiceLines.last.id, 'hiss_05');
      expect(pack.catHissVoiceLines.first.text, pack.catHissLines.first);

      expect(pack.learnSummaryVoiceLine.id, 'cheer_01');
      expect(pack.learnSummaryVoiceLine.text, pack.learnSummaryQuote);
      expect(pack.reviewSummaryVoiceLine.id, 'cheer_02');
      expect(pack.reviewSummaryVoiceLine.text, pack.reviewSummaryQuote);
    });
  });
}
