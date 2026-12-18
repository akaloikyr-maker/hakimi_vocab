import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Metadata for the currently installed application build.
class AppVersionInfo {
  const AppVersionInfo({
    required this.version,
    required this.buildNumber,
    this.appName = 'HakimiVocab',
    this.packageName = '',
  });

  final String version;
  final String buildNumber;
  final String appName;
  final String packageName;

  /// Human-readable version label, e.g. `v0.4.3 (1)`.
  String get displayLabel {
    final cleanVersion =
        version.startsWith('v') || version.startsWith('V')
            ? version.substring(1)
            : version;
    if (buildNumber.trim().isEmpty) {
      return 'v$cleanVersion';
    }
    return 'v$cleanVersion ($buildNumber)';
  }
}

/// Parsed GitHub Release metadata with an installable Android APK asset.
class AppUpdateReleaseInfo {
  const AppUpdateReleaseInfo({
    required this.tagName,
    required this.releaseName,
    required this.changelog,
    required this.apkName,
    required this.apkDownloadUrl,
    required this.apkSizeBytes,
    this.htmlUrl = '',
    this.publishedAt,
  });

  final String tagName;
  final String releaseName;
  final String changelog;
  final String apkName;
  final String apkDownloadUrl;
  final int apkSizeBytes;
  final String htmlUrl;
  final DateTime? publishedAt;

  /// Normalized display tag starting with `v`, e.g. `v0.4.4`.
  String get versionLabel {
    final trimmed = tagName.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('v') || trimmed.startsWith('V')) {
      return 'v${trimmed.substring(1)}';
    }
    return 'v$trimmed';
  }

  String get formattedSize => AppUpdateService.formatByteSize(apkSizeBytes);
}

/// Download route options offered in the in-app update dialog.
enum UpdateDownloadRoute {
  accelerated('应用内加速下载', '优先使用国内加速节点，失败自动回退直链'),
  direct('GitHub 直连下载', '直接从 GitHub Releases 官方线路下载');

  const UpdateDownloadRoute(this.label, this.description);

  final String label;
  final String description;
}

/// Result returned by [AppUpdateService.checkForUpdate].
class AppUpdateCheckResult {
  const AppUpdateCheckResult({
    this.currentVersion,
    this.latestRelease,
    required this.hasUpdate,
    this.errorMessage,
  });

  final AppVersionInfo? currentVersion;
  final AppUpdateReleaseInfo? latestRelease;
  final bool hasUpdate;
  final String? errorMessage;

  bool get isError => errorMessage != null;
}

/// Exception thrown when an in-progress APK download is cancelled by the user.
class UpdateDownloadCancelledException implements Exception {
  const UpdateDownloadCancelledException();

  @override
  String toString() => '下载已取消';
}

/// Cooperative cancellation handle for streaming APK downloads.
class UpdateDownloadCancelToken {
  bool _isCancelled = false;
  VoidCallback? _onCancel;

  bool get isCancelled => _isCancelled;

  void bindOnCancel(VoidCallback? callback) {
    _onCancel = callback;
    if (_isCancelled) {
      callback?.call();
    }
  }

  void cancel() {
    if (_isCancelled) return;
    _isCancelled = true;
    _onCancel?.call();
  }
}

/// Progress snapshot emitted while streaming an update APK to temporary cache.
class UpdateDownloadProgress {
  const UpdateDownloadProgress({
    required this.receivedBytes,
    required this.totalBytes,
    required this.statusText,
  });

  final int receivedBytes;
  final int? totalBytes;
  final String statusText;

  double? get fraction {
    final total = totalBytes;
    if (total == null || total <= 0) return null;
    return (receivedBytes / total).clamp(0.0, 1.0);
  }
}

/// Service managing version inspection, GitHub Releases update checks,
/// accelerated/direct streaming APK downloads, and system installer launch.
class AppUpdateService {
  AppUpdateService._();

  static final AppUpdateService instance = AppUpdateService._();

  static const String latestReleaseEndpoint =
      'https://api.github.com/repos/akaloikyr-maker/hakimi_vocab/releases/latest';

  static const String userAgent = 'HakimiVocab';

  static const String updateApkFileName = 'hakimi_vocab_update.apk';

  static const String defaultProxyPrefix = 'https://ghfast.top/';

  /// Switchable acceleration mirror prefixes tried before direct GitHub fallback.
  static const List<String> mirrorProxyPrefixes = [
    'https://ghfast.top/',
    'https://gh-proxy.com/',
  ];

  static const Duration defaultCheckTimeout = Duration(seconds: 10);
  static const Duration defaultConnectTimeout = Duration(seconds: 15);

  /// Notifier holding the latest detected update during the current app session
  /// so the Profile screen can surface a subtle update badge.
  final ValueNotifier<AppUpdateReleaseInfo?> availableUpdateNotifier =
      ValueNotifier<AppUpdateReleaseInfo?>(null);

  bool _hasCompletedSilentCheck = false;
  bool _silentCheckInFlight = false;
  bool _isDownloading = false;

  /// Resets session-level silent check state (for unit/widget tests).
  @visibleForTesting
  void resetSessionState() {
    _hasCompletedSilentCheck = false;
    _silentCheckInFlight = false;
    _isDownloading = false;
    availableUpdateNotifier.value = null;
  }

  /// Removes leftover update APK files (`hakimi_vocab_update.apk`) and
  /// unfinished temporary download artifacts from the temporary/cache
  /// directory. All filesystem and platform errors are silently ignored.
  ///
  /// Returns the number of stale files deleted.
  Future<int> cleanupStaleUpdateApks({
    Future<Directory> Function()? tempDirectoryProvider,
    Future<Directory?> Function()? cacheDirectoryProvider,
  }) async {
    if (_isDownloading) return 0;

    final candidateDirs = <Directory>[];
    final seenPaths = <String>{};

    Future<void> collectDir(Future<Directory?> Function() provider) async {
      try {
        final dir = await provider();
        if (dir == null) return;
        final normalized = p.normalize(dir.path);
        if (seenPaths.add(normalized)) {
          candidateDirs.add(dir);
        }
      } catch (_) {
        // Silently ignore unavailable platform directories.
      }
    }

    if (tempDirectoryProvider != null || cacheDirectoryProvider != null) {
      if (tempDirectoryProvider != null) {
        await collectDir(tempDirectoryProvider);
      }
      if (cacheDirectoryProvider != null) {
        await collectDir(cacheDirectoryProvider);
      }
    } else {
      await collectDir(getTemporaryDirectory);
      await collectDir(getApplicationCacheDirectory);
    }

    var deletedCount = 0;
    const directTargets = <String>[
      updateApkFileName,
      '$updateApkFileName.part',
      '$updateApkFileName.tmp',
    ];

    for (final dir in candidateDirs) {
      try {
        if (!await dir.exists()) continue;

        final deletedPaths = <String>{};
        for (final fileName in directTargets) {
          final targetPath = p.join(dir.path, fileName);
          if (await _safeDeleteWithResult(targetPath)) {
            deletedPaths.add(p.normalize(targetPath));
            deletedCount++;
          }
        }

        await for (final entity in dir.list(followLinks: false)) {
          if (entity is! File) continue;
          final normalizedPath = p.normalize(entity.path);
          if (deletedPaths.contains(normalizedPath)) continue;
          final baseName = p.basename(entity.path).toLowerCase();
          if (_isStaleUpdateArtifactName(baseName)) {
            if (await _safeDeleteWithResult(entity.path)) {
              deletedPaths.add(normalizedPath);
              deletedCount++;
            }
          }
        }
      } catch (_) {
        // Best-effort cleanup only; never interrupt app startup.
      }
    }

    return deletedCount;
  }

  static bool _isStaleUpdateArtifactName(String lowerBaseName) {
    final lowerTarget = updateApkFileName.toLowerCase();
    return lowerBaseName == lowerTarget ||
        lowerBaseName.startsWith('$lowerTarget.') ||
        (lowerBaseName.startsWith('hakimi_vocab_update') &&
            (lowerBaseName.endsWith('.apk') ||
                lowerBaseName.endsWith('.part') ||
                lowerBaseName.endsWith('.tmp')));
  }

  /// Reads the currently installed app version and build number via `package_info_plus`.
  Future<AppVersionInfo?> getCurrentVersionInfo() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (info.version.trim().isEmpty) return null;
      return AppVersionInfo(
        version: info.version.trim(),
        buildNumber: info.buildNumber.trim(),
        appName: info.appName,
        packageName: info.packageName,
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Strict SemVer comparison (`major.minor.patch`) returning `true` iff
  /// [remoteTag] represents a strictly newer version than [localVersion].
  ///
  /// Automatically strips leading `v`/`V` prefixes and build metadata (`+...`).
  /// If core `major.minor.patch` are identical, a stable remote release is
  /// considered newer than a pre-release local version (e.g. `0.4.3` > `0.4.3-beta.1`).
  static bool isNewerVersion(String remoteTag, String localVersion) {
    final remote = _parseSemVer(remoteTag);
    final local = _parseSemVer(localVersion);
    if (remote == null || local == null) return false;

    for (var i = 0; i < 3; i++) {
      if (remote.core[i] != local.core[i]) {
        return remote.core[i] > local.core[i];
      }
    }

    if (local.preRelease != null && remote.preRelease == null) {
      return true;
    }
    return false;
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

    final parsed = <int>[];
    for (final segment in segments) {
      if (segment.isEmpty || !RegExp(r'^\d+$').hasMatch(segment)) {
        return null;
      }
      final value = int.tryParse(segment);
      if (value == null || value < 0) return null;
      parsed.add(value);
    }
    while (parsed.length < 3) {
      parsed.add(0);
    }
    return (core: parsed, preRelease: preRelease);
  }

  /// Parses a GitHub Releases `/releases/latest` JSON payload and extracts the
  /// primary `.apk` asset download URL, size, and release changelog.
  static AppUpdateReleaseInfo? parseLatestReleaseJson(
    Map<String, dynamic> json,
  ) {
    final tagName = (json['tag_name'] as String?)?.trim() ?? '';
    if (tagName.isEmpty) return null;

    final rawAssets = json['assets'];
    if (rawAssets is! List) return null;

    Map<String, dynamic>? selectedApk;
    var selectedPriority = -1;

    for (final item in rawAssets) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final name = (map['name'] as String?)?.trim() ?? '';
      final downloadUrl = (map['browser_download_url'] as String?)?.trim() ?? '';
      if (!name.toLowerCase().endsWith('.apk') || downloadUrl.isEmpty) {
        continue;
      }
      final uri = Uri.tryParse(downloadUrl);
      if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) {
        continue;
      }

      final lowerName = name.toLowerCase();
      final priority = lowerName.contains('arm64') ||
              lowerName.contains('universal') ||
              lowerName.contains('release')
          ? 2
          : 1;
      if (priority > selectedPriority) {
        selectedApk = map;
        selectedPriority = priority;
      }
    }

    if (selectedApk == null) return null;

    final rawBody = (json['body'] as String?)?.trim() ?? '';
    final releaseName = (json['name'] as String?)?.trim() ?? '';
    final htmlUrl = (json['html_url'] as String?)?.trim() ?? '';
    final publishedRaw = (json['published_at'] as String?)?.trim();
    final rawSize = selectedApk['size'];
    final sizeBytes = rawSize is int
        ? rawSize
        : (rawSize is num ? rawSize.toInt() : 0);

    return AppUpdateReleaseInfo(
      tagName: tagName,
      releaseName: releaseName.isNotEmpty ? releaseName : tagName,
      changelog: rawBody.isNotEmpty ? rawBody : '包含功能优化与已知问题修复。',
      apkName: (selectedApk['name'] as String).trim(),
      apkDownloadUrl: (selectedApk['browser_download_url'] as String).trim(),
      apkSizeBytes: sizeBytes < 0 ? 0 : sizeBytes,
      htmlUrl: htmlUrl,
      publishedAt:
          publishedRaw != null ? DateTime.tryParse(publishedRaw) : null,
    );
  }

  /// Prepends [proxyPrefix] to [directUrl] for China mirror acceleration while
  /// avoiding duplicate prefixes and normalizing trailing slashes.
  static String buildAcceleratedUrl(
    String directUrl, {
    String proxyPrefix = defaultProxyPrefix,
  }) {
    final trimmedUrl = directUrl.trim();
    final trimmedPrefix = proxyPrefix.trim();
    if (trimmedUrl.isEmpty || trimmedPrefix.isEmpty) {
      return trimmedUrl;
    }
    final normalizedPrefix =
        trimmedPrefix.endsWith('/') ? trimmedPrefix : '$trimmedPrefix/';
    if (trimmedUrl.startsWith(normalizedPrefix)) {
      return trimmedUrl;
    }
    return '$normalizedPrefix$trimmedUrl';
  }

  /// Builds the ordered candidate URL list for a chosen [route].
  /// For [UpdateDownloadRoute.accelerated], starts with [preferredProxyPrefix]
  /// and automatically falls back to direct GitHub URL if acceleration fails.
  static List<String> buildCandidateDownloadUrls({
    required String directUrl,
    required UpdateDownloadRoute route,
    String preferredProxyPrefix = defaultProxyPrefix,
  }) {
    final trimmedDirect = directUrl.trim();
    if (trimmedDirect.isEmpty) return const [];
    if (route == UpdateDownloadRoute.direct) {
      return [trimmedDirect];
    }

    final candidates = <String>[];
    void addUnique(String url) {
      if (url.isNotEmpty && !candidates.contains(url)) {
        candidates.add(url);
      }
    }

    final primary = buildAcceleratedUrl(
      trimmedDirect,
      proxyPrefix: preferredProxyPrefix,
    );
    addUnique(primary);
    addUnique(trimmedDirect);
    return List<String>.unmodifiable(candidates);
  }

  /// Formats a byte count into human-readable size text.
  static String formatByteSize(int bytes) {
    if (bytes <= 0) return '未知大小';
    const kb = 1024.0;
    const mb = 1024.0 * 1024.0;
    if (bytes >= mb) {
      return '${(bytes / mb).toStringAsFixed(1)} MB';
    }
    if (bytes >= kb) {
      return '${(bytes / kb).toStringAsFixed(0)} KB';
    }
    return '$bytes B';
  }

  /// Checks GitHub Releases once per app session without surfacing errors.
  /// Returns the new [AppUpdateReleaseInfo] if an update is available, or `null`.
  Future<AppUpdateReleaseInfo?> checkForUpdateSilentlyOnce({
    http.Client? client,
  }) async {
    if (_hasCompletedSilentCheck || _silentCheckInFlight) {
      return availableUpdateNotifier.value;
    }
    _silentCheckInFlight = true;
    try {
      final result = await checkForUpdate(client: client);
      _hasCompletedSilentCheck = true;
      if (result.hasUpdate && result.latestRelease != null) {
        return result.latestRelease;
      }
      return null;
    } catch (_) {
      _hasCompletedSilentCheck = true;
      return null;
    } finally {
      _silentCheckInFlight = false;
    }
  }

  /// Queries GitHub Releases `/releases/latest` and compares against the
  /// installed application version.
  Future<AppUpdateCheckResult> checkForUpdate({
    http.Client? client,
    Duration timeout = defaultCheckTimeout,
  }) async {
    final currentVersion = await getCurrentVersionInfo();
    if (currentVersion == null) {
      return const AppUpdateCheckResult(
        hasUpdate: false,
        errorMessage: '无法读取当前应用版本信息',
      );
    }

    final ownedClient = client == null;
    final httpClient = client ?? http.Client();
    try {
      final response = await httpClient
          .get(
            Uri.parse(latestReleaseEndpoint),
            headers: const {
              'Accept': 'application/vnd.github+json',
              'User-Agent': userAgent,
            },
          )
          .timeout(timeout);

      if (response.statusCode != 200) {
        return AppUpdateCheckResult(
          currentVersion: currentVersion,
          hasUpdate: false,
          errorMessage: '检查更新失败 (HTTP ${response.statusCode})',
        );
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        return AppUpdateCheckResult(
          currentVersion: currentVersion,
          hasUpdate: false,
          errorMessage: '更新响应数据格式异常',
        );
      }

      final latest = parseLatestReleaseJson(decoded);
      if (latest == null) {
        return AppUpdateCheckResult(
          currentVersion: currentVersion,
          hasUpdate: false,
        );
      }

      final hasNewer = isNewerVersion(latest.tagName, currentVersion.version);
      if (hasNewer) {
        availableUpdateNotifier.value = latest;
      } else {
        availableUpdateNotifier.value = null;
      }

      return AppUpdateCheckResult(
        currentVersion: currentVersion,
        latestRelease: latest,
        hasUpdate: hasNewer,
      );
    } on TimeoutException {
      return AppUpdateCheckResult(
        currentVersion: currentVersion,
        hasUpdate: false,
        errorMessage: '网络连接超时，请稍后重试',
      );
    } on SocketException {
      return AppUpdateCheckResult(
        currentVersion: currentVersion,
        hasUpdate: false,
        errorMessage: '网络未连接，请检查网络设置',
      );
    } catch (_) {
      return AppUpdateCheckResult(
        currentVersion: currentVersion,
        hasUpdate: false,
        errorMessage: '检查更新失败，请稍后重试',
      );
    } finally {
      if (ownedClient) {
        httpClient.close();
      }
    }
  }

  /// Streams the update APK into temporary cache (`hakimi_vocab_update.apk`),
  /// supporting mirror fallback, live progress updates, and cancellation.
  Future<File> downloadApk({
    required AppUpdateReleaseInfo release,
    required UpdateDownloadRoute route,
    String proxyPrefix = defaultProxyPrefix,
    UpdateDownloadCancelToken? cancelToken,
    void Function(UpdateDownloadProgress progress)? onProgress,
  }) async {
    final candidates = buildCandidateDownloadUrls(
      directUrl: release.apkDownloadUrl,
      route: route,
      preferredProxyPrefix: proxyPrefix,
    );
    if (candidates.isEmpty) {
      throw const HttpException('无效的安装包下载地址');
    }

    final tempDir = await getTemporaryDirectory();
    final targetPath = p.join(tempDir.path, updateApkFileName);
    final partPath = '$targetPath.part';

    _isDownloading = true;
    try {
      Object? lastError;
      for (var i = 0; i < candidates.length; i++) {
        if (cancelToken?.isCancelled ?? false) {
          throw const UpdateDownloadCancelledException();
        }

        final url = candidates[i];
        final isMirrorAttempt = route == UpdateDownloadRoute.accelerated &&
            i < candidates.length - 1;
        final isFallbackDirect =
            route == UpdateDownloadRoute.accelerated && i > 0;

        onProgress?.call(
          UpdateDownloadProgress(
            receivedBytes: 0,
            totalBytes:
                release.apkSizeBytes > 0 ? release.apkSizeBytes : null,
            statusText: isFallbackDirect
                ? '加速节点不可用，已自动回退 GitHub 直链...'
                : (isMirrorAttempt
                    ? '正在连接国内加速节点...'
                    : '正在连接 GitHub 直链...'),
          ),
        );

        try {
          final file = await _streamDownloadToFile(
            url: url,
            partPath: partPath,
            targetPath: targetPath,
            expectedSizeBytes:
                release.apkSizeBytes > 0 ? release.apkSizeBytes : null,
            statusLabel: isFallbackDirect
                ? 'GitHub 直链下载中...'
                : (isMirrorAttempt ? '加速线路下载中...' : 'GitHub 直链下载中...'),
            cancelToken: cancelToken,
            onProgress: onProgress,
          );
          return file;
        } on UpdateDownloadCancelledException {
          await _safeDelete(partPath);
          rethrow;
        } catch (error) {
          await _safeDelete(partPath);
          lastError = error;
          if (cancelToken?.isCancelled ?? false) {
            throw const UpdateDownloadCancelledException();
          }
        }
      }

      throw Exception(
        lastError != null
            ? '下载安装包失败：$lastError'
            : '下载安装包失败，请切换路线或复制链接',
      );
    } finally {
      _isDownloading = false;
    }
  }

  Future<File> _streamDownloadToFile({
    required String url,
    required String partPath,
    required String targetPath,
    required int? expectedSizeBytes,
    required String statusLabel,
    required UpdateDownloadCancelToken? cancelToken,
    required void Function(UpdateDownloadProgress progress)? onProgress,
  }) async {
    final client = http.Client();
    IOSink? sink;
    StreamSubscription<List<int>>? subscription;

    void abortClient() {
      client.close();
    }

    cancelToken?.bindOnCancel(abortClient);

    try {
      final request = http.Request('GET', Uri.parse(url))
        ..headers['User-Agent'] = userAgent
        ..headers['Accept'] = 'application/octet-stream, */*';

      final response = await client.send(request).timeout(defaultConnectTimeout);
      if (cancelToken?.isCancelled ?? false) {
        throw const UpdateDownloadCancelledException();
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException('HTTP ${response.statusCode}', uri: Uri.parse(url));
      }

      final contentType =
          (response.headers['content-type'] ?? '').toLowerCase();
      if (contentType.contains('text/html')) {
        throw const FormatException('下载节点返回了非 APK 页面内容');
      }

      final contentLength = response.contentLength;
      final totalBytes = (contentLength != null && contentLength > 0)
          ? contentLength
          : expectedSizeBytes;

      final partFile = File(partPath);
      await partFile.parent.create(recursive: true);
      if (await partFile.exists()) {
        await partFile.delete();
      }
      sink = partFile.openWrite();

      var received = 0;
      var lastEmitMs = 0;
      final completer = Completer<void>();

      subscription = response.stream.listen(
        (chunk) {
          if (cancelToken?.isCancelled ?? false) {
            subscription?.cancel();
            if (!completer.isCompleted) {
              completer.completeError(const UpdateDownloadCancelledException());
            }
            return;
          }
          sink?.add(chunk);
          received += chunk.length;
          final nowMs = DateTime.now().millisecondsSinceEpoch;
          if (nowMs - lastEmitMs >= 80 ||
              (totalBytes != null && received >= totalBytes)) {
            lastEmitMs = nowMs;
            onProgress?.call(
              UpdateDownloadProgress(
                receivedBytes: received,
                totalBytes: totalBytes,
                statusText: statusLabel,
              ),
            );
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          if (!completer.isCompleted) {
            if (cancelToken?.isCancelled ?? false) {
              completer.completeError(const UpdateDownloadCancelledException());
            } else {
              completer.completeError(error, stackTrace);
            }
          }
        },
        onDone: () {
          if (!completer.isCompleted) {
            if (cancelToken?.isCancelled ?? false) {
              completer.completeError(const UpdateDownloadCancelledException());
            } else {
              completer.complete();
            }
          }
        },
        cancelOnError: true,
      );

      await completer.future;
      await sink.flush();
      await sink.close();
      sink = null;

      if (cancelToken?.isCancelled ?? false) {
        throw const UpdateDownloadCancelledException();
      }

      final downloadedLength = await partFile.length();
      if (downloadedLength <= 0) {
        throw const FileSystemException('下载的安装包为空文件');
      }

      final targetFile = File(targetPath);
      if (await targetFile.exists()) {
        await targetFile.delete();
      }
      final finalFile = await partFile.rename(targetPath);
      final finalSize = await finalFile.length();
      if (finalSize <= 0) {
        throw const FileSystemException('安装包校验失败');
      }

      onProgress?.call(
        UpdateDownloadProgress(
          receivedBytes: finalSize,
          totalBytes: finalSize,
          statusText: '下载完成，正在拉起系统安装...',
        ),
      );
      return finalFile;
    } finally {
      cancelToken?.bindOnCancel(null);
      await subscription?.cancel();
      if (sink != null) {
        try {
          await sink.close();
        } catch (_) {}
      }
      client.close();
    }
  }

  Future<void> _safeDelete(String path) async {
    await _safeDeleteWithResult(path);
  }

  Future<bool> _safeDeleteWithResult(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
        return true;
      }
    } catch (_) {}
    return false;
  }

  /// Launches the system package installer for the downloaded APK using `open_filex`.
  Future<OpenResult> installApk(String filePath) async {
    final file = File(filePath);
    if (!await file.exists() || await file.length() <= 0) {
      return OpenResult(
        type: ResultType.fileNotFound,
        message: '安装包文件不存在或已损坏',
      );
    }
    return OpenFilex.open(
      filePath,
      type: 'application/vnd.android.package-archive',
    );
  }
}
