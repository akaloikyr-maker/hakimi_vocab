import 'package:material_ui/material_ui.dart';

import '../models/user_data_models.dart';
import '../models/vocab_models.dart';
import '../theme/app_theme.dart';

/// Shared coral-red tone for error / forgot / reveal-answer accents across study flows.
const Color studyErrorCoral = Color(0xFFF87171);

/// Computes an adaptive headword font size when the upper-right cat tree
/// companion narrows the horizontal header budget, keeping long words crisp
/// without colliding with the companion or pushing down the 4-choice options.
double resolveStudyHeadwordFontSize(String word, {required bool compact}) {
  if (!compact) return 36;
  final length = word.trim().length;
  if (length <= 9) return 36;
  if (length <= 12) return 31;
  if (length <= 15) return 27;
  if (length <= 19) return 23;
  return 20;
}

/// Strips leading/trailing `/.../` or `[...]` delimiters from raw phonetic strings.
String stripPhoneticDelimiters(String raw) {
  var cleaned = raw.trim();
  while (cleaned.startsWith('/') || cleaned.startsWith('[')) {
    cleaned = cleaned.substring(1).trim();
  }
  while (cleaned.endsWith('/') || cleaned.endsWith(']')) {
    cleaned = cleaned.substring(0, cleaned.length - 1).trim();
  }
  return cleaned;
}

/// Resolves the single preferred phonetic line (falling back gracefully when
/// the preferred accent's IPA is absent).
({PronunciationAccent displayAccent, String phonetic}) resolveWordPhonetic(
  WordEntry entry,
  PronunciationAccent preferred,
) {
  final us = stripPhoneticDelimiters(entry.phoneticUs);
  final uk = stripPhoneticDelimiters(entry.phoneticUk);

  if (preferred == PronunciationAccent.us) {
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

final RegExp _posLineRegExp = RegExp(
  r'^([a-zA-Z]{1,6}\.(?:\s*/\s*[a-zA-Z]{1,6}\.)*)\s+(.+)$',
);

/// Splits a concise dictionary line like `'vt. 出口；输出'` into its leading
/// part-of-speech prefix and Chinese meaning body.
({String pos, String meaning}) parsePosAndMeaning(String rawLine) {
  final trimmed = rawLine.trim();
  final match = _posLineRegExp.firstMatch(trimmed);
  if (match == null) {
    return (pos: '', meaning: trimmed);
  }
  return (pos: match.group(1)!.trim(), meaning: match.group(2)!.trim());
}

/// Extracts up to [maxLines] clean non-empty core meaning lines from [entry].
List<String> extractCoreMeaningLines(WordEntry entry, {int maxLines = 3}) {
  final raw = entry.normalizedTranslation.isNotEmpty
      ? entry.normalizedTranslation
      : entry.normalizedDefinition;
  if (raw.isEmpty) {
    final brief = entry.briefTranslation.trim();
    return brief.isEmpty ? const [] : <String>[brief];
  }
  return raw
      .split('\n')
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .take(maxLines)
      .toList(growable: false);
}

/// Minimalist top bar shared by Learn, Review, and Spelling screens:
/// - Left: `<` back button + `completed/total` tabular counter
/// - Right: `↩` previous completed word, `☆` star toggle, `熟` one-tap slash
class StudyTopBar extends StatelessWidget {
  const StudyTopBar({
    super.key,
    required this.backButtonKey,
    required this.onBack,
    this.progressTextKey,
    this.progressText,
    this.prevWordButtonKey,
    this.showPrevWordButton = false,
    this.canOpenPrevWord = false,
    this.onOpenPrevWord,
    this.starButtonKey,
    this.showStarButton = false,
    this.isStarred = false,
    this.onToggleStar,
    this.slashButtonKey,
    this.showSlashButton = false,
    this.onSlash,
  });

  final Key backButtonKey;
  final VoidCallback onBack;
  final Key? progressTextKey;
  final String? progressText;
  final Key? prevWordButtonKey;
  final bool showPrevWordButton;
  final bool canOpenPrevWord;
  final VoidCallback? onOpenPrevWord;
  final Key? starButtonKey;
  final bool showStarButton;
  final bool isStarred;
  final VoidCallback? onToggleStar;
  final Key? slashButtonKey;
  final bool showSlashButton;
  final VoidCallback? onSlash;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 6, 10, 4),
      child: Row(
        children: [
          IconButton(
            key: backButtonKey,
            onPressed: onBack,
            icon: Icon(
              Icons.arrow_back_ios_new_rounded,
              size: 19,
              color: theme.textPrimary,
            ),
            tooltip: '返回',
          ),
          if (progressText != null)
            Text(
              progressText!,
              key: progressTextKey,
              style: TextStyle(
                color: theme.textSecondary,
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          const Spacer(),
          if (showPrevWordButton)
            IconButton(
              key: prevWordButtonKey,
              onPressed: canOpenPrevWord ? onOpenPrevWord : null,
              tooltip: '回看上一已完成词',
              icon: Icon(
                Icons.undo_rounded,
                size: 21,
                color: canOpenPrevWord
                    ? theme.textSecondary
                    : theme.textMuted.withValues(alpha: 0.35),
              ),
            ),
          if (showStarButton)
            IconButton(
              key: starButtonKey,
              onPressed: onToggleStar,
              tooltip: isStarred ? '移出生词本' : '加入生词本',
              icon: Icon(
                isStarred ? Icons.star_rounded : Icons.star_outline_rounded,
                size: 22,
                color: isStarred ? theme.accentTertiary : theme.textSecondary,
              ),
            ),
          if (showSlashButton)
            TextButton(
              key: slashButtonKey,
              onPressed: onSlash,
              style: TextButton.styleFrom(
                foregroundColor: theme.accentSecondary,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                minimumSize: const Size(36, 36),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text(
                '熟',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Left-aligned single preferred phonetic row (`美 🔊 /.../`) without dual
/// phonetic clutter. Tapping the accent label toggles US/UK & plays audio;
/// tapping the speaker/phonetic plays standard pronunciation.
class StudyPhoneticRow extends StatelessWidget {
  const StudyPhoneticRow({
    super.key,
    required this.displayAccent,
    required this.phonetic,
    required this.onToggleAccentAndSpeak,
    required this.onSpeak,
    this.accentToggleKey,
    this.speakKey,
  });

  final PronunciationAccent displayAccent;
  final String phonetic;
  final VoidCallback onToggleAccentAndSpeak;
  final VoidCallback onSpeak;
  final Key? accentToggleKey;
  final Key? speakKey;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Material(
          color: Colors.transparent,
          child: InkWell(
            key: accentToggleKey,
            onTap: onToggleAccentAndSpeak,
            borderRadius: BorderRadius.circular(6),
            splashColor: theme.accentPrimary.withValues(alpha: 0.16),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, 3, 6, 3),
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
                  style: TextStyle(
                    color: theme.accentSecondary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    height: 1.15,
                  ),
                ),
              ),
            ),
          ),
        ),
        Flexible(
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              key: speakKey,
              onTap: onSpeak,
              borderRadius: BorderRadius.circular(8),
              splashColor: theme.accentPrimary.withValues(alpha: 0.16),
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
                      size: 17,
                      color: theme.accentSoft.withValues(alpha: 0.9),
                    ),
                    if (phonetic.isNotEmpty) ...[
                      const SizedBox(width: 7),
                      Flexible(
                        child: Text(
                          '/$phonetic/',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: theme.textSecondary,
                            fontSize: 14.5,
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
    );
  }
}

/// Soft dark blurred placeholder bars masking either Chinese meanings (Learn
/// Stage 2/3, Review Stage 1) or the top English headword (Review Stage 3).
class StudyBlurredBars extends StatelessWidget {
  const StudyBlurredBars({
    super.key,
    this.firstWidthFactor = 0.66,
    this.secondWidthFactor = 0.44,
    this.firstHeight = 14,
    this.secondHeight = 14,
    this.spacing = 10,
  });

  final double firstWidthFactor;
  final double secondWidthFactor;
  final double firstHeight;
  final double secondHeight;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        FractionallySizedBox(
          widthFactor: firstWidthFactor,
          child: _buildBar(firstHeight, theme),
        ),
        SizedBox(height: spacing),
        FractionallySizedBox(
          widthFactor: secondWidthFactor,
          child: _buildBar(secondHeight, theme),
        ),
      ],
    );
  }

  Widget _buildBar(double height, AppThemePack theme) {
    return Container(
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(height / 2),
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            theme.surfaceElevated.withValues(alpha: 0.78),
            theme.surfaceCard.withValues(alpha: 0.42),
          ],
        ),
      ),
    );
  }
}

/// Visual feedback state for a 4-choice quiz option card.
enum StudyOptionVisualState {
  idle,
  correct,
  wrong,
  dimmed,
}

/// Spacious, flat dark rounded option card for EN -> CN 4-choice quizzes:
/// - Upper line: muted POS (e.g. `n.`, `vt.`) when present
/// - Lower line: crisp large Chinese meaning (zero nested inner boxes)
class StudyChoiceOptionCard extends StatelessWidget {
  const StudyChoiceOptionCard({
    super.key,
    required this.translation,
    required this.visualState,
    required this.onTap,
  });

  final String translation;
  final StudyOptionVisualState visualState;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    final parsed = parsePosAndMeaning(translation);
    final (bgColor, borderColor, posColor, meaningColor) = switch (visualState) {
      StudyOptionVisualState.idle => (
          theme.surfaceCard.withValues(alpha: 0.78),
          Colors.white.withValues(alpha: 0.06),
          theme.textSecondary.withValues(alpha: 0.85),
          theme.textPrimary,
        ),
      StudyOptionVisualState.correct => (
          theme.successColor.withValues(alpha: 0.16),
          theme.successColor.withValues(alpha: 0.75),
          theme.successColor.withValues(alpha: 0.9),
          theme.successColor,
        ),
      StudyOptionVisualState.wrong => (
          studyErrorCoral.withValues(alpha: 0.16),
          studyErrorCoral.withValues(alpha: 0.75),
          studyErrorCoral.withValues(alpha: 0.9),
          studyErrorCoral,
        ),
      StudyOptionVisualState.dimmed => (
          theme.surfaceCard.withValues(alpha: 0.42),
          Colors.white.withValues(alpha: 0.03),
          theme.textMuted.withValues(alpha: 0.7),
          theme.textMuted,
        ),
    };

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        splashColor: theme.accentPrimary.withValues(alpha: 0.14),
        child: Ink(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: borderColor, width: 1.0),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (parsed.pos.isNotEmpty) ...[
                Text(
                  parsed.pos,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: posColor,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 5),
              ],
              Text(
                parsed.meaning,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: meaningColor,
                  fontSize: 16.5,
                  fontWeight: FontWeight.w500,
                  height: 1.38,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Clean bottom judgment button featuring bold text with a short colored
/// indicator bar beneath it (`认识` green, `模糊` amber, `不认识`/`看答案` red).
class StudyUnderlineActionButton extends StatelessWidget {
  const StudyUnderlineActionButton({
    super.key,
    required this.label,
    required this.indicatorColor,
    required this.onTap,
    this.filledSurface = true,
  });

  final String label;
  final Color indicatorColor;
  final VoidCallback? onTap;
  final bool filledSurface;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    final enabled = onTap != null;
    final textColor = enabled
        ? theme.textPrimary
        : theme.textMuted.withValues(alpha: 0.55);
    final barColor = enabled
        ? indicatorColor
        : indicatorColor.withValues(alpha: 0.35);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        splashColor: indicatorColor.withValues(alpha: 0.16),
        child: Ink(
          padding: EdgeInsets.symmetric(
            horizontal: filledSurface ? 12 : 28,
            vertical: filledSurface ? 15 : 12,
          ),
          decoration: filledSurface
              ? BoxDecoration(
                  color: theme.surfaceCard.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.06),
                    width: 0.9,
                  ),
                )
              : null,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                label,
                style: TextStyle(
                  color: textColor,
                  fontSize: 16.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                ),
              ),
              const SizedBox(height: 6),
              Container(
                width: 28,
                height: 3.5,
                decoration: BoxDecoration(
                  color: barColor,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Left-aligned core POS + Chinese meaning lines with soft dashed underline,
/// visually matching [WordDetailContent] for Review Stage 3 and Spelling screens.
class StudyDashedMeaningBlock extends StatelessWidget {
  const StudyDashedMeaningBlock({
    super.key,
    required this.entry,
    this.maxLines = 3,
    this.fontSize = 19,
  });

  final WordEntry entry;
  final int maxLines;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    final lines = extractCoreMeaningLines(entry, maxLines: maxLines);
    if (lines.isEmpty) return const SizedBox.shrink();

    final underlineStyle = TextStyle(
      color: theme.textPrimary,
      fontSize: fontSize,
      fontWeight: FontWeight.w600,
      height: 1.6,
      decoration: TextDecoration.underline,
      decorationStyle: TextDecorationStyle.dashed,
      decorationColor: theme.accentSoft.withValues(alpha: 0.36),
      decorationThickness: 1.0,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < lines.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          Builder(
            builder: (_) {
              final parsed = parsePosAndMeaning(lines[i]);
              if (parsed.pos.isEmpty) {
                return Text(parsed.meaning, style: underlineStyle);
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    parsed.pos,
                    style: TextStyle(
                      color: theme.accentSecondary,
                      fontSize: fontSize - 3.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(parsed.meaning, style: underlineStyle),
                  ),
                ],
              );
            },
          ),
        ],
      ],
    );
  }
}

/// Renders an English-only sentence or collocation snippet with the target
/// headword (and its inflections) bolded and subtly highlighted.
class StudyHighlightedEnglishText extends StatelessWidget {
  const StudyHighlightedEnglishText({
    super.key,
    required this.text,
    required this.highlightRegex,
    this.fontSize = 16,
  });

  final String text;
  final RegExp? highlightRegex;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    final baseStyle = TextStyle(
      color: theme.textPrimary.withValues(alpha: 0.88),
      fontSize: fontSize,
      fontWeight: FontWeight.w400,
      height: 1.6,
    );
    final highlightStyle = TextStyle(
      color: theme.accentSoft,
      fontSize: fontSize,
      fontWeight: FontWeight.w700,
      height: 1.6,
    );

    final regex = highlightRegex;
    if (regex == null) {
      return Text(text, style: baseStyle);
    }

    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final match in regex.allMatches(text)) {
      if (match.start > cursor) {
        spans.add(
          TextSpan(
            text: text.substring(cursor, match.start),
            style: baseStyle,
          ),
        );
      }
      spans.add(
        TextSpan(
          text: text.substring(match.start, match.end),
          style: highlightStyle,
        ),
      );
      cursor = match.end;
    }
    if (cursor < text.length) {
      spans.add(
        TextSpan(
          text: text.substring(cursor),
          style: baseStyle,
        ),
      );
    }

    return Text.rich(TextSpan(children: spans));
  }
}
