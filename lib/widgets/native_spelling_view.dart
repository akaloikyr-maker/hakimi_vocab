import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/user_data_models.dart';
import '../models/vocab_models.dart';
import '../services/study_engine.dart';
import '../theme/app_theme.dart';
import '../utils/app_haptics.dart';
import 'study_session_components.dart';
import 'word_detail_content.dart';

/// Synchronous hook allowing an owning engine (such as [OptionalSpellingEngine])
/// to perform evaluation when the user explicitly submits or taps "看答案".
typedef NativeSpellingEvaluateCallback = SpellingEvaluation Function(
  String userInput, {
  required bool isReveal,
});

/// Callback fired after the inline feedback state completes (auto-advance on
/// exact match, tap "记住了，继续" on tolerant match, or brief red flash on
/// mismatch before escalating to [WordDetailContent]).
typedef NativeSpellingFinishedCallback = void Function(
  String userInput,
  SpellingEvaluation evaluation,
);

/// Minimalist native-keyboard spelling view with exact letter underline slots:
/// - Zero scrambled letter tiles; uses the system keyboard via a borderless
///   synchronized [TextField] (`autofocus: true`, `autocorrect: false`,
///   `enableSuggestions: false`, `textCapitalization: TextCapitalization.none`).
/// - Left-top aligned core POS + Chinese meaning, single switchable phonetic
///   row, and exact letter slots (hyphens/spaces fixed in place).
/// - Evaluation is ONLY triggered when tapping `提交`, pressing keyboard Done,
///   or tapping `看答案`.
class NativeSpellingView extends StatefulWidget {
  const NativeSpellingView({
    super.key,
    required this.entry,
    required this.onFinishedFeedback,
    this.puzzle,
    this.accent = PronunciationAccent.us,
    this.onAccentChanged,
    this.onSpeak,
    this.onEvaluate,
    this.exactAdvanceDelay = const Duration(milliseconds: 520),
    this.mismatchDelay = const Duration(milliseconds: 280),
  });

  final WordEntry entry;
  final SpellingPuzzle? puzzle;
  final PronunciationAccent accent;
  final ValueChanged<PronunciationAccent>? onAccentChanged;
  final WordSpeakCallback? onSpeak;
  final NativeSpellingEvaluateCallback? onEvaluate;
  final NativeSpellingFinishedCallback onFinishedFeedback;
  final Duration exactAdvanceDelay;
  final Duration mismatchDelay;

  @override
  State<NativeSpellingView> createState() => _NativeSpellingViewState();
}

class _NativeSpellingViewState extends State<NativeSpellingView> {
  late SpellingPuzzle _puzzle;
  late List<String> _expectedLetters;
  late final TextEditingController _controller;
  late final FocusNode _focusNode;

  SpellingEvaluation? _evaluation;
  String _submittedInput = '';
  bool _finishedEmitted = false;
  Timer? _advanceTimer;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
    _focusNode = FocusNode();
    _initPuzzle();
  }

  @override
  void didUpdateWidget(covariant NativeSpellingView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entry.id != widget.entry.id ||
        oldWidget.entry.word != widget.entry.word ||
        oldWidget.puzzle != widget.puzzle) {
      _advanceTimer?.cancel();
      _initPuzzle();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_isLocked) {
          _requestKeyboardFocus();
        }
      });
    }
  }

  @override
  void dispose() {
    _advanceTimer?.cancel();
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _initPuzzle() {
    _puzzle = widget.puzzle ?? SpellingEvaluator.buildPuzzle(widget.entry.word);
    _expectedLetters = _puzzle.slots
        .where((s) => !s.isFixed)
        .map((s) => s.expectedChar)
        .toList(growable: false);
    _controller.clear();
    _evaluation = null;
    _submittedInput = '';
    _finishedEmitted = false;
  }

  bool get _isLocked => _evaluation != null;

  List<String> get _enteredLetters {
    final text = _controller.text;
    if (text.isEmpty) return const [];
    return List<String>.generate(
      text.length,
      (index) => text[index],
      growable: false,
    );
  }

  void _requestKeyboardFocus() {
    if (_isLocked) return;
    _focusNode.requestFocus();
    try {
      SystemChannels.textInput.invokeMethod<void>('TextInput.show');
    } catch (_) {
      // Safe no-op in headless test environments.
    }
  }

  void _handleInputChanged(String _) {
    if (!mounted) return;
    setState(() {});
  }

  void _handleHintFirstLetter() {
    if (_isLocked || _expectedLetters.isEmpty) return;
    AppHaptics.selectionClick();

    final current = _controller.text;
    var prefixLen = 0;
    while (prefixLen < current.length &&
        prefixLen < _expectedLetters.length &&
        current[prefixLen] == _expectedLetters[prefixLen]) {
      prefixLen++;
    }

    if (prefixLen >= _expectedLetters.length) {
      _requestKeyboardFocus();
      return;
    }

    final nextText = _expectedLetters.take(prefixLen + 1).join();
    _controller.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: nextText.length),
    );
    setState(() {});
    _requestKeyboardFocus();
  }

  void _handleSubmit() {
    if (_isLocked) return;
    final letters = _enteredLetters;
    if (letters.isEmpty) {
      _requestKeyboardFocus();
      return;
    }
    final assembled = _puzzle.assembleAnswer(letters);
    _evaluateAndPresentFeedback(assembled, isReveal: false);
  }

  void _handleRevealAnswer() {
    if (_isLocked) return;
    AppHaptics.lightImpact();
    _evaluateAndPresentFeedback('', isReveal: true);
  }

  void _evaluateAndPresentFeedback(
    String assembledInput, {
    required bool isReveal,
  }) {
    final evaluation = widget.onEvaluate != null
        ? widget.onEvaluate!(assembledInput, isReveal: isReveal)
        : SpellingEvaluator.evaluate(
            targetWord: widget.entry.word,
            userInput: isReveal ? '' : assembledInput,
          );

    _focusNode.unfocus();
    setState(() {
      _submittedInput = assembledInput;
      _evaluation = evaluation;
    });

    final resolved = resolveWordPhonetic(widget.entry, widget.accent);
    switch (evaluation.result) {
      case SpellingResult.exactMatch:
        AppHaptics.lightImpact();
        widget.onSpeak?.call(
          widget.entry.word,
          language: resolved.displayAccent.ttsLanguage,
        );
        _advanceTimer?.cancel();
        _advanceTimer = Timer(widget.exactAdvanceDelay, _emitFinishedOnce);
      case SpellingResult.tolerantMatch:
        AppHaptics.selectionClick();
        widget.onSpeak?.call(
          widget.entry.word,
          language: resolved.displayAccent.ttsLanguage,
        );
      case SpellingResult.mismatch:
        AppHaptics.mediumImpact();
        _advanceTimer?.cancel();
        _advanceTimer = Timer(widget.mismatchDelay, _emitFinishedOnce);
    }
  }

  void _emitFinishedOnce() {
    if (!mounted || _finishedEmitted || _evaluation == null) return;
    _finishedEmitted = true;
    _advanceTimer?.cancel();
    widget.onFinishedFeedback(_submittedInput, _evaluation!);
  }

  void _handleToggleAccentAndSpeak() {
    final nextAccent = widget.accent.toggled;
    widget.onAccentChanged?.call(nextAccent);
    final resolved = resolveWordPhonetic(widget.entry, nextAccent);
    widget.onSpeak?.call(
      widget.entry.word,
      language: resolved.displayAccent.ttsLanguage,
    );
  }

  void _handleSpeakCurrent() {
    final resolved = resolveWordPhonetic(widget.entry, widget.accent);
    widget.onSpeak?.call(
      widget.entry.word,
      language: resolved.displayAccent.ttsLanguage,
    );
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
    final resolved = resolveWordPhonetic(widget.entry, widget.accent);
    final evaluation = _evaluation;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final hasInput = _controller.text.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 16, 22, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                StudyDashedMeaningBlock(
                  key: const Key('spelling_meaning_text'),
                  entry: widget.entry,
                  maxLines: 3,
                  fontSize: 20,
                ),
                const SizedBox(height: 14),
                StudyPhoneticRow(
                  displayAccent: resolved.displayAccent,
                  phonetic: resolved.phonetic,
                  accentToggleKey: const Key('spelling_accent_toggle'),
                  speakKey: const Key('spelling_speak_btn'),
                  onToggleAccentAndSpeak: _handleToggleAccentAndSpeak,
                  onSpeak: _handleSpeakCurrent,
                ),
                const SizedBox(height: 36),
                _buildInteractiveSlotArea(evaluation),
                if (evaluation != null) ...[
                  const SizedBox(height: 24),
                  _buildFeedbackArea(evaluation),
                ],
              ],
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(22, 8, 22, 18 + bottomInset),
          child: _buildBottomControls(
            evaluation: evaluation,
            hasInput: hasInput,
          ),
        ),
      ],
    );
  }

  Widget _buildInteractiveSlotArea(SpellingEvaluation? evaluation) {
    return GestureDetector(
      key: const Key('spelling_slots_tap_area'),
      onTap: _requestKeyboardFocus,
      behavior: HitTestBehavior.opaque,
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          // Borderless transparent TextField synchronized with native IME.
          Positioned.fill(
            child: IgnorePointer(
              ignoring: _isLocked,
              child: Opacity(
                opacity: 0.0,
                child: TextField(
                  key: const Key('spelling_native_input'),
                  controller: _controller,
                  focusNode: _focusNode,
                  autofocus: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  enableInteractiveSelection: false,
                  showCursor: false,
                  spellCheckConfiguration:
                      const SpellCheckConfiguration.disabled(),
                  textCapitalization: TextCapitalization.none,
                  keyboardType: TextInputType.text,
                  textInputAction: TextInputAction.done,
                  inputFormatters: [
                    _AsciiLetterSlotsFormatter(
                      maxLength: _puzzle.editableLetterCount,
                    ),
                  ],
                  decoration: const InputDecoration.collapsed(hintText: ''),
                  style: const TextStyle(color: Colors.transparent),
                  onChanged: _handleInputChanged,
                  onSubmitted: (_) => _handleSubmit(),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: _buildSlotWrap(evaluation),
          ),
        ],
      ),
    );
  }

  Widget _buildSlotWrap(SpellingEvaluation? evaluation) {
    final letters = _enteredLetters;
    final slotWidgets = <Widget>[];
    var editableCursor = 0;

    final Color activeLineColor = switch (evaluation?.result) {
      SpellingResult.exactMatch => HakimiColors.successMint,
      SpellingResult.tolerantMatch => HakimiColors.warmAmber,
      SpellingResult.mismatch => studyErrorCoral,
      null => HakimiColors.softLavender.withValues(alpha: 0.78),
    };

    final Color letterColor = switch (evaluation?.result) {
      SpellingResult.exactMatch => HakimiColors.successMint,
      SpellingResult.tolerantMatch => HakimiColors.warmAmber,
      SpellingResult.mismatch => studyErrorCoral,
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
              height: 46,
              child: Center(
                child: Text(
                  isSpace ? ' ' : slot.expectedChar,
                  style: const TextStyle(
                    color: HakimiColors.textSecondary,
                    fontSize: 24,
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
      final hasLetter = currentEditableIdx < letters.length;
      final isCurrentCursor =
          !_isLocked && currentEditableIdx == letters.length;
      final displayChar = hasLetter ? letters[currentEditableIdx] : '';

      slotWidgets.add(
        Container(
          key: Key('spelling_slot_${slot.index}'),
          width: 28,
          height: 46,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: hasLetter
                    ? activeLineColor
                    : (isCurrentCursor
                        ? HakimiColors.primaryPurple
                        : Colors.white.withValues(alpha: 0.24)),
                width: hasLetter || isCurrentCursor ? 2.4 : 1.5,
              ),
            ),
          ),
          child: Text(
            displayChar,
            style: TextStyle(
              color: letterColor,
              fontSize: 25,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
            ),
          ),
        ),
      );
    }

    return Wrap(
      alignment: WrapAlignment.start,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 14,
      children: slotWidgets,
    );
  }

  Widget _buildFeedbackArea(SpellingEvaluation evaluation) {
    if (evaluation.isExact) {
      return GestureDetector(
        key: const Key('spelling_exact_banner'),
        onTap: _emitFinishedOnce,
        behavior: HitTestBehavior.opaque,
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.check_circle_rounded,
              size: 19,
              color: HakimiColors.successMint,
            ),
            SizedBox(width: 7),
            Text(
              '拼写正确',
              style: TextStyle(
                color: HakimiColors.successMint,
                fontSize: 15,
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
              fontSize: 23,
              fontWeight: highlighted ? FontWeight.w800 : FontWeight.w600,
              decoration:
                  highlighted ? TextDecoration.underline : TextDecoration.none,
              decorationColor: HakimiColors.warmAmber,
              decorationThickness: 2.2,
            ),
          ),
        );
      }

      return Column(
        key: const Key('spelling_tolerant_banner'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.auto_fix_high_rounded,
                size: 17,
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
          const SizedBox(height: 10),
          Text.rich(
            TextSpan(children: spans),
            key: const Key('spelling_tolerant_correct_word'),
          ),
          const SizedBox(height: 8),
          Text(
            _tolerantKindCaption(evaluation.errorKind),
            style: const TextStyle(
              color: HakimiColors.textSecondary,
              fontSize: 13,
            ),
          ),
        ],
      );
    }

    return const Row(
      key: Key('spelling_mismatch_banner'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.error_outline_rounded,
          size: 18,
          color: studyErrorCoral,
        ),
        SizedBox(width: 6),
        Text(
          '拼写有偏差，进入精解复盘',
          style: TextStyle(
            color: studyErrorCoral,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  Widget _buildBottomControls({
    required SpellingEvaluation? evaluation,
    required bool hasInput,
  }) {
    if (evaluation != null && evaluation.isTolerant) {
      return FilledButton(
        key: const Key('spelling_tolerant_continue_btn'),
        onPressed: _emitFinishedOnce,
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
      );
    }

    if (evaluation != null) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            TextButton.icon(
              key: const Key('spelling_hint_btn'),
              onPressed: _handleHintFirstLetter,
              style: TextButton.styleFrom(
                foregroundColor: HakimiColors.textSecondary,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              ),
              icon: const Icon(Icons.lightbulb_outline_rounded, size: 17),
              label: const Text(
                '提示首字母',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
              ),
            ),
            TextButton.icon(
              key: const Key('spelling_reveal_btn'),
              onPressed: _handleRevealAnswer,
              style: TextButton.styleFrom(
                foregroundColor: studyErrorCoral.withValues(alpha: 0.9),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              ),
              icon: const Icon(Icons.visibility_outlined, size: 17),
              label: const Text(
                '看答案',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        FilledButton(
          key: const Key('spelling_submit_btn'),
          onPressed: hasInput ? _handleSubmit : null,
          style: FilledButton.styleFrom(
            backgroundColor: HakimiColors.primaryPurple,
            disabledBackgroundColor:
                HakimiColors.surfaceCard.withValues(alpha: 0.65),
            foregroundColor: const Color(0xFF120C29),
            disabledForegroundColor: HakimiColors.textMuted,
            padding: const EdgeInsets.symmetric(vertical: 15),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
          child: const Text(
            '提交',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
            ),
          ),
        ),
      ],
    );
  }
}

/// Filters native IME input to lowercase ASCII letters capped at [maxLength].
class _AsciiLetterSlotsFormatter extends TextInputFormatter {
  const _AsciiLetterSlotsFormatter({required this.maxLength});

  final int maxLength;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final buffer = StringBuffer();
    final lower = newValue.text.toLowerCase();
    for (var i = 0; i < lower.length && buffer.length < maxLength; i++) {
      final unit = lower.codeUnitAt(i);
      if (unit >= 97 && unit <= 122) {
        buffer.writeCharCode(unit);
      }
    }
    final sanitized = buffer.toString();
    return TextEditingValue(
      text: sanitized,
      selection: TextSelection.collapsed(offset: sanitized.length),
    );
  }
}
