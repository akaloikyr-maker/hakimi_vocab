import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_filex/open_filex.dart';

import '../services/app_update_service.dart';
import '../theme/app_theme.dart';

/// Displays the minimalist deep-space in-app update dialog for [release].
Future<void> showAppUpdateDialog(
  BuildContext context, {
  required AppUpdateReleaseInfo release,
  AppUpdateService? updateService,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black.withValues(alpha: 0.72),
    builder: (_) => AppUpdateDialog(
      release: release,
      updateService: updateService ?? AppUpdateService.instance,
    ),
  );
}

/// Deep-space dark dialog presenting release notes, accelerated/direct route
/// selection, live streaming APK download progress, cancellation, and install.
class AppUpdateDialog extends StatefulWidget {
  const AppUpdateDialog({
    super.key,
    required this.release,
    required this.updateService,
  });

  final AppUpdateReleaseInfo release;
  final AppUpdateService updateService;

  @override
  State<AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<AppUpdateDialog> {
  UpdateDownloadRoute _route = UpdateDownloadRoute.accelerated;
  int _mirrorIndex = 0;

  bool _downloading = false;
  bool _installing = false;
  UpdateDownloadCancelToken? _cancelToken;
  UpdateDownloadProgress? _progress;
  String? _downloadedFilePath;
  String? _errorMessage;

  String get _currentMirrorPrefix =>
      AppUpdateService.mirrorProxyPrefixes[_mirrorIndex];

  String get _currentMirrorHost {
    final uri = Uri.tryParse(_currentMirrorPrefix);
    return uri?.host ?? _currentMirrorPrefix;
  }

  String get _copyableDownloadUrl {
    if (_route == UpdateDownloadRoute.accelerated) {
      return AppUpdateService.buildAcceleratedUrl(
        widget.release.apkDownloadUrl,
        proxyPrefix: _currentMirrorPrefix,
      );
    }
    return widget.release.apkDownloadUrl;
  }

  @override
  void dispose() {
    _cancelToken?.cancel();
    super.dispose();
  }

  void _cycleMirrorPrefix() {
    if (_downloading || AppUpdateService.mirrorProxyPrefixes.length <= 1) {
      return;
    }
    setState(() {
      _mirrorIndex =
          (_mirrorIndex + 1) % AppUpdateService.mirrorProxyPrefixes.length;
    });
  }

  Future<void> _copyDownloadLink() async {
    await Clipboard.setData(ClipboardData(text: _copyableDownloadUrl));
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        duration: const Duration(milliseconds: 2200),
        content: Text(
          _route == UpdateDownloadRoute.accelerated
              ? '已复制加速下载链接，可粘贴至浏览器下载'
              : '已复制 GitHub 直连下载链接',
        ),
      ),
    );
  }

  void _cancelDownload() {
    _cancelToken?.cancel();
  }

  Future<void> _startDownloadAndInstall() async {
    if (_downloading || _installing) return;

    final cancelToken = UpdateDownloadCancelToken();
    setState(() {
      _downloading = true;
      _errorMessage = null;
      _cancelToken = cancelToken;
      _progress = UpdateDownloadProgress(
        receivedBytes: 0,
        totalBytes: widget.release.apkSizeBytes > 0
            ? widget.release.apkSizeBytes
            : null,
        statusText: _route == UpdateDownloadRoute.accelerated
            ? '正在连接国内加速节点...'
            : '正在连接 GitHub 直链...',
      );
    });

    try {
      final apkFile = await widget.updateService.downloadApk(
        release: widget.release,
        route: _route,
        proxyPrefix: _currentMirrorPrefix,
        cancelToken: cancelToken,
        onProgress: (progress) {
          if (!mounted) return;
          setState(() => _progress = progress);
        },
      );

      if (!mounted) return;
      setState(() {
        _downloading = false;
        _downloadedFilePath = apkFile.path;
      });
      await _triggerInstall(apkFile.path);
    } on UpdateDownloadCancelledException {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _cancelToken = null;
        _progress = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _cancelToken = null;
        _errorMessage = '下载失败，请切换下载路线或复制链接在浏览器中下载';
      });
    }
  }

  Future<void> _triggerInstall(String filePath) async {
    if (_installing) return;
    setState(() {
      _installing = true;
      _errorMessage = null;
    });
    try {
      final result = await widget.updateService.installApk(filePath);
      if (!mounted) return;
      if (result.type == ResultType.done) {
        Navigator.of(context).pop();
        return;
      }
      setState(() {
        _installing = false;
        _errorMessage = switch (result.type) {
          ResultType.permissionDenied =>
            '系统拦截了安装请求，请在系统设置中允许 HakimiVocab 安装未知应用后点击重试',
          ResultType.noAppToOpen => '当前设备未找到可用的 APK 安装程序',
          ResultType.fileNotFound => '安装包缓存已失效，请重新下载',
          _ => result.message.isNotEmpty
              ? '拉起安装失败：${result.message}'
              : '拉起系统安装失败，请点击重试或复制链接下载',
        };
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _installing = false;
        _errorMessage = '拉起系统安装失败，请点击重试';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final progress = _progress;
    final fraction = progress?.fraction;
    final percentText =
        fraction != null ? '${(fraction * 100).round().clamp(0, 100)}%' : '...';

    return PopScope(
      canPop: !_downloading && !_installing,
      child: Dialog(
        key: const Key('app_update_dialog'),
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24),
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          decoration: BoxDecoration(
            color: HakimiColors.surfaceElevated,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: HakimiColors.borderHighlight),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.56),
                blurRadius: 28,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header: icon + title + version & size badges.
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color:
                          HakimiColors.primaryPurple.withValues(alpha: 0.16),
                      border: Border.all(
                        color:
                            HakimiColors.softLavender.withValues(alpha: 0.36),
                      ),
                    ),
                    child: const Center(
                      child: GeminiStarEmblem(size: 18, glowIntensity: 0.9),
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Text(
                              '发现新版本',
                              style: TextStyle(
                                color: HakimiColors.textPrimary,
                                fontSize: 16.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: HakimiColors.primaryPurple
                                    .withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(99),
                                border: Border.all(
                                  color: HakimiColors.softLavender
                                      .withValues(alpha: 0.4),
                                  width: 0.8,
                                ),
                              ),
                              child: Text(
                                widget.release.versionLabel,
                                style: const TextStyle(
                                  color: HakimiColors.softLavender,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '安装包大小：${widget.release.formattedSize}',
                          style: const TextStyle(
                            color: HakimiColors.textMuted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              // Changelog viewport.
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 168),
                child: Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: HakimiColors.bgDeep.withValues(alpha: 0.78),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: HakimiColors.borderSubtle),
                  ),
                  child: SingleChildScrollView(
                    child: Text(
                      widget.release.changelog,
                      style: const TextStyle(
                        color: HakimiColors.textSecondary,
                        fontSize: 13,
                        height: 1.55,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              // Route selector (disabled while downloading).
              if (!_downloading) ...[
                _RouteOptionRow(
                  selected: _route == UpdateDownloadRoute.accelerated,
                  title: UpdateDownloadRoute.accelerated.label,
                  subtitle:
                      '当前节点 $_currentMirrorHost · 失败自动回退直链',
                  trailingActionLabel:
                      AppUpdateService.mirrorProxyPrefixes.length > 1
                          ? '切换节点'
                          : null,
                  onTrailingTap: _cycleMirrorPrefix,
                  onTap: () => setState(
                    () => _route = UpdateDownloadRoute.accelerated,
                  ),
                ),
                const SizedBox(height: 8),
                _RouteOptionRow(
                  selected: _route == UpdateDownloadRoute.direct,
                  title: UpdateDownloadRoute.direct.label,
                  subtitle: UpdateDownloadRoute.direct.description,
                  onTap: () => setState(
                    () => _route = UpdateDownloadRoute.direct,
                  ),
                ),
              ],
              // Live streaming progress bar.
              if (_downloading && progress != null) ...[
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        progress.statusText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: HakimiColors.textSecondary,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      percentText,
                      style: const TextStyle(
                        color: HakimiColors.starCyan,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: fraction,
                    minHeight: 7,
                    backgroundColor: HakimiColors.bgDeep,
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      HakimiColors.primaryPurple,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  progress.totalBytes != null && progress.totalBytes! > 0
                      ? '${AppUpdateService.formatByteSize(progress.receivedBytes)} / ${AppUpdateService.formatByteSize(progress.totalBytes!)}'
                      : '已下载 ${AppUpdateService.formatByteSize(progress.receivedBytes)}',
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    color: HakimiColors.textMuted,
                    fontSize: 11.5,
                  ),
                ),
              ],
              // Error feedback banner.
              if (_errorMessage != null) ...[
                const SizedBox(height: 10),
                Text(
                  _errorMessage!,
                  style: const TextStyle(
                    color: Color(0xFFFCA5A5),
                    fontSize: 12,
                    height: 1.45,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              // Actions row: copy link on left, dismiss / download / cancel on right.
              Row(
                children: [
                  TextButton.icon(
                    key: const Key('app_update_copy_link_btn'),
                    onPressed: _copyDownloadLink,
                    style: TextButton.styleFrom(
                      foregroundColor: HakimiColors.textSecondary,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.link_rounded, size: 15),
                    label: const Text(
                      '复制链接',
                      style: TextStyle(fontSize: 12.5),
                    ),
                  ),
                  const Spacer(),
                  if (_downloading)
                    OutlinedButton(
                      key: const Key('app_update_cancel_download_btn'),
                      onPressed: _cancelDownload,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFFCA5A5),
                        side: BorderSide(
                          color: const Color(0xFFF87171).withValues(alpha: 0.45),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text('取消下载'),
                    )
                  else ...[
                    TextButton(
                      key: const Key('app_update_later_btn'),
                      onPressed: _installing
                          ? null
                          : () => Navigator.of(context).pop(),
                      style: TextButton.styleFrom(
                        foregroundColor: HakimiColors.textSecondary,
                      ),
                      child: const Text('暂不更新'),
                    ),
                    const SizedBox(width: 6),
                    FilledButton(
                      key: const Key('app_update_confirm_btn'),
                      onPressed: _installing
                          ? null
                          : () {
                              final cachedPath = _downloadedFilePath;
                              if (cachedPath != null) {
                                _triggerInstall(cachedPath);
                              } else {
                                _startDownloadAndInstall();
                              }
                            },
                      style: FilledButton.styleFrom(
                        backgroundColor: HakimiColors.primaryPurple,
                        foregroundColor: const Color(0xFF120C29),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        _installing
                            ? '正在安装...'
                            : (_downloadedFilePath != null ? '重试安装' : '立即更新'),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RouteOptionRow extends StatelessWidget {
  const _RouteOptionRow({
    required this.selected,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailingActionLabel,
    this.onTrailingTap,
  });

  final bool selected;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final String? trailingActionLabel;
  final VoidCallback? onTrailingTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: selected
                ? HakimiColors.primaryPurple.withValues(alpha: 0.14)
                : HakimiColors.bgDeep.withValues(alpha: 0.62),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? HakimiColors.softLavender.withValues(alpha: 0.45)
                  : HakimiColors.borderSubtle,
            ),
          ),
          child: Row(
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 17,
                color: selected
                    ? HakimiColors.primaryPurple
                    : HakimiColors.textMuted,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: selected
                            ? HakimiColors.textPrimary
                            : HakimiColors.textSecondary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: HakimiColors.textMuted,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              if (trailingActionLabel != null && onTrailingTap != null) ...[
                const SizedBox(width: 6),
                GestureDetector(
                  onTap: onTrailingTap,
                  behavior: HitTestBehavior.opaque,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                    child: Text(
                      trailingActionLabel!,
                      style: const TextStyle(
                        color: HakimiColors.starCyan,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
