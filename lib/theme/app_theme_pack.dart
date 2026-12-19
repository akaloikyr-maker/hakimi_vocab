import 'package:material_ui/material_ui.dart';

import 'theme_four_modules.dart';
import 'voice_pack.dart';

export 'theme_four_modules.dart';

/// Immutable theme pack describing colors, visual/audio asset slots, and
/// companion persona copy for HakimiVocab.
///
/// Built-in packs live in [AppThemePacks]. Runtime hot-switching is driven by
/// [AppThemeController] and [AppThemeScope] without restarting the app.
@immutable
class AppThemePack {
  const AppThemePack({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.previewColors,
    // Core dark canvas & surface palette.
    required this.bgVoid,
    required this.bgDeep,
    required this.bgIndigo,
    required this.homeBackdropBase,
    required this.surfaceCard,
    required this.surfaceElevated,
    required this.surfaceGlass,
    // Accent & text palette.
    required this.accentPrimary,
    required this.accentDeep,
    required this.accentSoft,
    required this.accentSecondary,
    required this.accentTertiary,
    required this.onAccentPrimary,
    required this.onAccentSecondary,
    required this.onAccentTertiary,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.borderSubtle,
    required this.borderHighlight,
    // Semantic tones.
    required this.successColor,
    required this.warningColor,
    required this.dangerColor,
    // Home frosted cards, pill & ambient glow palette.
    required this.homeLearnCardTints,
    required this.homeLearnCardBorder,
    required this.homeReviewCardTints,
    required this.homeReviewCardBorder,
    required this.homeBubbleTints,
    required this.homeDrawerTints,
    required this.homeStatsPillBg,
    required this.ambientCheckedInGlow,
    required this.ambientDawnGlow,
    required this.ambientNoonGlow,
    required this.ambientTwilightGlow,
    required this.ambientMidnightGlow,
    required this.ambientTwilightSecondaryGlow,
    required this.starFieldColor,
    required this.starEmblemColors,
    required this.starEmblemGlowColors,
    required this.waveCalmGlowColors,
    required this.waveActiveGlowColors,
    required this.waveEnergeticGlowColors,
    required this.waveCalmCoreColors,
    required this.waveActiveCoreColors,
    required this.waveEnergeticCoreColors,
    this.homeArtworkTint,
    // Visual & audio asset slots.
    this.homeBgOpenPath = 'assets/images/home_bg_open.webp',
    this.homeBgBlinkPath = 'assets/images/home_bg_blink.webp',
    this.mascotIdlePath = 'assets/images/hakimi_idle.png',
    this.mascotEdgePeekPath = 'assets/images/hakimi_edge_peek.png',
    this.mascotBoxPeekPath = 'assets/images/hakimi_box_peek.png',
    this.mascotBoxStarPath = 'assets/images/hakimi_box_star.png',
    this.mascotBoxCheerPath = 'assets/images/hakimi_box_cheer.png',
    this.boxClosedPath = 'assets/images/box_closed.png',
    this.sleepingCatPath = 'assets/images/cat_tree_sleep.png',
    this.hissingCatPath = 'assets/images/cat_tree_hiss.png',
    this.hissAudioPath = 'assets/audio/hiss.mp3',
    this.homeTapAudioPath = 'assets/audio/meow.mp3',
    // Companion persona copy slots.
    required this.companionName,
    required this.homeTapQuotes,
    this.catHissLines = defaultCatHissLines,
    required this.planPraiseTemplates,
    required this.learnSummaryHeadline,
    required this.learnSummaryQuote,
    required this.reviewSummaryHeadline,
    required this.reviewSummaryQuote,
    required this.spellingCompletedSubtitle,
    // Theme pack metadata & four-module dynamic theme configuration.
    this.series = '哈基米',
    this.packVersion = '1.0.0',
    this.minAppVersion = '0.7.0',
    this.description = '',
    this.isBuiltIn = true,
    this.coreElements = const CoreElementsConfig(),
    this.homeTheme = const HomeThemeConfig(),
    this.studyWidget = const StudyWidgetConfig(),
    this.checkinAnimation = const CheckinAnimationConfig(),
  });

  final String id;
  final String name;
  final String subtitle;
  final List<Color> previewColors;

  final Color bgVoid;
  final Color bgDeep;
  final Color bgIndigo;
  final Color homeBackdropBase;

  final Color surfaceCard;
  final Color surfaceElevated;
  final Color surfaceGlass;

  final Color accentPrimary;
  final Color accentDeep;
  final Color accentSoft;
  final Color accentSecondary;
  final Color accentTertiary;
  final Color onAccentPrimary;
  final Color onAccentSecondary;
  final Color onAccentTertiary;

  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;

  final Color borderSubtle;
  final Color borderHighlight;

  final Color successColor;
  final Color warningColor;
  final Color dangerColor;

  final List<Color> homeLearnCardTints;
  final Color homeLearnCardBorder;
  final List<Color> homeReviewCardTints;
  final Color homeReviewCardBorder;
  final List<Color> homeBubbleTints;
  final List<Color> homeDrawerTints;
  final Color homeStatsPillBg;

  final Color ambientCheckedInGlow;
  final Color ambientDawnGlow;
  final Color ambientNoonGlow;
  final Color ambientTwilightGlow;
  final Color ambientMidnightGlow;
  final Color ambientTwilightSecondaryGlow;
  final Color starFieldColor;

  final List<Color> starEmblemColors;
  final List<Color> starEmblemGlowColors;

  final List<Color> waveCalmGlowColors;
  final List<Color> waveActiveGlowColors;
  final List<Color> waveEnergeticGlowColors;
  final List<Color> waveCalmCoreColors;
  final List<Color> waveActiveCoreColors;
  final List<Color> waveEnergeticCoreColors;

  /// Optional subtle ambient veil over the home artwork for alternate themes.
  /// Strictly `null` for [AppThemePacks.geminiStarry] to guarantee zero artwork
  /// regression.
  final Color? homeArtworkTint;

  // Visual artwork asset slots.
  final String homeBgOpenPath;
  final String homeBgBlinkPath;
  final String mascotIdlePath;
  final String mascotEdgePeekPath;
  final String mascotBoxPeekPath;
  final String mascotBoxStarPath;
  final String mascotBoxCheerPath;
  final String boxClosedPath;
  final String sleepingCatPath;
  final String hissingCatPath;

  // Audio asset slots (reserved for subsequent audio stages).
  final String hissAudioPath;
  final String homeTapAudioPath;

  static const List<String> defaultHomeTapQuotes = [
    '哼，才不是特意在等你呢，今天的词量可别想偷懒！',
    '盯——昨天背过的词还记得几个？快点 Review 吧！',
    '只是路过顺便提醒你，连签断掉我可不会安慰你哦。',
    '把今天的新词消灭掉，我就勉为其难夸你一句很厉害。',
    '别一直戳我啦！有这手速，早多记住五个核心词了！',
    '星光都亮起来了，不完成 Learn 目标可不许偷偷溜走。',
    '哼，既然都点亮星芒了，今天也乖乖把词背完吧！',
  ];

  static const List<String> defaultCatHissLines = [
    '别吵本喵睡觉！',
    '哈——快去背词！',
    '手拿开，在补觉！',
    '戳啥呢，词记住了？',
    '再戳就扣你连签！',
  ];

  static const String defaultLearnSummaryQuote =
      '星光已为你记下今天的努力，明天记得来复查巩固哦！';

  static const String defaultReviewSummaryQuote =
      '记忆星轨又稳固了一圈，哈基米为你点亮星芒！';

  // Companion persona copy slots.
  final String companionName;
  final List<String> homeTapQuotes;
  final List<String> catHissLines;
  final List<String> planPraiseTemplates;
  final String learnSummaryHeadline;
  final String learnSummaryQuote;
  final String reviewSummaryHeadline;
  final String reviewSummaryQuote;
  final String spellingCompletedSubtitle;

  // Theme pack metadata & four-module dynamic theme configuration.
  final String series;
  final String packVersion;
  final String minAppVersion;
  final String description;
  final bool isBuiltIn;
  final CoreElementsConfig coreElements;
  final HomeThemeConfig homeTheme;
  final StudyWidgetConfig studyWidget;
  final CheckinAnimationConfig checkinAnimation;

  bool get isDefault => id == AppThemePacks.defaultId;

  /// Home-screen Hakimi tap quotes paired 1:1 with canonical IDs
  /// (`home_01`, `home_02`, ...).
  List<VoiceLine> get homeTapVoiceLines => List<VoiceLine>.unmodifiable([
        for (var i = 0; i < homeTapQuotes.length; i++)
          VoiceLine(
            id: VoicePacks.homeLineId(i + 1),
            text: homeTapQuotes[i],
          ),
      ]);

  /// Cat-tree hissing lines paired 1:1 with canonical IDs
  /// (`hiss_01`, `hiss_02`, ...).
  List<VoiceLine> get catHissVoiceLines => List<VoiceLine>.unmodifiable([
        for (var i = 0; i < catHissLines.length; i++)
          VoiceLine(
            id: VoicePacks.hissLineId(i + 1),
            text: catHissLines[i],
          ),
      ]);

  /// Learn session completion encouragement paired 1:1 with `cheer_01`.
  VoiceLine get learnSummaryVoiceLine => VoiceLine(
        id: VoicePacks.cheerLineId(1),
        text: learnSummaryQuote,
      );

  /// Review session completion encouragement paired 1:1 with `cheer_02`.
  VoiceLine get reviewSummaryVoiceLine => VoiceLine(
        id: VoicePacks.cheerLineId(2),
        text: reviewSummaryQuote,
      );

  /// Formats a praise quote for a completed short-term plan using [index].
  String formatPlanPraise(String planDisplay, int index) {
    if (planPraiseTemplates.isEmpty) {
      return '「$planDisplay」已完成！';
    }
    final template = planPraiseTemplates[index % planPraiseTemplates.length];
    return template.replaceAll('{plan}', planDisplay);
  }

  /// Parses a dynamic theme pack from decoded `theme.json` (`schema_version: 1`).
  ///
  /// Only `id` and `name` are required; missing colors, assets, copy, or
  /// modules automatically inherit from [fallback] (defaulting to
  /// [AppThemePacks.geminiStarry]). Relative asset paths are resolved against
  /// [baseDir].
  static AppThemePack fromThemeJson(
    Map<String, dynamic> json, {
    required String baseDir,
    AppThemePack? fallback,
  }) {
    final id = ThemeJsonParser.parseString(json['id']);
    final name = ThemeJsonParser.parseString(json['name']);
    if (id == null || name == null) {
      throw const FormatException(
        'theme.json requires non-empty "id" and "name" fields.',
      );
    }

    final baseId = ThemeJsonParser.parseString(
      ThemeJsonParser.pick(json, const ['base_theme', 'baseTheme', 'extends']),
    );
    final base = fallback ??
        (baseId != null
            ? AppThemePacks.byId(baseId)
            : AppThemePacks.geminiStarry);

    final modules = ThemeFourModules.fromJson(
      json,
      baseDir: baseDir,
      fallback: ThemeFourModules(
        coreElements: base.coreElements,
        homeTheme: base.homeTheme,
        studyWidget: base.studyWidget,
        checkinAnimation: base.checkinAnimation,
      ),
    );

    final rawColorsMap = ThemeJsonParser.asMap(
      ThemeJsonParser.pick(json, const ['colors', 'palette']),
    );
    final topColorMap = ThemeJsonParser.parseColorMap(rawColorsMap);
    final topColorLookup = topColorMap.isEmpty
        ? null
        : CoreElementsConfig(paletteOverrides: topColorMap);

    Color pickColor(List<String> keys, Color defaultValue) {
      return modules.coreElements.colorForAny(keys) ??
          topColorLookup?.colorForAny(keys) ??
          defaultValue;
    }

    Color? pickNullableColor(List<String> keys, Color? defaultValue) {
      return modules.coreElements.colorForAny(keys) ??
          topColorLookup?.colorForAny(keys) ??
          defaultValue;
    }

    List<Color> pickColorList(
      List<String> keys,
      List<Color> defaultValue, {
      int minLength = 1,
    }) {
      final fromTop = ThemeJsonParser.parseColorList(
        ThemeJsonParser.pick(json, keys),
      );
      if (fromTop.length >= minLength) return fromTop;
      if (rawColorsMap != null) {
        final fromColors = ThemeJsonParser.parseColorList(
          ThemeJsonParser.pick(rawColorsMap, keys),
        );
        if (fromColors.length >= minLength) return fromColors;
      }
      return defaultValue;
    }

    final assetsMap = ThemeJsonParser.asMap(json['assets']);
    String? pickOptionalPath(List<String> keys) {
      if (assetsMap != null) {
        final fromAssets = ThemeJsonParser.resolvePath(
          ThemeJsonParser.pick(assetsMap, keys),
          baseDir: baseDir,
        );
        if (fromAssets != null) return fromAssets;
      }
      return ThemeJsonParser.resolvePath(
        ThemeJsonParser.pick(json, keys),
        baseDir: baseDir,
      );
    }

    String pickPath(List<String> keys, String defaultValue) {
      return pickOptionalPath(keys) ?? defaultValue;
    }

    final copyMap = ThemeJsonParser.asMap(
      ThemeJsonParser.pick(json, const ['copy', 'persona']),
    );
    String? pickCopyString(List<String> keys) {
      if (copyMap != null) {
        final fromCopy = ThemeJsonParser.parseString(
          ThemeJsonParser.pick(copyMap, keys),
        );
        if (fromCopy != null) return fromCopy;
      }
      return ThemeJsonParser.parseString(ThemeJsonParser.pick(json, keys));
    }

    List<String>? pickCopyList(List<String> keys) {
      if (copyMap != null) {
        final fromCopy = ThemeJsonParser.parseStringList(
          ThemeJsonParser.pick(copyMap, keys),
        );
        if (fromCopy != null) return fromCopy;
      }
      return ThemeJsonParser.parseStringList(ThemeJsonParser.pick(json, keys));
    }

    final bgVoid = pickColor(const ['bg_void', 'bgVoid'], base.bgVoid);
    final bgDeep = pickColor(const ['bg_deep', 'bgDeep'], base.bgDeep);
    final bgIndigo = pickColor(const ['bg_indigo', 'bgIndigo'], base.bgIndigo);
    final homeBackdropBase = pickColor(
      const ['home_backdrop_base', 'homeBackdropBase'],
      base.homeBackdropBase,
    );
    final surfaceCard = pickColor(
      const ['surface_card', 'surfaceCard'],
      base.surfaceCard,
    );
    final surfaceElevated = pickColor(
      const ['surface_elevated', 'surfaceElevated'],
      base.surfaceElevated,
    );
    final surfaceGlass = pickColor(
      const ['surface_glass', 'surfaceGlass'],
      base.surfaceGlass,
    );
    final accentPrimary = pickColor(
      const ['accent_primary', 'accentPrimary', 'primary'],
      base.accentPrimary,
    );
    final accentDeep = pickColor(
      const ['accent_deep', 'accentDeep'],
      base.accentDeep,
    );
    final accentSoft = pickColor(
      const ['accent_soft', 'accentSoft'],
      base.accentSoft,
    );
    final accentSecondary = pickColor(
      const ['accent_secondary', 'accentSecondary', 'secondary'],
      base.accentSecondary,
    );
    final accentTertiary = pickColor(
      const ['accent_tertiary', 'accentTertiary', 'tertiary'],
      base.accentTertiary,
    );

    final explicitPreviewColors = pickColorList(
      const ['preview_colors', 'previewColors'],
      const <Color>[],
      minLength: 2,
    );
    final previewColors = explicitPreviewColors.isNotEmpty
        ? explicitPreviewColors
        : List<Color>.unmodifiable(<Color>[
            bgVoid,
            bgIndigo,
            accentPrimary,
            accentSecondary,
          ]);

    final explicitHomeBgOpen = pickOptionalPath(const [
      'home_bg_open_path',
      'homeBgOpenPath',
      'home_bg_open',
      'homeBgOpen',
    ]);
    final resolvedHomeBgOpen = explicitHomeBgOpen ??
        modules.homeTheme.heroImagePath ??
        base.homeBgOpenPath;
    final explicitHomeBgBlink = pickOptionalPath(const [
      'home_bg_blink_path',
      'homeBgBlinkPath',
      'home_bg_blink',
      'homeBgBlink',
    ]);
    final resolvedHomeBgBlink = explicitHomeBgBlink ??
        ((explicitHomeBgOpen != null || modules.homeTheme.heroImagePath != null)
            ? resolvedHomeBgOpen
            : base.homeBgBlinkPath);

    final resolvedSleepingCat = pickOptionalPath(const [
          'sleeping_cat_path',
          'sleepingCatPath',
          'sleeping_cat',
          'sleepingCat',
        ]) ??
        modules.studyWidget.idleImagePath ??
        base.sleepingCatPath;
    final resolvedHissingCat = pickOptionalPath(const [
          'hissing_cat_path',
          'hissingCatPath',
          'hissing_cat',
          'hissingCat',
        ]) ??
        modules.studyWidget.reactImagePath ??
        base.hissingCatPath;

    return AppThemePack(
      id: id,
      name: name,
      subtitle: ThemeJsonParser.parseString(json['subtitle']) ?? base.subtitle,
      previewColors: previewColors,
      bgVoid: bgVoid,
      bgDeep: bgDeep,
      bgIndigo: bgIndigo,
      homeBackdropBase: homeBackdropBase,
      surfaceCard: surfaceCard,
      surfaceElevated: surfaceElevated,
      surfaceGlass: surfaceGlass,
      accentPrimary: accentPrimary,
      accentDeep: accentDeep,
      accentSoft: accentSoft,
      accentSecondary: accentSecondary,
      accentTertiary: accentTertiary,
      onAccentPrimary: pickColor(
        const ['on_accent_primary', 'onAccentPrimary'],
        base.onAccentPrimary,
      ),
      onAccentSecondary: pickColor(
        const ['on_accent_secondary', 'onAccentSecondary'],
        base.onAccentSecondary,
      ),
      onAccentTertiary: pickColor(
        const ['on_accent_tertiary', 'onAccentTertiary'],
        base.onAccentTertiary,
      ),
      textPrimary: pickColor(
        const ['text_primary', 'textPrimary'],
        base.textPrimary,
      ),
      textSecondary: pickColor(
        const ['text_secondary', 'textSecondary'],
        base.textSecondary,
      ),
      textMuted: pickColor(const ['text_muted', 'textMuted'], base.textMuted),
      borderSubtle: pickColor(
        const ['border_subtle', 'borderSubtle'],
        base.borderSubtle,
      ),
      borderHighlight: pickColor(
        const ['border_highlight', 'borderHighlight'],
        base.borderHighlight,
      ),
      successColor: pickColor(
        const ['success_color', 'successColor', 'success'],
        base.successColor,
      ),
      warningColor: pickColor(
        const ['warning_color', 'warningColor', 'warning'],
        base.warningColor,
      ),
      dangerColor: pickColor(
        const ['danger_color', 'dangerColor', 'danger'],
        base.dangerColor,
      ),
      homeLearnCardTints: pickColorList(
        const ['home_learn_card_tints', 'homeLearnCardTints'],
        base.homeLearnCardTints,
        minLength: 2,
      ),
      homeLearnCardBorder: pickColor(
        const ['home_learn_card_border', 'homeLearnCardBorder'],
        base.homeLearnCardBorder,
      ),
      homeReviewCardTints: pickColorList(
        const ['home_review_card_tints', 'homeReviewCardTints'],
        base.homeReviewCardTints,
        minLength: 2,
      ),
      homeReviewCardBorder: pickColor(
        const ['home_review_card_border', 'homeReviewCardBorder'],
        base.homeReviewCardBorder,
      ),
      homeBubbleTints: pickColorList(
        const ['home_bubble_tints', 'homeBubbleTints'],
        base.homeBubbleTints,
        minLength: 2,
      ),
      homeDrawerTints: pickColorList(
        const ['home_drawer_tints', 'homeDrawerTints'],
        base.homeDrawerTints,
        minLength: 2,
      ),
      homeStatsPillBg: pickColor(
        const ['home_stats_pill_bg', 'homeStatsPillBg'],
        base.homeStatsPillBg,
      ),
      ambientCheckedInGlow: pickColor(
        const ['ambient_checked_in_glow', 'ambientCheckedInGlow'],
        base.ambientCheckedInGlow,
      ),
      ambientDawnGlow: pickColor(
        const ['ambient_dawn_glow', 'ambientDawnGlow'],
        base.ambientDawnGlow,
      ),
      ambientNoonGlow: pickColor(
        const ['ambient_noon_glow', 'ambientNoonGlow'],
        base.ambientNoonGlow,
      ),
      ambientTwilightGlow: pickColor(
        const ['ambient_twilight_glow', 'ambientTwilightGlow'],
        base.ambientTwilightGlow,
      ),
      ambientMidnightGlow: pickColor(
        const ['ambient_midnight_glow', 'ambientMidnightGlow'],
        base.ambientMidnightGlow,
      ),
      ambientTwilightSecondaryGlow: pickColor(
        const [
          'ambient_twilight_secondary_glow',
          'ambientTwilightSecondaryGlow',
        ],
        base.ambientTwilightSecondaryGlow,
      ),
      starFieldColor: pickColor(
        const ['star_field_color', 'starFieldColor'],
        base.starFieldColor,
      ),
      starEmblemColors: pickColorList(
        const ['star_emblem_colors', 'starEmblemColors'],
        base.starEmblemColors,
        minLength: 2,
      ),
      starEmblemGlowColors: pickColorList(
        const ['star_emblem_glow_colors', 'starEmblemGlowColors'],
        base.starEmblemGlowColors,
        minLength: 2,
      ),
      waveCalmGlowColors: pickColorList(
        const ['wave_calm_glow_colors', 'waveCalmGlowColors'],
        base.waveCalmGlowColors,
        minLength: 2,
      ),
      waveActiveGlowColors: pickColorList(
        const ['wave_active_glow_colors', 'waveActiveGlowColors'],
        base.waveActiveGlowColors,
        minLength: 2,
      ),
      waveEnergeticGlowColors: pickColorList(
        const ['wave_energetic_glow_colors', 'waveEnergeticGlowColors'],
        base.waveEnergeticGlowColors,
        minLength: 2,
      ),
      waveCalmCoreColors: pickColorList(
        const ['wave_calm_core_colors', 'waveCalmCoreColors'],
        base.waveCalmCoreColors,
        minLength: 2,
      ),
      waveActiveCoreColors: pickColorList(
        const ['wave_active_core_colors', 'waveActiveCoreColors'],
        base.waveActiveCoreColors,
        minLength: 2,
      ),
      waveEnergeticCoreColors: pickColorList(
        const ['wave_energetic_core_colors', 'waveEnergeticCoreColors'],
        base.waveEnergeticCoreColors,
        minLength: 2,
      ),
      homeArtworkTint: pickNullableColor(
        const ['home_artwork_tint', 'homeArtworkTint'],
        base.homeArtworkTint,
      ),
      homeBgOpenPath: resolvedHomeBgOpen,
      homeBgBlinkPath: resolvedHomeBgBlink,
      mascotIdlePath: pickPath(
        const ['mascot_idle_path', 'mascotIdlePath', 'mascot_idle'],
        base.mascotIdlePath,
      ),
      mascotEdgePeekPath: pickPath(
        const [
          'mascot_edge_peek_path',
          'mascotEdgePeekPath',
          'mascot_edge_peek',
        ],
        base.mascotEdgePeekPath,
      ),
      mascotBoxPeekPath: pickPath(
        const ['mascot_box_peek_path', 'mascotBoxPeekPath', 'mascot_box_peek'],
        base.mascotBoxPeekPath,
      ),
      mascotBoxStarPath: pickPath(
        const ['mascot_box_star_path', 'mascotBoxStarPath', 'mascot_box_star'],
        base.mascotBoxStarPath,
      ),
      mascotBoxCheerPath: pickPath(
        const [
          'mascot_box_cheer_path',
          'mascotBoxCheerPath',
          'mascot_box_cheer',
        ],
        base.mascotBoxCheerPath,
      ),
      boxClosedPath: pickPath(
        const ['box_closed_path', 'boxClosedPath', 'box_closed'],
        base.boxClosedPath,
      ),
      sleepingCatPath: resolvedSleepingCat,
      hissingCatPath: resolvedHissingCat,
      hissAudioPath: pickPath(
        const ['hiss_audio_path', 'hissAudioPath', 'hiss_audio'],
        base.hissAudioPath,
      ),
      homeTapAudioPath: pickPath(
        const ['home_tap_audio_path', 'homeTapAudioPath', 'home_tap_audio'],
        base.homeTapAudioPath,
      ),
      companionName: pickCopyString(
            const ['companion_name', 'companionName'],
          ) ??
          modules.studyWidget.name ??
          base.companionName,
      homeTapQuotes: modules.homeTheme.tapQuotes ??
          pickCopyList(const ['home_tap_quotes', 'homeTapQuotes']) ??
          base.homeTapQuotes,
      catHissLines: modules.studyWidget.tapQuotes ??
          pickCopyList(const ['cat_hiss_lines', 'catHissLines']) ??
          base.catHissLines,
      planPraiseTemplates: pickCopyList(
            const ['plan_praise_templates', 'planPraiseTemplates'],
          ) ??
          base.planPraiseTemplates,
      learnSummaryHeadline: pickCopyString(
            const ['learn_summary_headline', 'learnSummaryHeadline'],
          ) ??
          base.learnSummaryHeadline,
      learnSummaryQuote: pickCopyString(
            const ['learn_summary_quote', 'learnSummaryQuote'],
          ) ??
          base.learnSummaryQuote,
      reviewSummaryHeadline: pickCopyString(
            const ['review_summary_headline', 'reviewSummaryHeadline'],
          ) ??
          base.reviewSummaryHeadline,
      reviewSummaryQuote: pickCopyString(
            const ['review_summary_quote', 'reviewSummaryQuote'],
          ) ??
          base.reviewSummaryQuote,
      spellingCompletedSubtitle: pickCopyString(
            const ['spelling_completed_subtitle', 'spellingCompletedSubtitle'],
          ) ??
          base.spellingCompletedSubtitle,
      series: ThemeJsonParser.parseString(json['series']) ?? base.series,
      packVersion: ThemeJsonParser.parseString(
            ThemeJsonParser.pick(json, const [
              'pack_version',
              'packVersion',
              'version',
            ]),
          ) ??
          base.packVersion,
      minAppVersion: ThemeJsonParser.parseString(
            ThemeJsonParser.pick(json, const [
              'min_app_version',
              'minAppVersion',
            ]),
          ) ??
          base.minAppVersion,
      description:
          ThemeJsonParser.parseString(json['description']) ?? base.description,
      isBuiltIn: false,
      coreElements: modules.coreElements,
      homeTheme: modules.homeTheme,
      studyWidget: modules.studyWidget,
      checkinAnimation: modules.checkinAnimation,
    );
  }
}

/// Built-in theme pack registry and lookup utilities.
abstract final class AppThemePacks {
  static const String geminiStarryId = 'gemini_starry';
  static const String obsidianAmberId = 'obsidian_amber';
  static const String defaultId = geminiStarryId;

  /// Default deep-space starry purple theme preserving 100% of the v0.4.x
  /// Gemini aesthetic and Hakimi assets.
  static const AppThemePack geminiStarry = AppThemePack(
    id: geminiStarryId,
    name: '星穹 Gemini',
    subtitle: '深空暗紫星空 · 默认极简星夜',
    previewColors: [
      Color(0xFF070912),
      Color(0xFF14132A),
      Color(0xFFA78BFA),
      Color(0xFF7DD3FC),
    ],
    bgVoid: Color(0xFF070912),
    bgDeep: Color(0xFF0C1020),
    bgIndigo: Color(0xFF14132A),
    homeBackdropBase: Color(0xFF0E0E11),
    surfaceCard: Color(0xFF13172B),
    surfaceElevated: Color(0xFF1A1F38),
    surfaceGlass: Color(0xCC13172B),
    accentPrimary: Color(0xFFA78BFA),
    accentDeep: Color(0xFF7C5CFF),
    accentSoft: Color(0xFFC4B5FD),
    accentSecondary: Color(0xFF7DD3FC),
    accentTertiary: Color(0xFFFDE68A),
    onAccentPrimary: Color(0xFF120C29),
    onAccentSecondary: Color(0xFF061A26),
    onAccentTertiary: Color(0xFF1A1405),
    textPrimary: Color(0xFFF3F4FA),
    textSecondary: Color(0xFF9AA3C2),
    textMuted: Color(0xFF636B8C),
    borderSubtle: Color(0x1EC4B5FD),
    borderHighlight: Color(0x40A78BFA),
    successColor: Color(0xFF6EE7B7),
    warningColor: Color(0xFFFBBF24),
    dangerColor: Color(0xFFF87171),
    homeLearnCardTints: [
      Color(0xAD271B47),
      Color(0x94141026),
    ],
    homeLearnCardBorder: Color(0x66C4B5FD),
    homeReviewCardTints: [
      Color(0xA81D1B3F),
      Color(0x90111124),
    ],
    homeReviewCardBorder: Color(0x557DD3FC),
    homeBubbleTints: [
      Color(0xFF221A3B),
      Color(0xFF141125),
    ],
    homeDrawerTints: [
      Color(0xFF191430),
      Color(0xFF0E0E15),
    ],
    homeStatsPillBg: Color(0xFF141222),
    ambientCheckedInGlow: Color(0xFF8B5CF6),
    ambientDawnGlow: Color(0xFF60A5FA),
    ambientNoonGlow: Color(0xFF818CF8),
    ambientTwilightGlow: Color(0xFFA855F7),
    ambientMidnightGlow: Color(0xFF6D28D9),
    ambientTwilightSecondaryGlow: Color(0xFFF472B6),
    starFieldColor: Color(0xFFC4B5FD),
    starEmblemColors: [
      Color(0xFF38BDF8),
      Color(0xFF8B5CF6),
      Color(0xFFF472B6),
      Color(0xFFFDE68A),
    ],
    starEmblemGlowColors: [
      Color(0xFF8B5CF6),
      Color(0xFF38BDF8),
      Color(0xFFF472B6),
    ],
    waveCalmGlowColors: [
      Color(0xFF5B4B9E),
      Color(0xFF7C5CFF),
      Color(0xFF4F46A5),
    ],
    waveActiveGlowColors: [
      Color(0xFF7C5CFF),
      Color(0xFF818CF8),
      Color(0xFF60A5FA),
    ],
    waveEnergeticGlowColors: [
      Color(0xFF8B5CF6),
      Color(0xFF38BDF8),
      Color(0xFFC4B5FD),
    ],
    waveCalmCoreColors: [
      Color(0xFF9F8FE8),
      Color(0xFFD8CCFF),
      Color(0xFF93C5FD),
    ],
    waveActiveCoreColors: [
      Color(0xFFC4B5FD),
      Color(0xFFF5F3FF),
      Color(0xFFBAE6FD),
    ],
    waveEnergeticCoreColors: [
      Color(0xFFE0F2FE),
      Color(0xFFFFFFFF),
      Color(0xFF7DD3FC),
    ],
    homeArtworkTint: null,
    homeBgOpenPath: 'assets/images/home_bg_open.webp',
    homeBgBlinkPath: 'assets/images/home_bg_blink.webp',
    mascotIdlePath: 'assets/images/hakimi_idle.png',
    mascotEdgePeekPath: 'assets/images/hakimi_edge_peek.png',
    mascotBoxPeekPath: 'assets/images/hakimi_box_peek.png',
    mascotBoxStarPath: 'assets/images/hakimi_box_star.png',
    mascotBoxCheerPath: 'assets/images/hakimi_box_cheer.png',
    boxClosedPath: 'assets/images/box_closed.png',
    sleepingCatPath: 'assets/images/cat_tree_sleep.png',
    hissingCatPath: 'assets/images/cat_tree_hiss.png',
    hissAudioPath: 'assets/audio/hiss.mp3',
    homeTapAudioPath: 'assets/audio/meow.mp3',
    companionName: '哈基米',
    homeTapQuotes: AppThemePack.defaultHomeTapQuotes,
    catHissLines: AppThemePack.defaultCatHissLines,
    planPraiseTemplates: [
      '哟，这么快就把「{plan}」搞定啦？星光帮你记在小本本里了，下一个目标别偷懒！',
      '哼，还算有点本事嘛，「{plan}」这就拿下了！勉为其难夸你一句很厉害。',
      '「{plan}」封存成功！才、才不是特意替你开心呢，继续保持这股干劲！',
      '盯——居然真的把「{plan}」完成了？星芒都为你亮了一瞬哦，下个目标也别掉链子！',
      '不错嘛，「{plan}」已经收入星光足迹啦！歇一口气就准备迎接新挑战吧！',
    ],
    learnSummaryHeadline: '本轮新词已点亮',
    learnSummaryQuote: AppThemePack.defaultLearnSummaryQuote,
    reviewSummaryHeadline: '本轮复习已巩固',
    reviewSummaryQuote: AppThemePack.defaultReviewSummaryQuote,
    spellingCompletedSubtitle: '每一个字母都稳稳敲进星轨里啦！',
    series: '哈基米',
    checkinAnimation: CheckinAnimationConfig(
      preset: CheckinAnimationPreset.starlightBurst,
    ),
  );

  /// Warm charcoal-brown & amber-gold night-reading theme.
  static const AppThemePack obsidianAmber = AppThemePack(
    id: obsidianAmberId,
    name: '暖夜琥珀',
    subtitle: '深炭黑暖棕渐变 · 琥珀金夜读光晕',
    previewColors: [
      Color(0xFF0D0906),
      Color(0xFF26180E),
      Color(0xFFF59E0B),
      Color(0xFFFDBA74),
    ],
    bgVoid: Color(0xFF0D0906),
    bgDeep: Color(0xFF16100B),
    bgIndigo: Color(0xFF26180E),
    homeBackdropBase: Color(0xFF120D09),
    surfaceCard: Color(0xFF1D1510),
    surfaceElevated: Color(0xFF281D15),
    surfaceGlass: Color(0xCC1D1510),
    accentPrimary: Color(0xFFF59E0B),
    accentDeep: Color(0xFFD97706),
    accentSoft: Color(0xFFFCD34D),
    accentSecondary: Color(0xFFFDBA74),
    accentTertiary: Color(0xFFFEF08A),
    onAccentPrimary: Color(0xFF1F1304),
    onAccentSecondary: Color(0xFF231305),
    onAccentTertiary: Color(0xFF1E1504),
    textPrimary: Color(0xFFFAF3E8),
    textSecondary: Color(0xFFC2AE98),
    textMuted: Color(0xFF86725E),
    borderSubtle: Color(0x24FCD34D),
    borderHighlight: Color(0x4DF59E0B),
    successColor: Color(0xFF6EE7B7),
    warningColor: Color(0xFFFBBF24),
    dangerColor: Color(0xFFF87171),
    homeLearnCardTints: [
      Color(0xB33D2612),
      Color(0x961D130B),
    ],
    homeLearnCardBorder: Color(0x66FCD34D),
    homeReviewCardTints: [
      Color(0xAD312013),
      Color(0x9218100A),
    ],
    homeReviewCardBorder: Color(0x5CFDBA74),
    homeBubbleTints: [
      Color(0xFF342314),
      Color(0xFF1D140C),
    ],
    homeDrawerTints: [
      Color(0xFF2B1C11),
      Color(0xFF150E09),
    ],
    homeStatsPillBg: Color(0xFF1F160F),
    ambientCheckedInGlow: Color(0xFFD97706),
    ambientDawnGlow: Color(0xFFF59E0B),
    ambientNoonGlow: Color(0xFFEA580C),
    ambientTwilightGlow: Color(0xFFD97706),
    ambientMidnightGlow: Color(0xFFB45309),
    ambientTwilightSecondaryGlow: Color(0xFFFB923C),
    starFieldColor: Color(0xFFFDE68A),
    starEmblemColors: [
      Color(0xFFFEF08A),
      Color(0xFFF59E0B),
      Color(0xFFFB923C),
      Color(0xFFFDE68A),
    ],
    starEmblemGlowColors: [
      Color(0xFFF59E0B),
      Color(0xFFFDBA74),
      Color(0xFFEA580C),
    ],
    waveCalmGlowColors: [
      Color(0xFF92400E),
      Color(0xFFD97706),
      Color(0xFF78350F),
    ],
    waveActiveGlowColors: [
      Color(0xFFD97706),
      Color(0xFFF59E0B),
      Color(0xFFFB923C),
    ],
    waveEnergeticGlowColors: [
      Color(0xFFF59E0B),
      Color(0xFFFDBA74),
      Color(0xFFFEF08A),
    ],
    waveCalmCoreColors: [
      Color(0xFFD97706),
      Color(0xFFFDE68A),
      Color(0xFFFDBA74),
    ],
    waveActiveCoreColors: [
      Color(0xFFFCD34D),
      Color(0xFFFFFBEB),
      Color(0xFFFED7AA),
    ],
    waveEnergeticCoreColors: [
      Color(0xFFFEF3C7),
      Color(0xFFFFFFFF),
      Color(0xFFFDBA74),
    ],
    homeArtworkTint: Color(0x16D97706),
    homeBgOpenPath: 'assets/images/home_bg_open.webp',
    homeBgBlinkPath: 'assets/images/home_bg_blink.webp',
    mascotIdlePath: 'assets/images/hakimi_idle.png',
    mascotEdgePeekPath: 'assets/images/hakimi_edge_peek.png',
    mascotBoxPeekPath: 'assets/images/hakimi_box_peek.png',
    mascotBoxStarPath: 'assets/images/hakimi_box_star.png',
    mascotBoxCheerPath: 'assets/images/hakimi_box_cheer.png',
    boxClosedPath: 'assets/images/box_closed.png',
    sleepingCatPath: 'assets/images/cat_tree_sleep.png',
    hissingCatPath: 'assets/images/cat_tree_hiss.png',
    hissAudioPath: 'assets/audio/hiss.mp3',
    homeTapAudioPath: 'assets/audio/meow.mp3',
    companionName: '哈基米',
    homeTapQuotes: AppThemePack.defaultHomeTapQuotes,
    catHissLines: AppThemePack.defaultCatHissLines,
    planPraiseTemplates: [
      '哟，这么快就把「{plan}」搞定啦？暖灯帮你记在小本本里了，下一个目标别偷懒！',
      '哼，还算有点本事嘛，「{plan}」这就拿下了！勉为其难夸你一句很厉害。',
      '「{plan}」封存成功！才、才不是特意替你开心呢，继续保持这股干劲！',
      '盯——居然真的把「{plan}」完成了？琥珀星光都为你亮了一瞬哦，下个目标也别掉链子！',
      '不错嘛，「{plan}」已经收入足迹啦！歇一口气就准备迎接新挑战吧！',
    ],
    learnSummaryHeadline: '本轮新词已点亮',
    learnSummaryQuote: AppThemePack.defaultLearnSummaryQuote,
    reviewSummaryHeadline: '本轮复习已巩固',
    reviewSummaryQuote: AppThemePack.defaultReviewSummaryQuote,
    spellingCompletedSubtitle: '每一个字母都稳稳落在暖夜星轨里啦！',
    series: '哈基米',
    checkinAnimation: CheckinAnimationConfig(
      preset: CheckinAnimationPreset.warmGlow,
    ),
  );

  /// All built-in theme packs in display order.
  static const List<AppThemePack> builtIn = [
    geminiStarry,
    obsidianAmber,
  ];

  static List<AppThemePack> _extensionPacks = const <AppThemePack>[];

  /// Locally installed extension theme packs registered by [ThemePackManager].
  static List<AppThemePack> get extensionPacks => _extensionPacks;

  /// Combined list of built-in and scanned extension theme packs.
  static List<AppThemePack> get all => List<AppThemePack>.unmodifiable([
        ...builtIn,
        ..._extensionPacks,
      ]);

  /// Synchronizes the in-memory extension theme pack registry after scanning.
  static void setExtensionPacks(Iterable<AppThemePack> packs) {
    final builtInIds = <String>{for (final pack in builtIn) pack.id};
    final seenIds = <String>{};
    final next = <AppThemePack>[];
    for (final pack in packs) {
      final normalized = pack.id.trim().toLowerCase();
      if (normalized.isEmpty ||
          builtInIds.contains(normalized) ||
          !seenIds.add(normalized)) {
        continue;
      }
      next.add(pack);
    }
    _extensionPacks = List<AppThemePack>.unmodifiable(next);
  }

  /// Resolves a theme pack by [id] across built-in and scanned extension packs,
  /// falling back safely to [geminiStarry].
  static AppThemePack byId(String? id) {
    final normalized = id?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) {
      return geminiStarry;
    }
    for (final pack in builtIn) {
      if (pack.id == normalized) {
        return pack;
      }
    }
    for (final pack in _extensionPacks) {
      if (pack.id == normalized) {
        return pack;
      }
    }
    return geminiStarry;
  }

  /// Normalizes any raw theme pack ID against available built-in + scanned
  /// extension packs, falling back to [defaultId] when absent.
  static String normalizeId(String? id) => byId(id).id;
}

/// Reactive controller holding the active [AppThemePack].
class AppThemeController extends ValueNotifier<AppThemePack> {
  AppThemeController([super.initial = AppThemePacks.geminiStarry]);

  /// Fallback shared instance when widgets are mounted outside [AppThemeScope].
  static final AppThemeController fallbackInstance = AppThemeController();

  String get currentId => value.id;

  void selectPack(AppThemePack pack) {
    if (identical(value, pack)) return;
    value = pack;
  }

  void selectById(String? id) {
    selectPack(AppThemePacks.byId(id));
  }

  void resetToDefault() {
    selectPack(AppThemePacks.geminiStarry);
  }
}

/// InheritedNotifier propagating [AppThemeController] across the entire widget
/// tree, including MaterialApp routes, dialogs, and bottom sheets.
class AppThemeScope extends InheritedNotifier<AppThemeController> {
  const AppThemeScope({
    super.key,
    required AppThemeController controller,
    required super.child,
  }) : super(notifier: controller);

  /// Returns the active [AppThemePack] and registers the calling [BuildContext]
  /// for instant reactive rebuilds whenever the theme changes.
  static AppThemePack of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppThemeScope>();
    return scope?.notifier?.value ?? AppThemeController.fallbackInstance.value;
  }

  /// Returns the active [AppThemeController] for updating the current theme.
  static AppThemeController controllerOf(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppThemeScope>();
    return scope?.notifier ?? AppThemeController.fallbackInstance;
  }
}
