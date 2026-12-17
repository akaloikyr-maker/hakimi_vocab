import 'package:material_ui/material_ui.dart';

import '../models/user_data_models.dart';
import '../models/vocab_models.dart';
import '../services/vocab_repository.dart';
import '../theme/app_theme.dart';

const Map<String, int> _highToLowIdPriority = {
  'cet46_core': 10,
  'ky': 20,
  'cet6': 30,
  'cet4': 40,
  'ielts': 50,
  'toefl': 60,
  'gre': 70,
  'sat': 75,
  'gmat': 76,
  'tem8': 77,
  'tem4': 78,
  'bec': 79,
  'gk': 100,
  'zk': 110,
};

int _highToLowRank(VocabBook book) {
  final exact = _highToLowIdPriority[book.id];
  if (exact != null) return exact;
  return switch (book.category) {
    'grad' => 25,
    'college' => 45,
    'abroad' => 80,
    'high' => 105,
    'middle' => 115,
    'primary' => 200,
    _ => 150,
  };
}

/// Sorts [books] according to [sortMode] while ALWAYS pinning the currently
/// active wordbook ([selectedBookId]) to index 0 whenever present.
List<VocabBook> sortVocabBooks({
  required List<VocabBook> books,
  required String selectedBookId,
  required BookSortMode sortMode,
  required Map<String, BookProgressStats> progressByBookId,
}) {
  final sorted = List<VocabBook>.of(books);
  sorted.sort((a, b) {
    final aCurrent = a.id == selectedBookId;
    final bCurrent = b.id == selectedBookId;
    if (aCurrent != bCurrent) {
      return aCurrent ? -1 : 1;
    }

    switch (sortMode) {
      case BookSortMode.highToLow:
        final rankCmp = _highToLowRank(a).compareTo(_highToLowRank(b));
        if (rankCmp != 0) return rankCmp;
        return a.sortOrder.compareTo(b.sortOrder);

      case BookSortMode.lowToHigh:
        final orderCmp = a.sortOrder.compareTo(b.sortOrder);
        if (orderCmp != 0) return orderCmp;
        return a.id.compareTo(b.id);

      case BookSortMode.wordCountDesc:
        final countCmp = b.wordCount.compareTo(a.wordCount);
        if (countCmp != 0) return countCmp;
        return a.sortOrder.compareTo(b.sortOrder);

      case BookSortMode.progressDesc:
        final aStats = progressByBookId[a.id];
        final bStats = progressByBookId[b.id];
        final aLearned = aStats?.learnedCount ?? 0;
        final bLearned = bStats?.learnedCount ?? 0;
        final learnedCmp = bLearned.compareTo(aLearned);
        if (learnedCmp != 0) return learnedCmp;
        final aRatio = aStats?.learnedRatio ?? 0.0;
        final bRatio = bStats?.learnedRatio ?? 0.0;
        final ratioCmp = bRatio.compareTo(aRatio);
        if (ratioCmp != 0) return ratioCmp;
        final rankCmp = _highToLowRank(a).compareTo(_highToLowRank(b));
        if (rankCmp != 0) return rankCmp;
        return a.sortOrder.compareTo(b.sortOrder);
    }
  });
  return sorted;
}

/// Displays all wordbooks stored in `vocab.db` with category filtering,
/// persistent 4-mode sorting, active-book top pinning, and one-tap switching.
class BooksScreen extends StatefulWidget {
  const BooksScreen({
    super.key,
    required this.repository,
    required this.refreshTick,
    required this.onBookSelected,
  });

  final VocabRepository repository;
  final int refreshTick;
  final ValueChanged<VocabBook> onBookSelected;

  @override
  State<BooksScreen> createState() => _BooksScreenState();
}

class _BooksScreenState extends State<BooksScreen> {
  static const List<(String?, String)> _categories = [
    (null, '全部'),
    ('college', '大学四六级'),
    ('grad', '考研'),
    ('abroad', '出国留学'),
    ('high', '高考'),
    ('middle', '中考'),
    ('primary', '小学人教'),
  ];

  List<VocabBook> _allBooks = const [];
  Map<String, BookProgressStats> _progressByBookId = const {};
  String _selectedBookId = '';
  String? _activeCategory;
  BookSortMode _sortMode = UserPreferences.defaultBookSortMode;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadBooks();
  }

  @override
  void didUpdateWidget(covariant BooksScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshTick != oldWidget.refreshTick) {
      _loadBooks(silent: true);
    }
  }

  Future<void> _loadBooks({bool silent = false}) async {
    if (!silent && mounted) {
      setState(() => _loading = true);
    }
    try {
      final results = await Future.wait<Object?>([
        widget.repository.getAllBooks(),
        widget.repository.getSelectedBookId(),
        widget.repository.getBookSortMode(),
        widget.repository.getAllBookProgressStats(),
      ]);
      if (!mounted) return;
      setState(() {
        _allBooks = results[0] as List<VocabBook>;
        _selectedBookId = results[1] as String;
        _sortMode = results[2] as BookSortMode;
        _progressByBookId = results[3] as Map<String, BookProgressStats>;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  List<VocabBook> get _visibleBooks {
    final filtered = _activeCategory == null
        ? _allBooks
        : _allBooks
            .where((book) => book.category == _activeCategory)
            .toList(growable: false);
    return sortVocabBooks(
      books: filtered,
      selectedBookId: _selectedBookId,
      sortMode: _sortMode,
      progressByBookId: _progressByBookId,
    );
  }

  String _categoryLabel(String category) {
    return switch (category) {
      'primary' => '小学',
      'middle' => '中考',
      'high' => '高考',
      'college' => '大学四六级',
      'grad' => '考研',
      'abroad' => '出国留学',
      _ => category,
    };
  }

  Future<void> _selectSortMode(BookSortMode mode) async {
    if (_sortMode == mode) return;
    setState(() {
      _sortMode = mode;
    });
    await widget.repository.updateBookSortMode(mode);
  }

  Future<void> _selectBook(VocabBook book) async {
    if (book.id == _selectedBookId) return;
    await widget.repository.selectBook(book.id);
    if (!mounted) return;
    setState(() {
      _selectedBookId = book.id;
    });
    widget.onBookSelected(book);

    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        duration: const Duration(milliseconds: 1500),
        content: Text('已切换当前词书：${book.name}'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final books = _visibleBooks;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
          child: Row(
            children: [
              const Text(
                '词书星图',
                style: TextStyle(
                  color: HakimiColors.textPrimary,
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '共 ${_allBooks.length} 本离线词书',
                style: const TextStyle(
                  color: HakimiColors.textMuted,
                  fontSize: 12.5,
                ),
              ),
            ],
          ),
        ),
        // Category filter row.
        SizedBox(
          height: 38,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: _categories.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final (code, label) = _categories[index];
              final isSelected = _activeCategory == code;
              return ChoiceChip(
                label: Text(label),
                selected: isSelected,
                showCheckmark: false,
                onSelected: (_) {
                  setState(() {
                    _activeCategory = code;
                  });
                },
                labelStyle: TextStyle(
                  color: isSelected
                      ? HakimiColors.textPrimary
                      : HakimiColors.textSecondary,
                  fontSize: 12.5,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                ),
                backgroundColor:
                    HakimiColors.surfaceCard.withValues(alpha: 0.72),
                selectedColor:
                    HakimiColors.primaryPurple.withValues(alpha: 0.24),
                side: BorderSide(
                  color: isSelected
                      ? HakimiColors.borderHighlight
                      : HakimiColors.borderSubtle,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(99),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        // Compact horizontal sort control (4 persistent modes).
        SizedBox(
          height: 32,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: BookSortMode.values.length + 1,
            separatorBuilder: (_, _) => const SizedBox(width: 7),
            itemBuilder: (context, index) {
              if (index == 0) {
                return const Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.sort_rounded,
                        size: 14,
                        color: HakimiColors.textMuted,
                      ),
                      SizedBox(width: 4),
                      Text(
                        '排序',
                        style: TextStyle(
                          color: HakimiColors.textMuted,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                );
              }
              final mode = BookSortMode.values[index - 1];
              final selected = _sortMode == mode;
              return GestureDetector(
                key: Key('book_sort_${mode.storageKey}'),
                onTap: () => _selectSortMode(mode),
                behavior: HitTestBehavior.opaque,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? HakimiColors.starCyan.withValues(alpha: 0.16)
                        : HakimiColors.bgDeep.withValues(alpha: 0.68),
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(
                      color: selected
                          ? HakimiColors.starCyan.withValues(alpha: 0.48)
                          : HakimiColors.borderSubtle,
                      width: 0.9,
                    ),
                  ),
                  child: Center(
                    child: Text(
                      mode.label,
                      style: TextStyle(
                        color: selected
                            ? HakimiColors.starCyan
                            : HakimiColors.textSecondary,
                        fontSize: 11.5,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: _loading
              ? const Center(
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: HakimiColors.primaryPurple,
                  ),
                )
              : ListView.separated(
                  key: const Key('books_list_view'),
                  padding: EdgeInsets.fromLTRB(20, 4, 20, 148 + bottomInset),
                  itemCount: books.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final book = books[index];
                    final isCurrent = book.id == _selectedBookId;
                    final stats = _progressByBookId[book.id];
                    final learnedCount = stats?.learnedCount ?? 0;
                    final progressRatio =
                        (stats?.learnedRatio ?? 0.0).clamp(0.0, 1.0);

                    return StarryGlassCard(
                      key: Key('book_card_${book.id}'),
                      highlighted: isCurrent,
                      padding: const EdgeInsets.all(18),
                      borderRadius: 20,
                      onTap: () => _selectBook(book),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2.5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: HakimiColors.bgDeep
                                                .withValues(alpha: 0.8),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            border: Border.all(
                                              color: HakimiColors.borderSubtle,
                                            ),
                                          ),
                                          child: Text(
                                            _categoryLabel(book.category),
                                            style: const TextStyle(
                                              color: HakimiColors.softLavender,
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          '${book.wordCount} 词',
                                          style: const TextStyle(
                                            color: HakimiColors.textMuted,
                                            fontSize: 12,
                                          ),
                                        ),
                                        if (learnedCount > 0) ...[
                                          const SizedBox(width: 8),
                                          Text(
                                            '· 已学 $learnedCount 词',
                                            style: const TextStyle(
                                              color: HakimiColors.starCyan,
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      book.name,
                                      style: const TextStyle(
                                        color: HakimiColors.textPrimary,
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    if (book.description.isNotEmpty) ...[
                                      const SizedBox(height: 5),
                                      Text(
                                        book.description,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: HakimiColors.textSecondary,
                                          fontSize: 12.5,
                                          height: 1.4,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              if (isCurrent)
                                Container(
                                  key: Key('book_current_badge_${book.id}'),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: HakimiColors.primaryPurple
                                        .withValues(alpha: 0.22),
                                    borderRadius: BorderRadius.circular(99),
                                    border: Border.all(
                                      color: HakimiColors.borderHighlight,
                                    ),
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.auto_awesome_rounded,
                                        size: 11,
                                        color: HakimiColors.softLavender,
                                      ),
                                      SizedBox(width: 4),
                                      Text(
                                        '当前在学',
                                        style: TextStyle(
                                          color: HakimiColors.softLavender,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              else
                                Icon(
                                  Icons.radio_button_unchecked_rounded,
                                  size: 20,
                                  color: HakimiColors.textMuted
                                      .withValues(alpha: 0.7),
                                ),
                            ],
                          ),
                          if (learnedCount > 0) ...[
                            const SizedBox(height: 10),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(99),
                              child: LinearProgressIndicator(
                                value: progressRatio,
                                minHeight: 3,
                                backgroundColor:
                                    HakimiColors.bgVoid.withValues(alpha: 0.7),
                                valueColor: const AlwaysStoppedAnimation<Color>(
                                  HakimiColors.starCyan,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
