import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../services/app_update_service.dart';
import '../services/theme_pack_manager.dart';
import '../theme/app_theme_pack.dart';

/// Parsed `themes_catalog.json` document published under the `theme-store`
/// GitHub Release.
@immutable
class ThemeStoreCatalog {
  const ThemeStoreCatalog({
    required this.schemaVersion,
    required this.packs,
  });

  final int schemaVersion;
  final List<ThemeStoreCatalogEntry> packs;

  static ThemeStoreCatalog fromJson(Map<String, dynamic> json) {
    final schemaVersion = ThemeJsonParser.parseInt(json['schema_version']) ?? 1;
    final rawPacks = json['packs'];
    final entries = <ThemeStoreCatalogEntry>[];
    final seenIds = <String>{};

    if (rawPacks is List) {
      for (final item in rawPacks) {
        final map = ThemeJsonParser.asMap(item);
        if (map == null) continue;
        final parsed = ThemeStoreCatalogEntry.tryFromJson(map);
        if (parsed != null && seenIds.add(parsed.id)) {
          entries.add(parsed);
        }
      }
    }

    return ThemeStoreCatalog(
      schemaVersion: schemaVersion,
      packs: List<ThemeStoreCatalogEntry>.unmodifiable(entries),
    );
  }
}

/// Single theme pack listing inside `themes_catalog.json`.
@immutable
class ThemeStoreCatalogEntry {
  const ThemeStoreCatalogEntry({
    required this.id,
    required this.name,
    required this.series,
    required this.packVersion,
    required this.minAppVersion,
    required this.sizeBytes,
    required this.previewColors,
    required this.description,
    required this.downloadUrl,
    this.sha256,
  });

  final String id;
  final String name;
  final String series;
  final String packVersion;
  final String minAppVersion;
  final int sizeBytes;
  final List<Color> previewColors;
  final String description;
  final String downloadUrl;
  final String? sha256;

  /// Always returns exactly 4 preview colors for consistent 4-dot rendering.
  List<Color> get fourPreviewColors {
    if (previewColors.length >= 4) {
      return List<Color>.unmodifiable(previewColors.take(4));
    }
    const defaults = <Color>[
      Color(0xFF070912),
      Color(0xFF14132A),
      Color(0xFFA78BFA),
      Color(0xFF38BDF8),
    ];
    final padded = <Color>[...previewColors];
    for (var i = padded.length; i < 4; i++) {
      padded.add(defaults[i % defaults.length]);
    }
    return List<Color>.unmodifiable(padded);
  }

  static ThemeStoreCatalogEntry? tryFromJson(Map<String, dynamic> json) {
    final rawId = ThemeJsonParser.parseString(json['id']);
    final name = ThemeJsonParser.parseString(json['name']);
    final downloadUrl = ThemeJsonParser.parseString(
      ThemeJsonParser.pick(json, const ['download_url', 'downloadUrl']),
    );
    if (rawId == null || name == null || downloadUrl == null) {
      return null;
    }

    final uri = Uri.tryParse(downloadUrl);
    if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) {
      return null;
    }

    final id = rawId.toLowerCase();
    final series = ThemeJsonParser.parseString(json['series']) ?? '主题工坊';
    final packVersion = ThemeJsonParser.parseString(
          ThemeJsonParser.pick(
            json,
            const ['pack_version', 'packVersion', 'version'],
          ),
        ) ??
        '1.0.0';
    final minAppVersion = ThemeJsonParser.parseString(
          ThemeJsonParser.pick(
            json,
            const ['min_app_version', 'minAppVersion'],
          ),
        ) ??
        '';
    final rawSize = ThemeJsonParser.parseInt(
          ThemeJsonParser.pick(json, const ['size_bytes', 'sizeBytes']),
        ) ??
        0;
    final parsedColors = ThemeJsonParser.parseColorList(
      ThemeJsonParser.pick(json, const ['preview_colors', 'previewColors']),
    );
    final description =
        ThemeJsonParser.parseString(json['description']) ?? '扩展动态视觉与陪伴主题包';
    final sha256 = ThemeJsonParser.parseString(json['sha256'])?.toLowerCase();

    return ThemeStoreCatalogEntry(
      id: id,
      name: name,
      series: series,
      packVersion: packVersion,
      minAppVersion: minAppVersion,
      sizeBytes: rawSize < 0 ? 0 : rawSize,
      previewColors: parsedColors,
      description: description,
      downloadUrl: downloadUrl,
      sha256: sha256,
    );
  }
}

/// The 4 mutually exclusive card operation states in the GitHub Theme Store.
enum ThemeStoreCardAction {
  download('下载'),
  useNow('立即使用'),
  update('更新'),
  upgradeApp('需升级 App');

  const ThemeStoreCardAction(this.label);

  final String label;
}

@immutable
class _PackDownloadSnapshot {
  const _PackDownloadSnapshot({
    required this.receivedBytes,
    required this.totalBytes,
    this.isUnpacking = false,
  });

  final int receivedBytes;
  final int? totalBytes;
  final bool isUnpacking;

  double? get fraction {
    if (isUnpacking) return 1.0;
    final total = totalBytes;
    if (total == null || total <= 0) return null;
    return (receivedBytes / total).clamp(0.0, 1.0);
  }

  int? get percentage {
    final f = fraction;
    if (f == null) return null;
    return (f * 100).round().clamp(0, 100);
  }
}

/// GitHub Release (`theme-store`) dynamic skin store screen supporting catalog
/// browsing, version compatibility & update detection, streaming progress
/// display, pure-Dart SHA-256 verification, atomic unpacking, and one-tap
/// theme activation.
class ThemeStoreScreen extends StatefulWidget {
  const ThemeStoreScreen({
    super.key,
    this.packManager,
    this.updateService,
    this.httpClient,
    this.catalogUrlOverride,
    this.currentAppVersionOverride,
    this.initialRoute = UpdateDownloadRoute.accelerated,
  });

  static const String themeStoreReleaseTag = 'theme-store';
  static const String catalogFileName = 'themes_catalog.json';

  /// Derives `<owner>/<repo>` directly from [AppUpdateService.latestReleaseEndpoint]
  /// so repository configuration stays unified in a single source of truth.
  static String get githubRepoSlug {
    final uri = Uri.tryParse(AppUpdateService.latestReleaseEndpoint);
    final segments = uri?.pathSegments ?? const <String>[];
    final reposIndex = segments.indexOf('repos');
    if (reposIndex != -1 && segments.length >= reposIndex + 3) {
      return '${segments[reposIndex + 1]}/${segments[reposIndex + 2]}';
    }
    return 'akaloikyr-maker/hakimi_vocab';
  }

  /// Direct `themes_catalog.json` asset URL under the `theme-store` Release.
  static String get defaultCatalogAssetUrl =>
      'https://github.com/$githubRepoSlug/releases/download/'
      '$themeStoreReleaseTag/$catalogFileName';

  /// GitHub Releases API endpoint for the `theme-store` tag.
  static String get releaseTagApiEndpoint =>
      'https://api.github.com/repos/$githubRepoSlug/releases/tags/'
      '$themeStoreReleaseTag';

  /// Resolves the exact [ThemeStoreCardAction] for [entry] given
  /// [currentAppVersion] and any locally [installedPack].
  static ThemeStoreCardAction resolveCardAction({
    required ThemeStoreCatalogEntry entry,
    required String currentAppVersion,
    required AppThemePack? installedPack,
  }) {
    final isCompatible = ThemePackManager.isAppVersionCompatible(
      currentAppVersion: currentAppVersion,
      minAppVersion: entry.minAppVersion,
    );
    if (!isCompatible) {
      return ThemeStoreCardAction.upgradeApp;
    }
    if (installedPack == null || installedPack.isBuiltIn) {
      return ThemeStoreCardAction.download;
    }
    final hasUpdate = ThemePackManager.hasNewerPackVersion(
      remotePackVersion: entry.packVersion,
      localPackVersion: installedPack.packVersion,
    );
    if (hasUpdate) {
      return ThemeStoreCardAction.update;
    }
    return ThemeStoreCardAction.useNow;
  }

  final ThemePackManager? packManager;
  final AppUpdateService? updateService;
  final http.Client? httpClient;
  final String? catalogUrlOverride;
  final String? currentAppVersionOverride;
  final UpdateDownloadRoute initialRoute;

  @override
  State<ThemeStoreScreen> createState() => _ThemeStoreScreenState();
}

class _ThemeStoreScreenState extends State<ThemeStoreScreen> {
  static const String _allSeriesFilter = '全部';

  late final ThemePackManager _packManager =
      widget.packManager ?? ThemePackManager.instance;
  late final AppUpdateService _updateService =
      widget.updateService ?? AppUpdateService.instance;

  late UpdateDownloadRoute _downloadRoute = widget.initialRoute;
  final Map<String, _PackDownloadSnapshot> _downloads =
      <String, _PackDownloadSnapshot>{};
  final Map<String, http.Client> _activeDownloadClients =
      <String, http.Client>{};

  ThemeStoreCatalog? _catalog;
  String _currentAppVersion = '0.7.0';
  String _selectedSeries = _allSeriesFilter;
  String? _errorMessage;
  bool _isLoading = true;
  int _loadEpoch = 0;

  @override
  void initState() {
    super.initState();
    _loadStoreData();
  }

  @override
  void dispose() {
    for (final client in _activeDownloadClients.values) {
      client.close();
    }
    _activeDownloadClients.clear();
    super.dispose();
  }

  Future<void> _loadStoreData() async {
    final requestId = ++_loadEpoch;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      await _packManager.scanAndLoadInstalledPacks();

      var resolvedAppVersion = widget.currentAppVersionOverride?.trim() ?? '';
      if (resolvedAppVersion.isEmpty) {
        final versionInfo = await _updateService.getCurrentVersionInfo();
        resolvedAppVersion = versionInfo?.version.trim() ?? '';
      }
      if (resolvedAppVersion.isEmpty) {
        resolvedAppVersion = '0.7.0';
      }

      final catalog = await _fetchCatalog();
      if (!mounted || requestId != _loadEpoch) return;

      final availableSeries = <String>{
        _allSeriesFilter,
        for (final item in catalog.packs) item.series,
      };
      setState(() {
        _currentAppVersion = resolvedAppVersion;
        _catalog = catalog;
        if (!availableSeries.contains(_selectedSeries)) {
          _selectedSeries = _allSeriesFilter;
        }
        _isLoading = false;
        _errorMessage = null;
      });
    } on TimeoutException {
      _setLoadError(requestId, '连接主题商店超时，请检查网络或切换线路后重试');
    } on SocketException {
      _setLoadError(requestId, '当前网络未连接，请检查网络设置后重试');
    } on http.ClientException {
      _setLoadError(requestId, '网络请求失败，请检查网络连接后重试');
    } catch (error) {
      final detail = error.toString().replaceFirst('Exception: ', '').trim();
      _setLoadError(
        requestId,
        detail.isNotEmpty ? detail : '获取主题目录失败，请稍后重试',
      );
    }
  }

  void _setLoadError(int requestId, String message) {
    if (!mounted || requestId != _loadEpoch) return;
    setState(() {
      _isLoading = false;
      _errorMessage = message;
    });
  }

  Future<ThemeStoreCatalog> _fetchCatalog() async {
    final externalClient = widget.httpClient;
    final client = externalClient ?? http.Client();
    final ownsClient = externalClient == null;

    try {
      final baseUrl =
          widget.catalogUrlOverride?.trim().isNotEmpty == true
              ? widget.catalogUrlOverride!.trim()
              : ThemeStoreScreen.defaultCatalogAssetUrl;
      final candidates = AppUpdateService.buildCandidateDownloadUrls(
        directUrl: baseUrl,
        route: _downloadRoute,
      );

      Object? lastError;
      var sawNotFound = false;

      for (final url in candidates) {
        try {
          final response = await client
              .get(
                Uri.parse(url),
                headers: const {
                  'Accept': 'application/json, application/octet-stream, */*',
                  'User-Agent': AppUpdateService.userAgent,
                },
              )
              .timeout(AppUpdateService.defaultCheckTimeout);

          if (response.statusCode == 404) {
            sawNotFound = true;
            continue;
          }
          if (response.statusCode < 200 || response.statusCode >= 300) {
            lastError = HttpException('HTTP ${response.statusCode}');
            continue;
          }

          final bodyText = utf8.decode(response.bodyBytes, allowMalformed: true);
          final decoded = jsonDecode(bodyText);
          final catalogMap = ThemeJsonParser.asMap(decoded);
          if (catalogMap == null) {
            lastError = const FormatException('主题目录 JSON 结构异常');
            continue;
          }
          return ThemeStoreCatalog.fromJson(catalogMap);
        } catch (error) {
          lastError = error;
        }
      }

      // Fallback to GitHub Releases tag API when using the default repository.
      if (widget.catalogUrlOverride == null) {
        final viaTagApi = await _tryFetchCatalogViaReleaseTagApi(client);
        if (viaTagApi != null) {
          return viaTagApi;
        }
      }

      if (sawNotFound) {
        return const ThemeStoreCatalog(schemaVersion: 1, packs: []);
      }

      if (lastError != null) {
        throw lastError;
      }
      throw Exception('无法连接 GitHub 主题商店');
    } finally {
      if (ownsClient) {
        client.close();
      }
    }
  }

  Future<ThemeStoreCatalog?> _tryFetchCatalogViaReleaseTagApi(
    http.Client client,
  ) async {
    try {
      final tagResp = await client
          .get(
            Uri.parse(ThemeStoreScreen.releaseTagApiEndpoint),
            headers: const {
              'Accept': 'application/vnd.github+json',
              'User-Agent': AppUpdateService.userAgent,
            },
          )
          .timeout(AppUpdateService.defaultCheckTimeout);

      if (tagResp.statusCode == 404) {
        return const ThemeStoreCatalog(schemaVersion: 1, packs: []);
      }
      if (tagResp.statusCode != 200) return null;

      final releaseMap = ThemeJsonParser.asMap(jsonDecode(tagResp.body));
      final rawAssets = releaseMap?['assets'];
      if (rawAssets is! List) return null;

      String? assetDownloadUrl;
      for (final item in rawAssets) {
        final assetMap = ThemeJsonParser.asMap(item);
        if (assetMap == null) continue;
        final name = ThemeJsonParser.parseString(assetMap['name']) ?? '';
        if (name == ThemeStoreScreen.catalogFileName) {
          assetDownloadUrl =
              ThemeJsonParser.parseString(assetMap['browser_download_url']);
          break;
        }
      }

      if (assetDownloadUrl == null) {
        return const ThemeStoreCatalog(schemaVersion: 1, packs: []);
      }

      final candidates = AppUpdateService.buildCandidateDownloadUrls(
        directUrl: assetDownloadUrl,
        route: _downloadRoute,
      );
      for (final candidate in candidates) {
        try {
          final resp = await client
              .get(
                Uri.parse(candidate),
                headers: const {
                  'Accept': 'application/json, */*',
                  'User-Agent': AppUpdateService.userAgent,
                },
              )
              .timeout(AppUpdateService.defaultCheckTimeout);
          if (resp.statusCode >= 200 && resp.statusCode < 300) {
            final text = utf8.decode(resp.bodyBytes, allowMalformed: true);
            final map = ThemeJsonParser.asMap(jsonDecode(text));
            if (map != null) {
              return ThemeStoreCatalog.fromJson(map);
            }
          }
        } catch (_) {}
      }
    } catch (_) {}
    return null;
  }

  Future<void> _downloadAndInstallPack(ThemeStoreCatalogEntry entry) async {
    if (_downloads.containsKey(entry.id)) return;

    setState(() {
      _downloads[entry.id] = _PackDownloadSnapshot(
        receivedBytes: 0,
        totalBytes: entry.sizeBytes > 0 ? entry.sizeBytes : null,
      );
    });

    try {
      final candidates = AppUpdateService.buildCandidateDownloadUrls(
        directUrl: entry.downloadUrl,
        route: _downloadRoute,
      );
      if (candidates.isEmpty) {
        throw const ThemePackException('无效的皮肤包下载地址');
      }

      Uint8List? verifiedBytes;
      Object? lastError;

      for (final url in candidates) {
        if (!mounted) return;
        try {
          final downloaded = await _streamPackBytes(
            packId: entry.id,
            url: url,
            expectedSizeBytes: entry.sizeBytes > 0 ? entry.sizeBytes : null,
          );
          if (!ThemePackManager.verifySha256(downloaded, entry.sha256)) {
            throw const ThemePackException(
              'SHA-256 校验未通过，皮肤包可能已损坏',
            );
          }
          verifiedBytes = downloaded;
          break;
        } catch (error) {
          lastError = error;
        }
      }

      if (verifiedBytes == null) {
        if (lastError is ThemePackException) {
          throw lastError;
        }
        throw ThemePackException(
          lastError != null ? '下载失败：$lastError' : '下载皮肤包失败，请稍后重试',
        );
      }

      if (!mounted) return;
      final readyBytes = verifiedBytes;
      setState(() {
        _downloads[entry.id] = _PackDownloadSnapshot(
          receivedBytes: readyBytes.length,
          totalBytes: readyBytes.length,
          isUnpacking: true,
        );
      });

      await _packManager.installFromBytes(
        readyBytes,
        expectedSha256: entry.sha256,
      );

      if (!mounted) return;
      setState(() {
        _downloads.remove(entry.id);
      });
      _showMessage('「${entry.name}」已安装就绪，点击即可立即使用');
    } on TimeoutException {
      _handleDownloadFailure(entry, '下载超时，请切换线路或稍后重试');
    } on SocketException {
      _handleDownloadFailure(entry, '网络连接中断，下载失败');
    } on ThemePackException catch (e) {
      _handleDownloadFailure(entry, e.message);
    } catch (_) {
      _handleDownloadFailure(entry, '安装「${entry.name}」失败，请稍后重试');
    }
  }

  void _handleDownloadFailure(ThemeStoreCatalogEntry entry, String reason) {
    if (!mounted) return;
    setState(() {
      _downloads.remove(entry.id);
    });
    _showMessage(reason, isError: true);
  }

  Future<Uint8List> _streamPackBytes({
    required String packId,
    required String url,
    required int? expectedSizeBytes,
  }) async {
    final externalClient = widget.httpClient;
    final client = externalClient ?? http.Client();
    final ownsClient = externalClient == null;
    if (ownsClient) {
      _activeDownloadClients[packId] = client;
    }

    StreamSubscription<List<int>>? subscription;
    try {
      final request = http.Request('GET', Uri.parse(url))
        ..headers['User-Agent'] = AppUpdateService.userAgent
        ..headers['Accept'] = 'application/octet-stream, */*';

      final response = await client
          .send(request)
          .timeout(AppUpdateService.defaultConnectTimeout);

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException('HTTP ${response.statusCode}');
      }

      final contentType =
          (response.headers['content-type'] ?? '').toLowerCase();
      if (contentType.contains('text/html')) {
        throw const FormatException('下载节点返回了无效页面');
      }

      final contentLength = response.contentLength;
      final totalBytes = (contentLength != null && contentLength > 0)
          ? contentLength
          : expectedSizeBytes;

      final builder = BytesBuilder(copy: false);
      var received = 0;
      var lastUiTickMs = 0;
      final completer = Completer<void>();

      subscription = response.stream.listen(
        (chunk) {
          builder.add(chunk);
          received += chunk.length;
          final nowMs = DateTime.now().millisecondsSinceEpoch;
          if (mounted &&
              (nowMs - lastUiTickMs >= 60 ||
                  (totalBytes != null && received >= totalBytes))) {
            lastUiTickMs = nowMs;
            setState(() {
              _downloads[packId] = _PackDownloadSnapshot(
                receivedBytes: received,
                totalBytes: totalBytes,
              );
            });
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          if (!completer.isCompleted) {
            completer.completeError(error, stackTrace);
          }
        },
        onDone: () {
          if (!completer.isCompleted) {
            completer.complete();
          }
        },
        cancelOnError: true,
      );

      await completer.future;
      final bytes = builder.takeBytes();
      if (bytes.isEmpty) {
        throw const ThemePackException('下载的皮肤包内容为空');
      }
      return bytes;
    } finally {
      await subscription?.cancel();
      if (ownsClient) {
        _activeDownloadClients.remove(packId);
        client.close();
      }
    }
  }

  Future<void> _activateInstalledPack(AppThemePack pack) async {
    final controller = AppThemeScope.controllerOf(context);
    await _packManager.activatePack(pack, controller: controller);
    if (!mounted) return;
    _showMessage('已切换至主题「${pack.name}」');
  }

  void _toggleRoute() {
    setState(() {
      _downloadRoute = _downloadRoute == UpdateDownloadRoute.accelerated
          ? UpdateDownloadRoute.direct
          : UpdateDownloadRoute.accelerated;
    });
    _showMessage('已切换为：${_downloadRoute.label}');
  }

  void _showMessage(String text, {bool isError = false}) {
    if (!mounted) return;
    final theme = AppThemeScope.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor:
              isError ? theme.dangerColor : theme.surfaceElevated,
          content: Text(
            text,
            style: TextStyle(
              color: isError ? Colors.white : theme.textPrimary,
              fontSize: 13.5,
            ),
          ),
        ),
      );
  }

  static String _formatCleanVersion(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('v') || trimmed.startsWith('V')) {
      return trimmed.substring(1);
    }
    return trimmed;
  }

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);

    return Scaffold(
      backgroundColor: theme.bgVoid,
      appBar: AppBar(
        backgroundColor: theme.bgDeep,
        foregroundColor: theme.textPrimary,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'GitHub 主题商店',
              style: TextStyle(
                color: theme.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              '动态皮肤工坊 · 当前版本 v${_formatCleanVersion(_currentAppVersion)}',
              style: TextStyle(
                color: theme.textMuted,
                fontSize: 11.5,
              ),
            ),
          ],
        ),
        actions: [
          Tooltip(
            message: _downloadRoute.description,
            child: TextButton.icon(
              onPressed: _toggleRoute,
              icon: Icon(
                _downloadRoute == UpdateDownloadRoute.accelerated
                    ? Icons.bolt_rounded
                    : Icons.public_rounded,
                size: 16,
                color: theme.accentSecondary,
              ),
              label: Text(
                _downloadRoute == UpdateDownloadRoute.accelerated
                    ? '加速线路'
                    : '直连线路',
                style: TextStyle(
                  color: theme.accentSecondary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: '刷新目录',
            onPressed: _isLoading ? null : _loadStoreData,
            icon: Icon(
              Icons.refresh_rounded,
              color: _isLoading ? theme.textMuted : theme.textSecondary,
            ),
          ),
        ],
      ),
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              theme.bgDeep,
              theme.bgVoid,
              theme.bgIndigo.withValues(alpha: 0.45),
            ],
          ),
        ),
        child: SafeArea(
          child: _buildBody(theme),
        ),
      ),
    );
  }

  Widget _buildBody(AppThemePack theme) {
    if (_isLoading) {
      return _buildLoadingState(theme);
    }
    if (_errorMessage != null) {
      return _buildErrorState(theme, _errorMessage!);
    }

    final packs = _catalog?.packs ?? const <ThemeStoreCatalogEntry>[];
    if (packs.isEmpty) {
      return _buildEmptyState(theme);
    }

    final seriesOptions = <String>[
      _allSeriesFilter,
      ...{for (final entry in packs) entry.series},
    ];
    final filteredPacks = _selectedSeries == _allSeriesFilter
        ? packs
        : packs
            .where((entry) => entry.series == _selectedSeries)
            .toList(growable: false);

    return ListenableBuilder(
      listenable: _packManager,
      builder: (context, _) {
        final activeThemeId = AppThemeScope.of(context).id;

        return Column(
          children: [
            if (seriesOptions.length > 2)
              _buildSeriesFilterBar(theme, seriesOptions),
            Expanded(
              child: RefreshIndicator(
                color: theme.accentPrimary,
                backgroundColor: theme.surfaceElevated,
                onRefresh: _loadStoreData,
                child: ListView.separated(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
                  itemCount: filteredPacks.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 14),
                  itemBuilder: (context, index) {
                    final entry = filteredPacks[index];
                    final installedInfo =
                        _packManager.installedPacksNotifier.value[entry.id];
                    final installedPack = installedInfo?.pack;
                    final action = ThemeStoreScreen.resolveCardAction(
                      entry: entry,
                      currentAppVersion: _currentAppVersion,
                      installedPack: installedPack,
                    );
                    final downloadSnapshot = _downloads[entry.id];
                    final isCurrentActive = activeThemeId == entry.id;
                    final displayBytes = installedInfo != null &&
                            installedInfo.sizeBytes > 0 &&
                            action == ThemeStoreCardAction.useNow
                        ? installedInfo.sizeBytes
                        : entry.sizeBytes;

                    return _ThemeStorePackCard(
                      theme: theme,
                      entry: entry,
                      installedPack: installedPack,
                      action: action,
                      downloadSnapshot: downloadSnapshot,
                      isCurrentActive: isCurrentActive,
                      displaySizeText:
                          AppUpdateService.formatByteSize(displayBytes),
                      onPrimaryAction: () {
                        switch (action) {
                          case ThemeStoreCardAction.download:
                          case ThemeStoreCardAction.update:
                            _downloadAndInstallPack(entry);
                          case ThemeStoreCardAction.useNow:
                            if (installedPack != null) {
                              _activateInstalledPack(installedPack);
                            }
                          case ThemeStoreCardAction.upgradeApp:
                            break;
                        }
                      },
                    );
                  },
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSeriesFilterBar(AppThemePack theme, List<String> seriesList) {
    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
        itemCount: seriesList.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final series = seriesList[index];
          final selected = series == _selectedSeries;
          return Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: () {
                setState(() {
                  _selectedSeries = series;
                });
              },
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: selected
                      ? theme.accentPrimary.withValues(alpha: 0.22)
                      : theme.surfaceCard.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: selected
                        ? theme.accentPrimary
                        : theme.borderSubtle.withValues(alpha: 0.6),
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  series,
                  style: TextStyle(
                    color:
                        selected ? theme.accentPrimary : theme.textSecondary,
                    fontSize: 12.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildLoadingState(AppThemePack theme) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 36,
              height: 36,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                color: theme.accentPrimary,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              '正在同步 GitHub 主题商店目录...',
              style: TextStyle(
                color: theme.textSecondary,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorState(AppThemePack theme, String message) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: theme.surfaceCard.withValues(alpha: 0.88),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: theme.borderSubtle),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.cloud_off_rounded,
                size: 44,
                color: theme.warningColor,
              ),
              const SizedBox(height: 14),
              Text(
                '无法加载主题商店',
                style: TextStyle(
                  color: theme.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: theme.textSecondary,
                  fontSize: 13,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: () {
                      _toggleRoute();
                      _loadStoreData();
                    },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.textSecondary,
                      side: BorderSide(color: theme.borderSubtle),
                    ),
                    icon: const Icon(Icons.swap_horiz_rounded, size: 16),
                    label: const Text('切换线路重试'),
                  ),
                  FilledButton.icon(
                    onPressed: _loadStoreData,
                    style: FilledButton.styleFrom(
                      backgroundColor: theme.accentPrimary,
                      foregroundColor: theme.onAccentPrimary,
                    ),
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: const Text('重试'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(AppThemePack theme) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: theme.surfaceCard.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: theme.borderSubtle),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.palette_outlined,
                size: 44,
                color: theme.accentSoft,
              ),
              const SizedBox(height: 14),
              Text(
                '主题商店暂无上架皮肤',
                style: TextStyle(
                  color: theme.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '云端 theme-store 目录当前为空，敬请期待后续主题包更新。',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: theme.textSecondary,
                  fontSize: 13,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: _loadStoreData,
                style: FilledButton.styleFrom(
                  backgroundColor: theme.accentPrimary,
                  foregroundColor: theme.onAccentPrimary,
                ),
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('重试'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ThemeStorePackCard extends StatelessWidget {
  const _ThemeStorePackCard({
    required this.theme,
    required this.entry,
    required this.installedPack,
    required this.action,
    required this.downloadSnapshot,
    required this.isCurrentActive,
    required this.displaySizeText,
    required this.onPrimaryAction,
  });

  final AppThemePack theme;
  final ThemeStoreCatalogEntry entry;
  final AppThemePack? installedPack;
  final ThemeStoreCardAction action;
  final _PackDownloadSnapshot? downloadSnapshot;
  final bool isCurrentActive;
  final String displaySizeText;
  final VoidCallback onPrimaryAction;

  @override
  Widget build(BuildContext context) {
    final previewDots = entry.fourPreviewColors;
    final isDownloading = downloadSnapshot != null;
    final cardBorderColor = isCurrentActive
        ? theme.accentPrimary.withValues(alpha: 0.85)
        : theme.borderSubtle.withValues(alpha: 0.8);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.surfaceCard.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: cardBorderColor,
          width: isCurrentActive ? 1.4 : 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.22),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      entry.name,
                      style: TextStyle(
                        color: theme.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    _buildTagPill(
                      label: entry.series,
                      fg: theme.accentSecondary,
                      bg: theme.accentSecondary.withValues(alpha: 0.14),
                    ),
                    if (isCurrentActive)
                      _buildTagPill(
                        label: '当前使用',
                        fg: theme.successColor,
                        bg: theme.successColor.withValues(alpha: 0.16),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              _buildFourColorDots(previewDots),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            entry.description,
            style: TextStyle(
              color: theme.textSecondary,
              fontSize: 13,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 14),
          if (isDownloading) ...[
            _buildDownloadProgressSection(downloadSnapshot!),
          ] else ...[
            Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        displaySizeText,
                        style: TextStyle(
                          color: theme.textMuted,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      Text(
                        installedPack != null &&
                                action == ThemeStoreCardAction.update
                            ? 'v${_cleanVer(installedPack!.packVersion)} → v${_cleanVer(entry.packVersion)}'
                            : 'v${_cleanVer(entry.packVersion)}',
                        style: TextStyle(
                          color: action == ThemeStoreCardAction.update
                              ? theme.warningColor
                              : theme.textMuted,
                          fontSize: 12,
                          fontWeight: action == ThemeStoreCardAction.update
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                      if (action == ThemeStoreCardAction.upgradeApp &&
                          entry.minAppVersion.trim().isNotEmpty)
                        Text(
                          '需 App ≥ v${_cleanVer(entry.minAppVersion)}',
                          style: TextStyle(
                            color: theme.warningColor,
                            fontSize: 11.5,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                _buildActionButton(),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTagPill({
    required String label,
    required Color fg,
    required Color bg,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: fg,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildFourColorDots(List<Color> colors) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < colors.length; i++) ...[
          if (i > 0) const SizedBox(width: 5),
          Container(
            width: 15,
            height: 15,
            decoration: BoxDecoration(
              color: colors[i],
              shape: BoxShape.circle,
              border: Border.all(
                color: theme.borderHighlight.withValues(alpha: 0.65),
                width: 1,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildDownloadProgressSection(_PackDownloadSnapshot snapshot) {
    final pct = snapshot.percentage;
    final statusLabel = snapshot.isUnpacking
        ? '校验并解压中...'
        : (pct != null
            ? '下载中 $pct%'
            : '下载中 ${AppUpdateService.formatByteSize(snapshot.receivedBytes)}');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              statusLabel,
              style: TextStyle(
                color: theme.accentPrimary,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (pct != null)
              Text(
                '$pct%',
                style: TextStyle(
                  color: theme.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            minHeight: 6,
            value: snapshot.fraction,
            backgroundColor: theme.surfaceElevated,
            color: theme.accentPrimary,
          ),
        ),
      ],
    );
  }

  Widget _buildActionButton() {
    switch (action) {
      case ThemeStoreCardAction.download:
        return FilledButton.icon(
          onPressed: onPrimaryAction,
          style: FilledButton.styleFrom(
            backgroundColor: theme.accentPrimary,
            foregroundColor: theme.onAccentPrimary,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            visualDensity: VisualDensity.compact,
          ),
          icon: const Icon(Icons.download_rounded, size: 16),
          label: Text(action.label),
        );

      case ThemeStoreCardAction.useNow:
        return OutlinedButton.icon(
          onPressed: onPrimaryAction,
          style: OutlinedButton.styleFrom(
            foregroundColor:
                isCurrentActive ? theme.successColor : theme.accentPrimary,
            side: BorderSide(
              color: isCurrentActive
                  ? theme.successColor.withValues(alpha: 0.8)
                  : theme.accentPrimary,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            visualDensity: VisualDensity.compact,
          ),
          icon: Icon(
            isCurrentActive
                ? Icons.check_circle_outline_rounded
                : Icons.auto_awesome_rounded,
            size: 16,
          ),
          label: Text(action.label),
        );

      case ThemeStoreCardAction.update:
        return FilledButton.icon(
          onPressed: onPrimaryAction,
          style: FilledButton.styleFrom(
            backgroundColor: theme.warningColor,
            foregroundColor: Colors.black,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            visualDensity: VisualDensity.compact,
          ),
          icon: const Icon(Icons.system_update_alt_rounded, size: 16),
          label: Text(action.label),
        );

      case ThemeStoreCardAction.upgradeApp:
        return FilledButton(
          onPressed: null,
          style: FilledButton.styleFrom(
            disabledBackgroundColor:
                theme.surfaceElevated.withValues(alpha: 0.7),
            disabledForegroundColor: theme.textMuted,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            visualDensity: VisualDensity.compact,
          ),
          child: Text(action.label),
        );
    }
  }

  static String _cleanVer(String raw) {
    final trimmed = raw.trim();
    if (trimmed.startsWith('v') || trimmed.startsWith('V')) {
      return trimmed.substring(1);
    }
    return trimmed;
  }
}
