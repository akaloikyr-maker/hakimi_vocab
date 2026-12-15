import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/vocab_models.dart';
import '../services/tts_service.dart';
import '../services/vocab_repository.dart';
import '../theme/app_theme.dart';

/// Presents the pull-down offline instant dictionary sheet with a smooth
/// top-anchored slide transition and auto-focused search input.
Future<void> showOfflineDictSheet(
  BuildContext context, {
  required VocabRepository repository,
  Future<void> Function(String word)? onSpeak,
  VoidCallback? onNotebookChanged,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭离线词典',
    barrierColor: Colors.black.withValues(alpha: 0.64),
    transitionDuration: const Duration(milliseconds: 280),
    pageBuilder: (context, animation, secondaryAnimation) {
      return OfflineDictSheet(
        repository: repository,
        onSpeak: onSpeak,
        onNotebookChanged: onNotebookChanged,
      );
    },
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, -1),
          end: Offset.zero,
        ).animate(curved),
        child: FadeTransition(
          opacity: Tween<double>(begin: 0.4, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// Offline instant dictionary panel backed by `vocab.db` -> `words` and
/// `user_data.db` notebook toggling.
class OfflineDictSheet extends StatefulWidget {
  const OfflineDictSheet({
    super.key,
    required this.repository,
    this.onSpeak,
    this.onNotebookChanged,
  });

  final VocabRepository repository;
  final Future<void> Function(String word)? onSpeak;
  final VoidCallback? onNotebookChanged;

  @override
  State<OfflineDictSheet> createState() => _OfflineDictSheetState();
}

class _OfflineDictSheetState extends State<OfflineDictSheet> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  Timer? _debounce;
  int _searchGeneration = 0;

  List<WordEntry> _results = const [];
  Set<int> _notebookIds = const {};
  int? _expandedWordId;
  int? _speakingWordId;
  bool _isSearching = false;
  String _lastQuery = '';

  static const List<String> _quickHints = [
    'abandon',
    'resilient',
    'serendipity',
    '星',
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _focusNode.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      _searchGeneration++;
      setState(() {
        _lastQuery = '';
        _results = const [];
        _notebookIds = const {};
        _expandedWordId = null;
        _isSearching = false;
      });
      return;
    }

    setState(() {
      _isSearching = true;
      _lastQuery = trimmed;
    });

    _debounce = Timer(const Duration(milliseconds: 90), () {
      _executeSearch(trimmed);
    });
  }

  Future<void> _executeSearch(String query) async {
    final generation = ++_searchGeneration;
    try {
      final words = await widget.repository.searchDictionary(query, limit: 30);
      final starred = await widget.repository.getNotebookWordIds(
        words.map((w) => w.id).toList(growable: false),
      );
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _results = words;
        _notebookIds = starred;
        _isSearching = false;
        if (words.length == 1) {
          _expandedWordId = words.first.id;
        }
      });
    } catch (_) {
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _isSearching = false;
      });
    }
  }

  Future<void> _handleSpeak(WordEntry entry) async {
    setState(() {
      _speakingWordId = entry.id;
    });
    if (widget.onSpeak != null) {
      await widget.onSpeak!(entry.word);
    } else {
      await TtsService.instance.speak(entry.word);
    }
    if (!mounted) return;
    Future<void>.delayed(const Duration(milliseconds: 600), () {
      if (mounted && _speakingWordId == entry.id) {
        setState(() {
          _speakingWordId = null;
        });
      }
    });
  }

  Future<void> _handleToggleNotebook(WordEntry entry) async {
    final added = await widget.repository.toggleNotebookWord(entry);
    if (!mounted) return;
    setState(() {
      final next = Set<int>.from(_notebookIds);
      if (added) {
        next.add(entry.id);
      } else {
        next.remove(entry.id);
      }
      _notebookIds = next;
    });
    widget.onNotebookChanged?.call();

    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        duration: const Duration(milliseconds: 1400),
        content: Text(
          added ? '已加入生词本：${entry.word}' : '已移出生词本：${entry.word}',
        ),
      ),
    );
  }

  void _applyQuickHint(String hint) {
    _searchController.text = hint;
    _searchController.selection = TextSelection.collapsed(offset: hint.length);
    _onQueryChanged(hint);
  }

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.sizeOf(context).height;
    final maxSheetHeight = screenHeight * 0.86;

    return Align(
      alignment: Alignment.topCenter,
      child: Material(
        color: Colors.transparent,
        child: Container(
          constraints: BoxConstraints(
            maxHeight: maxSheetHeight,
            maxWidth: 680,
          ),
          decoration: BoxDecoration(
            color: HakimiColors.bgDeep.withValues(alpha: 0.97),
            borderRadius: const BorderRadius.vertical(
              bottom: Radius.circular(28),
            ),
            border: Border.all(
              color: HakimiColors.borderHighlight,
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.52),
                blurRadius: 36,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          child: SafeArea(
            bottom: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 14, 10),
                  child: Row(
                    children: [
                      const GeminiStarEmblem(size: 18, glowIntensity: 0.8),
                      const SizedBox(width: 8),
                      const Text(
                        '离线秒查词典',
                        style: TextStyle(
                          color: HakimiColors.textPrimary,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '本地双库 · 零流量',
                        style: TextStyle(
                          color: HakimiColors.textMuted.withValues(alpha: 0.95),
                          fontSize: 11.5,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        key: const Key('offline_dict_close_btn'),
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(
                          Icons.close_rounded,
                          color: HakimiColors.textSecondary,
                          size: 20,
                        ),
                        tooltip: '关闭词典',
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: TextField(
                    key: const Key('offline_dict_search_input'),
                    controller: _searchController,
                    focusNode: _focusNode,
                    autofocus: true,
                    textInputAction: TextInputAction.search,
                    onChanged: _onQueryChanged,
                    style: const TextStyle(
                      color: HakimiColors.textPrimary,
                      fontSize: 15.5,
                    ),
                    decoration: InputDecoration(
                      hintText: '输入英文前缀、完整词或中文释义…',
                      hintStyle: const TextStyle(
                        color: HakimiColors.textMuted,
                        fontSize: 14,
                      ),
                      prefixIcon: const Icon(
                        Icons.search_rounded,
                        color: HakimiColors.softLavender,
                        size: 20,
                      ),
                      suffixIcon: _searchController.text.isNotEmpty
                          ? IconButton(
                              onPressed: () {
                                _searchController.clear();
                                _onQueryChanged('');
                                _focusNode.requestFocus();
                              },
                              icon: const Icon(
                                Icons.cancel_rounded,
                                color: HakimiColors.textMuted,
                                size: 18,
                              ),
                            )
                          : null,
                      filled: true,
                      fillColor: HakimiColors.surfaceCard,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 13,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(18),
                        borderSide: const BorderSide(
                          color: HakimiColors.borderSubtle,
                        ),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(18),
                        borderSide: const BorderSide(
                          color: HakimiColors.borderSubtle,
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(18),
                        borderSide: const BorderSide(
                          color: HakimiColors.primaryPurple,
                          width: 1.2,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Flexible(
                  child: _buildBody(),
                ),
                // Bottom subtle drag handle to pull back up.
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragEnd: (details) {
                    if ((details.primaryVelocity ?? 0) < -180) {
                      Navigator.of(context).pop();
                    }
                  },
                  onTap: () => Navigator.of(context).pop(),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: HakimiColors.textMuted.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_lastQuery.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '试试秒查',
              style: TextStyle(
                color: HakimiColors.textMuted,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _quickHints
                  .map(
                    (hint) => ActionChip(
                      label: Text(
                        hint,
                        style: const TextStyle(
                          color: HakimiColors.softLavender,
                          fontSize: 12.5,
                        ),
                      ),
                      backgroundColor: HakimiColors.surfaceCard,
                      side: const BorderSide(color: HakimiColors.borderSubtle),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(99),
                      ),
                      onPressed: () => _applyQuickHint(hint),
                    ),
                  )
                  .toList(growable: false),
            ),
          ],
        ),
      );
    }

    if (_isSearching) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 28),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: HakimiColors.primaryPurple,
            ),
          ),
        ),
      );
    }

    if (_results.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 30),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.travel_explore_rounded,
              size: 32,
              color: HakimiColors.textMuted.withValues(alpha: 0.7),
            ),
            const SizedBox(height: 10),
            Text(
              '词库里没有找到「$_lastQuery」',
              style: const TextStyle(
                color: HakimiColors.textSecondary,
                fontSize: 13.5,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              '试试缩短英文前缀或换一个中文关键词',
              style: TextStyle(
                color: HakimiColors.textMuted,
                fontSize: 12,
              ),
            ),
          ],
        ),
      );
    }

    return ListView.separated(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      itemCount: _results.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final entry = _results[index];
        final isStarred = _notebookIds.contains(entry.id);
        final isExpanded = _expandedWordId == entry.id;
        final isSpeaking = _speakingWordId == entry.id;

        return _DictionaryResultCard(
          entry: entry,
          isStarred: isStarred,
          isExpanded: isExpanded,
          isSpeaking: isSpeaking,
          onTap: () {
            setState(() {
              _expandedWordId = isExpanded ? null : entry.id;
            });
          },
          onSpeak: () => _handleSpeak(entry),
          onToggleNotebook: () => _handleToggleNotebook(entry),
        );
      },
    );
  }
}

class _DictionaryResultCard extends StatelessWidget {
  const _DictionaryResultCard({
    required this.entry,
    required this.isStarred,
    required this.isExpanded,
    required this.isSpeaking,
    required this.onTap,
    required this.onSpeak,
    required this.onToggleNotebook,
  });

  final WordEntry entry;
  final bool isStarred;
  final bool isExpanded;
  final bool isSpeaking;
  final VoidCallback onTap;
  final VoidCallback onSpeak;
  final VoidCallback onToggleNotebook;

  String get _phoneticLabel {
    final parts = <String>[];
    if (entry.phoneticUk.isNotEmpty) {
      parts.add('英 /${entry.phoneticUk}/');
    }
    if (entry.phoneticUs.isNotEmpty) {
      parts.add('美 /${entry.phoneticUs}/');
    }
    return parts.join('  ');
  }

  @override
  Widget build(BuildContext context) {
    final showSyllable = entry.syllableWord.isNotEmpty;
    final translationText = entry.translation.isNotEmpty
        ? entry.translation
        : entry.definition;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Ink(
          padding: const EdgeInsets.fromLTRB(15, 13, 10, 13),
          decoration: BoxDecoration(
            color: HakimiColors.surfaceCard.withValues(alpha: 0.9),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isExpanded
                  ? HakimiColors.borderHighlight
                  : HakimiColors.borderSubtle,
            ),
          ),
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
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            Text(
                              entry.word,
                              style: const TextStyle(
                                color: HakimiColors.textPrimary,
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.2,
                              ),
                            ),
                            if (showSyllable)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: HakimiColors.primaryPurple
                                      .withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  entry.syllableWord,
                                  style: const TextStyle(
                                    color: HakimiColors.softLavender,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            if (entry.pos.isNotEmpty)
                              Text(
                                entry.pos,
                                style: const TextStyle(
                                  color: HakimiColors.starCyan,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                          ],
                        ),
                        if (_phoneticLabel.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            _phoneticLabel,
                            style: const TextStyle(
                              color: HakimiColors.textMuted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  IconButton(
                    key: Key('dict_speak_${entry.id}'),
                    onPressed: onSpeak,
                    visualDensity: VisualDensity.compact,
                    tooltip: '离线朗读',
                    icon: Icon(
                      isSpeaking
                          ? Icons.volume_up_rounded
                          : Icons.volume_down_rounded,
                      color: isSpeaking
                          ? HakimiColors.starCyan
                          : HakimiColors.textSecondary,
                      size: 20,
                    ),
                  ),
                  IconButton(
                    key: Key('dict_notebook_${entry.id}'),
                    onPressed: onToggleNotebook,
                    visualDensity: VisualDensity.compact,
                    tooltip: isStarred ? '移出生词本' : '加入生词本',
                    icon: Icon(
                      isStarred
                          ? Icons.bookmark_rounded
                          : Icons.bookmark_add_outlined,
                      color: isStarred
                          ? HakimiColors.starGold
                          : HakimiColors.textSecondary,
                      size: 20,
                    ),
                  ),
                ],
              ),
              if (translationText.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  isExpanded ? translationText : entry.briefTranslation,
                  maxLines: isExpanded ? null : 2,
                  overflow: isExpanded
                      ? TextOverflow.visible
                      : TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: HakimiColors.textSecondary,
                    fontSize: 13.5,
                    height: 1.45,
                  ),
                ),
              ],
              if (isExpanded && entry.sentences.isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: HakimiColors.bgDeep.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: HakimiColors.borderSubtle),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.sentences.first.en,
                        style: const TextStyle(
                          color: HakimiColors.textPrimary,
                          fontSize: 12.5,
                          height: 1.4,
                        ),
                      ),
                      if (entry.sentences.first.cn.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          entry.sentences.first.cn,
                          style: const TextStyle(
                            color: HakimiColors.textMuted,
                            fontSize: 12,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              if (isExpanded && entry.remMethod.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  '助记：${entry.remMethod}',
                  style: const TextStyle(
                    color: HakimiColors.softLavender,
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
