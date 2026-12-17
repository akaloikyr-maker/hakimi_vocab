import 'package:material_ui/material_ui.dart';

import '../models/user_data_models.dart';
import '../models/vocab_models.dart';
import '../theme/app_theme.dart';

/// Callback for invoking offline TTS playback on a word, phrase, or sentence.
typedef WordSpeakCallback = Future<void> Function(
  String text, {
  String language,
});

/// Selects and ranks example sentences for [entry], prioritizing complete,
/// moderate-length bilingual sentences that visibly contain the target word
/// and are free of leading truncation markers.
List<WordSentence> selectOrderedSentences(WordEntry entry) {
  final valid = <WordSentence>[];
  final seenEn = <String>{};

  for (final sentence in entry.sentences) {
    final en = sentence.en.trim();
    if (en.isEmpty) continue;
    final normalizedKey = en.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    if (seenEn.add(normalizedKey)) {
      valid.add(
        WordSentence(
          en: en,
          cn: sentence.cn.trim(),
          source: sentence.source.trim(),
        ),
      );
    }
  }

  if (valid.length <= 1) return List<WordSentence>.unmodifiable(valid);

  final highlightRegex = buildWordHighlightRegExp(
    entry.word,
    exchangeItems: entry.exchangeItems,
  );
  final cjkRegex = RegExp(r'[\u4e00-\u9fff]');

  int scoreSentence(WordSentence s) {
    var score = 0;
    final en = s.en;
    final cn = s.cn;

    // 1. Bilingual completeness is the top priority.
    if (cn.isNotEmpty && cjkRegex.hasMatch(cn)) {
      score += 1000;
    } else if (cn.isNotEmpty) {
      score += 300;
    }

    // 2. Reject/penalize truncated fragments or ellipsis-prefixed snippets.
    final startsTruncated = en.startsWith('...') ||
        en.startsWith('…') ||
        en.startsWith(',') ||
        en.startsWith(';') ||
        en.startsWith('-') ||
        en.startsWith('—');
    if (startsTruncated) {
      score -= 450;
    }
    if (en.isNotEmpty && RegExp(r'^[a-z]').hasMatch(en)) {
      score -= 220;
    }
    final endsCleanly = RegExp(r'[.!?]["”’\x27]?$').hasMatch(en);
    if (endsCleanly) {
      score += 60;
    } else {
      score -= 90;
    }

    // 3. Moderate, readable sentence length.
    final len = en.length;
    if (len >= 32 && len <= 125) {
      score += 140;
    } else if (len >= 20 && len <= 165) {
      score += 70;
    } else if (len < 16) {
      score -= 120;
    } else if (len > 210) {
      score -= 140;
    }

    // 4. Target headword (or inflection) appears in the sentence.
    if (highlightRegex != null && highlightRegex.hasMatch(en)) {
      score += 90;
    }

    // 5. Penalize messy bracketed or noisy markup.
    if (en.contains('[') || en.contains(']') || en.contains('<')) {
      score -= 80;
    }

    return score;
  }

  final indexed = [
    for (var i = 0; i < valid.length; i++) (index: i, sentence: valid[i]),
  ];
  indexed.sort((a, b) {
    final scoreCmp = scoreSentence(b.sentence).compareTo(
      scoreSentence(a.sentence),
    );
    if (scoreCmp != 0) return scoreCmp;
    return a.index.compareTo(b.index);
  });

  return List<WordSentence>.unmodifiable(
    indexed.map((e) => e.sentence),
  );
}

/// Curates, filters, and ranks collocations/phrases for [headword]:
/// - Prioritizes verb collocations, prepositional fixed phrases, and high-value
///   academic/idiomatic expressions.
/// - Filters/demotes generic transparent modifier combinations such as
///   `working/living/social/external/internal/network/good/bad/new/old/big/small + word`.
/// - Filters malformed text, obvious typos, and overly verbose redundant glosses.
List<WordPhrase> curateWordPhrases(
  List<WordPhrase> phrases,
  String headword,
) {
  if (phrases.isEmpty) return const [];

  final targetLower = headword.trim().toLowerCase();
  final seenEn = <String>{};
  final highValue = <({WordPhrase phrase, int score, int index})>[];
  final genericFallback = <({WordPhrase phrase, int score, int index})>[];

  for (var i = 0; i < phrases.length; i++) {
    final rawEn = phrases[i].en.trim().replaceAll(RegExp(r'\s+'), ' ');
    final rawCn = phrases[i].cn.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (rawEn.isEmpty || rawCn.isEmpty) continue;

    final enLower = rawEn.toLowerCase();
    if (enLower == targetLower) continue;
    if (!seenEn.add(enLower)) continue;

    // Filter malformed English, typos, or noisy bracket/HTML artifacts.
    if (_isMalformedPhraseEn(rawEn)) continue;

    // Filter noisy/redundant overly long Chinese glosses.
    if (_isRedundantOrNoisyCn(rawCn)) continue;

    final tokens = _extractWordTokens(enLower);
    if (tokens.length < 2 || tokens.length > 7) continue;

    final isGenericCombo = _isGenericTransparentCombination(tokens, targetLower);
    final score = _scorePhrase(
      tokens: tokens,
      enLower: enLower,
      cn: rawCn,
      targetLower: targetLower,
      isGenericCombo: isGenericCombo,
    );

    final cleaned = WordPhrase(
      en: rawEn,
      cn: _formatConciseCn(rawCn),
    );

    if (isGenericCombo) {
      genericFallback.add((phrase: cleaned, score: score, index: i));
    } else {
      highValue.add((phrase: cleaned, score: score, index: i));
    }
  }

  int comparator(
    ({WordPhrase phrase, int score, int index}) a,
    ({WordPhrase phrase, int score, int index}) b,
  ) {
    final scoreCmp = b.score.compareTo(a.score);
    if (scoreCmp != 0) return scoreCmp;
    return a.index.compareTo(b.index);
  }

  if (highValue.isNotEmpty) {
    highValue.sort(comparator);
    return List<WordPhrase>.unmodifiable(highValue.map((e) => e.phrase));
  }

  // Fallback gracefully only when every phrase is generic so data isn't lost.
  genericFallback.sort(comparator);
  return List<WordPhrase>.unmodifiable(
    genericFallback.take(3).map((e) => e.phrase),
  );
}

const Set<String> _phrasePrepositions = {
  'to',
  'of',
  'in',
  'on',
  'with',
  'for',
  'at',
  'from',
  'by',
  'up',
  'out',
  'off',
  'into',
  'over',
  'under',
  'through',
  'against',
  'about',
  'around',
  'down',
  'away',
  'back',
  'upon',
  'as',
  'within',
  'without',
  'between',
  'beyond',
};

const Set<String> _phraseArticles = {'a', 'an', 'the', 'this', 'that', 'our', 'your', 'their'};

const Set<String> _genericModifiers = {
  'working',
  'living',
  'social',
  'external',
  'internal',
  'network',
  'good',
  'bad',
  'new',
  'old',
  'big',
  'small',
  'large',
  'little',
  'great',
  'high',
  'low',
  'local',
  'global',
  'national',
  'international',
  'modern',
  'traditional',
  'general',
  'special',
  'different',
  'various',
  'certain',
  'specific',
  'main',
  'major',
  'basic',
  'simple',
  'common',
  'normal',
  'real',
  'true',
  'human',
  'public',
  'private',
  'personal',
  'physical',
  'mental',
  'economic',
  'political',
  'cultural',
  'natural',
  'business',
  'office',
  'home',
  'school',
  'family',
  'work',
  'life',
  'system',
  'computer',
  'software',
  'hardware',
  'online',
  'digital',
  'current',
  'present',
  'future',
  'past',
  'whole',
  'entire',
  'full',
  'better',
  'best',
  'worse',
  'worst',
  'safe',
  'clean',
  'healthy',
  'daily',
  'everyday',
};

const Set<String> _highValueVerbs = {
  'adapt',
  'adopt',
  'affect',
  'alleviate',
  'apply',
  'assess',
  'avoid',
  'bear',
  'boost',
  'break',
  'bridge',
  'bring',
  'build',
  'carry',
  'cast',
  'catch',
  'cause',
  'change',
  'combat',
  'come',
  'compromise',
  'conduct',
  'consider',
  'contribute',
  'cope',
  'create',
  'curb',
  'cut',
  'damage',
  'deal',
  'deliver',
  'demonstrate',
  'depend',
  'derive',
  'destroy',
  'develop',
  'devote',
  'display',
  'draw',
  'eliminate',
  'embrace',
  'emphasize',
  'enable',
  'encounter',
  'encourage',
  'enhance',
  'ensure',
  'establish',
  'evaluate',
  'exacerbate',
  'exert',
  'expand',
  'experience',
  'explore',
  'express',
  'face',
  'facilitate',
  'fall',
  'foster',
  'fuel',
  'fulfill',
  'gain',
  'generate',
  'get',
  'give',
  'go',
  'handle',
  'have',
  'highlight',
  'hold',
  'identify',
  'implement',
  'impose',
  'improve',
  'incorporate',
  'increase',
  'indicate',
  'influence',
  'initiate',
  'integrate',
  'interact',
  'introduce',
  'involve',
  'jeopardize',
  'keep',
  'launch',
  'lay',
  'lead',
  'leave',
  'limit',
  'live',
  'lose',
  'maintain',
  'make',
  'manage',
  'measure',
  'meet',
  'minimize',
  'mitigate',
  'monitor',
  'obtain',
  'occupy',
  'offer',
  'overcome',
  'pass',
  'pay',
  'perform',
  'play',
  'pose',
  'preserve',
  'protect',
  'provide',
  'pursue',
  'put',
  'raise',
  'reach',
  'reduce',
  'reflect',
  'regulate',
  'rely',
  'remain',
  'remove',
  'replace',
  'require',
  'resolve',
  'respond',
  'restore',
  'restrict',
  'retain',
  'reveal',
  'run',
  'seek',
  'serve',
  'set',
  'shape',
  'shed',
  'shift',
  'solve',
  'spark',
  'stand',
  'stimulate',
  'strengthen',
  'strike',
  'suffer',
  'support',
  'survive',
  'sustain',
  'tackle',
  'take',
  'threaten',
  'transform',
  'trigger',
  'turn',
  'undergo',
  'undermine',
  'undertake',
  'utilize',
  'violate',
  'yield',
};

const Set<String> _idiomaticMarkers = {
  'oneself',
  "one's",
  'sb',
  'sth',
  'somebody',
  'something',
  'each',
  'other',
};

bool _isMalformedPhraseEn(String en) {
  if (en.length < 4 || en.length > 56) return true;
  // Reject non-ASCII (e.g. stray Chinese characters or garbled bytes) inside EN.
  if (!RegExp(r"^[a-zA-Z0-9\s\-'’.,/]+$").hasMatch(en)) return true;
  // Reject obvious typo patterns like 3+ repeated letters (e.g. "enviiironment").
  if (RegExp(r'([a-zA-Z])\1\1').hasMatch(en)) return true;
  // Reject digits-only or excessive punctuation.
  if (!RegExp(r'[a-zA-Z]{2,}').hasMatch(en)) return true;
  return false;
}

bool _isRedundantOrNoisyCn(String cn) {
  // Must contain Chinese characters to be a valid gloss.
  if (!RegExp(r'[\u4e00-\u9fff]').hasMatch(cn)) return true;
  // Reject bracketed dictionary tags or HTML-like noise.
  if (cn.contains('[') || cn.contains(']') || cn.contains('<') || cn.contains('>')) {
    return true;
  }
  // Reject overly verbose sentence-like redundant explanations.
  if (cn.length > 34) return true;
  return false;
}

String _formatConciseCn(String cn) {
  // Keep concise glosses clean without excessive trailing synonym chains.
  final parts = cn
      .split(RegExp(r'[;；]'))
      .map((p) => p.trim())
      .where((p) => p.isNotEmpty)
      .toList(growable: false);
  if (parts.length <= 2) return cn;
  final concise = '${parts[0]}；${parts[1]}';
  return concise.length <= 20 ? concise : parts[0];
}

List<String> _extractWordTokens(String lowerEn) {
  return RegExp(r"[a-z]+(?:'[a-z]+)?")
      .allMatches(lowerEn)
      .map((m) => m.group(0)!)
      .toList(growable: false);
}

bool _matchesHeadwordToken(String token, String targetLower) {
  if (targetLower.isEmpty) return false;
  if (token == targetLower) return true;
  if (token == '${targetLower}s' || token == '${targetLower}es') return true;
  if (token == '${targetLower}ed' || token == '${targetLower}d') return true;
  if (token == '${targetLower}ing') return true;
  if (targetLower.endsWith('y') &&
      targetLower.length > 3 &&
      token == '${targetLower.substring(0, targetLower.length - 1)}ies') {
    return true;
  }
  return false;
}

bool _isGenericTransparentCombination(
  List<String> tokens,
  String targetLower,
) {
  final contentTokens = tokens
      .where((t) => !_phraseArticles.contains(t))
      .toList(growable: false);
  if (contentTokens.length != 2) return false;

  // Never mark phrases containing a preposition or high-value verb as generic.
  if (tokens.any(_phrasePrepositions.contains)) return false;

  final first = contentTokens[0];
  final second = contentTokens[1];

  if (_genericModifiers.contains(first) &&
      _matchesHeadwordToken(second, targetLower)) {
    return true;
  }
  if (_matchesHeadwordToken(first, targetLower) &&
      _genericModifiers.contains(second)) {
    return true;
  }
  return false;
}

int _scorePhrase({
  required List<String> tokens,
  required String enLower,
  required String cn,
  required String targetLower,
  required bool isGenericCombo,
}) {
  if (isGenericCombo) return -100;

  var score = 0;

  final hasPrep = tokens.any(_phrasePrepositions.contains);
  if (hasPrep) {
    score += 45;
    // Extra boost for leading prepositional phrases (e.g. "with abandon", "in a hostile environment")
    // or headword followed by preposition (e.g. "abandon oneself to", "impact on").
    if (_phrasePrepositions.contains(tokens.first) ||
        _phrasePrepositions.contains(tokens.last)) {
      score += 18;
    }
  }

  final hasHighVerb = tokens.any(
    (t) => !_matchesHeadwordToken(t, targetLower) && _highValueVerbs.contains(t),
  );
  if (hasHighVerb) {
    score += 40;
  }

  if (tokens.any(_idiomaticMarkers.contains)) {
    score += 38;
  }

  // Boost specific non-generic academic modifiers paired with the target word.
  final hasSpecificModifier = tokens.any(
    (t) =>
        !_matchesHeadwordToken(t, targetLower) &&
        !_phrasePrepositions.contains(t) &&
        !_phraseArticles.contains(t) &&
        !_genericModifiers.contains(t) &&
        t.length >= 6,
  );
  if (hasSpecificModifier) {
    score += 20;
  }

  // Reward crisp, memorable length.
  if (tokens.length >= 2 && tokens.length <= 4 && enLower.length <= 32) {
    score += 15;
  }
  if (cn.length <= 14) {
    score += 10;
  }

  return score;
}

/// Builds a case-insensitive word-boundary regex matching [headword] and its
/// common English morphological inflections (plus explicit [exchangeItems]).
RegExp? buildWordHighlightRegExp(
  String headword, {
  List<WordExchangeItem> exchangeItems = const [],
}) {
  final base = headword.trim().toLowerCase();
  if (base.isEmpty) return null;

  final variants = <String>{base};
  for (final item in exchangeItems) {
    final w = item.word.trim().toLowerCase();
    if (w.isNotEmpty) variants.add(w);
  }

  // Regular inflections for single-word headwords.
  if (!base.contains(' ') && base.length >= 2) {
    variants.addAll([
      '${base}s',
      '${base}es',
      '${base}ed',
      '${base}d',
      '${base}ing',
      '${base}er',
      '${base}est',
      '${base}ly',
      '${base}al',
    ]);
    if (base.endsWith('e') && base.length > 3) {
      final stem = base.substring(0, base.length - 1);
      variants.addAll([
        '${stem}ed',
        '${stem}ing',
        '${stem}er',
        '${stem}est',
        '${stem}ion',
        '${stem}ation',
      ]);
    }
    if (base.endsWith('y') && base.length > 3) {
      final stem = base.substring(0, base.length - 1);
      variants.addAll([
        '${stem}ies',
        '${stem}ied',
        '${stem}ier',
        '${stem}iest',
        '${stem}ily',
      ]);
    }
    final last = base[base.length - 1];
    if (RegExp(r'[bcdfghjklmnpqrstvwxz]').hasMatch(last) && base.length >= 3) {
      variants.addAll([
        '$base${last}ed',
        '$base${last}ing',
        '$base${last}er',
        '$base${last}est',
      ]);
    }
  }

  final sorted = variants.toList(growable: false)
    ..sort((a, b) => b.length.compareTo(a.length));
  final escaped = sorted.map(RegExp.escape).join('|');
  return RegExp('\\b($escaped)\\b', caseSensitive: false);
}

enum _KnowledgeTab {
  phrases('词组搭配'),
  derived('派生'),
  root('词根'),
  synonyms('近义');

  const _KnowledgeTab(this.label);

  final String label;
}

/// Reusable, Scaffold-independent minimalist vocabulary card designed for both
/// [WordDetailScreen] and upcoming v0.4.0 learn/review sessions.
///
/// Visual architecture (zero box-in-box nesting):
/// 1. Flat headword area directly on the starry backdrop (headword, single
///    switchable phonetic line, clickable core Chinese meanings with dashed
///    underline).
/// 2. Card 1 — Featured bilingual sentence card (hidden when empty) with
///    headword highlighting, offline TTS speaker, and expand trigger.
/// 3. Card 2 — Bottom-tabbed knowledge card (`词组搭配`, `派生`, `词根`, `近义`)
///    dynamically omitting empty tabs.
/// 4. Optional [bottomActionBar] slot reserved for v0.4.0 study controls.
class WordDetailContent extends StatefulWidget {
  const WordDetailContent({
    super.key,
    required this.entry,
    this.accent = PronunciationAccent.us,
    this.onAccentChanged,
    this.onSpeak,
    this.onWordTap,
    this.bottomActionBar,
  });

  final WordEntry entry;
  final PronunciationAccent accent;
  final ValueChanged<PronunciationAccent>? onAccentChanged;
  final WordSpeakCallback? onSpeak;
  final ValueChanged<String>? onWordTap;

  /// Optional bottom action area (e.g. v0.4.0 "下一词" / rating controls).
  final Widget? bottomActionBar;

  @override
  State<WordDetailContent> createState() => _WordDetailContentState();
}

class _WordDetailContentState extends State<WordDetailContent> {
  _KnowledgeTab? _selectedTab;
  bool _phrasesExpanded = false;

  late List<WordSentence> _orderedSentences;
  late List<WordPhrase> _curatedPhrases;
  late List<WordRelGroup> _validRelWords;
  late List<WordSynonymGroup> _validSynonyms;
  late List<WordExchangeItem> _exchangeItems;
  late String _remMethod;
  late List<_KnowledgeTab> _availableTabs;
  RegExp? _highlightRegex;

  @override
  void initState() {
    super.initState();
    _recomputeWordData(resetState: true);
  }

  @override
  void didUpdateWidget(covariant WordDetailContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entry.id != widget.entry.id ||
        oldWidget.entry.word != widget.entry.word) {
      _recomputeWordData(resetState: true);
    }
  }

  void _recomputeWordData({required bool resetState}) {
    final entry = widget.entry;
    _orderedSentences = selectOrderedSentences(entry);
    _curatedPhrases = curateWordPhrases(entry.phrases, entry.word);
    _exchangeItems = entry.exchangeItems;
    _remMethod = entry.remMethod.trim();
    _highlightRegex = buildWordHighlightRegExp(
      entry.word,
      exchangeItems: _exchangeItems,
    );

    _validRelWords = entry.relWords
        .map(
          (g) => WordRelGroup(
            pos: g.pos.trim(),
            words: g.words
                .where((item) => item.word.trim().isNotEmpty)
                .toList(growable: false),
          ),
        )
        .where((g) => g.words.isNotEmpty)
        .toList(growable: false);

    _validSynonyms = entry.synonyms
        .map(
          (g) => WordSynonymGroup(
            pos: g.pos.trim(),
            tran: g.tran.trim(),
            words: _dedupeWords(g.words),
          ),
        )
        .where((g) => g.words.isNotEmpty)
        .toList(growable: false);

    _availableTabs = <_KnowledgeTab>[
      if (_curatedPhrases.isNotEmpty) _KnowledgeTab.phrases,
      if (_validRelWords.isNotEmpty || _exchangeItems.isNotEmpty)
        _KnowledgeTab.derived,
      if (_remMethod.isNotEmpty) _KnowledgeTab.root,
      if (_validSynonyms.isNotEmpty) _KnowledgeTab.synonyms,
    ];

    if (resetState ||
        _selectedTab == null ||
        !_availableTabs.contains(_selectedTab)) {
      _selectedTab = _availableTabs.isNotEmpty ? _availableTabs.first : null;
      _phrasesExpanded = false;
    }
  }

  static List<String> _dedupeWords(List<String> words) {
    final seen = <String>{};
    final result = <String>[];
    for (final raw in words) {
      final cleaned = raw.trim();
      if (cleaned.isEmpty) continue;
      if (seen.add(cleaned.toLowerCase())) {
        result.add(cleaned);
      }
    }
    return List<String>.unmodifiable(result);
  }

  static String _stripPhoneticDelimiters(String raw) {
    var cleaned = raw.trim();
    while (cleaned.startsWith('/') || cleaned.startsWith('[')) {
      cleaned = cleaned.substring(1).trim();
    }
    while (cleaned.endsWith('/') || cleaned.endsWith(']')) {
      cleaned = cleaned.substring(0, cleaned.length - 1).trim();
    }
    return cleaned;
  }

  ({PronunciationAccent displayAccent, String phonetic}) _resolvePhonetic() {
    final us = _stripPhoneticDelimiters(widget.entry.phoneticUs);
    final uk = _stripPhoneticDelimiters(widget.entry.phoneticUk);

    if (widget.accent == PronunciationAccent.us) {
      if (us.isNotEmpty) {
        return (displayAccent: PronunciationAccent.us, phonetic: us);
      }
      if (uk.isNotEmpty) {
        return (displayAccent: PronunciationAccent.uk, phonetic: uk);
      }
      return (displayAccent: PronunciationAccent.us, phonetic: '');
    }

    if (uk.isNotEmpty) {
      return (displayAccent: PronunciationAccent.uk, phonetic: uk);
    }
    if (us.isNotEmpty) {
      return (displayAccent: PronunciationAccent.us, phonetic: us);
    }
    return (displayAccent: PronunciationAccent.uk, phonetic: '');
  }

  Future<void> _openExplanationModal() {
    final resolved = _resolvePhonetic();
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '收起卡片',
      barrierColor: Colors.black.withValues(alpha: 0.72),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (dialogContext, _, _) {
        return _WordExplanationModal(
          entry: widget.entry,
          orderedSentences: _orderedSentences,
          exchangeItems: _exchangeItems,
          highlightRegex: _highlightRegex,
          ttsLanguage: resolved.displayAccent.ttsLanguage,
          onSpeak: widget.onSpeak,
        );
      },
      transitionBuilder: (_, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final resolvedPhonetic = _resolvePhonetic();
    final featuredSentence =
        _orderedSentences.isNotEmpty ? _orderedSentences.first : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _FlatHeadwordSection(
          entry: widget.entry,
          preferredAccent: widget.accent,
          displayAccent: resolvedPhonetic.displayAccent,
          phonetic: resolvedPhonetic.phonetic,
          onToggleAccent: widget.onAccentChanged != null
              ? () => widget.onAccentChanged!(widget.accent.toggled)
              : null,
          onSpeakWord: widget.onSpeak != null
              ? () => widget.onSpeak!(
                    widget.entry.word,
                    language: resolvedPhonetic.displayAccent.ttsLanguage,
                  )
              : null,
          onTapMeaning: _openExplanationModal,
        ),
        if (featuredSentence != null) ...[
          const SizedBox(height: 22),
          _FeaturedSentenceCard(
            sentence: featuredSentence,
            highlightRegex: _highlightRegex,
            onSpeak: widget.onSpeak != null
                ? () => widget.onSpeak!(
                      featuredSentence.en,
                      language: resolvedPhonetic.displayAccent.ttsLanguage,
                    )
                : null,
            onExpand: _openExplanationModal,
          ),
        ],
        if (_availableTabs.isNotEmpty && _selectedTab != null) ...[
          const SizedBox(height: 14),
          _KnowledgeTabbedCard(
            availableTabs: _availableTabs,
            selectedTab: _selectedTab!,
            onSelectTab: (tab) => setState(() => _selectedTab = tab),
            phrases: _curatedPhrases,
            phrasesExpanded: _phrasesExpanded,
            onTogglePhrasesExpanded: () =>
                setState(() => _phrasesExpanded = !_phrasesExpanded),
            relWords: _validRelWords,
            exchangeItems: _exchangeItems,
            remMethod: _remMethod,
            synonyms: _validSynonyms,
            onSpeakPhrase: widget.onSpeak != null
                ? (text) => widget.onSpeak!(
                      text,
                      language: resolvedPhonetic.displayAccent.ttsLanguage,
                    )
                : null,
            onWordTap: widget.onWordTap,
          ),
        ],
        if (widget.bottomActionBar != null) ...[
          const SizedBox(height: 20),
          widget.bottomActionBar!,
        ],
      ],
    );
  }
}

/// Minimalist low-contrast translucent dark rounded container with zero bright
/// borders and zero nested sub-boxes.
class _MinimalDarkCard extends StatelessWidget {
  const _MinimalDarkCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(18, 16, 18, 14),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: HakimiColors.surfaceCard.withValues(alpha: 0.62),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.05),
          width: 0.6,
        ),
      ),
      child: child,
    );
  }
}

/// Flat headword section rendered directly onto the starry-night backdrop
/// without any surrounding card frame or redundant tag/status capsules.
class _FlatHeadwordSection extends StatelessWidget {
  const _FlatHeadwordSection({
    required this.entry,
    required this.preferredAccent,
    required this.displayAccent,
    required this.phonetic,
    required this.onToggleAccent,
    required this.onSpeakWord,
    required this.onTapMeaning,
  });

  final WordEntry entry;
  final PronunciationAccent preferredAccent;
  final PronunciationAccent displayAccent;
  final String phonetic;
  final VoidCallback? onToggleAccent;
  final VoidCallback? onSpeakWord;
  final VoidCallback onTapMeaning;

  static final RegExp _posLinePattern = RegExp(
    r'^([a-zA-Z]{1,6}\.(?:\s*/\s*[a-zA-Z]{1,6}\.)*)\s+(.+)$',
  );

  @override
  Widget build(BuildContext context) {
    final translation = entry.normalizedTranslation;
    final definition = entry.normalizedDefinition;
    final meaningSource =
        translation.isNotEmpty ? translation : definition;
    final meaningLines = meaningSource
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList(growable: false);

    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            entry.word,
            key: const Key('word_detail_headword'),
            style: const TextStyle(
              color: HakimiColors.textPrimary,
              fontSize: 32,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.25,
              height: 1.15,
            ),
          ),
          const SizedBox(height: 10),
          // Single compact phonetic row: [美 🔊] /.../
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Material(
                color: Colors.transparent,
                child: InkWell(
                  key: const Key('word_detail_accent_toggle'),
                  onTap: onToggleAccent,
                  borderRadius: BorderRadius.circular(6),
                  splashColor:
                      HakimiColors.primaryPurple.withValues(alpha: 0.16),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 3,
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        displayAccent.shortLabel,
                        style: const TextStyle(
                          color: HakimiColors.starCyan,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          height: 1.15,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 2),
              Flexible(
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    key: const Key('word_detail_phonetic_speak'),
                    onTap: onSpeakWord,
                    borderRadius: BorderRadius.circular(8),
                    splashColor:
                        HakimiColors.primaryPurple.withValues(alpha: 0.16),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.volume_up_rounded,
                            size: 16,
                            color: HakimiColors.softLavender
                                .withValues(alpha: 0.88),
                          ),
                          if (phonetic.isNotEmpty) ...[
                            const SizedBox(width: 7),
                            Flexible(
                              child: Text(
                                '/$phonetic/',
                                key: const Key('word_detail_phonetic_text'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: HakimiColors.textSecondary,
                                  fontSize: 14,
                                  letterSpacing: 0.15,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (meaningLines.isNotEmpty) ...[
            const SizedBox(height: 16),
            Column(
              key: const Key('word_detail_meaning_section'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < meaningLines.length; i++) ...[
                  if (i > 0) const SizedBox(height: 6),
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      key: Key('word_detail_meaning_line_$i'),
                      onTap: onTapMeaning,
                      borderRadius: BorderRadius.circular(8),
                      splashColor:
                          HakimiColors.primaryPurple.withValues(alpha: 0.12),
                      highlightColor:
                          HakimiColors.primaryPurple.withValues(alpha: 0.05),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: 2,
                          horizontal: 2,
                        ),
                        child: _buildMeaningLine(meaningLines[i]),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMeaningLine(String line) {
    final underlineStyle = TextStyle(
      color: HakimiColors.textPrimary,
      fontSize: 15.5,
      height: 1.62,
      decoration: TextDecoration.underline,
      decorationStyle: TextDecorationStyle.dashed,
      decorationColor: HakimiColors.softLavender.withValues(alpha: 0.34),
      decorationThickness: 1.0,
    );

    final match = _posLinePattern.firstMatch(line);
    if (match == null) {
      return Text(line, style: underlineStyle);
    }

    final pos = match.group(1)!;
    final body = match.group(2)!;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(
          pos,
          style: const TextStyle(
            color: HakimiColors.starCyan,
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(body, style: underlineStyle),
        ),
      ],
    );
  }
}

/// Card 1: Single featured bilingual example sentence with headword highlight,
/// offline TTS icon, and bottom-right expand trigger.
class _FeaturedSentenceCard extends StatelessWidget {
  const _FeaturedSentenceCard({
    required this.sentence,
    required this.highlightRegex,
    required this.onSpeak,
    required this.onExpand,
  });

  final WordSentence sentence;
  final RegExp? highlightRegex;
  final VoidCallback? onSpeak;
  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context) {
    final en = sentence.en.trim();
    final cn = sentence.cn.trim();

    return _MinimalDarkCard(
      key: const Key('word_detail_featured_sentence_card'),
      padding: const EdgeInsets.fromLTRB(18, 16, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onExpand,
                  child: _HighlightedSentenceText(
                    text: en,
                    highlightRegex: highlightRegex,
                    fontSize: 14.5,
                  ),
                ),
              ),
              if (onSpeak != null)
                IconButton(
                  key: const Key('word_detail_sentence_speak_btn'),
                  onPressed: onSpeak,
                  padding: const EdgeInsets.only(left: 6),
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                  visualDensity: VisualDensity.compact,
                  tooltip: '朗读例句',
                  icon: Icon(
                    Icons.volume_up_rounded,
                    size: 17,
                    color: HakimiColors.softLavender.withValues(alpha: 0.78),
                  ),
                ),
            ],
          ),
          if (cn.isNotEmpty) ...[
            const SizedBox(height: 6),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onExpand,
              child: Text(
                cn,
                style: const TextStyle(
                  color: HakimiColors.textSecondary,
                  fontSize: 13.5,
                  height: 1.5,
                ),
              ),
            ),
          ],
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerRight,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                key: const Key('word_detail_sentence_expand_btn'),
                onTap: onExpand,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: Icon(
                    Icons.open_in_full_rounded,
                    size: 15,
                    color: HakimiColors.textMuted.withValues(alpha: 0.85),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Card 2: Single low-contrast container with flat content area above and an
/// integrated horizontal bottom tab bar (`词组搭配`, `派生`, `词根`, `近义`).
class _KnowledgeTabbedCard extends StatelessWidget {
  const _KnowledgeTabbedCard({
    required this.availableTabs,
    required this.selectedTab,
    required this.onSelectTab,
    required this.phrases,
    required this.phrasesExpanded,
    required this.onTogglePhrasesExpanded,
    required this.relWords,
    required this.exchangeItems,
    required this.remMethod,
    required this.synonyms,
    required this.onSpeakPhrase,
    required this.onWordTap,
  });

  final List<_KnowledgeTab> availableTabs;
  final _KnowledgeTab selectedTab;
  final ValueChanged<_KnowledgeTab> onSelectTab;
  final List<WordPhrase> phrases;
  final bool phrasesExpanded;
  final VoidCallback onTogglePhrasesExpanded;
  final List<WordRelGroup> relWords;
  final List<WordExchangeItem> exchangeItems;
  final String remMethod;
  final List<WordSynonymGroup> synonyms;
  final ValueChanged<String>? onSpeakPhrase;
  final ValueChanged<String>? onWordTap;

  @override
  Widget build(BuildContext context) {
    return _MinimalDarkCard(
      key: const Key('word_detail_knowledge_card'),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: _buildTabBody(),
          ),
          const SizedBox(height: 16),
          Row(
            key: const Key('word_detail_knowledge_tab_bar'),
            children: [
              for (var i = 0; i < availableTabs.length; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                _buildTabItem(availableTabs[i]),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTabBody() {
    return switch (selectedTab) {
      _KnowledgeTab.phrases => _buildPhrasesBody(),
      _KnowledgeTab.derived => _buildDerivedBody(),
      _KnowledgeTab.root => _buildRootBody(),
      _KnowledgeTab.synonyms => _buildSynonymsBody(),
    };
  }

  Widget _buildPhrasesBody() {
    final visibleCount = phrasesExpanded
        ? phrases.length
        : (phrases.length > 3 ? 3 : phrases.length);
    final visible = phrases.take(visibleCount).toList(growable: false);

    return Column(
      key: const Key('word_detail_phrases_content'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < visible.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          InkWell(
            onTap: onSpeakPhrase != null
                ? () => onSpeakPhrase!(visible[i].en)
                : null,
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                    flex: 6,
                    child: Text(
                      visible[i].en,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: HakimiColors.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        decoration: TextDecoration.underline,
                        decorationStyle: TextDecorationStyle.dashed,
                        decorationColor:
                            HakimiColors.textMuted.withValues(alpha: 0.32),
                        decorationThickness: 0.9,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    flex: 5,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        visible[i].cn,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          color: HakimiColors.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        if (phrases.length > 3) ...[
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: GestureDetector(
              key: const Key('word_detail_phrases_toggle_btn'),
              behavior: HitTestBehavior.opaque,
              onTap: onTogglePhrasesExpanded,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Text(
                  phrasesExpanded
                      ? '收起搭配'
                      : '查看全部 ${phrases.length} 条搭配 >',
                  style: TextStyle(
                    color: HakimiColors.softLavender.withValues(alpha: 0.78),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildDerivedBody() {
    final rows = <({String pos, WordRelItem item})>[];
    for (final group in relWords) {
      for (final item in group.words) {
        rows.add((pos: group.pos, item: item));
      }
    }

    final exchangeSummary = exchangeItems
        .map((e) => '${e.label} ${e.word}')
        .join('  ·  ');

    return Column(
      key: const Key('word_detail_derived_content'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          Material(
            color: Colors.transparent,
            child: InkWell(
              key: Key('word_detail_rel_${rows[i].item.word.toLowerCase()}'),
              onTap: onWordTap != null
                  ? () => onWordTap!(rows[i].item.word.trim())
                  : null,
              borderRadius: BorderRadius.circular(8),
              splashColor: HakimiColors.primaryPurple.withValues(alpha: 0.12),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    if (rows[i].pos.isNotEmpty) ...[
                      SizedBox(
                        width: 34,
                        child: Text(
                          rows[i].pos,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: HakimiColors.starCyan.withValues(alpha: 0.85),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                    ],
                    Text(
                      rows[i].item.word.trim(),
                      style: const TextStyle(
                        color: HakimiColors.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (rows[i].item.tran.trim().isNotEmpty) ...[
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          rows[i].item.tran.trim(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: HakimiColors.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ] else
                      const Spacer(),
                    if (onWordTap != null)
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 15,
                        color: HakimiColors.textMuted.withValues(alpha: 0.45),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
        if (exchangeSummary.isNotEmpty) ...[
          if (rows.isNotEmpty) const SizedBox(height: 12),
          Text(
            exchangeSummary,
            key: const Key('word_detail_exchange_footnote'),
            style: TextStyle(
              color: HakimiColors.textMuted.withValues(alpha: 0.92),
              fontSize: 12,
              height: 1.5,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildRootBody() {
    return Text(
      remMethod,
      key: const Key('word_detail_rem_method_text'),
      style: const TextStyle(
        color: HakimiColors.textPrimary,
        fontSize: 14,
        height: 1.65,
      ),
    );
  }

  Widget _buildSynonymsBody() {
    return Column(
      key: const Key('word_detail_synonyms_content'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < synonyms.length; i++) ...[
          if (i > 0) const SizedBox(height: 12),
          if (synonyms[i].pos.isNotEmpty || synonyms[i].tran.isNotEmpty) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                if (synonyms[i].pos.isNotEmpty) ...[
                  Text(
                    synonyms[i].pos,
                    style: TextStyle(
                      color: HakimiColors.starCyan.withValues(alpha: 0.85),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 7),
                ],
                if (synonyms[i].tran.isNotEmpty)
                  Expanded(
                    child: Text(
                      synonyms[i].tran,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: HakimiColors.textMuted,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
          ],
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (var j = 0; j < synonyms[i].words.length; j++) ...[
                if (j > 0)
                  Text(
                    '·',
                    style: TextStyle(
                      color: HakimiColors.textMuted.withValues(alpha: 0.55),
                      fontSize: 13,
                    ),
                  ),
                Material(
                  color: Colors.transparent,
                  child: InkWell(
                    key: Key(
                      'word_detail_synonym_${synonyms[i].words[j].toLowerCase()}',
                    ),
                    onTap: onWordTap != null
                        ? () => onWordTap!(synonyms[i].words[j])
                        : null,
                    borderRadius: BorderRadius.circular(6),
                    splashColor:
                        HakimiColors.primaryPurple.withValues(alpha: 0.14),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 3,
                        vertical: 2,
                      ),
                      child: Text(
                        synonyms[i].words[j],
                        style: TextStyle(
                          color: HakimiColors.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          decoration: onWordTap != null
                              ? TextDecoration.underline
                              : TextDecoration.none,
                          decorationStyle: TextDecorationStyle.dashed,
                          decorationColor:
                              HakimiColors.softLavender.withValues(alpha: 0.30),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildTabItem(_KnowledgeTab tab) {
    final isSelected = tab == selectedTab;
    final tabKey = switch (tab) {
      _KnowledgeTab.phrases => const Key('word_detail_tab_phrases'),
      _KnowledgeTab.derived => const Key('word_detail_tab_derived'),
      _KnowledgeTab.root => const Key('word_detail_tab_root'),
      _KnowledgeTab.synonyms => const Key('word_detail_tab_synonyms'),
    };

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: tabKey,
        onTap: () => onSelectTab(tab),
        borderRadius: BorderRadius.circular(10),
        splashColor: HakimiColors.primaryPurple.withValues(alpha: 0.12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: isSelected
                ? Colors.white.withValues(alpha: 0.09)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            tab.label,
            style: TextStyle(
              color: isSelected
                  ? HakimiColors.textPrimary
                  : HakimiColors.textMuted,
              fontSize: 12.5,
              fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

/// Renders an English sentence with [highlightRegex] matches bolded and
/// subtly brightened without adding any background pills.
class _HighlightedSentenceText extends StatelessWidget {
  const _HighlightedSentenceText({
    required this.text,
    required this.highlightRegex,
    this.fontSize = 14.5,
  });

  final String text;
  final RegExp? highlightRegex;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final baseStyle = TextStyle(
      color: HakimiColors.textPrimary.withValues(alpha: 0.88),
      fontSize: fontSize,
      height: 1.55,
    );
    final highlightStyle = TextStyle(
      color: Colors.white,
      fontSize: fontSize,
      fontWeight: FontWeight.w700,
      height: 1.55,
    );

    final regex = highlightRegex;
    if (regex == null) {
      return Text(text, style: baseStyle);
    }

    final matches = regex.allMatches(text).toList(growable: false);
    if (matches.isEmpty) {
      return Text(text, style: baseStyle);
    }

    final spans = <TextSpan>[];
    var cursor = 0;
    for (final m in matches) {
      if (m.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, m.start)));
      }
      spans.add(
        TextSpan(
          text: text.substring(m.start, m.end),
          style: highlightStyle,
        ),
      );
      cursor = m.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }

    return Text.rich(
      TextSpan(style: baseStyle, children: spans),
    );
  }
}

/// Centered dark rounded floating modal ("释义与例句精解卡") with clean upper
/// swipeable sentence pager and deeper-toned lower definition/translation zone.
class _WordExplanationModal extends StatefulWidget {
  const _WordExplanationModal({
    required this.entry,
    required this.orderedSentences,
    required this.exchangeItems,
    required this.highlightRegex,
    required this.ttsLanguage,
    required this.onSpeak,
  });

  final WordEntry entry;
  final List<WordSentence> orderedSentences;
  final List<WordExchangeItem> exchangeItems;
  final RegExp? highlightRegex;
  final String ttsLanguage;
  final WordSpeakCallback? onSpeak;

  @override
  State<_WordExplanationModal> createState() => _WordExplanationModalState();
}

class _WordExplanationModalState extends State<_WordExplanationModal> {
  late final PageController _pageController;
  int _currentPage = 0;

  static final RegExp _posLinePattern = RegExp(
    r'^([a-zA-Z]{1,6}\.(?:\s*/\s*[a-zA-Z]{1,6}\.)*)\s+(.+)$',
  );

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sentences = widget.orderedSentences;
    final definitionLines = widget.entry.normalizedDefinition
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList(growable: false);
    final translationLines = widget.entry.normalizedTranslation
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList(growable: false);

    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Material(
              color: Colors.transparent,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    key: const Key('word_detail_explanation_modal'),
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: HakimiColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.08),
                        width: 0.8,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.55),
                          blurRadius: 34,
                          offset: const Offset(0, 16),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (sentences.isNotEmpty) _buildUpperSentenceZone(sentences),
                        _buildLowerMeaningZone(
                          definitionLines: definitionLines,
                          translationLines: translationLines,
                          showHeadwordHeader: sentences.isEmpty,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      key: const Key('word_detail_modal_close_btn'),
                      onTap: () => Navigator.of(context).pop(),
                      borderRadius: BorderRadius.circular(99),
                      splashColor:
                          HakimiColors.primaryPurple.withValues(alpha: 0.16),
                      child: Ink(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 28,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          color: HakimiColors.surfaceElevated
                              .withValues(alpha: 0.92),
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.08),
                            width: 0.8,
                          ),
                        ),
                        child: const Text(
                          '收起卡片',
                          style: TextStyle(
                            color: HakimiColors.textPrimary,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildUpperSentenceZone(List<WordSentence> sentences) {
    final currentSource =
        _currentPage < sentences.length ? sentences[_currentPage].source : '';

    return Container(
      color: HakimiColors.surfaceElevated,
      padding: const EdgeInsets.fromLTRB(20, 18, 16, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                widget.entry.word,
                style: const TextStyle(
                  color: HakimiColors.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.2,
                ),
              ),
              const Spacer(),
              if (currentSource.isNotEmpty)
                Flexible(
                  child: Text(
                    currentSource,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: HakimiColors.textMuted,
                      fontSize: 11.5,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 144,
            child: PageView.builder(
              key: const Key('word_detail_modal_sentence_pager'),
              controller: _pageController,
              itemCount: sentences.length,
              onPageChanged: (index) {
                setState(() => _currentPage = index);
              },
              itemBuilder: (_, index) {
                final sentence = sentences[index];
                return SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: _HighlightedSentenceText(
                              text: sentence.en,
                              highlightRegex: widget.highlightRegex,
                              fontSize: 15,
                            ),
                          ),
                          if (widget.onSpeak != null)
                            IconButton(
                              key: Key('word_detail_modal_speak_btn_$index'),
                              onPressed: () => widget.onSpeak!(
                                sentence.en,
                                language: widget.ttsLanguage,
                              ),
                              padding: const EdgeInsets.only(left: 6),
                              constraints: const BoxConstraints(
                                minWidth: 32,
                                minHeight: 32,
                              ),
                              visualDensity: VisualDensity.compact,
                              tooltip: '朗读例句',
                              icon: Icon(
                                Icons.volume_up_rounded,
                                size: 17,
                                color: HakimiColors.softLavender
                                    .withValues(alpha: 0.85),
                              ),
                            ),
                        ],
                      ),
                      if (sentence.cn.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          sentence.cn,
                          style: const TextStyle(
                            color: HakimiColors.textSecondary,
                            fontSize: 13.5,
                            height: 1.5,
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < sentences.length && i < 8; i++) ...[
                    if (i > 0) const SizedBox(width: 5),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      width: i == _currentPage ? 14 : 5,
                      height: 5,
                      decoration: BoxDecoration(
                        color: i == _currentPage
                            ? HakimiColors.softLavender
                            : HakimiColors.textMuted.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ],
                ],
              ),
              const Spacer(),
              Text(
                '${_currentPage + 1}/${sentences.length}',
                key: const Key('word_detail_modal_page_indicator'),
                style: const TextStyle(
                  color: HakimiColors.textMuted,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLowerMeaningZone({
    required List<String> definitionLines,
    required List<String> translationLines,
    required bool showHeadwordHeader,
  }) {
    final hasAny = definitionLines.isNotEmpty ||
        translationLines.isNotEmpty ||
        widget.exchangeItems.isNotEmpty;

    return Container(
      color: HakimiColors.bgDeep,
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 250),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showHeadwordHeader) ...[
                Text(
                  widget.entry.word,
                  style: const TextStyle(
                    color: HakimiColors.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (definitionLines.isNotEmpty) ...[
                const Text(
                  '英英释义',
                  style: TextStyle(
                    color: HakimiColors.textMuted,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.3,
                  ),
                ),
                const SizedBox(height: 6),
                for (var i = 0; i < definitionLines.length; i++) ...[
                  if (i > 0) const SizedBox(height: 4),
                  Text(
                    definitionLines[i],
                    style: const TextStyle(
                      color: HakimiColors.textSecondary,
                      fontSize: 13.5,
                      height: 1.5,
                    ),
                  ),
                ],
              ],
              if (translationLines.isNotEmpty) ...[
                if (definitionLines.isNotEmpty) const SizedBox(height: 14),
                const Text(
                  '核心释义',
                  style: TextStyle(
                    color: HakimiColors.textMuted,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.3,
                  ),
                ),
                const SizedBox(height: 6),
                for (var i = 0; i < translationLines.length; i++) ...[
                  if (i > 0) const SizedBox(height: 5),
                  _buildModalTranslationLine(translationLines[i]),
                ],
              ],
              if (widget.exchangeItems.isNotEmpty) ...[
                if (definitionLines.isNotEmpty || translationLines.isNotEmpty)
                  const SizedBox(height: 14),
                Wrap(
                  key: const Key('word_detail_modal_exchange_wrap'),
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final item in widget.exchangeItems)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: Text(
                          '${item.label} ${item.word}',
                          style: const TextStyle(
                            color: HakimiColors.textSecondary,
                            fontSize: 11.5,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
              if (!hasAny)
                const Text(
                  '暂无更多释义信息',
                  style: TextStyle(
                    color: HakimiColors.textMuted,
                    fontSize: 13,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildModalTranslationLine(String line) {
    final match = _posLinePattern.firstMatch(line);
    if (match == null) {
      return Text(
        line,
        style: const TextStyle(
          color: HakimiColors.textPrimary,
          fontSize: 14,
          height: 1.5,
        ),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(
          match.group(1)!,
          style: const TextStyle(
            color: HakimiColors.starCyan,
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            match.group(2)!,
            style: const TextStyle(
              color: HakimiColors.textPrimary,
              fontSize: 14,
              height: 1.5,
            ),
          ),
        ),
      ],
    );
  }
}
