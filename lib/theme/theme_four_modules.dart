import 'package:material_ui/material_ui.dart';

import 'theme_image_loader.dart';

/// Supported layout presets for the home screen hero artwork.
enum HomeThemePreset {
  classicBottom('classic_bottom'),
  immersiveFullbleed('immersive_fullbleed');

  const HomeThemePreset(this.wireName);

  final String wireName;

  static HomeThemePreset fromWire(
    Object? raw, {
    HomeThemePreset fallback = HomeThemePreset.classicBottom,
  }) {
    final normalized = ThemeJsonParser.parseString(raw)?.toLowerCase();
    switch (normalized) {
      case 'classic_bottom':
      case 'classicbottom':
        return HomeThemePreset.classicBottom;
      case 'immersive_fullbleed':
      case 'immersivefullbleed':
        return HomeThemePreset.immersiveFullbleed;
      default:
        return fallback;
    }
  }
}

/// Supported idle motion modes for the study-screen companion widget.
enum StudyWidgetMotion {
  breathe('breathe'),
  float('float'),
  none('none');

  const StudyWidgetMotion(this.wireName);

  final String wireName;

  static StudyWidgetMotion fromWire(
    Object? raw, {
    StudyWidgetMotion fallback = StudyWidgetMotion.breathe,
  }) {
    final normalized = ThemeJsonParser.parseString(raw)?.toLowerCase();
    switch (normalized) {
      case 'breathe':
        return StudyWidgetMotion.breathe;
      case 'float':
        return StudyWidgetMotion.float;
      case 'none':
        return StudyWidgetMotion.none;
      default:
        return fallback;
    }
  }
}

/// Supported celebration animation presets for daily check-in completion.
enum CheckinAnimationPreset {
  starlightBurst('starlight_burst'),
  warmGlow('warm_glow'),
  fireflyDrift('firefly_drift');

  const CheckinAnimationPreset(this.wireName);

  final String wireName;

  static CheckinAnimationPreset fromWire(
    Object? raw, {
    CheckinAnimationPreset fallback = CheckinAnimationPreset.starlightBurst,
  }) {
    final normalized = ThemeJsonParser.parseString(raw)?.toLowerCase();
    switch (normalized) {
      case 'starlight_burst':
      case 'starlightburst':
        return CheckinAnimationPreset.starlightBurst;
      case 'warm_glow':
      case 'warmglow':
        return CheckinAnimationPreset.warmGlow;
      case 'firefly_drift':
      case 'fireflydrift':
        return CheckinAnimationPreset.fireflyDrift;
      default:
        return fallback;
    }
  }
}

/// Module 1: Core semantic visual elements (palette overrides, emblems, glass).
@immutable
class CoreElementsConfig {
  const CoreElementsConfig({
    this.paletteOverrides = const <String, Color>{},
    this.badgeIconPath,
    this.checkinStampPath,
    this.glassOpacity = defaultGlassOpacity,
  });

  static const double defaultGlassOpacity = 0.62;

  /// Optional semantic palette override table (keys normalized or raw).
  final Map<String, Color> paletteOverrides;

  /// Optional custom badge icon path (bundled asset or absolute local path).
  final String? badgeIconPath;

  /// Optional custom check-in stamp image path.
  final String? checkinStampPath;

  /// Glass card surface opacity clamped to `[0.0, 1.0]`.
  final double glassOpacity;

  /// Looks up a semantic color override by [key], tolerating snake_case and
  /// camelCase equivalents.
  Color? colorFor(String key) {
    final direct = paletteOverrides[key];
    if (direct != null) return direct;
    final target = ThemeJsonParser.canonicalKey(key);
    for (final entry in paletteOverrides.entries) {
      if (ThemeJsonParser.canonicalKey(entry.key) == target) {
        return entry.value;
      }
    }
    return null;
  }

  /// Looks up the first matching semantic color override from [keys].
  Color? colorForAny(Iterable<String> keys) {
    for (final key in keys) {
      final found = colorFor(key);
      if (found != null) return found;
    }
    return null;
  }

  factory CoreElementsConfig.fromJson(
    Map<String, dynamic>? json, {
    String? baseDir,
    CoreElementsConfig fallback = const CoreElementsConfig(),
  }) {
    if (json == null) return fallback;

    final rawPalette = ThemeJsonParser.pick(json, const [
      'palette_overrides',
      'paletteOverrides',
      'palette',
      'semantic_colors',
      'semanticColors',
      'colors',
    ]);
    final parsedPalette = ThemeJsonParser.parseColorMap(rawPalette);
    final mergedPalette = parsedPalette.isEmpty
        ? fallback.paletteOverrides
        : Map<String, Color>.unmodifiable(<String, Color>{
            ...fallback.paletteOverrides,
            ...parsedPalette,
          });

    final badgeIconPath = ThemeJsonParser.resolvePath(
          ThemeJsonParser.pick(json, const [
            'badge_icon_path',
            'badgeIconPath',
            'badge_icon',
            'badgeIcon',
          ]),
          baseDir: baseDir,
        ) ??
        fallback.badgeIconPath;

    final checkinStampPath = ThemeJsonParser.resolvePath(
          ThemeJsonParser.pick(json, const [
            'checkin_stamp_path',
            'checkinStampPath',
            'checkin_stamp',
            'checkinStamp',
          ]),
          baseDir: baseDir,
        ) ??
        fallback.checkinStampPath;

    final glassOpacity = ThemeJsonParser.parseDouble(
          ThemeJsonParser.pick(json, const ['glass_opacity', 'glassOpacity']),
          min: 0.0,
          max: 1.0,
        ) ??
        fallback.glassOpacity;

    return CoreElementsConfig(
      paletteOverrides: mergedPalette,
      badgeIconPath: badgeIconPath,
      checkinStampPath: checkinStampPath,
      glassOpacity: glassOpacity,
    );
  }
}

/// Module 2: Home screen layout, artwork framing, tap hitbox, and tap quotes.
@immutable
class HomeThemeConfig {
  const HomeThemeConfig({
    this.preset = HomeThemePreset.classicBottom,
    this.heroImagePath,
    this.bgAlignmentX = 0.0,
    this.bgAlignmentY = 0.0,
    this.showBottomScrim = true,
    this.hitboxX = 0.5,
    this.hitboxY = 0.42,
    this.hitboxRadius = 0.22,
    this.tapQuotes,
  });

  final HomeThemePreset preset;
  final String? heroImagePath;
  final double bgAlignmentX;
  final double bgAlignmentY;
  final bool showBottomScrim;
  final double hitboxX;
  final double hitboxY;
  final double hitboxRadius;
  final List<String>? tapQuotes;

  Alignment get bgAlignment => Alignment(bgAlignmentX, bgAlignmentY);

  factory HomeThemeConfig.fromJson(
    Map<String, dynamic>? json, {
    String? baseDir,
    HomeThemeConfig fallback = const HomeThemeConfig(),
  }) {
    if (json == null) return fallback;

    final preset = HomeThemePreset.fromWire(
      ThemeJsonParser.pick(json, const [
        'preset',
        'layout_preset',
        'layoutPreset',
      ]),
      fallback: fallback.preset,
    );

    final heroImagePath = ThemeJsonParser.resolvePath(
          ThemeJsonParser.pick(json, const [
            'hero_image_path',
            'heroImagePath',
            'hero_image',
            'heroImage',
            'bg_image',
            'bgImage',
          ]),
          baseDir: baseDir,
        ) ??
        fallback.heroImagePath;

    final bgAlignmentX = ThemeJsonParser.parseDouble(
          ThemeJsonParser.pick(json, const ['bg_alignment_x', 'bgAlignmentX']),
          min: -1.0,
          max: 1.0,
        ) ??
        fallback.bgAlignmentX;

    final bgAlignmentY = ThemeJsonParser.parseDouble(
          ThemeJsonParser.pick(json, const ['bg_alignment_y', 'bgAlignmentY']),
          min: -1.0,
          max: 1.0,
        ) ??
        fallback.bgAlignmentY;

    final showBottomScrim = ThemeJsonParser.parseBool(
          ThemeJsonParser.pick(
            json,
            const ['show_bottom_scrim', 'showBottomScrim'],
          ),
        ) ??
        fallback.showBottomScrim;

    final hitboxX = ThemeJsonParser.parseDouble(
          ThemeJsonParser.pick(json, const ['hitbox_x', 'hitboxX']),
          min: 0.0,
          max: 1.0,
        ) ??
        fallback.hitboxX;

    final hitboxY = ThemeJsonParser.parseDouble(
          ThemeJsonParser.pick(json, const ['hitbox_y', 'hitboxY']),
          min: 0.0,
          max: 1.0,
        ) ??
        fallback.hitboxY;

    final hitboxRadius = ThemeJsonParser.parseDouble(
          ThemeJsonParser.pick(json, const ['hitbox_radius', 'hitboxRadius']),
          min: 0.04,
          max: 0.8,
        ) ??
        fallback.hitboxRadius;

    final tapQuotes = ThemeJsonParser.parseStringList(
          ThemeJsonParser.pick(json, const [
            'tap_quotes',
            'tapQuotes',
            'interactive_quotes',
            'interactiveQuotes',
            'quotes',
            'lines',
          ]),
        ) ??
        fallback.tapQuotes;

    return HomeThemeConfig(
      preset: preset,
      heroImagePath: heroImagePath,
      bgAlignmentX: bgAlignmentX,
      bgAlignmentY: bgAlignmentY,
      showBottomScrim: showBottomScrim,
      hitboxX: hitboxX,
      hitboxY: hitboxY,
      hitboxRadius: hitboxRadius,
      tapQuotes: tapQuotes,
    );
  }
}

/// Module 3: Study-screen companion widget sprite, idle motion, and lines.
@immutable
class StudyWidgetConfig {
  const StudyWidgetConfig({
    this.name,
    this.idleImagePath,
    this.reactImagePath,
    this.idleMotion = StudyWidgetMotion.breathe,
    this.tapQuotes,
  });

  final String? name;
  final String? idleImagePath;
  final String? reactImagePath;
  final StudyWidgetMotion idleMotion;
  final List<String>? tapQuotes;

  factory StudyWidgetConfig.fromJson(
    Map<String, dynamic>? json, {
    String? baseDir,
    StudyWidgetConfig fallback = const StudyWidgetConfig(),
  }) {
    if (json == null) return fallback;

    final name = ThemeJsonParser.parseString(
          ThemeJsonParser.pick(json, const [
            'name',
            'title',
            'companion_name',
            'companionName',
          ]),
        ) ??
        fallback.name;

    final idleImagePath = ThemeJsonParser.resolvePath(
          ThemeJsonParser.pick(json, const [
            'idle_image_path',
            'idleImagePath',
            'idle_image',
            'idleImage',
          ]),
          baseDir: baseDir,
        ) ??
        fallback.idleImagePath;

    final reactImagePath = ThemeJsonParser.resolvePath(
          ThemeJsonParser.pick(json, const [
            'react_image_path',
            'reactImagePath',
            'react_image',
            'reactImage',
          ]),
          baseDir: baseDir,
        ) ??
        fallback.reactImagePath;

    final idleMotion = StudyWidgetMotion.fromWire(
      ThemeJsonParser.pick(json, const ['idle_motion', 'idleMotion', 'motion']),
      fallback: fallback.idleMotion,
    );

    final tapQuotes = ThemeJsonParser.parseStringList(
          ThemeJsonParser.pick(json, const [
            'tap_quotes',
            'tapQuotes',
            'react_quotes',
            'reactQuotes',
            'interactive_quotes',
            'interactiveQuotes',
            'quotes',
            'lines',
          ]),
        ) ??
        fallback.tapQuotes;

    return StudyWidgetConfig(
      name: name,
      idleImagePath: idleImagePath,
      reactImagePath: reactImagePath,
      idleMotion: idleMotion,
      tapQuotes: tapQuotes,
    );
  }
}

/// Module 4: Daily check-in celebration animation preset, particles, and emblem.
@immutable
class CheckinAnimationConfig {
  const CheckinAnimationConfig({
    this.preset = CheckinAnimationPreset.starlightBurst,
    this.particleColors = const <Color>[],
    this.centerEmblemPath,
    this.subtitle,
  });

  final CheckinAnimationPreset preset;
  final List<Color> particleColors;
  final String? centerEmblemPath;
  final String? subtitle;

  factory CheckinAnimationConfig.fromJson(
    Map<String, dynamic>? json, {
    String? baseDir,
    CheckinAnimationConfig fallback = const CheckinAnimationConfig(),
  }) {
    if (json == null) return fallback;

    final preset = CheckinAnimationPreset.fromWire(
      ThemeJsonParser.pick(json, const [
        'preset',
        'animation_preset',
        'animationPreset',
      ]),
      fallback: fallback.preset,
    );

    final parsedColors = ThemeJsonParser.parseColorList(
      ThemeJsonParser.pick(json, const [
        'particle_colors',
        'particleColors',
        'colors',
      ]),
    );
    final particleColors =
        parsedColors.isNotEmpty ? parsedColors : fallback.particleColors;

    final centerEmblemPath = ThemeJsonParser.resolvePath(
          ThemeJsonParser.pick(json, const [
            'center_emblem_path',
            'centerEmblemPath',
            'center_emblem',
            'centerEmblem',
            'emblem_path',
            'emblemPath',
          ]),
          baseDir: baseDir,
        ) ??
        fallback.centerEmblemPath;

    final subtitle = ThemeJsonParser.parseString(
          ThemeJsonParser.pick(json, const ['subtitle', 'caption', 'message']),
        ) ??
        fallback.subtitle;

    return CheckinAnimationConfig(
      preset: preset,
      particleColors: particleColors,
      centerEmblemPath: centerEmblemPath,
      subtitle: subtitle,
    );
  }
}

/// Container and `theme.json` (`schema_version: 1`) safe parser for the four
/// modular dynamic theme blocks.
@immutable
class ThemeFourModules {
  const ThemeFourModules({
    this.schemaVersion = currentSchemaVersion,
    this.coreElements = const CoreElementsConfig(),
    this.homeTheme = const HomeThemeConfig(),
    this.studyWidget = const StudyWidgetConfig(),
    this.checkinAnimation = const CheckinAnimationConfig(),
  });

  static const int currentSchemaVersion = 1;

  final int schemaVersion;
  final CoreElementsConfig coreElements;
  final HomeThemeConfig homeTheme;
  final StudyWidgetConfig studyWidget;
  final CheckinAnimationConfig checkinAnimation;

  /// Parses the four-module configuration safely from a decoded `theme.json`
  /// map. Supports both nested `modules: { ... }` and top-level module keys.
  /// Missing subfields inherit from [fallback] and unknown fields are silently
  /// ignored.
  factory ThemeFourModules.fromJson(
    Map<String, dynamic>? json, {
    String? baseDir,
    ThemeFourModules fallback = const ThemeFourModules(),
  }) {
    if (json == null) return fallback;

    final schemaVersion = ThemeJsonParser.parseInt(
          ThemeJsonParser.pick(json, const ['schema_version', 'schemaVersion']),
        ) ??
        currentSchemaVersion;

    final modulesMap = ThemeJsonParser.asMap(json['modules']);

    Map<String, dynamic>? resolveSection(List<String> keys) {
      if (modulesMap != null) {
        final fromModules = ThemeJsonParser.asMap(
          ThemeJsonParser.pick(modulesMap, keys),
        );
        if (fromModules != null) return fromModules;
      }
      return ThemeJsonParser.asMap(ThemeJsonParser.pick(json, keys));
    }

    final coreJson = resolveSection(const [
      'core_elements',
      'coreElements',
      'core',
    ]);
    final homeJson = resolveSection(const [
      'home_theme',
      'homeTheme',
      'home',
    ]);
    final studyJson = resolveSection(const [
      'study_widget',
      'studyWidget',
      'study',
    ]);
    final checkinJson = resolveSection(const [
      'checkin_animation',
      'checkinAnimation',
      'checkin',
    ]);

    return ThemeFourModules(
      schemaVersion: schemaVersion,
      coreElements: CoreElementsConfig.fromJson(
        coreJson,
        baseDir: baseDir,
        fallback: fallback.coreElements,
      ),
      homeTheme: HomeThemeConfig.fromJson(
        homeJson,
        baseDir: baseDir,
        fallback: fallback.homeTheme,
      ),
      studyWidget: StudyWidgetConfig.fromJson(
        studyJson,
        baseDir: baseDir,
        fallback: fallback.studyWidget,
      ),
      checkinAnimation: CheckinAnimationConfig.fromJson(
        checkinJson,
        baseDir: baseDir,
        fallback: fallback.checkinAnimation,
      ),
    );
  }
}

/// Lenient, crash-free JSON primitive & color parsers shared by the four-module
/// protocol and `AppThemePack.fromThemeJson`.
abstract final class ThemeJsonParser {
  /// Returns the first non-null value matching any key in [keys].
  static Object? pick(Map<String, dynamic> map, List<String> keys) {
    for (final key in keys) {
      if (map.containsKey(key) && map[key] != null) {
        return map[key];
      }
    }
    return null;
  }

  /// Safely coerces a dynamic map into `Map<String, dynamic>`.
  static Map<String, dynamic>? asMap(Object? raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) {
      final result = <String, dynamic>{};
      for (final entry in raw.entries) {
        final key = entry.key;
        if (key is String) {
          result[key] = entry.value;
        }
      }
      return result;
    }
    return null;
  }

  /// Normalizes a key for snake_case / camelCase insensitive comparison.
  static String canonicalKey(String key) {
    return key.trim().toLowerCase().replaceAll('_', '').replaceAll('-', '');
  }

  /// Parses a non-empty trimmed string, or returns `null`.
  static String? parseString(Object? raw) {
    if (raw is! String) return null;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  /// Parses a non-empty unmodifiable list of trimmed strings, or returns `null`.
  static List<String>? parseStringList(Object? raw) {
    if (raw is! List) return null;
    final result = <String>[];
    for (final item in raw) {
      final text = parseString(item);
      if (text != null) {
        result.add(text);
      }
    }
    return result.isEmpty ? null : List<String>.unmodifiable(result);
  }

  /// Parses a finite `double` with optional `[min, max]` clamping.
  static double? parseDouble(
    Object? raw, {
    double? min,
    double? max,
  }) {
    double? value;
    if (raw is num) {
      value = raw.toDouble();
    } else if (raw is String) {
      value = double.tryParse(raw.trim());
    }
    if (value == null || !value.isFinite) return null;
    if (min != null && value < min) value = min;
    if (max != null && value > max) value = max;
    return value;
  }

  /// Parses an `int` from numeric or string inputs.
  static int? parseInt(Object? raw) {
    if (raw is int) return raw;
    if (raw is num && raw.isFinite) return raw.toInt();
    if (raw is String) return int.tryParse(raw.trim());
    return null;
  }

  /// Parses a boolean from `bool`, `'true'`/`'false'`, or `1`/`0`.
  static bool? parseBool(Object? raw) {
    if (raw is bool) return raw;
    if (raw is num) {
      if (raw == 1) return true;
      if (raw == 0) return false;
      return null;
    }
    if (raw is String) {
      final normalized = raw.trim().toLowerCase();
      if (normalized == 'true' || normalized == '1') return true;
      if (normalized == 'false' || normalized == '0') return false;
    }
    return null;
  }

  /// Parses a [Color] from `#RGB`, `#ARGB`, `#RRGGBB`, `#AARRGGBB`, `0x...`,
  /// or integer ARGB values. Invalid values return `null`.
  static Color? parseColor(Object? raw) {
    if (raw is int) {
      return Color(raw & 0xFFFFFFFF);
    }
    if (raw is! String) return null;
    var hex = raw.trim();
    if (hex.isEmpty) return null;

    if (hex.startsWith('#')) {
      hex = hex.substring(1);
    } else if (hex.startsWith('0x') || hex.startsWith('0X')) {
      hex = hex.substring(2);
    }

    if (hex.length == 3) {
      hex = 'FF${hex[0]}${hex[0]}${hex[1]}${hex[1]}${hex[2]}${hex[2]}';
    } else if (hex.length == 4) {
      hex =
          '${hex[0]}${hex[0]}${hex[1]}${hex[1]}${hex[2]}${hex[2]}${hex[3]}${hex[3]}';
    } else if (hex.length == 6) {
      hex = 'FF$hex';
    } else if (hex.length != 8) {
      return null;
    }

    final parsed = int.tryParse(hex, radix: 16);
    if (parsed == null) return null;
    return Color(parsed & 0xFFFFFFFF);
  }

  /// Parses an unmodifiable list of valid [Color] entries, ignoring invalid items.
  static List<Color> parseColorList(Object? raw) {
    if (raw is! List) return const <Color>[];
    final result = <Color>[];
    for (final item in raw) {
      final color = parseColor(item);
      if (color != null) {
        result.add(color);
      }
    }
    return result.isEmpty
        ? const <Color>[]
        : List<Color>.unmodifiable(result);
  }

  /// Parses a string-keyed map of valid [Color] overrides.
  static Map<String, Color> parseColorMap(Object? raw) {
    final map = asMap(raw);
    if (map == null || map.isEmpty) return const <String, Color>{};
    final result = <String, Color>{};
    for (final entry in map.entries) {
      final key = entry.key.trim();
      if (key.isEmpty) continue;
      final color = parseColor(entry.value);
      if (color != null) {
        result[key] = color;
      }
    }
    return result.isEmpty
        ? const <String, Color>{}
        : Map<String, Color>.unmodifiable(result);
  }

  /// Resolves a raw asset or relative pack path against [baseDir].
  static String? resolvePath(Object? raw, {String? baseDir}) {
    final text = parseString(raw);
    if (text == null) return null;
    return ThemeImageLoader.resolvePackPath(text, baseDir: baseDir);
  }
}
