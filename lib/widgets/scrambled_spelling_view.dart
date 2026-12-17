import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/user_data_models.dart';
import '../models/vocab_models.dart';
import '../services/study_engine.dart';
import '../theme/app_theme.dart';
import 'word_detail_content.dart';

/// Callback fired once a spelling attempt finishes feedback and is ready to
/// advance the active session engine.
typedef SpellingCompletedCallback = void Function(
  String userInput,
  SpellingEvaluation evaluation,
);

/// Minimalist, distraction-free scrambled-letter spelling widget shared by:
/// - New-word Stage 3 (`LearnScreen`)
/// - Post-forget / post-vague in-session spelling reinforcement (`ReviewScreen`)
///
/// Visual rules:
/// - Directly rendered onto the starry backdrop with zero box-in-box nesting.
/// - Non-letter punctuation/spaces in [SpellingPuzzle.slots] stay fixed in place.
/// - Integrates [SpellingEvaluator] 1-edit tolerance (`exactMatch` -> gentle
///   green advance, `tolerantMatch` -> soft amber highlight + single continue
///   button, `mismatch` -> red tint then escalate to minimal explanation card).
class ScrambledSpellingView extends StatefulWidget {
  const ScrambledSpellingView({
    super.key,
    required this.entry,
    required this.onCompleted,
    this.accent = PronunciationAccent.us,
    this.onSpeak,
    this.badgeText,
    this.random,
    this.exactAdvanceDelay = const Duration(milliseconds: 620),
    this.mismatchDelay = const Duration(milliseconds: 300),
  });

  final WordEntry entry;
  final SpellingCompletedCallback onCompleted;
  final PronunciationAccent accent;
  final WordSpeakCallback? onSpeak;

  /// Optional subtle top caption (e.g. `'拼写加固'` during Review sessions).
  final String? badgeText;

  /// Optional RNG for deterministic scrambled tiles in unit/widget tests.
  final math.Random? random;

  final Duration exactAdvanceDelay;
  final Duration mismatchDelay;

  @override
  State<ScrambledSpellingView> createState() => _ScrambledSpellingViewState();
}

class _ScrambledSpellingViewState extends State<ScrambledSpellingView> {
  static const Color _errorCoral = Color(0xFFF87171);

  late SpellingPuzzle _puzzle;
  late List<String> _expectedLetters;
  final List<int> _selectedTileIds = <int>[];

  SpellingEvaluation? _evaluation;
  String _submittedInput = '';
  bool _completedEmitted = false;
  Timer? _advanceTimer;

  @override
  void initState() {
    super.initState();
    _initPuzzle();
  }

  @override
  void didUpdateWidget(covariant ScrambledSpellingView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entry.id != widget.entry.id ||
        oldWidget.entry.word != widget.entry.word) {
      _advanceTimer?.cancel();
      _initPuzzle();
    }
  }

  @override
  void dispose() {
    _advanceTimer?.cancel();
    super.dispose();
  }

  void _initPuzzle() {
    _puzzle = SpellingEvaluator.buildPuzzle(
      widget.entry.word,
      random: widget.random,
    );
    _expectedLetters = _puzzle.slots
        .where((s) => !s.isFixed)
        .map((s) => s.expectedChar)
        .toList(growable: false);
    _selectedTileIds.clear();
    _evaluation = null;
    _submittedInput = '';
    _completedEmitted = false;
  }

  bool get _isLocked => _evaluation != null;

  String _letterForTileId(int id) {
    for (final tile in _puzzle.scrambledTiles) {
      if (tile.id == id) return tile.letter;
    }
    return '';
  }

  List<String> get _enteredLetters => _selectedTileIds
      .map(_letterForTileId)
      .where((l) => l.isNotEmpty)
      .toList(growable: false);

  void _handleTileTap(SpellingTile tile) {
    if (_isLocked) return;
    if (_selectedTileIds.contains(tile.id)) return;
    if (_selectedTileIds.length >= _puzzle.editableLetterCount) return;

    HapticFeedback.selectionClick();
    setState(() {
      _selectedTileIds.add(tile.id);
    });

    if (_selectedTileIds.length == _puzzle.editableLetterCount) {
      _evaluateInput(_puzzle.assembleAnswer(_enteredLetters));
    }
  }

  void _handleFilledSlotTap(int editableIdx) {
    if (_isLocked) return;
    if (editableIdx < 0 || editableIdx >= _selectedTileIds.length) return;
    HapticFeedback.selectionClick();
    setState(() {
      _selectedTileIds.removeAt(editableIdx);
    });
  }

  void _handleBackspace() {
    if (_isLocked || _selectedTileIds.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() {
      _selectedTileIds.removeLast();
    });
  }

  void _handleClear() {
    if (_isLocked || _selectedTileIds.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() {
      _selectedTileIds.clear();
    });
  }

  void _handleHint() {
    if (_isLocked || _expectedLetters.isEmpty) return;
    HapticFeedback.selectionClick();

    // Find the first mismatch or empty editable slot and place the right tile.
    var divergeIndex = 0;
    while (divergeIndex < _selectedTileIds.length &&
        divergeIndex < _expectedLetters.length &&
        _letterForTileId(_selectedTileIds[divergeIndex]) ==
            _expectedLetters[divergeIndex]) {
      divergeIndex++;
    }

    if (divergeIndex >= _expectedLetters.length) return;

    setState(() {
      if (divergeIndex < _selectedTileIds.length) {
        _selectedTileIds.removeRange(divergeIndex, _selectedTileIds.length);
      }
      final neededLetter = _expectedLetters[divergeIndex];
      final candidate = _puzzle.scrambledTiles.firstWhere(
        (t) =>
            t.letter == neededLetter && !_selectedTileIds.contains(t.id),
      );
      _selectedTileIds.add(candidate.id);
    });

    if (_selectedTileIds.length == _puzzle.editableLetterCount) {
      _evaluateInput(_puzzle.assembleAnswer(_enteredLetters));
    }
  }

  void _handleRevealAnswer() {
    if (_isLocked) return;
    HapticFeedback.lightImpact();
    _evaluateInput('');
  }

  void _handleManualSubmit() {
    if (_isLocked || _selectedTileIds.isEmpty) return;
    _evaluateInput(_puzzle.assembleAnswer(_enteredLetters));
  }

  void _evaluateInput(String userInput) {
    final evaluation = SpellingEvaluator.evaluate(
      targetWord: widget.entry.word,
      userInput: userInput,
    );

    setState(() {
      _submittedInput = userInput;
      _evaluation = evaluation;
    });

    switch (evaluation.result) {
      case SpellingResult.exactMatch:
        HapticFeedback.lightImpact();
        widget.onSpeak?.call(
          widget.entry.word,
          language: widget.accent.ttsLanguage,
        );
        _advanceTimer?.cancel();
        _advanceTimer = Timer(widget.exactAdvanceDelay, _emitCompletedOnce);
      case SpellingResult.tolerantMatch:
        HapticFeedback.selectionClick();
        widget.onSpeak?.call(
          widget.entry.word,
          language: widget.accent.ttsLanguage,
        );
      case SpellingResult.mismatch:
        HapticFeedback.mediumImpact();
        _advanceTimer?.cancel();
        _advanceTimer = Timer(widget.mismatchDelay, _emitCompletedOnce);
    }
  }

  void _emitCompletedOnce() {
    if (!mounted || _completedEmitted || _evaluation == null) return;
    _completedEmitted = true;
    _advanceTimer?.cancel();
    widget.onCompleted(_submittedInput, _evaluation!);
  }

  String _coreMeaningText() {
    final raw = widget.entry.normalizedTranslation;
    if (raw.isEmpty) {
      return widget.entry.briefTranslation;
    }
    final lines = raw
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .take(2)
        .toList(growable: false);
    return lines.isEmpty ? widget.entry.briefTranslation : lines.join('\n');
  }

  String _tolerantKindCaption(SpellingErrorKind kind) {
    return switch (kind) {
      SpellingErrorKind.transposition => '有 1 处相邻字母颠倒，本次算通过',
      SpellingErrorKind.substitution => '有 1 处字母小偏差，本次算通过',
      SpellingErrorKind.omission => '漏了 1 个字母，本次算通过',
      SpellingErrorKind.insertion => '多了 1 个字母，本次算通过',
      _ => '仅 1 处小笔误，本次算通过',
    };
  }

  @override
  Widget build(BuildContext context) {
    final meaning = _coreMeaningText();
    final evaluation = _evaluation;

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 8, 22, 24),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: math.max(0, constraints.maxHeight - 32),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    if (widget.badgeText != null &&
                        widget.badgeText!.trim().isNotEmpty) ...[
                      Text(
                        widget.badgeText!,
                        key: const Key('spelling_badge_text'),
                        style: TextStyle(
                          color: HakimiColors.starCyan.withValues(alpha: 0.9),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1.0,
                        ),
                      ),
                      const SizedBox(height: 10),
                    ] else
                      const SizedBox(height: 12),
                    Text(
                      meaning,
                      key: const Key('spelling_meaning_text'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: HakimiColors.textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                        height: 1.5,
                      ),
                    ),
                    if (widget.onSpeak != null) ...[
                      const SizedBox(height: 10),
                      TextButton.icon(
                        key: const Key('spelling_speak_btn'),
                        onPressed: () => widget.onSpeak!(
                          widget.entry.word,
                          language: widget.accent.ttsLanguage,
                        ),
                        style: TextButton.styleFrom(
                          foregroundColor:
                              HakimiColors.softLavender.withValues(alpha: 0.85),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        icon: const Icon(Icons.volume_up_rounded, size: 17),
                        label: Text(
                          '听发音 (${widget.accent.shortLabel})',
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                    ],
                    const SizedBox(height: 36),
                    _buildSlotRow(evaluation),
                    const SizedBox(height: 22),
                    if (evaluation != null) _buildFeedbackArea(evaluation),
                  ],
                ),
                const SizedBox(height: 28),
                if (evaluation == null || evaluation.isMismatch)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildTilePool(),
                      const SizedBox(height: 20),
                      _buildUtilityRow(),
                    ],
                  )
                else if (evaluation.isTolerant)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: FilledButton(
                      key: const Key('spelling_tolerant_continue_btn'),
                      onPressed: _emitCompletedOnce,
                      style: FilledButton.styleFrom(
                        backgroundColor: HakimiColors.warmAmber,
                        foregroundColor: const Color(0xFF1A1305),
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      child: const Text(
                        '记住了，继续',
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSlotRow(SpellingEvaluation? evaluation) {
    final slotWidgets = <Widget>[];
    var editableCursor = 0;

    final Color activeLineColor = switch (evaluation?.result) {
      SpellingResult.exactMatch => HakimiColors.successMint,
      SpellingResult.tolerantMatch => HakimiColors.warmAmber,
      SpellingResult.mismatch => _errorCoral,
      null => HakimiColors.softLavender.withValues(alpha: 0.72),
    };

    final Color letterColor = switch (evaluation?.result) {
      SpellingResult.exactMatch => HakimiColors.successMint,
      SpellingResult.tolerantMatch => HakimiColors.warmAmber,
      SpellingResult.mismatch => _errorCoral,
      null => HakimiColors.textPrimary,
    };

    for (final slot in _puzzle.slots) {
      if (slot.isFixed) {
        final isSpace = slot.expectedChar.trim().isEmpty;
        slotWidgets.add(
          Padding(
            key: Key('spelling_slot_${slot.index}'),
            padding: EdgeInsets.symmetric(horizontal: isSpace ? 8 : 3),
            child: SizedBox(
              height: 44,
              child: Center(
                child: Text(
                  isSpace ? ' ' : slot.expectedChar,
                  style: const TextStyle(
                    color: HakimiColors.textSecondary,
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        );
        continue;
      }

      final currentEditableIdx = editableCursor++;
      final hasLetter = currentEditableIdx < _selectedTileIds.length;
      final isCurrentCursor =
          !_isLocked && currentEditableIdx == _selectedTileIds.length;
      final displayChar =
          hasLetter ? _letterForTileId(_selectedTileIds[currentEditableIdx]) : '';

      slotWidgets.add(
        GestureDetector(
          key: Key('spelling_slot_${slot.index}'),
          onTap: hasLetter ? () => _handleFilledSlotTap(currentEditableIdx) : null,
          behavior: HitTestBehavior.opaque,
          child: Container(
            width: 30,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: hasLetter
                      ? activeLineColor
                      : (isCurrentCursor
                          ? HakimiColors.primaryPurple
                          : Colors.white.withValues(alpha: 0.22)),
                  width: hasLetter || isCurrentCursor ? 2.2 : 1.4,
                ),
              ),
            ),
            child: Text(
              displayChar,
              style: TextStyle(
                color: letterColor,
                fontSize: 24,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
              ),
            ),
          ),
        ),
      );
    }

    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 7,
      runSpacing: 12,
      children: slotWidgets,
    );
  }

  Widget _buildFeedbackArea(SpellingEvaluation evaluation) {
    if (evaluation.isExact) {
      return GestureDetector(
        key: const Key('spelling_exact_banner'),
        onTap: _emitCompletedOnce,
        behavior: HitTestBehavior.opaque,
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.check_circle_rounded,
              size: 18,
              color: HakimiColors.successMint,
            ),
            SizedBox(width: 6),
            Text(
              '拼写正确',
              style: TextStyle(
                color: HakimiColors.successMint,
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );
    }

    if (evaluation.isTolerant) {
      final highlightSet = evaluation.highlightIndices.toSet();
      final spans = <InlineSpan>[];
      final target = widget.entry.word.trim();
      var letterIdx = 0;
      for (var i = 0; i < target.length; i++) {
        final ch = target[i];
        final unit = ch.codeUnitAt(0);
        final isAsciiLetter =
            (unit >= 65 && unit <= 90) || (unit >= 97 && unit <= 122);
        final highlighted = isAsciiLetter && highlightSet.contains(letterIdx);
        if (isAsciiLetter) {
          letterIdx++;
        }
        spans.add(
          TextSpan(
            text: ch,
            style: TextStyle(
              color: highlighted
                  ? HakimiColors.warmAmber
                  : HakimiColors.textPrimary,
              fontSize: 20,
              fontWeight: highlighted ? FontWeight.w800 : FontWeight.w600,
              decoration:
                  highlighted ? TextDecoration.underline : TextDecoration.none,
              decorationColor: HakimiColors.warmAmber,
              decorationThickness: 2.0,
            ),
          ),
        );
      }

      return Column(
        key: const Key('spelling_tolerant_banner'),
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.auto_fix_high_rounded,
                size: 16,
                color: HakimiColors.warmAmber,
              ),
              const SizedBox(width: 6),
              Text(
                '差一点点 · 正确拼写',
                style: TextStyle(
                  color: HakimiColors.warmAmber.withValues(alpha: 0.95),
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text.rich(
            TextSpan(children: spans),
            key: const Key('spelling_tolerant_correct_word'),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          Text(
            _tolerantKindCaption(evaluation.errorKind),
            style: const TextStyle(
              color: HakimiColors.textSecondary,
              fontSize: 12.5,
            ),
          ),
        ],
      );
    }

    return const Row(
      key: Key('spelling_mismatch_banner'),
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(
          Icons.error_outline_rounded,
          size: 17,
          color: _errorCoral,
        ),
        SizedBox(width: 6),
        Text(
          '拼写有偏差，来看看精解',
          style: TextStyle(
            color: _errorCoral,
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  Widget _buildTilePool() {
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final tile in _puzzle.scrambledTiles)
          _SpellingLetterTile(
            key: Key('spelling_tile_${tile.id}'),
            letter: tile.letter,
            used: _selectedTileIds.contains(tile.id),
            disabled: _isLocked,
            onTap: () => _handleTileTap(tile),
          ),
      ],
    );
  }

  Widget _buildUtilityRow() {
    final hasInput = _selectedTileIds.isNotEmpty;

    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: [
        _FlatUtilityButton(
          key: const Key('spelling_backspace_btn'),
          icon: Icons.backspace_outlined,
          label: '退格',
          enabled: !_isLocked && hasInput,
          onTap: _handleBackspace,
        ),
        _FlatUtilityButton(
          key: const Key('spelling_clear_btn'),
          icon: Icons.refresh_rounded,
          label: '清空',
          enabled: !_isLocked && hasInput,
          onTap: _handleClear,
        ),
        _FlatUtilityButton(
          key: const Key('spelling_hint_btn'),
          icon: Icons.lightbulb_outline_rounded,
          label: '提示',
          enabled: !_isLocked,
          onTap: _handleHint,
        ),
        if (hasInput && _selectedTileIds.length < _puzzle.editableLetterCount)
          _FlatUtilityButton(
            key: const Key('spelling_submit_btn'),
            icon: Icons.check_rounded,
            label: '提交',
            enabled: !_isLocked,
            accentColor: HakimiColors.softLavender,
            onTap: _handleManualSubmit,
          ),
        _FlatUtilityButton(
          key: const Key('spelling_reveal_btn'),
          icon: Icons.visibility_outlined,
          label: '看答案',
          enabled: !_isLocked,
          onTap: _handleRevealAnswer,
        ),
      ],
    );
  }
}

class _SpellingLetterTile extends StatelessWidget {
  const _SpellingLetterTile({
    super.key,
    required this.letter,
    required this.used,
    required this.disabled,
    required this.onTap,
  });

  final String letter;
  final bool used;
  final bool disabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final inactive = used || disabled;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: inactive ? null : onTap,
        borderRadius: BorderRadius.circular(13),
        splashColor: HakimiColors.primaryPurple.withValues(alpha: 0.2),
        child: Ink(
          width: 46,
          height: 48,
          decoration: BoxDecoration(
            color: used
                ? HakimiColors.bgDeep.withValues(alpha: 0.35)
                : HakimiColors.surfaceCard.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: used
                  ? Colors.white.withValues(alpha: 0.04)
                  : Colors.white.withValues(alpha: 0.09),
              width: 0.9,
            ),
          ),
          child: Center(
            child: Text(
              letter,
              style: TextStyle(
                color: used
                    ? HakimiColors.textMuted.withValues(alpha: 0.28)
                    : HakimiColors.textPrimary,
                fontSize: 20,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FlatUtilityButton extends StatelessWidget {
  const _FlatUtilityButton({
    super.key,
    required this.icon,
    required this.label,
    required this.enabled,
    required this.onTap,
    this.accentColor,
  });

  final IconData icon;
  final String label;
  final bool enabled;
  final VoidCallback onTap;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final color = enabled
        ? (accentColor ?? HakimiColors.textSecondary)
        : HakimiColors.textMuted.withValues(alpha: 0.42);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15.5, color: color),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
