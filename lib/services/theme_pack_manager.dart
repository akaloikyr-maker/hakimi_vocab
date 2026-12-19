import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/app_theme_pack.dart';

typedef ThemeDocumentsDirectoryProvider = Future<Directory> Function();
typedef ThemeSharedPreferencesProvider = Future<SharedPreferences> Function();

/// Exception thrown when a `.hktpack` archive fails integrity, format, path
/// boundary, or `theme.json` schema validation.
class ThemePackException implements Exception {
  const ThemePackException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// On-disk metadata for a locally installed extension theme pack under
/// `<appDocs>/theme_packs/<id>/`.
@immutable
class InstalledThemePackInfo {
  const InstalledThemePackInfo({
    required this.pack,
    required this.directoryPath,
    required this.sizeBytes,
  });

  final AppThemePack pack;
  final String directoryPath;
  final int sizeBytes;

  String get id => pack.id;
  String get packVersion => pack.packVersion;
}

/// Manages `.hktpack` (`hakimi_theme_pack_v1`) validation, atomic extraction,
/// directory scanning, disk usage calculation, semantic version comparison,
/// and safe uninstallation for dynamic extension theme packs.
class ThemePackManager extends ChangeNotifier {
  ThemePackManager({
    ThemeDocumentsDirectoryProvider? documentsDirectoryProvider,
    ThemeSharedPreferencesProvider? prefsProvider,
    AppThemeController? themeController,
    this._themePrefKey = prefThemePackId,
  })  : _documentsDirectoryProvider =
            documentsDirectoryProvider ?? getApplicationDocumentsDirectory,
        _prefsProvider = prefsProvider ?? SharedPreferences.getInstance,
        _boundController = themeController;

  static final ThemePackManager instance = ThemePackManager();

  static const String packFormatV1 = 'hakimi_theme_pack_v1';
  static const String packFileExtension = 'hktpack';
  static const String themePacksDirName = 'theme_packs';
  static const String themeJsonFileName = 'theme.json';
  static const String prefThemePackId = 'hakimi_theme_pack_id';

  static final RegExp _validPackIdPattern =
      RegExp(r'^[a-z0-9][a-z0-9_-]{0,63}$');
  static final RegExp _sha256HexPattern = RegExp(r'^[0-9a-f]{64}$');

  final ThemeDocumentsDirectoryProvider _documentsDirectoryProvider;
  final ThemeSharedPreferencesProvider _prefsProvider;
  AppThemeController? _boundController;
  String _themePrefKey;

  final Set<String> _activeTempPaths = <String>{};
  bool _initialized = false;
  Future<List<AppThemePack>>? _pendingScan;

  /// Reactive list of all available theme packs (built-in packs followed by
  /// locally installed extension packs).
  final ValueNotifier<List<AppThemePack>> availablePacksNotifier =
      ValueNotifier<List<AppThemePack>>(
    List<AppThemePack>.unmodifiable(AppThemePacks.builtIn),
  );

  /// Reactive map of installed extension pack metadata keyed by pack `id`.
  final ValueNotifier<Map<String, InstalledThemePackInfo>>
      installedPacksNotifier =
      ValueNotifier<Map<String, InstalledThemePackInfo>>(
    const <String, InstalledThemePackInfo>{},
  );

  /// Whether [scanAndLoadInstalledPacks] has completed at least once.
  bool get isInitialized => _initialized;

  /// All available theme packs (built-in + installed extension packs).
  List<AppThemePack> get availablePacks => availablePacksNotifier.value;

  /// Installed non-built-in extension theme packs only.
  List<AppThemePack> get installedExtensionPacks =>
      List<AppThemePack>.unmodifiable(
        installedPacksNotifier.value.values.map((entry) => entry.pack),
      );

  /// Cached byte sizes for all installed extension packs keyed by `id`.
  Map<String, int> get installedPackSizes => Map<String, int>.unmodifiable({
        for (final entry in installedPacksNotifier.value.entries)
          entry.key: entry.value.sizeBytes,
      });

  /// Binds an [AppThemeController] (and optional SharedPreferences key) so
  /// live updates and active-pack uninstallation automatically synchronize UI
  /// state without coupling startup order.
  void bindThemeController(
    AppThemeController controller, {
    String? prefKey,
  }) {
    _boundController = controller;
    if (prefKey != null && prefKey.trim().isNotEmpty) {
      _themePrefKey = prefKey.trim();
    }
  }

  /// Looks up any built-in or installed extension pack by [id], or returns
  /// `null` when absent.
  AppThemePack? findPackById(String? id) {
    final normalized = id?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) return null;
    for (final pack in availablePacksNotifier.value) {
      if (pack.id == normalized) {
        return pack;
      }
    }
    return null;
  }

  /// Resolves [id] against all available packs (built-in + installed), falling
  /// back safely to [AppThemePacks.geminiStarry].
  AppThemePack resolvePackById(String? id) {
    return findPackById(id) ?? AppThemePacks.geminiStarry;
  }

  /// Returns `true` when an extension pack with [id] is currently installed.
  bool isExtensionPackInstalled(String id) {
    final normalized = id.trim().toLowerCase();
    return installedPacksNotifier.value.containsKey(normalized);
  }

  /// Returns the installed `packVersion` for extension pack [id], or `null` if
  /// not installed.
  String? getInstalledPackVersion(String id) {
    final normalized = id.trim().toLowerCase();
    return installedPacksNotifier.value[normalized]?.packVersion;
  }

  /// Returns the cached disk usage in bytes for installed extension pack [id],
  /// or `0` for built-in / uninstalled packs.
  int getCachedPackSizeBytes(String id) {
    final normalized = id.trim().toLowerCase();
    return installedPacksNotifier.value[normalized]?.sizeBytes ?? 0;
  }

  /// Calculates the real-time on-disk directory byte size of extension pack
  /// [id] under `theme_packs/<id>/`. Returns `0` for built-in or missing packs.
  Future<int> calculatePackSizeBytes(String id) async {
    final normalized = id.trim().toLowerCase();
    if (normalized.isEmpty || _isBuiltInId(normalized)) {
      return 0;
    }
    if (!_validPackIdPattern.hasMatch(normalized)) {
      return 0;
    }
    try {
      final rootDir = await _getThemePacksRootDirectory();
      final packDir = Directory(p.join(rootDir.path, normalized));
      if (!await packDir.exists()) return 0;
      return await _calculateDirectorySizeBytes(packDir);
    } catch (_) {
      return 0;
    }
  }

  /// Calculates total disk bytes occupied by all installed extension packs.
  Future<int> calculateTotalInstalledSizeBytes() async {
    try {
      final rootDir = await _getThemePacksRootDirectory();
      if (!await rootDir.exists()) return 0;
      var total = 0;
      await for (final entity in rootDir.list(followLinks: false)) {
        if (entity is! Directory) continue;
        final name = p.basename(entity.path);
        if (name.isEmpty || name.startsWith('.')) continue;
        total += await _calculateDirectorySizeBytes(entity);
      }
      return total;
    } catch (_) {
      return 0;
    }
  }

  /// Scans `<appDocs>/theme_packs/` for valid extension directories, parses
  /// each `theme.json` via [AppThemePack.fromThemeJson], merges them with
  /// [AppThemePacks.builtIn], and notifies listeners.
  Future<List<AppThemePack>> scanAndLoadInstalledPacks() {
    final inFlight = _pendingScan;
    if (inFlight != null) {
      return inFlight;
    }
    final future = _scanAndLoadInternal();
    _pendingScan = future;
    return future.whenComplete(() {
      if (identical(_pendingScan, future)) {
        _pendingScan = null;
      }
    });
  }

  Future<List<AppThemePack>> _scanAndLoadInternal() async {
    final loadedEntries = <InstalledThemePackInfo>[];
    try {
      final rootDir = await _getThemePacksRootDirectory();
      if (await rootDir.exists()) {
        final seenIds = <String>{
          for (final builtIn in AppThemePacks.builtIn) builtIn.id,
        };

        await for (final entity in rootDir.list(followLinks: false)) {
          if (entity is! Directory) continue;
          final dirName = p.basename(entity.path);
          if (dirName.isEmpty) continue;

          if (dirName.startsWith('.')) {
            final normalizedEntityPath = p.normalize(entity.path);
            if (!_activeTempPaths.contains(normalizedEntityPath)) {
              await _safeDeleteDirectory(entity);
            }
            continue;
          }

          final themeFile = File(p.join(entity.path, themeJsonFileName));
          if (!await themeFile.exists()) continue;

          try {
            final rawJson = await themeFile.readAsString();
            final decoded = jsonDecode(rawJson);
            final themeMap = ThemeJsonParser.asMap(decoded);
            if (themeMap == null) continue;

            final rawId = ThemeJsonParser.parseString(themeMap['id']);
            if (rawId == null) continue;
            final normalizedId = rawId.toLowerCase();
            if (!_validPackIdPattern.hasMatch(normalizedId) ||
                seenIds.contains(normalizedId)) {
              continue;
            }

            final normalizedMap = Map<String, dynamic>.from(themeMap)
              ..['id'] = normalizedId;
            final pack = AppThemePack.fromThemeJson(
              normalizedMap,
              baseDir: entity.path,
            );
            final sizeBytes = await _calculateDirectorySizeBytes(entity);

            seenIds.add(pack.id);
            loadedEntries.add(
              InstalledThemePackInfo(
                pack: pack,
                directoryPath: entity.path,
                sizeBytes: sizeBytes,
              ),
            );
          } catch (_) {
            // Skip malformed directories without interrupting other packs.
          }
        }
      }
    } catch (_) {
      // Fall back cleanly to built-in theme packs if storage is inaccessible.
    }

    loadedEntries.sort((a, b) {
      final seriesCompare = a.pack.series.compareTo(b.pack.series);
      if (seriesCompare != 0) return seriesCompare;
      return a.pack.name.compareTo(b.pack.name);
    });

    final nextMetaMap = <String, InstalledThemePackInfo>{
      for (final entry in loadedEntries) entry.id: entry,
    };
    final mergedPacks = List<AppThemePack>.unmodifiable(<AppThemePack>[
      ...AppThemePacks.builtIn,
      for (final entry in loadedEntries) entry.pack,
    ]);

    AppThemePacks.setExtensionPacks(
      loadedEntries.map((entry) => entry.pack),
    );
    installedPacksNotifier.value =
        Map<String, InstalledThemePackInfo>.unmodifiable(nextMetaMap);
    availablePacksNotifier.value = mergedPacks;
    _initialized = true;

    _syncControllerAfterScan(mergedPacks);
    notifyListeners();
    return mergedPacks;
  }

  void _syncControllerAfterScan(List<AppThemePack> mergedPacks) {
    final controllers = <AppThemeController>{
      ?_boundController,
      AppThemeController.fallbackInstance,
    };
    for (final controller in controllers) {
      final activeId = controller.currentId;
      AppThemePack? matched;
      for (final candidate in mergedPacks) {
        if (candidate.id == activeId) {
          matched = candidate;
          break;
        }
      }
      if (matched == null) {
        controller.resetToDefault();
      } else if (!identical(controller.value, matched)) {
        controller.value = matched;
      }
    }
  }

  /// Activates [pack] on [controller] (plus any bound controller) and persists
  /// its ID to [SharedPreferences].
  Future<void> activatePack(
    AppThemePack pack, {
    AppThemeController? controller,
  }) async {
    final target = controller ?? _boundController ?? AppThemeController.fallbackInstance;
    target.value = pack;
    if (_boundController != null && !identical(_boundController, target)) {
      _boundController!.value = pack;
    }
    try {
      final prefs = await _prefsProvider();
      await prefs.setString(_themePrefKey, pack.id);
    } catch (_) {
      // Ignore persistence errors in restricted test environments.
    }
    notifyListeners();
  }

  /// Activates a built-in or installed pack by [id], returning `true` if found.
  Future<bool> activatePackById(
    String id, {
    AppThemeController? controller,
  }) async {
    if (!_initialized) {
      await scanAndLoadInstalledPacks();
    }
    final pack = findPackById(id);
    if (pack == null) return false;
    await activatePack(pack, controller: controller);
    return true;
  }

  /// Imports and installs a `.hktpack` archive from local filesystem path
  /// [filePath], suitable for offline beta testing and file-picker flows.
  Future<AppThemePack> importFromLocalFile(
    String filePath, {
    String? expectedSha256,
  }) async {
    final trimmed = filePath.trim();
    if (trimmed.isEmpty) {
      throw const ThemePackException('未指定皮肤包文件路径');
    }
    final file = File(trimmed);
    if (!await file.exists()) {
      throw const ThemePackException('所选皮肤包文件不存在');
    }
    final bytes = await file.readAsBytes();
    return installFromBytes(bytes, expectedSha256: expectedSha256);
  }

  /// Validates (including optional [expectedSha256] verification), atomically
  /// extracts a `.hktpack` GZip+JSON payload into `theme_packs/<pack_id>/`,
  /// rescans installed packs, and returns the loaded [AppThemePack].
  Future<AppThemePack> installFromBytes(
    Uint8List gzipBytes, {
    String? expectedSha256,
  }) async {
    if (gzipBytes.isEmpty) {
      throw const ThemePackException('皮肤包文件为空');
    }

    if (!verifySha256(gzipBytes, expectedSha256)) {
      throw const ThemePackException('皮肤包 SHA-256 校验未通过，文件可能已损坏');
    }

    final List<int> decompressed;
    try {
      decompressed = gzip.decode(gzipBytes);
    } catch (_) {
      throw const ThemePackException('无法解压 .hktpack 文件，请确认文件未损坏');
    }

    final String jsonText;
    try {
      jsonText = utf8.decode(decompressed, allowMalformed: false);
    } on FormatException {
      throw const ThemePackException('皮肤包 UTF-8 编码无效');
    }

    final Object? decodedRoot;
    try {
      decodedRoot = jsonDecode(jsonText);
    } on FormatException {
      throw const ThemePackException('皮肤包容器不是有效的 JSON 结构');
    }

    final container = ThemeJsonParser.asMap(decodedRoot);
    if (container == null) {
      throw const ThemePackException('皮肤包容器数据结构无效');
    }

    final format = ThemeJsonParser.parseString(container['format']) ?? '';
    if (format != packFormatV1) {
      throw ThemePackException(
        format.isEmpty
            ? '皮肤包缺少 format 标识（需为 $packFormatV1）'
            : '不支持的皮肤包格式：$format',
      );
    }

    final rawThemeNode =
        container['theme.json'] ?? container['theme'] ?? container['theme_json'];
    Map<String, dynamic>? themeMap;
    if (rawThemeNode is String) {
      try {
        themeMap = ThemeJsonParser.asMap(jsonDecode(rawThemeNode));
      } on FormatException {
        throw const ThemePackException('皮肤包内嵌 theme.json 解析失败');
      }
    } else {
      themeMap = ThemeJsonParser.asMap(rawThemeNode);
    }
    if (themeMap == null) {
      throw const ThemePackException('皮肤包缺少有效的 theme.json 对象');
    }

    final rawId = ThemeJsonParser.parseString(themeMap['id']);
    final rawName = ThemeJsonParser.parseString(themeMap['name']);
    if (rawId == null || rawName == null) {
      throw const ThemePackException('theme.json 缺少必填的 id 或 name 字段');
    }

    final packId = rawId.toLowerCase();
    if (!_validPackIdPattern.hasMatch(packId)) {
      throw ThemePackException('皮肤包 id 格式不合法：$rawId');
    }
    if (_isBuiltInId(packId)) {
      throw ThemePackException('皮肤包 id "$packId" 与内置主题冲突');
    }

    final normalizedThemeMap = Map<String, dynamic>.from(themeMap)
      ..['id'] = packId
      ..['name'] = rawName;

    final rawAssetsNode = container['assets'];
    Map<String, dynamic>? rawAssetsMap;
    if (rawAssetsNode != null) {
      rawAssetsMap = ThemeJsonParser.asMap(rawAssetsNode);
      if (rawAssetsMap == null) {
        throw const ThemePackException('皮肤包 assets 映射表格式无效');
      }
    }

    final decodedAssets = <String, Uint8List>{};
    if (rawAssetsMap != null) {
      for (final entry in rawAssetsMap.entries) {
        final safeRelPath = _sanitizeRelativeAssetPath(entry.key);
        if (safeRelPath == null) {
          throw ThemePackException('皮肤包包含非法资源路径：${entry.key}');
        }
        final rawB64 = entry.value;
        if (rawB64 is! String) {
          throw ThemePackException('资源 "$safeRelPath" 的 Base64 内容无效');
        }
        final cleanedB64 = _stripBase64Payload(rawB64);
        if (cleanedB64.isEmpty) continue;
        try {
          decodedAssets[safeRelPath] = base64Decode(cleanedB64);
        } on FormatException {
          throw ThemePackException('资源 "$safeRelPath" 的 Base64 解码失败');
        }
      }
    }

    final rootDir = await _getThemePacksRootDirectory();
    await rootDir.create(recursive: true);

    final stamp = DateTime.now().microsecondsSinceEpoch;
    final stagingDir = Directory(
      p.join(rootDir.path, '.staging_${packId}_$stamp'),
    );
    final backupDir = Directory(
      p.join(rootDir.path, '.backup_${packId}_$stamp'),
    );
    final targetDir = Directory(p.join(rootDir.path, packId));

    final normalizedStagingPath = p.normalize(stagingDir.path);
    final normalizedBackupPath = p.normalize(backupDir.path);
    _activeTempPaths.add(normalizedStagingPath);
    _activeTempPaths.add(normalizedBackupPath);

    try {
      if (await stagingDir.exists()) {
        await stagingDir.delete(recursive: true);
      }
      await stagingDir.create(recursive: true);

      // 1. Write all decoded binary assets into the isolated staging directory.
      for (final entry in decodedAssets.entries) {
        final assetPath = p.normalize(p.join(stagingDir.path, entry.key));
        if (!p.isWithin(normalizedStagingPath, assetPath)) {
          throw ThemePackException('皮肤包资源路径越界：${entry.key}');
        }
        final outFile = File(assetPath);
        await outFile.parent.create(recursive: true);
        await outFile.writeAsBytes(entry.value, flush: true);
      }

      // 2. Write theme.json and verify full schema deserialization before swap.
      final stagedThemeFile = File(
        p.join(stagingDir.path, themeJsonFileName),
      );
      await stagedThemeFile.writeAsString(
        const JsonEncoder.withIndent('  ').convert(normalizedThemeMap),
        flush: true,
      );

      final verifiedRaw = await stagedThemeFile.readAsString();
      final verifiedMap = ThemeJsonParser.asMap(jsonDecode(verifiedRaw));
      if (verifiedMap == null) {
        throw const ThemePackException('皮肤包校验失败：theme.json 无法读取');
      }
      // Validate parsing against staging directory before touching targetDir.
      AppThemePack.fromThemeJson(verifiedMap, baseDir: stagingDir.path);

      // 3. Atomically swap stagingDir into targetDir with backup rollback.
      var hadExistingTarget = false;
      if (await targetDir.exists()) {
        if (await backupDir.exists()) {
          await backupDir.delete(recursive: true);
        }
        await targetDir.rename(backupDir.path);
        hadExistingTarget = true;
      }

      try {
        await stagingDir.rename(targetDir.path);
      } catch (swapError) {
        if (hadExistingTarget &&
            await backupDir.exists() &&
            !await targetDir.exists()) {
          try {
            await backupDir.rename(targetDir.path);
          } catch (_) {}
        }
        throw ThemePackException('写入皮肤目录失败：$swapError');
      }

      if (hadExistingTarget) {
        await _safeDeleteDirectory(backupDir);
      }
    } finally {
      await _safeDeleteDirectory(stagingDir);
      await _safeDeleteDirectory(backupDir);
      _activeTempPaths.remove(normalizedStagingPath);
      _activeTempPaths.remove(normalizedBackupPath);
    }

    await scanAndLoadInstalledPacks();
    final loaded = findPackById(packId);
    if (loaded != null) {
      return loaded;
    }
    return AppThemePack.fromThemeJson(
      normalizedThemeMap,
      baseDir: targetDir.path,
    );
  }

  /// Uninstalls locally installed extension pack [id], triggers a rescan, and
  /// safely resets the active theme to [AppThemePacks.geminiStarry] if [id]
  /// was currently active.
  Future<bool> uninstallPack(
    String id, {
    AppThemeController? controller,
  }) async {
    final normalized = id.trim().toLowerCase();
    if (normalized.isEmpty ||
        _isBuiltInId(normalized) ||
        !_validPackIdPattern.hasMatch(normalized)) {
      return false;
    }

    try {
      final rootDir = await _getThemePacksRootDirectory();
      final packDir = Directory(p.join(rootDir.path, normalized));
      if (await packDir.exists()) {
        await packDir.delete(recursive: true);
      }
    } catch (_) {
      return false;
    }

    final controllersToCheck = <AppThemeController>{
      ?controller,
      ?_boundController,
      AppThemeController.fallbackInstance,
    };

    var wasActive = false;
    for (final c in controllersToCheck) {
      if (c.currentId == normalized) {
        c.resetToDefault();
        wasActive = true;
      }
    }

    try {
      final prefs = await _prefsProvider();
      final savedId = prefs.getString(_themePrefKey)?.trim().toLowerCase();
      if (wasActive || savedId == normalized) {
        await prefs.setString(_themePrefKey, AppThemePacks.defaultId);
      }
    } catch (_) {
      // Ignore persistence errors in restricted environments.
    }

    await scanAndLoadInstalledPacks();
    return true;
  }

  /// Encodes a `theme.json` object and optional binary [assets] map into a
  /// GZip-compressed `.hktpack` (`hakimi_theme_pack_v1`) binary payload.
  static Uint8List encodeHktPack({
    required Map<String, dynamic> themeJson,
    Map<String, Uint8List> assets = const <String, Uint8List>{},
  }) {
    final encodedAssets = <String, String>{};
    for (final entry in assets.entries) {
      final safeRelPath = _sanitizeRelativeAssetPath(entry.key);
      if (safeRelPath == null) {
        throw ThemePackException('无法打包非法资源路径：${entry.key}');
      }
      encodedAssets[safeRelPath] = base64Encode(entry.value);
    }

    final payload = <String, Object?>{
      'format': packFormatV1,
      'theme.json': themeJson,
      if (encodedAssets.isNotEmpty) 'assets': encodedAssets,
    };
    final utf8Bytes = utf8.encode(jsonEncode(payload));
    return Uint8List.fromList(gzip.encode(utf8Bytes));
  }

  /// Compares two semantic version strings (e.g. `'0.7.0'` vs `'1.0.0'`).
  ///
  /// Returns a negative integer if `versionA < versionB`, `0` if equal, and a
  /// positive integer if `versionA > versionB`. Leading `v`/`V` prefixes and
  /// `+build` metadata are ignored; stable releases rank above pre-releases of
  /// the same `major.minor.patch`.
  static int compareSemVer(String versionA, String versionB) {
    final parsedA = _parseSemVer(versionA);
    final parsedB = _parseSemVer(versionB);
    if (parsedA == null && parsedB == null) return 0;
    if (parsedA == null) return -1;
    if (parsedB == null) return 1;

    for (var i = 0; i < 3; i++) {
      final diff = parsedA.core[i].compareTo(parsedB.core[i]);
      if (diff != 0) return diff;
    }

    final preA = parsedA.preRelease;
    final preB = parsedB.preRelease;
    if (preA == null && preB == null) return 0;
    if (preA == null) return 1;
    if (preB == null) return -1;

    final partsA = preA.split('.');
    final partsB = preB.split('.');
    final minLen = math.min(partsA.length, partsB.length);
    for (var i = 0; i < minLen; i++) {
      final segA = partsA[i];
      final segB = partsB[i];
      if (segA == segB) continue;
      final numA = int.tryParse(segA);
      final numB = int.tryParse(segB);
      if (numA != null && numB != null) {
        return numA.compareTo(numB);
      }
      if (numA != null) return -1;
      if (numB != null) return 1;
      return segA.compareTo(segB);
    }
    return partsA.length.compareTo(partsB.length);
  }

  /// Returns `true` when [currentAppVersion] satisfies [minAppVersion]
  /// (`currentAppVersion >= minAppVersion`), or when [minAppVersion] is empty.
  static bool isAppVersionCompatible({
    required String currentAppVersion,
    required String? minAppVersion,
  }) {
    final requiredMin = minAppVersion?.trim() ?? '';
    if (requiredMin.isEmpty) return true;
    return compareSemVer(currentAppVersion, requiredMin) >= 0;
  }

  /// Returns `true` when [remotePackVersion] is strictly newer than
  /// [localPackVersion].
  static bool hasNewerPackVersion({
    required String remotePackVersion,
    required String localPackVersion,
  }) {
    return compareSemVer(remotePackVersion, localPackVersion) > 0;
  }

  /// Computes the lowercase 64-character hexadecimal FIPS 180-4 SHA-256 digest
  /// of [bytes] using a zero-dependency pure-Dart implementation.
  static String computeSha256Hex(List<int> bytes) {
    return _PureSha256.hashHex(bytes);
  }

  /// Verifies [bytes] against [expectedSha256]. Returns `true` when
  /// [expectedSha256] is null/empty or matches the computed SHA-256 digest.
  static bool verifySha256(List<int> bytes, String? expectedSha256) {
    var normalized = expectedSha256?.trim().toLowerCase() ?? '';
    if (normalized.isEmpty) return true;
    if (normalized.startsWith('sha256:')) {
      normalized = normalized.substring('sha256:'.length).trim();
    } else if (normalized.startsWith('sha256-')) {
      normalized = normalized.substring('sha256-'.length).trim();
    }
    if (!_sha256HexPattern.hasMatch(normalized)) {
      return false;
    }
    return computeSha256Hex(bytes) == normalized;
  }

  static bool _isBuiltInId(String id) {
    for (final pack in AppThemePacks.builtIn) {
      if (pack.id == id) return true;
    }
    return false;
  }

  static String? _sanitizeRelativeAssetPath(String rawPath) {
    final unix = rawPath.trim().replaceAll('\\', '/');
    if (unix.isEmpty ||
        unix.startsWith('/') ||
        unix.contains(':') ||
        p.isAbsolute(rawPath.trim())) {
      return null;
    }
    final segments = <String>[];
    for (final part in unix.split('/')) {
      final trimmed = part.trim();
      if (trimmed.isEmpty || trimmed == '.') continue;
      if (trimmed == '..') return null;
      segments.add(trimmed);
    }
    if (segments.isEmpty) return null;
    if (segments.length == 1 &&
        segments.first.toLowerCase() == themeJsonFileName) {
      return null;
    }
    return segments.join('/');
  }

  static String _stripBase64Payload(String raw) {
    var text = raw.trim();
    final commaIndex = text.indexOf(',');
    if (commaIndex != -1 &&
        text.substring(0, commaIndex).toLowerCase().contains(';base64')) {
      text = text.substring(commaIndex + 1);
    }
    return text.replaceAll(RegExp(r'\s+'), '');
  }

  static ({List<int> core, String? preRelease})? _parseSemVer(String raw) {
    var normalized = raw.trim();
    if (normalized.isEmpty) return null;
    if (normalized.startsWith('v') || normalized.startsWith('V')) {
      normalized = normalized.substring(1).trim();
    }
    final plusIdx = normalized.indexOf('+');
    if (plusIdx != -1) {
      normalized = normalized.substring(0, plusIdx);
    }
    String? preRelease;
    final dashIdx = normalized.indexOf('-');
    if (dashIdx != -1) {
      preRelease = normalized.substring(dashIdx + 1).trim();
      if (preRelease.isEmpty) preRelease = null;
      normalized = normalized.substring(0, dashIdx);
    }
    if (normalized.isEmpty) return null;

    final segments = normalized.split('.');
    if (segments.isEmpty || segments.length > 3) return null;

    final core = <int>[];
    for (final segment in segments) {
      if (segment.isEmpty || !RegExp(r'^\d+$').hasMatch(segment)) {
        return null;
      }
      final parsed = int.tryParse(segment);
      if (parsed == null || parsed < 0) return null;
      core.add(parsed);
    }
    while (core.length < 3) {
      core.add(0);
    }
    return (core: core, preRelease: preRelease);
  }

  Future<Directory> _getThemePacksRootDirectory() async {
    final docsDir = await _documentsDirectoryProvider();
    return Directory(p.join(docsDir.path, themePacksDirName));
  }

  static Future<int> _calculateDirectorySizeBytes(Directory dir) async {
    var total = 0;
    try {
      await for (final entity in dir.list(recursive: true, followLinks: false)) {
        if (entity is File) {
          try {
            final len = await entity.length();
            if (len > 0) total += len;
          } catch (_) {}
        }
      }
    } catch (_) {}
    return total;
  }

  static Future<void> _safeDeleteDirectory(Directory dir) async {
    try {
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (_) {}
  }
}

/// Lightweight zero-dependency pure-Dart SHA-256 implementation deriving
/// round constants directly from prime roots per FIPS 180-4.
abstract final class _PureSha256 {
  static const int _mask32 = 0xFFFFFFFF;
  static const double _twoPow32 = 4294967296.0;

  static final List<int> _initialState = _deriveFractionalRoots(
    count: 8,
    cubeRoot: false,
  );
  static final List<int> _roundConstants = _deriveFractionalRoots(
    count: 64,
    cubeRoot: true,
  );

  static List<int> _deriveFractionalRoots({
    required int count,
    required bool cubeRoot,
  }) {
    final values = <int>[];
    var candidate = 2;
    while (values.length < count) {
      if (_isPrime(candidate)) {
        final root = cubeRoot
            ? _newtonCubeRoot(candidate.toDouble())
            : math.sqrt(candidate.toDouble());
        final fractional = root - root.floorToDouble();
        values.add((fractional * _twoPow32).floor() & _mask32);
      }
      candidate++;
    }
    return List<int>.unmodifiable(values);
  }

  static bool _isPrime(int n) {
    if (n < 2) return false;
    if (n == 2) return true;
    if (n.isEven) return false;
    for (var d = 3; d * d <= n; d += 2) {
      if (n % d == 0) return false;
    }
    return true;
  }

  static double _newtonCubeRoot(double n) {
    var x = math.pow(n, 1.0 / 3.0).toDouble();
    for (var i = 0; i < 4; i++) {
      x = (2.0 * x + n / (x * x)) / 3.0;
    }
    return x;
  }

  static int _rotr32(int value, int shift) {
    final v = value & _mask32;
    return (v >>> shift) | ((v << (32 - shift)) & _mask32);
  }

  static String hashHex(List<int> input) {
    final len = input.length;
    final paddedLen = ((len + 9 + 63) ~/ 64) * 64;
    final buffer = Uint8List(paddedLen);
    buffer.setRange(0, len, input);
    buffer[len] = 0x80;

    final bitLen = len * 8;
    final view = ByteData.sublistView(buffer);
    view.setUint32(
      paddedLen - 8,
      (bitLen ~/ 0x100000000) & _mask32,
      Endian.big,
    );
    view.setUint32(paddedLen - 4, bitLen & _mask32, Endian.big);

    var h0 = _initialState[0];
    var h1 = _initialState[1];
    var h2 = _initialState[2];
    var h3 = _initialState[3];
    var h4 = _initialState[4];
    var h5 = _initialState[5];
    var h6 = _initialState[6];
    var h7 = _initialState[7];

    final schedule = Uint32List(64);

    for (var offset = 0; offset < paddedLen; offset += 64) {
      for (var i = 0; i < 16; i++) {
        schedule[i] = view.getUint32(offset + i * 4, Endian.big);
      }
      for (var i = 16; i < 64; i++) {
        final w15 = schedule[i - 15];
        final w2 = schedule[i - 2];
        final s0 = _rotr32(w15, 7) ^ _rotr32(w15, 18) ^ (w15 >>> 3);
        final s1 = _rotr32(w2, 17) ^ _rotr32(w2, 19) ^ (w2 >>> 10);
        schedule[i] =
            (schedule[i - 16] + s0 + schedule[i - 7] + s1) & _mask32;
      }

      var a = h0;
      var b = h1;
      var c = h2;
      var d = h3;
      var e = h4;
      var f = h5;
      var g = h6;
      var h = h7;

      for (var i = 0; i < 64; i++) {
        final sum1 = _rotr32(e, 6) ^ _rotr32(e, 11) ^ _rotr32(e, 25);
        final choice = (e & f) ^ ((~e & _mask32) & g);
        final temp1 =
            (h + sum1 + choice + _roundConstants[i] + schedule[i]) & _mask32;
        final sum0 = _rotr32(a, 2) ^ _rotr32(a, 13) ^ _rotr32(a, 22);
        final majority = (a & b) ^ (a & c) ^ (b & c);
        final temp2 = (sum0 + majority) & _mask32;

        h = g;
        g = f;
        f = e;
        e = (d + temp1) & _mask32;
        d = c;
        c = b;
        b = a;
        a = (temp1 + temp2) & _mask32;
      }

      h0 = (h0 + a) & _mask32;
      h1 = (h1 + b) & _mask32;
      h2 = (h2 + c) & _mask32;
      h3 = (h3 + d) & _mask32;
      h4 = (h4 + e) & _mask32;
      h5 = (h5 + f) & _mask32;
      h6 = (h6 + g) & _mask32;
      h7 = (h7 + h) & _mask32;
    }

    final sb = StringBuffer()
      ..write(h0.toRadixString(16).padLeft(8, '0'))
      ..write(h1.toRadixString(16).padLeft(8, '0'))
      ..write(h2.toRadixString(16).padLeft(8, '0'))
      ..write(h3.toRadixString(16).padLeft(8, '0'))
      ..write(h4.toRadixString(16).padLeft(8, '0'))
      ..write(h5.toRadixString(16).padLeft(8, '0'))
      ..write(h6.toRadixString(16).padLeft(8, '0'))
      ..write(h7.toRadixString(16).padLeft(8, '0'));
    return sb.toString();
  }
}
