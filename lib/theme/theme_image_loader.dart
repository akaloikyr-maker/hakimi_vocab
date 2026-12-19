import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

/// Unified dual-source image resolver & widget supporting both bundled Flutter
/// assets (`assets/...`) and locally unpacked theme pack files (absolute paths).
///
/// Missing files, relative non-asset paths, or corrupted image bytes always
/// degrade gracefully to the specified [fallbackAssetPath] or
/// [fallbackBuilder], never throwing or showing a red error box.
abstract final class ThemeImageLoader {
  /// Normalizes a bundled asset path to use forward slashes.
  static String normalizeAssetPath(String path) {
    return path.trim().replaceAll('\\', '/');
  }

  /// Returns `true` when [path] references a bundled Flutter asset.
  static bool isAssetPath(String? path) {
    final normalized = normalizeAssetPath(path ?? '');
    return normalized.startsWith('assets/');
  }

  /// Returns `true` when [path] is a non-empty local absolute filesystem path
  /// (and not a bundled `assets/` path).
  static bool isAbsoluteLocalPath(String? path) {
    final trimmed = path?.trim() ?? '';
    if (trimmed.isEmpty || isAssetPath(trimmed)) return false;
    return p.isAbsolute(trimmed);
  }

  /// Resolves a raw path declared inside `theme.json` into either a bundled
  /// asset path (`assets/...`) or a normalized local absolute file path.
  ///
  /// - Empty/null inputs return `null`.
  /// - Bundled asset paths (`assets/...`) are returned unix-normalized.
  /// - Already-absolute local paths are returned normalized as-is.
  /// - Relative paths are joined with [baseDir] when provided, guarding against
  ///   parent-directory traversal (`..`) outside [baseDir].
  /// - Relative non-asset paths without a [baseDir] return `null` so callers
  ///   cleanly fall back to built-in default assets.
  static String? resolvePackPath(
    String? rawPath, {
    String? baseDir,
  }) {
    final trimmed = rawPath?.trim() ?? '';
    if (trimmed.isEmpty) return null;

    final unixNormalized = normalizeAssetPath(trimmed);
    if (isAssetPath(unixNormalized)) {
      return unixNormalized;
    }
    if (p.isAbsolute(trimmed)) {
      return p.normalize(trimmed);
    }

    final root = baseDir?.trim() ?? '';
    if (root.isEmpty) {
      return null;
    }

    final normalizedRoot = p.normalize(root);
    final resolved = p.normalize(p.join(normalizedRoot, trimmed));
    if (!p.isWithin(normalizedRoot, resolved) &&
        !p.equals(normalizedRoot, resolved)) {
      return null;
    }
    return resolved;
  }

  /// Resolves [rawPath] via [resolvePackPath], returning [fallback] when
  /// [rawPath] is null, empty, or rejected.
  static String resolvePackPathOrFallback(
    String? rawPath, {
    required String fallback,
    String? baseDir,
  }) {
    return resolvePackPath(rawPath, baseDir: baseDir) ?? fallback;
  }

  /// Checks safely whether a local absolute [path] points to a readable,
  /// non-empty file on disk.
  static bool localFileExistsSync(String? path) {
    final trimmed = path?.trim() ?? '';
    if (!isAbsoluteLocalPath(trimmed)) return false;
    try {
      final file = File(trimmed);
      return file.existsSync() && file.lengthSync() > 0;
    } catch (_) {
      return false;
    }
  }

  /// Resolves an [ImageProvider] for [path], falling back to
  /// [fallbackAssetPath] when [path] is empty or points to a missing local file.
  static ImageProvider<Object>? resolveProvider(
    String? path, {
    String? fallbackAssetPath,
  }) {
    final trimmed = path?.trim() ?? '';
    if (trimmed.isNotEmpty) {
      if (isAssetPath(trimmed)) {
        return AssetImage(normalizeAssetPath(trimmed));
      }
      if (localFileExistsSync(trimmed)) {
        return FileImage(File(trimmed));
      }
    }

    final fallback = fallbackAssetPath?.trim() ?? '';
    if (fallback.isNotEmpty) {
      if (isAssetPath(fallback)) {
        return AssetImage(normalizeAssetPath(fallback));
      }
      if (localFileExistsSync(fallback)) {
        return FileImage(File(fallback));
      }
    }
    return null;
  }

  /// Best-effort precache for either asset or local file image paths.
  /// Silently degrades to [fallbackAssetPath] on decode/load failure and never
  /// surfaces exceptions to the UI.
  static Future<void> safePrecache(
    String? path,
    BuildContext context, {
    String? fallbackAssetPath,
  }) async {
    final provider = resolveProvider(
      path,
      fallbackAssetPath: fallbackAssetPath,
    );
    if (provider == null) return;

    var failed = false;
    try {
      await precacheImage(
        provider,
        context,
        onError: (_, _) {
          failed = true;
        },
      );
    } catch (_) {
      failed = true;
    }

    if (!failed || !context.mounted) return;
    final fallback = fallbackAssetPath?.trim() ?? '';
    if (fallback.isEmpty || fallback == path?.trim()) return;
    final fallbackProvider = resolveProvider(fallback);
    if (fallbackProvider == null || fallbackProvider == provider) return;
    try {
      await precacheImage(
        fallbackProvider,
        context,
        onError: (_, _) {},
      );
    } catch (_) {
      // Never surface fallback precache failures to the UI.
    }
  }

  /// Convenience builder returning a [ThemeImage] widget.
  static Widget build({
    Key? key,
    required String? path,
    Key? imageKey,
    String? fallbackAssetPath,
    WidgetBuilder? fallbackBuilder,
    double? width,
    double? height,
    BoxFit fit = BoxFit.contain,
    AlignmentGeometry alignment = Alignment.center,
    bool gaplessPlayback = true,
    FilterQuality filterQuality = FilterQuality.medium,
    Color? color,
    BlendMode? colorBlendMode,
    int? cacheWidth,
    int? cacheHeight,
    String? semanticLabel,
    bool excludeFromSemantics = false,
  }) {
    return ThemeImage(
      key: key,
      path: path,
      imageKey: imageKey,
      fallbackAssetPath: fallbackAssetPath,
      fallbackBuilder: fallbackBuilder,
      width: width,
      height: height,
      fit: fit,
      alignment: alignment,
      gaplessPlayback: gaplessPlayback,
      filterQuality: filterQuality,
      color: color,
      colorBlendMode: colorBlendMode,
      cacheWidth: cacheWidth,
      cacheHeight: cacheHeight,
      semanticLabel: semanticLabel,
      excludeFromSemantics: excludeFromSemantics,
    );
  }
}

/// Dual-source image widget rendering `assets/...` via [Image.asset] and local
/// absolute filesystem paths via [Image.file], with multi-level graceful
/// fallback.
class ThemeImage extends StatelessWidget {
  const ThemeImage({
    super.key,
    required this.path,
    this.imageKey,
    this.fallbackAssetPath,
    this.fallbackBuilder,
    this.width,
    this.height,
    this.fit = BoxFit.contain,
    this.alignment = Alignment.center,
    this.gaplessPlayback = true,
    this.filterQuality = FilterQuality.medium,
    this.color,
    this.colorBlendMode,
    this.cacheWidth,
    this.cacheHeight,
    this.semanticLabel,
    this.excludeFromSemantics = false,
  });

  final String? path;
  final Key? imageKey;
  final String? fallbackAssetPath;
  final WidgetBuilder? fallbackBuilder;
  final double? width;
  final double? height;
  final BoxFit fit;
  final AlignmentGeometry alignment;
  final bool gaplessPlayback;
  final FilterQuality filterQuality;
  final Color? color;
  final BlendMode? colorBlendMode;
  final int? cacheWidth;
  final int? cacheHeight;
  final String? semanticLabel;
  final bool excludeFromSemantics;

  Widget _buildTerminalFallback(BuildContext context) {
    return fallbackBuilder?.call(context) ?? const SizedBox.shrink();
  }

  Widget _buildAssetFallback(BuildContext context, {String? excludePath}) {
    final fallback = fallbackAssetPath?.trim() ?? '';
    if (fallback.isEmpty) {
      return _buildTerminalFallback(context);
    }
    if (ThemeImageLoader.isAssetPath(fallback)) {
      final normalizedFallback = ThemeImageLoader.normalizeAssetPath(fallback);
      if (normalizedFallback == excludePath) {
        return _buildTerminalFallback(context);
      }
      return Image.asset(
        normalizedFallback,
        key: imageKey,
        width: width,
        height: height,
        fit: fit,
        alignment: alignment,
        gaplessPlayback: gaplessPlayback,
        filterQuality: filterQuality,
        color: color,
        colorBlendMode: colorBlendMode,
        cacheWidth: cacheWidth,
        cacheHeight: cacheHeight,
        semanticLabel: semanticLabel,
        excludeFromSemantics: excludeFromSemantics,
        errorBuilder: (ctx, _, _) => _buildTerminalFallback(ctx),
      );
    }
    if (fallback != excludePath &&
        ThemeImageLoader.localFileExistsSync(fallback)) {
      return Image.file(
        File(fallback),
        key: imageKey,
        width: width,
        height: height,
        fit: fit,
        alignment: alignment,
        gaplessPlayback: gaplessPlayback,
        filterQuality: filterQuality,
        color: color,
        colorBlendMode: colorBlendMode,
        cacheWidth: cacheWidth,
        cacheHeight: cacheHeight,
        semanticLabel: semanticLabel,
        excludeFromSemantics: excludeFromSemantics,
        errorBuilder: (ctx, _, _) => _buildTerminalFallback(ctx),
      );
    }
    return _buildTerminalFallback(context);
  }

  @override
  Widget build(BuildContext context) {
    final trimmed = path?.trim() ?? '';
    if (trimmed.isEmpty) {
      return _buildAssetFallback(context);
    }

    if (ThemeImageLoader.isAssetPath(trimmed)) {
      final normalizedAsset = ThemeImageLoader.normalizeAssetPath(trimmed);
      return Image.asset(
        normalizedAsset,
        key: imageKey,
        width: width,
        height: height,
        fit: fit,
        alignment: alignment,
        gaplessPlayback: gaplessPlayback,
        filterQuality: filterQuality,
        color: color,
        colorBlendMode: colorBlendMode,
        cacheWidth: cacheWidth,
        cacheHeight: cacheHeight,
        semanticLabel: semanticLabel,
        excludeFromSemantics: excludeFromSemantics,
        errorBuilder: (ctx, _, _) =>
            _buildAssetFallback(ctx, excludePath: normalizedAsset),
      );
    }

    if (!ThemeImageLoader.localFileExistsSync(trimmed)) {
      return _buildAssetFallback(context, excludePath: trimmed);
    }

    return Image.file(
      File(trimmed),
      key: imageKey,
      width: width,
      height: height,
      fit: fit,
      alignment: alignment,
      gaplessPlayback: gaplessPlayback,
      filterQuality: filterQuality,
      color: color,
      colorBlendMode: colorBlendMode,
      cacheWidth: cacheWidth,
      cacheHeight: cacheHeight,
      semanticLabel: semanticLabel,
      excludeFromSemantics: excludeFromSemantics,
      errorBuilder: (ctx, _, _) =>
          _buildAssetFallback(ctx, excludePath: trimmed),
    );
  }
}
