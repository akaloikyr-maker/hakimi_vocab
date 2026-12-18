import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/voice_pack.dart';

typedef DocumentsDirectoryProvider = Future<Directory> Function();
typedef SharedPreferencesProvider = Future<SharedPreferences> Function();

/// Manages built-in and locally imported character voice packs independently of
/// `VocabRepository`, persisting the active selection in `SharedPreferences`
/// (`hakimi_voice_pack_id`) and storing imported audio files under
/// `<appDocs>/voice_packs/<pack_id>/`.
class VoicePackManager extends ChangeNotifier {
  VoicePackManager({
    DocumentsDirectoryProvider? documentsDirectoryProvider,
    SharedPreferencesProvider? prefsProvider,
  })  : _documentsDirectoryProvider =
            documentsDirectoryProvider ?? getApplicationDocumentsDirectory,
        _prefsProvider = prefsProvider ?? SharedPreferences.getInstance;

  static final VoicePackManager instance = VoicePackManager();

  static const String prefVoicePackId = 'hakimi_voice_pack_id';
  static const String voicePacksDirName = 'voice_packs';
  static const String manifestFileName = 'manifest.json';

  final DocumentsDirectoryProvider _documentsDirectoryProvider;
  final SharedPreferencesProvider _prefsProvider;

  List<VoicePackInfo> _packs = const <VoicePackInfo>[VoicePacks.defaultSilent];
  String _activePackId = VoicePacks.defaultSilentId;
  bool _initialized = false;
  Future<void>? _pendingInit;

  /// All available voice packs with [VoicePacks.defaultSilent] always first.
  List<VoicePackInfo> get packs => List<VoicePackInfo>.unmodifiable(_packs);

  /// Currently selected voice pack ID.
  String get activePackId => _activePackId;

  /// Currently selected [VoicePackInfo], always safely falling back to
  /// [VoicePacks.defaultSilent].
  VoicePackInfo get activePack {
    for (final pack in _packs) {
      if (pack.id == _activePackId) {
        return pack;
      }
    }
    return VoicePacks.defaultSilent;
  }

  /// Whether [initialize] has completed at least once.
  bool get isInitialized => _initialized;

  /// Loads installed local voice packs from disk and restores the persisted
  /// active voice pack selection from [SharedPreferences].
  Future<void> initialize({bool forceReload = false}) {
    if (_initialized && !forceReload) {
      return Future<void>.value();
    }
    if (!forceReload && _pendingInit != null) {
      return _pendingInit!;
    }
    final future = _initializeInternal();
    _pendingInit = future;
    return future.whenComplete(() {
      if (identical(_pendingInit, future)) {
        _pendingInit = null;
      }
    });
  }

  Future<void> _initializeInternal() async {
    final loadedLocalPacks = await _scanLocalVoicePacks();
    String persistedId = VoicePacks.defaultSilentId;
    try {
      final prefs = await _prefsProvider();
      persistedId =
          prefs.getString(prefVoicePackId)?.trim() ?? VoicePacks.defaultSilentId;
    } catch (_) {
      persistedId = VoicePacks.defaultSilentId;
    }

    final nextPacks = <VoicePackInfo>[
      VoicePacks.defaultSilent,
      ...loadedLocalPacks,
    ];
    final hasPersisted = nextPacks.any((pack) => pack.id == persistedId);

    _packs = nextPacks;
    _activePackId = hasPersisted ? persistedId : VoicePacks.defaultSilentId;
    _initialized = true;
    notifyListeners();
  }

  /// Switches the active voice pack and persists its ID to [SharedPreferences].
  Future<void> selectPack(String packId) async {
    final normalized = packId.trim();
    final matched = _packs.any((pack) => pack.id == normalized)
        ? normalized
        : VoicePacks.defaultSilentId;

    _activePackId = matched;
    try {
      final prefs = await _prefsProvider();
      await prefs.setString(prefVoicePackId, matched);
    } catch (_) {
      // Ignore persistence failures in restricted environments.
    }
    notifyListeners();
  }

  /// Resolves the local audio file (`<voiceId>.mp3` / `.wav` / `.m4a`) inside
  /// the active (or specified [packId]) voice pack, returning `null` when
  /// using the built-in silent mode or when the clip is absent.
  Future<File?> resolveVoiceFile(
    String voiceId, {
    String? packId,
  }) async {
    final targetId = (packId ?? _activePackId).trim();
    if (targetId.isEmpty || targetId == VoicePacks.defaultSilentId) {
      return null;
    }

    final normalizedVoiceId = voiceId.trim().toLowerCase();
    if (!VoicePacks.isValidVoiceId(normalizedVoiceId)) {
      return null;
    }

    final pack = findPackById(targetId);
    final dirPath = pack?.directoryPath;
    if (pack == null || pack.isBuiltIn || dirPath == null || dirPath.isEmpty) {
      return null;
    }

    for (final ext in VoicePacks.supportedAudioExtensions) {
      final candidate = File(p.join(dirPath, '$normalizedVoiceId.$ext'));
      try {
        if (await candidate.exists() && await candidate.length() > 0) {
          return candidate;
        }
      } catch (_) {
        // Try next extension safely.
      }
    }
    return null;
  }

  /// Returns the first playable audio file inside [packId] for previewing,
  /// prioritizing `home_01` -> `home_*` -> `hiss_*` -> `cheer_*` -> others.
  Future<File?> findFirstAvailableAudioFile(String packId) async {
    final pack = findPackById(packId);
    final dirPath = pack?.directoryPath;
    if (pack == null || pack.isBuiltIn || dirPath == null || dirPath.isEmpty) {
      return null;
    }

    final dir = Directory(dirPath);
    try {
      if (!await dir.exists()) return null;
      final audioFiles = <File>[];
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final ext = _normalizedExtension(entity.path);
        if (!VoicePacks.supportedAudioExtensions.contains(ext)) continue;
        if (await entity.length() <= 0) continue;
        audioFiles.add(entity);
      }
      if (audioFiles.isEmpty) return null;

      audioFiles.sort((a, b) {
        final nameA = p.basenameWithoutExtension(a.path).toLowerCase();
        final nameB = p.basenameWithoutExtension(b.path).toLowerCase();
        final rankCompare = _previewSortRank(nameA).compareTo(
          _previewSortRank(nameB),
        );
        if (rankCompare != 0) return rankCompare;
        return nameA.compareTo(nameB);
      });
      return audioFiles.first;
    } catch (_) {
      return null;
    }
  }

  /// Looks up a loaded [VoicePackInfo] by [packId], or `null` if not found.
  VoicePackInfo? findPackById(String packId) {
    for (final pack in _packs) {
      if (pack.id == packId) return pack;
    }
    return null;
  }

  /// Encodes a voice pack into the standard GZip-compressed UTF-8 JSON
  /// `.hkvpack` binary format (`hakimi_voice_pack_v1`).
  static Uint8List encodeHkvPack({
    required String id,
    required String name,
    String subtitle = '',
    required Map<String, Uint8List> files,
  }) {
    final encodedFiles = <String, String>{};
    for (final entry in files.entries) {
      final safeName = _normalizeAudioFileName(entry.key);
      if (safeName == null || entry.value.isEmpty) continue;
      encodedFiles[safeName] = base64Encode(entry.value);
    }
    final payload = <String, Object?>{
      'format': VoicePacks.packFormatV1,
      'id': VoicePacks.sanitizePackId(id),
      'name': name.trim(),
      'subtitle': subtitle.trim(),
      'files': encodedFiles,
    };
    final utf8Bytes = utf8.encode(jsonEncode(payload));
    return Uint8List.fromList(gzip.encode(utf8Bytes));
  }

  /// Method A: Imports a single `.hkvpack` archive (GZip-compressed UTF-8 JSON)
  /// from raw [gzipBytes], writes its manifest and decoded audio files to
  /// `<appDocs>/voice_packs/<pack_id>/`, and activates the imported pack.
  Future<VoicePackInfo> importFromHkvPackBytes(Uint8List gzipBytes) async {
    if (gzipBytes.isEmpty) {
      throw const VoicePackImportException('音色包文件为空');
    }

    final List<int> decompressed;
    try {
      decompressed = gzip.decode(gzipBytes);
    } catch (_) {
      throw const VoicePackImportException('无法解压 .hkvpack 文件，请确认文件未损坏');
    }

    final String jsonString;
    try {
      jsonString = utf8.decode(decompressed, allowMalformed: false);
    } on FormatException {
      throw const VoicePackImportException('音色包编码无效，无法解析 JSON');
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(jsonString);
    } on FormatException {
      throw const VoicePackImportException('音色包内容不是有效的 JSON 结构');
    }

    if (decoded is! Map<String, dynamic>) {
      throw const VoicePackImportException('音色包数据结构无效');
    }

    final format = (decoded['format'] as String?)?.trim() ?? '';
    if (format != VoicePacks.packFormatV1) {
      throw VoicePackImportException(
        format.isEmpty
            ? '音色包缺少 format 版本标识'
            : '不支持的音色包格式：$format',
      );
    }

    final name = (decoded['name'] as String?)?.trim() ?? '';
    if (name.isEmpty) {
      throw const VoicePackImportException('音色包缺少名称（name）');
    }

    final rawSubtitle = (decoded['subtitle'] as String?)?.trim() ?? '';
    final rawFiles = decoded['files'];
    if (rawFiles is! Map<String, dynamic> || rawFiles.isEmpty) {
      throw const VoicePackImportException('音色包内未包含任何音频文件');
    }

    final extractedFiles = <String, Uint8List>{};
    for (final entry in rawFiles.entries) {
      final safeName = _normalizeAudioFileName(entry.key);
      if (safeName == null) continue;
      final value = entry.value;
      if (value is! String || value.trim().isEmpty) continue;
      try {
        final audioBytes = base64Decode(
          value.replaceAll(RegExp(r'\s+'), ''),
        );
        if (audioBytes.isNotEmpty) {
          extractedFiles[safeName] = audioBytes;
        }
      } on FormatException {
        throw VoicePackImportException('音频条目 $safeName 的 Base64 数据已损坏');
      }
    }

    if (extractedFiles.isEmpty) {
      throw const VoicePackImportException(
        '音色包内未找到有效的音频文件（支持 mp3 / wav / m4a）',
      );
    }

    final rawId = (decoded['id'] as String?)?.trim();
    final packId = VoicePacks.sanitizePackId(
      rawId,
      fallback: 'pack_${DateTime.now().millisecondsSinceEpoch}',
    );
    final subtitle = rawSubtitle.isNotEmpty
        ? rawSubtitle
        : '本地导入 · ${extractedFiles.length} 条语音';

    return _writeAndActivatePack(
      id: packId,
      name: name,
      subtitle: subtitle,
      audioFiles: extractedFiles,
      replaceExisting: true,
    );
  }

  /// Convenience wrapper importing a `.hkvpack` archive directly from [file].
  Future<VoicePackInfo> importFromHkvPackFile(File file) async {
    final bytes = await file.readAsBytes();
    return importFromHkvPackBytes(bytes);
  }

  /// Method B: Imports multiple ID-named audio files (e.g. `home_01.mp3`,
  /// `hiss_01.mp3`) under a user-supplied [name], copying them into a new
  /// local voice pack directory and activating it automatically.
  Future<VoicePackInfo> importFromAudioFiles({
    required String name,
    String subtitle = '',
    String? id,
    required List<VoicePackAudioInput> files,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw const VoicePackImportException('请输入音色名称');
    }

    final normalizedFiles = <String, Uint8List>{};
    for (final item in files) {
      final safeName = _normalizeAudioFileName(item.fileName);
      if (safeName == null || item.bytes.isEmpty) continue;
      normalizedFiles[safeName] = item.bytes;
    }

    if (normalizedFiles.isEmpty) {
      throw const VoicePackImportException(
        '未选择有效的音频文件（请按 home_01.mp3 / hiss_01.mp3 等 ID 命名，支持 mp3 / wav / m4a）',
      );
    }

    if (!_initialized) {
      await initialize();
    }

    final existingIds = <String>{for (final pack in _packs) pack.id};
    final packId = (id != null && id.trim().isNotEmpty)
        ? VoicePacks.sanitizePackId(id)
        : VoicePacks.generateUniquePackId(
            trimmedName,
            existingIds: existingIds,
          );
    final trimmedSubtitle = subtitle.trim();
    final effectiveSubtitle = trimmedSubtitle.isNotEmpty
        ? trimmedSubtitle
        : '自定义音频导入 · ${normalizedFiles.length} 条语音';

    return _writeAndActivatePack(
      id: packId,
      name: trimmedName,
      subtitle: effectiveSubtitle,
      audioFiles: normalizedFiles,
      replaceExisting: true,
    );
  }

  /// Deletes a locally imported voice pack by [packId]. If the deleted pack
  /// was active, automatically falls back to [VoicePacks.defaultSilentId].
  Future<bool> deletePack(String packId) async {
    final normalized = packId.trim();
    if (normalized.isEmpty || normalized == VoicePacks.defaultSilentId) {
      return false;
    }

    final target = findPackById(normalized);
    if (target != null && target.isBuiltIn) {
      return false;
    }

    try {
      final rootDir = await _getVoicePacksRootDirectory();
      final packDir = Directory(
        target?.directoryPath ?? p.join(rootDir.path, normalized),
      );
      if (await packDir.exists()) {
        await packDir.delete(recursive: true);
      }
    } catch (_) {
      return false;
    }

    final wasActive = _activePackId == normalized;
    final loadedLocalPacks = await _scanLocalVoicePacks();
    _packs = <VoicePackInfo>[
      VoicePacks.defaultSilent,
      ...loadedLocalPacks,
    ];

    if (wasActive || !_packs.any((pack) => pack.id == _activePackId)) {
      _activePackId = VoicePacks.defaultSilentId;
      try {
        final prefs = await _prefsProvider();
        await prefs.setString(prefVoicePackId, _activePackId);
      } catch (_) {
        // Ignore persistence errors.
      }
    }

    notifyListeners();
    return true;
  }

  Future<VoicePackInfo> _writeAndActivatePack({
    required String id,
    required String name,
    required String subtitle,
    required Map<String, Uint8List> audioFiles,
    required bool replaceExisting,
  }) async {
    final rootDir = await _getVoicePacksRootDirectory();
    await rootDir.create(recursive: true);

    final targetDir = Directory(p.join(rootDir.path, id));
    if (replaceExisting && await targetDir.exists()) {
      await targetDir.delete(recursive: true);
    }
    await targetDir.create(recursive: true);

    for (final entry in audioFiles.entries) {
      final outFile = File(p.join(targetDir.path, entry.key));
      await outFile.writeAsBytes(entry.value, flush: true);
    }

    final info = VoicePackInfo(
      id: id,
      name: name,
      subtitle: subtitle,
      isBuiltIn: false,
      directoryPath: targetDir.path,
      audioCount: audioFiles.length,
    );

    final manifestFile = File(p.join(targetDir.path, manifestFileName));
    await manifestFile.writeAsString(
      const JsonEncoder.withIndent('  ').convert(info.toManifestJson()),
      flush: true,
    );

    final loadedLocalPacks = await _scanLocalVoicePacks();
    _packs = <VoicePackInfo>[
      VoicePacks.defaultSilent,
      ...loadedLocalPacks,
    ];
    _initialized = true;
    await selectPack(id);
    return findPackById(id) ?? info;
  }

  Future<Directory> _getVoicePacksRootDirectory() async {
    final docsDir = await _documentsDirectoryProvider();
    return Directory(p.join(docsDir.path, voicePacksDirName));
  }

  Future<List<VoicePackInfo>> _scanLocalVoicePacks() async {
    try {
      final rootDir = await _getVoicePacksRootDirectory();
      if (!await rootDir.exists()) {
        return const <VoicePackInfo>[];
      }

      final result = <VoicePackInfo>[];
      await for (final entity in rootDir.list(followLinks: false)) {
        if (entity is! Directory) continue;
        final dirName = p.basename(entity.path);
        if (dirName.isEmpty ||
            dirName.startsWith('.') ||
            dirName == VoicePacks.defaultSilentId) {
          continue;
        }

        final audioCount = await _countAudioFiles(entity);
        final manifestFile = File(p.join(entity.path, manifestFileName));
        VoicePackInfo? parsed;

        if (await manifestFile.exists()) {
          try {
            final raw = await manifestFile.readAsString();
            final decoded = jsonDecode(raw);
            if (decoded is Map<String, dynamic>) {
              parsed = VoicePackInfo.fromManifestJson(
                decoded.cast<String, Object?>(),
                fallbackId: dirName,
                directoryPath: entity.path,
                audioCount: audioCount,
              );
            }
          } catch (_) {
            parsed = null;
          }
        }

        if (parsed == null && audioCount > 0) {
          final safeId = VoicePacks.sanitizePackId(dirName);
          parsed = VoicePackInfo(
            id: safeId,
            name: safeId,
            subtitle: '本地导入 · $audioCount 条语音',
            isBuiltIn: false,
            directoryPath: entity.path,
            audioCount: audioCount,
          );
        }

        if (parsed != null) {
          result.add(parsed);
        }
      }

      result.sort((a, b) => a.name.compareTo(b.name));
      return result;
    } catch (_) {
      return const <VoicePackInfo>[];
    }
  }

  Future<int> _countAudioFiles(Directory dir) async {
    var count = 0;
    try {
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final ext = _normalizedExtension(entity.path);
        if (!VoicePacks.supportedAudioExtensions.contains(ext)) continue;
        if (await entity.length() > 0) {
          count++;
        }
      }
    } catch (_) {
      return count;
    }
    return count;
  }

  static String _normalizedExtension(String filePath) {
    final ext = p.extension(filePath).toLowerCase();
    return ext.startsWith('.') ? ext.substring(1) : ext;
  }

  static String? _normalizeAudioFileName(String rawName) {
    final trimmed = rawName.trim();
    if (trimmed.isEmpty ||
        trimmed.contains('..') ||
        trimmed.contains('/') ||
        trimmed.contains('\\')) {
      return null;
    }
    final ext = _normalizedExtension(trimmed);
    if (!VoicePacks.supportedAudioExtensions.contains(ext)) {
      return null;
    }
    final rawStem = p.basenameWithoutExtension(trimmed).trim().toLowerCase();
    final safeStem = rawStem
        .replaceAll(RegExp(r'[^a-z0-9_]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    if (!VoicePacks.isValidVoiceId(safeStem)) {
      return null;
    }
    return '$safeStem.$ext';
  }

  static int _previewSortRank(String voiceId) {
    if (voiceId == 'home_01') return 0;
    if (voiceId.startsWith('home_')) return 1;
    if (voiceId.startsWith('hiss_')) return 2;
    if (voiceId.startsWith('cheer_')) return 3;
    return 4;
  }
}
