import '../models/vocab_models.dart';

/// Detail-view state shown after each answer inside [FocusedDrillEngine].
class FocusedDrillDetailState {
  const FocusedDrillDetailState({
    required this.word,
    required this.passed,
    required this.reinsertedToTail,
    required this.remainingInQueue,
  });

  final WordEntry word;
  final bool passed;
  final bool reinsertedToTail;
  final int remainingInQueue;
}

/// Pure-Dart queue state machine for independent focused word drills
/// ("星标生词突击" / "顽固错词突击"):
/// - Takes at most [maxBatchSize] (default `20`) words per session.
/// - Correct answer removes the word from the active queue.
/// - Wrong / reveal-answer re-inserts the word at the tail of the queue for
///   immediate same-session reinforcement.
/// - Strictly stateless with respect to daily Learn/Review session snapshots
///   and spaced-repetition quotas.
class FocusedDrillEngine {
  FocusedDrillEngine({
    required Iterable<WordEntry> words,
    this.maxBatchSize = defaultMaxBatchSize,
  })  : assert(maxBatchSize > 0),
        _queue = _deduplicateAndLimit(words, maxBatchSize) {
    _totalInitialWords = _queue.length;
  }

  static const int defaultMaxBatchSize = 20;

  final int maxBatchSize;
  final List<WordEntry> _queue;
  late final int _totalInitialWords;

  final List<WordEntry> _clearedWords = <WordEntry>[];
  final Set<int> _mistakeWordIds = <int>{};
  int _totalWrongAttempts = 0;
  FocusedDrillDetailState? _activeDetail;

  static List<WordEntry> _deduplicateAndLimit(
    Iterable<WordEntry> words,
    int limit,
  ) {
    final result = <WordEntry>[];
    final seenIds = <int>{};
    for (final word in words) {
      if (seenIds.add(word.id)) {
        result.add(word);
        if (result.length >= limit) break;
      }
    }
    return result;
  }

  int get totalInitialWords => _totalInitialWords;

  WordEntry? get currentWord => _queue.isEmpty ? null : _queue.first;

  List<WordEntry> get pendingQueue => List<WordEntry>.unmodifiable(_queue);

  List<WordEntry> get clearedWords => List<WordEntry>.unmodifiable(_clearedWords);

  Set<int> get mistakeWordIds => Set<int>.unmodifiable(_mistakeWordIds);

  int get clearedCount => _clearedWords.length;

  int get remainingCount => _queue.length;

  int get totalWrongAttempts => _totalWrongAttempts;

  bool get showingDetail => _activeDetail != null;

  FocusedDrillDetailState? get activeDetail => _activeDetail;

  bool get isFinished => _queue.isEmpty && !showingDetail;

  /// Submits the answer for [currentWord]:
  /// - If [isCorrect] is `true`, pops the word permanently from the queue and
  ///   records it in [clearedWords].
  /// - If [isCorrect] is `false`, moves the word to the tail of the queue so
  ///   the learner must conquer it before finishing the batch.
  FocusedDrillDetailState submitAnswer({required bool isCorrect}) {
    if (_activeDetail != null) {
      throw StateError('Cannot submit answer while detail view is active.');
    }
    if (_queue.isEmpty) {
      throw StateError('Focused drill queue is already empty.');
    }

    final word = _queue.removeAt(0);
    if (isCorrect) {
      _clearedWords.add(word);
    } else {
      _totalWrongAttempts++;
      _mistakeWordIds.add(word.id);
      _queue.add(word);
    }

    final detail = FocusedDrillDetailState(
      word: word,
      passed: isCorrect,
      reinsertedToTail: !isCorrect,
      remainingInQueue: _queue.length,
    );
    _activeDetail = detail;
    return detail;
  }

  /// Dismisses the detail view and reveals the next queued card (or finishes
  /// the drill when the queue is empty).
  void advanceFromDetail() {
    _activeDetail = null;
  }
}
