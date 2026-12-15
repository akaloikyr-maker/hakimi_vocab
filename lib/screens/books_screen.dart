import 'package:material_ui/material_ui.dart';

import '../models/vocab_models.dart';
import '../services/vocab_repository.dart';
import '../theme/app_theme.dart';

/// Displays all wordbooks stored in `vocab.db` (all 17 books) with category
/// filtering and one-tap switching of the active study wordbook.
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
  String _selectedBookId = '';
  String? _activeCategory;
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
      ]);
      if (!mounted) return;
      setState(() {
        _allBooks = results[0] as List<VocabBook>;
        _selectedBookId = results[1] as String;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  List<VocabBook> get _filteredBooks {
    if (_activeCategory == null) return _allBooks;
    return _allBooks
        .where((book) => book.category == _activeCategory)
        .toList(growable: false);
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
    final books = _filteredBooks;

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
        SizedBox(
          height: 40,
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
        const SizedBox(height: 12),
        Expanded(
          child: _loading
              ? const Center(
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: HakimiColors.primaryPurple,
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 124),
                  itemCount: books.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final book = books[index];
                    final isCurrent = book.id == _selectedBookId;
                    return StarryGlassCard(
                      key: Key('book_card_${book.id}'),
                      highlighted: isCurrent,
                      padding: const EdgeInsets.all(18),
                      borderRadius: 20,
                      onTap: () => _selectBook(book),
                      child: Row(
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
                                        borderRadius: BorderRadius.circular(8),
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
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: HakimiColors.primaryPurple
                                    .withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(99),
                                border: Border.all(
                                  color: HakimiColors.borderHighlight,
                                ),
                              ),
                              child: const Text(
                                '在学中',
                                style: TextStyle(
                                  color: HakimiColors.softLavender,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            )
                          else
                            Icon(
                              Icons.radio_button_unchecked_rounded,
                              size: 20,
                              color:
                                  HakimiColors.textMuted.withValues(alpha: 0.7),
                            ),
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
