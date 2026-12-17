import 'package:material_ui/material_ui.dart';

import '../models/user_data_models.dart';
import '../models/vocab_models.dart';
import '../theme/app_theme.dart';

/// Callback for invoking offline TTS playback on a word or example sentence.
typedef WordSpeakCallback = Future<void> Function(
  String text, {
  String language,
});

/// Reusable, Scaffold-independent full vocabulary detail view presenting:
/// 1. Headword info card (word, syllables, UK/US phonetics, exam tags,
///    learning status badge, and prominent star/notebook button)
/// 2. Core translations, English definition, and parsed morphological forms
/// 3. Root / affix mnemonic card highlighted with starry-purple border
/// 4. Common phrases & collocations
/// 5. Interactive clickable synonym & cognate/derived word capsules
/// 6. Bilingual / real-exam example sentences (gracefully omitting missing CN)
///
/// Any empty field or section is automatically hidden so no empty cards remain.
/// Designed for both [WordDetailScreen] and future v0.4.0 wrong-answer analysis.
class WordDetailContent extends StatelessWidget {
  const WordDetailContent({
    super.key,
    required this.entry,
    this.learningStatus = WordLearningStatus.unlearned,
    this.isStarred = false,
    this.isTogglingStar = false,
    this.onToggleStar,
    this.onSpeak,
    this.onWordTap,
  });

  final WordEntry entry;
  final WordLearningStatus learningStatus;
  final bool isStarred;
  final bool isTogglingStar;
  final VoidCallback? onToggleStar;
  final WordSpeakCallback? onSpeak;
  final ValueChanged<String>? onWordTap;

  @override
  Widget build(BuildContext context) {
    final translation = entry.normalizedTranslation;
    final definition = entry.normalizedDefinition;
    final exchangeItems = entry.exchangeItems;
    final hasCoreMeaningSection = translation.isNotEmpty ||
        definition.isNotEmpty ||
        exchangeItems.isNotEmpty;

    final remMethod = entry.remMethod.trim();

    final validPhrases = entry.phrases
        .where((p) => p.en.trim().isNotEmpty || p.cn.trim().isNotEmpty)
        .toList(growable: false);

    final validSynonyms = entry.synonyms
        .map(
          (g) => WordSynonymGroup(
            pos: g.pos.trim(),
            tran: g.tran.trim(),
            words: _dedupeWords(g.words),
          ),
        )
        .where((g) => g.words.isNotEmpty)
        .toList(growable: false);

    final validRelWords = entry.relWords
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

    final validSentences = entry.sentences
        .where((s) => s.en.trim().isNotEmpty)
        .toList(growable: false);

    final sections = <Widget>[
      _HeadwordInfoCard(
        entry: entry,
        learningStatus: learningStatus,
        isStarred: isStarred,
        isTogglingStar: isTogglingStar,
        onToggleStar: onToggleStar,
        onSpeak: onSpeak,
      ),
      if (hasCoreMeaningSection)
        _CoreMeaningCard(
          translation: translation,
          definition: definition,
          exchangeItems: exchangeItems,
        ),
      if (remMethod.isNotEmpty) _RemMethodCard(remMethod: remMethod),
      if (validPhrases.isNotEmpty) _PhrasesCard(phrases: validPhrases),
      if (validSynonyms.isNotEmpty)
        _SynonymsCard(
          groups: validSynonyms,
          onWordTap: onWordTap,
        ),
      if (validRelWords.isNotEmpty)
        _RelWordsCard(
          groups: validRelWords,
          onWordTap: onWordTap,
        ),
      if (validSentences.isNotEmpty)
        _SentencesCard(
          sentences: validSentences,
          onSpeak: onSpeak,
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < sections.length; i++) ...[
          if (i > 0) const SizedBox(height: 14),
          sections[i],
        ],
      ],
    );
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
}

/// 1. Headword card: word, syllables, UK/US phonetics, exam tags,
/// learning status badge, and prominent star button.
class _HeadwordInfoCard extends StatelessWidget {
  const _HeadwordInfoCard({
    required this.entry,
    required this.learningStatus,
    required this.isStarred,
    required this.isTogglingStar,
    required this.onToggleStar,
    required this.onSpeak,
  });

  final WordEntry entry;
  final WordLearningStatus learningStatus;
  final bool isStarred;
  final bool isTogglingStar;
  final VoidCallback? onToggleStar;
  final WordSpeakCallback? onSpeak;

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

  @override
  Widget build(BuildContext context) {
    final syllable = entry.syllableWord.trim();
    final uk = _stripPhoneticDelimiters(entry.phoneticUk);
    final us = _stripPhoneticDelimiters(entry.phoneticUs);
    final tagLabels = entry.displayTagLabels;

    return StarryGlassCard(
      key: const Key('word_detail_header_card'),
      highlighted: true,
      borderRadius: 24,
      padding: const EdgeInsets.fromLTRB(20, 18, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.word,
                      key: const Key('word_detail_headword'),
                      style: const TextStyle(
                        color: HakimiColors.textPrimary,
                        fontSize: 28,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.3,
                        height: 1.18,
                      ),
                    ),
                    if (syllable.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Container(
                        key: const Key('word_detail_syllable'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: HakimiColors.primaryPurple
                              .withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: HakimiColors.softLavender
                                .withValues(alpha: 0.24),
                            width: 0.8,
                          ),
                        ),
                        child: Text(
                          syllable,
                          style: const TextStyle(
                            color: HakimiColors.softLavender,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (onToggleStar != null) ...[
                const SizedBox(width: 12),
                _HeaderStarButton(
                  isStarred: isStarred,
                  busy: isTogglingStar,
                  onTap: onToggleStar!,
                ),
              ],
            ],
          ),
          if (uk.isNotEmpty || us.isNotEmpty) ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                if (uk.isNotEmpty)
                  _PhoneticPill(
                    key: const Key('word_detail_phonetic_uk'),
                    region: 'UK',
                    phonetic: '/$uk/',
                    onTap: onSpeak != null
                        ? () => onSpeak!(entry.word, language: 'en-GB')
                        : null,
                  ),
                if (us.isNotEmpty)
                  _PhoneticPill(
                    key: const Key('word_detail_phonetic_us'),
                    region: 'US',
                    phonetic: '/$us/',
                    onTap: onSpeak != null
                        ? () => onSpeak!(entry.word, language: 'en-US')
                        : null,
                  ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _LearningStatusBadge(status: learningStatus),
              for (final tag in tagLabels) _ExamTagCapsule(label: tag),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeaderStarButton extends StatelessWidget {
  const _HeaderStarButton({
    required this.isStarred,
    required this.busy,
    required this.onTap,
  });

  final bool isStarred;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = isStarred ? HakimiColors.starGold : HakimiColors.softLavender;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const Key('word_detail_star_btn'),
        onTap: busy ? null : onTap,
        borderRadius: BorderRadius.circular(16),
        splashColor: accent.withValues(alpha: 0.18),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: isStarred
                ? HakimiColors.starGold.withValues(alpha: 0.14)
                : HakimiColors.surfaceElevated.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isStarred
                  ? HakimiColors.starGold.withValues(alpha: 0.52)
                  : HakimiColors.borderHighlight,
              width: 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isStarred ? Icons.star_rounded : Icons.star_outline_rounded,
                size: 18,
                color: accent,
              ),
              const SizedBox(width: 5),
              Text(
                isStarred ? '已收藏' : '生词本',
                style: TextStyle(
                  color: isStarred
                      ? HakimiColors.starGold
                      : HakimiColors.textPrimary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PhoneticPill extends StatelessWidget {
  const _PhoneticPill({
    super.key,
    required this.region,
    required this.phonetic,
    this.onTap,
  });

  final String region;
  final String phonetic;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final content = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: HakimiColors.bgDeep.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: HakimiColors.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            region,
            style: const TextStyle(
              color: HakimiColors.starCyan,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
            ),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              phonetic,
              style: const TextStyle(
                color: HakimiColors.textSecondary,
                fontSize: 13,
              ),
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 6),
            Icon(
              Icons.volume_up_rounded,
              size: 15,
              color: HakimiColors.softLavender.withValues(alpha: 0.85),
            ),
          ],
        ],
      ),
    );

    if (onTap == null) return content;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        splashColor: HakimiColors.primaryPurple.withValues(alpha: 0.16),
        child: content,
      ),
    );
  }
}

class _LearningStatusBadge extends StatelessWidget {
  const _LearningStatusBadge({required this.status});

  final WordLearningStatus status;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (status) {
      WordLearningStatus.unlearned => ('未学习', HakimiColors.textSecondary),
      WordLearningStatus.learning => ('学习中', HakimiColors.starCyan),
      WordLearningStatus.mastered => ('已掌握', HakimiColors.successMint),
      WordLearningStatus.slashed => ('已斩', HakimiColors.starGold),
    };

    return Container(
      key: const Key('word_detail_learning_status'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(
          color: color.withValues(alpha: 0.42),
          width: 0.9,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _ExamTagCapsule extends StatelessWidget {
  const _ExamTagCapsule({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: HakimiColors.surfaceElevated.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(
          color: HakimiColors.borderSubtle,
          width: 0.9,
        ),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: HakimiColors.softLavender,
          fontSize: 11.5,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

/// 2. Core translations, English definition, and parsed morphological forms.
class _CoreMeaningCard extends StatelessWidget {
  const _CoreMeaningCard({
    required this.translation,
    required this.definition,
    required this.exchangeItems,
  });

  final String translation;
  final String definition;
  final List<WordExchangeItem> exchangeItems;

  static final RegExp _posLinePattern = RegExp(
    r'^([a-zA-Z]{1,6}\.(?:\s*/\s*[a-zA-Z]{1,6}\.)*)\s+(.+)$',
  );

  @override
  Widget build(BuildContext context) {
    final translationLines = translation
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList(growable: false);

    final definitionLines = definition
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList(growable: false);

    return StarryGlassCard(
      key: const Key('word_detail_meaning_card'),
      borderRadius: 22,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionTitle(
            icon: Icons.translate_rounded,
            title: exchangeItems.isNotEmpty ? '核心释义与词形' : '核心释义',
          ),
          if (translationLines.isNotEmpty) ...[
            const SizedBox(height: 12),
            for (var i = 0; i < translationLines.length; i++) ...[
              if (i > 0) const SizedBox(height: 6),
              _buildMeaningLine(translationLines[i]),
            ],
          ],
          if (definitionLines.isNotEmpty) ...[
            if (translationLines.isNotEmpty) ...[
              const SizedBox(height: 14),
              const Divider(height: 1, color: HakimiColors.borderSubtle),
              const SizedBox(height: 12),
            ] else
              const SizedBox(height: 12),
            const Text(
              '英英释义',
              style: TextStyle(
                color: HakimiColors.textMuted,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.4,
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
                  height: 1.52,
                ),
              ),
            ],
          ],
          if (exchangeItems.isNotEmpty) ...[
            if (translationLines.isNotEmpty || definitionLines.isNotEmpty) ...[
              const SizedBox(height: 14),
              const Divider(height: 1, color: HakimiColors.borderSubtle),
              const SizedBox(height: 12),
            ] else
              const SizedBox(height: 12),
            const Text(
              '词形变化',
              style: TextStyle(
                color: HakimiColors.textMuted,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.4,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              key: const Key('word_detail_exchange_wrap'),
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final item in exchangeItems)
                  _ExchangeChip(item: item),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMeaningLine(String line) {
    final match = _posLinePattern.firstMatch(line);
    if (match == null) {
      return Text(
        line,
        style: const TextStyle(
          color: HakimiColors.textPrimary,
          fontSize: 14.5,
          height: 1.55,
        ),
      );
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
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            body,
            style: const TextStyle(
              color: HakimiColors.textPrimary,
              fontSize: 14.5,
              height: 1.55,
            ),
          ),
        ),
      ],
    );
  }
}

class _ExchangeChip extends StatelessWidget {
  const _ExchangeChip({required this.item});

  final WordExchangeItem item;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: HakimiColors.bgDeep.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: HakimiColors.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            item.label,
            style: const TextStyle(
              color: HakimiColors.textMuted,
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(width: 7),
          Text(
            item.word,
            style: const TextStyle(
              color: HakimiColors.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// 3. Root/affix mnemonic highlighted with soft starry-purple border.
class _RemMethodCard extends StatelessWidget {
  const _RemMethodCard({required this.remMethod});

  final String remMethod;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('word_detail_rem_method_card'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            HakimiColors.deepPurple.withValues(alpha: 0.16),
            HakimiColors.surfaceCard.withValues(alpha: 0.90),
          ],
        ),
        border: Border.all(
          color: HakimiColors.primaryPurple.withValues(alpha: 0.45),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: HakimiColors.deepPurple.withValues(alpha: 0.10),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionTitle(
            icon: Icons.auto_awesome_rounded,
            title: '词根词缀 · 记忆法',
            accent: HakimiColors.softLavender,
          ),
          const SizedBox(height: 10),
          Text(
            remMethod,
            style: const TextStyle(
              color: HakimiColors.textPrimary,
              fontSize: 14,
              height: 1.62,
            ),
          ),
        ],
      ),
    );
  }
}

/// 4. Common phrases and collocations card.
class _PhrasesCard extends StatelessWidget {
  const _PhrasesCard({required this.phrases});

  final List<WordPhrase> phrases;

  @override
  Widget build(BuildContext context) {
    return StarryGlassCard(
      key: const Key('word_detail_phrases_card'),
      borderRadius: 22,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionTitle(
            icon: Icons.link_rounded,
            title: '常用搭配',
            trailingCount: phrases.length,
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < phrases.length; i++) ...[
            if (i > 0)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 10),
                child: Divider(height: 1, color: HakimiColors.borderSubtle),
              ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (phrases[i].en.trim().isNotEmpty)
                  Text(
                    phrases[i].en.trim(),
                    style: const TextStyle(
                      color: HakimiColors.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      height: 1.4,
                    ),
                  ),
                if (phrases[i].cn.trim().isNotEmpty) ...[
                  if (phrases[i].en.trim().isNotEmpty)
                    const SizedBox(height: 3),
                  Text(
                    phrases[i].cn.trim(),
                    style: const TextStyle(
                      color: HakimiColors.textSecondary,
                      fontSize: 13,
                      height: 1.4,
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
}

/// 5A. Interactive synonyms grouped by part of speech.
class _SynonymsCard extends StatelessWidget {
  const _SynonymsCard({
    required this.groups,
    required this.onWordTap,
  });

  final List<WordSynonymGroup> groups;
  final ValueChanged<String>? onWordTap;

  @override
  Widget build(BuildContext context) {
    return StarryGlassCard(
      key: const Key('word_detail_synonyms_card'),
      borderRadius: 22,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionTitle(
            icon: Icons.hub_outlined,
            title: '同近义词',
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < groups.length; i++) ...[
            if (i > 0) const SizedBox(height: 14),
            _WordGroupHeader(
              pos: groups[i].pos,
              caption: groups[i].tran,
            ),
            if (groups[i].pos.isNotEmpty || groups[i].tran.isNotEmpty)
              const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final word in groups[i].words)
                  _ClickableWordCapsule(
                    key: Key('word_detail_synonym_${word.toLowerCase()}'),
                    word: word,
                    onTap: onWordTap != null ? () => onWordTap!(word) : null,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// 5B. Interactive cognate/derived words grouped by part of speech.
class _RelWordsCard extends StatelessWidget {
  const _RelWordsCard({
    required this.groups,
    required this.onWordTap,
  });

  final List<WordRelGroup> groups;
  final ValueChanged<String>? onWordTap;

  @override
  Widget build(BuildContext context) {
    return StarryGlassCard(
      key: const Key('word_detail_rel_words_card'),
      borderRadius: 22,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionTitle(
            icon: Icons.account_tree_outlined,
            title: '同根派生词',
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < groups.length; i++) ...[
            if (i > 0) const SizedBox(height: 14),
            if (groups[i].pos.isNotEmpty) ...[
              _WordGroupHeader(pos: groups[i].pos),
              const SizedBox(height: 8),
            ],
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final item in groups[i].words)
                  _ClickableWordCapsule(
                    key: Key('word_detail_rel_${item.word.toLowerCase()}'),
                    word: item.word.trim(),
                    subtitle: item.tran.trim(),
                    onTap: onWordTap != null
                        ? () => onWordTap!(item.word.trim())
                        : null,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _WordGroupHeader extends StatelessWidget {
  const _WordGroupHeader({
    required this.pos,
    this.caption = '',
  });

  final String pos;
  final String caption;

  @override
  Widget build(BuildContext context) {
    if (pos.isEmpty && caption.isEmpty) return const SizedBox.shrink();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        if (pos.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: HakimiColors.starCyan.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              pos,
              style: const TextStyle(
                color: HakimiColors.starCyan,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        if (pos.isNotEmpty && caption.isNotEmpty) const SizedBox(width: 8),
        if (caption.isNotEmpty)
          Expanded(
            child: Text(
              caption,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: HakimiColors.textMuted,
                fontSize: 12,
                height: 1.35,
              ),
            ),
          ),
      ],
    );
  }
}

class _ClickableWordCapsule extends StatelessWidget {
  const _ClickableWordCapsule({
    super.key,
    required this.word,
    this.subtitle = '',
    this.onTap,
  });

  final String word;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(99);
    return Material(
      color: Colors.transparent,
      borderRadius: radius,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        splashColor: HakimiColors.primaryPurple.withValues(alpha: 0.18),
        highlightColor: HakimiColors.primaryPurple.withValues(alpha: 0.08),
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: HakimiColors.bgDeep.withValues(alpha: 0.84),
            borderRadius: radius,
            border: Border.all(
              color: onTap != null
                  ? HakimiColors.borderHighlight.withValues(alpha: 0.65)
                  : HakimiColors.borderSubtle,
              width: 0.9,
            ),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 280),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  word,
                  style: const TextStyle(
                    color: HakimiColors.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: HakimiColors.textMuted,
                        fontSize: 11.5,
                      ),
                    ),
                  ),
                ],
                if (onTap != null) ...[
                  const SizedBox(width: 4),
                  Icon(
                    Icons.north_east_rounded,
                    size: 12,
                    color: HakimiColors.softLavender.withValues(alpha: 0.72),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 6. Bilingual / real-exam example sentences card.
class _SentencesCard extends StatelessWidget {
  const _SentencesCard({
    required this.sentences,
    required this.onSpeak,
  });

  final List<WordSentence> sentences;
  final WordSpeakCallback? onSpeak;

  @override
  Widget build(BuildContext context) {
    return StarryGlassCard(
      key: const Key('word_detail_sentences_card'),
      borderRadius: 22,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionTitle(
            icon: Icons.format_quote_rounded,
            title: '双语 / 真题例句',
            trailingCount: sentences.length,
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < sentences.length; i++) ...[
            if (i > 0)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Divider(height: 1, color: HakimiColors.borderSubtle),
              ),
            _SentenceItem(
              sentence: sentences[i],
              onSpeak: onSpeak,
            ),
          ],
        ],
      ),
    );
  }
}

class _SentenceItem extends StatelessWidget {
  const _SentenceItem({
    required this.sentence,
    required this.onSpeak,
  });

  final WordSentence sentence;
  final WordSpeakCallback? onSpeak;

  @override
  Widget build(BuildContext context) {
    final en = sentence.en.trim();
    final cn = sentence.cn.trim();
    final source = sentence.source.trim();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (source.isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: HakimiColors.primaryPurple.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              source,
              style: const TextStyle(
                color: HakimiColors.softLavender,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 7),
        ],
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                en,
                style: const TextStyle(
                  color: HakimiColors.textPrimary,
                  fontSize: 14,
                  height: 1.55,
                ),
              ),
            ),
            if (onSpeak != null)
              IconButton(
                onPressed: () => onSpeak!(en, language: 'en-US'),
                padding: const EdgeInsets.only(left: 8),
                constraints: const BoxConstraints(
                  minWidth: 32,
                  minHeight: 32,
                ),
                visualDensity: VisualDensity.compact,
                tooltip: '朗读例句',
                icon: Icon(
                  Icons.volume_down_rounded,
                  size: 18,
                  color: HakimiColors.textMuted.withValues(alpha: 0.9),
                ),
              ),
          ],
        ),
        if (cn.isNotEmpty) ...[
          const SizedBox(height: 5),
          Text(
            cn,
            style: const TextStyle(
              color: HakimiColors.textSecondary,
              fontSize: 13,
              height: 1.48,
            ),
          ),
        ],
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({
    required this.icon,
    required this.title,
    this.accent = HakimiColors.primaryPurple,
    this.trailingCount,
  });

  final IconData icon;
  final String title;
  final Color accent;
  final int? trailingCount;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 16, color: accent),
        const SizedBox(width: 7),
        Text(
          title,
          style: const TextStyle(
            color: HakimiColors.textPrimary,
            fontSize: 14.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.2,
          ),
        ),
        if (trailingCount != null) ...[
          const Spacer(),
          Text(
            '$trailingCount 条',
            style: const TextStyle(
              color: HakimiColors.textMuted,
              fontSize: 11.5,
            ),
          ),
        ],
      ],
    );
  }
}
