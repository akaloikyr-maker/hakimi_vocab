import 'package:material_ui/material_ui.dart';

import 'voice_pack.dart';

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

  static const List<String> defaultCatHissLines = [
    '别吵本喵睡觉！',
    '哈——快去背词！',
    '手拿开，在补觉！',
    '戳啥呢，词记住了？',
    '再戳就扣你连签！',
  ];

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
    homeTapQuotes: [
      '哼，才不是特意在等你呢，今天的词量可别想偷懒！',
      '盯——昨天背过的词还记得几个？快点 Review 吧！',
      '只是路过顺便提醒你，连签断掉我可不会安慰你哦。',
      '把今天的新词消灭掉，我就勉为其难夸你一句很厉害。',
      '别一直戳我啦！有这手速，早多记住五个核心词了！',
      '星光都亮起来了，不完成 Learn 目标可不许偷偷溜走。',
      '哼，既然都点亮星芒了，今天也乖乖把词背完吧！',
    ],
    catHissLines: AppThemePack.defaultCatHissLines,
    planPraiseTemplates: [
      '哟，这么快就把「{plan}」搞定啦？星光帮你记在小本本里了，下一个目标别偷懒！',
      '哼，还算有点本事嘛，「{plan}」这就拿下了！勉为其难夸你一句很厉害。',
      '「{plan}」封存成功！才、才不是特意替你开心呢，继续保持这股干劲！',
      '盯——居然真的把「{plan}」完成了？星芒都为你亮了一瞬哦，下个目标也别掉链子！',
      '不错嘛，「{plan}」已经收入星光足迹啦！歇一口气就准备迎接新挑战吧！',
    ],
    learnSummaryHeadline: '本轮新词已点亮',
    learnSummaryQuote: '星光已为你记下今天的努力，明天记得来复查巩固哦！',
    reviewSummaryHeadline: '本轮复习已巩固',
    reviewSummaryQuote: '记忆星轨又稳固了一圈，哈基米为你点亮星芒！',
    spellingCompletedSubtitle: '每一个字母都稳稳敲进星轨里啦！',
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
    homeTapQuotes: [
      '暖灯都替你点好了，还不快把今天的新词拿下！',
      '盯——趁着夜色刚好，把昨天学过的词再 Review 一遍吧！',
      '琥珀夜灯下背词最专心了，连签断掉我可不会哄你哦。',
      '把今天的新词稳稳收进心里，我就勉为其难夸你一句厉害。',
      '别光顾着戳我啦！有这手速，早多记住五个核心词了！',
      '暖夜微光都亮着呢，没完成 Learn 目标可不许偷偷开溜。',
      '哼，既然都坐下来夜读了，今天也乖乖把词背完吧！',
    ],
    catHissLines: [
      '暖灯下别吵我打盹！',
      '哈——专心背词啦！',
      '手拿开，本喵要睡了！',
      '再戳我，这词算你忘！',
      '哼，夜读不许摸鱼！',
    ],
    planPraiseTemplates: [
      '哟，这么快就把「{plan}」搞定啦？暖灯帮你记在小本本里了，下一个目标别偷懒！',
      '哼，还算有点本事嘛，「{plan}」这就拿下了！勉为其难夸你一句很厉害。',
      '「{plan}」封存成功！才、才不是特意替你开心呢，继续保持这股干劲！',
      '盯——居然真的把「{plan}」完成了？琥珀星光都为你亮了一瞬哦，下个目标也别掉链子！',
      '不错嘛，「{plan}」已经收入足迹啦！歇一口气就准备迎接新挑战吧！',
    ],
    learnSummaryHeadline: '本轮新词已点亮',
    learnSummaryQuote: '暖夜微光已记下今天的专注，明天记得回来复查巩固哦！',
    reviewSummaryHeadline: '本轮复习已巩固',
    reviewSummaryQuote: '记忆轮廓又清晰了一圈，哈基米为你点亮琥珀星芒！',
    spellingCompletedSubtitle: '每一个字母都稳稳落在暖夜星轨里啦！',
  );

  /// All built-in theme packs in display order.
  static const List<AppThemePack> builtIn = [
    geminiStarry,
    obsidianAmber,
  ];

  /// Resolves a theme pack by [id], falling back safely to [geminiStarry].
  static AppThemePack byId(String? id) {
    final normalized = id?.trim().toLowerCase();
    for (final pack in builtIn) {
      if (pack.id == normalized) {
        return pack;
      }
    }
    return geminiStarry;
  }

  /// Normalizes any raw theme pack ID to a guaranteed valid built-in ID.
  static String normalizeId(String? id) => byId(id).id;
}

/// Reactive controller holding the active [AppThemePack].
class AppThemeController extends ValueNotifier<AppThemePack> {
  AppThemeController([super.initial = AppThemePacks.geminiStarry]);

  /// Fallback shared instance when widgets are mounted outside [AppThemeScope].
  static final AppThemeController fallbackInstance = AppThemeController();

  String get currentId => value.id;

  void selectPack(AppThemePack pack) {
    if (value.id == pack.id) return;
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
