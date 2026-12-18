import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/user_data_models.dart';
import '../models/vocab_models.dart';
import '../screens/word_detail_screen.dart';
import '../services/audio_manager.dart';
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
  PronunciationAccent _accent = UserPreferences.defaultPronunciationAccent;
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
    _loadPronunciationAccent();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _focusNode.requestFocus();
      }
    });
  }

  Future<void> _loadPronunciationAccent() async {
    try {
      final accent = await widget.repository.getPronunciationAccent();
      if (!mounted) return;
      if (_accent != accent) {
        setState(() {
          _accent = accent;
        });
      }
    } catch (_) {
      // Keep default/last accent if preference lookup fails.
    }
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
      await AudioManager.instance.playWordAudio(
        entry.word,
        isUs: _accent == PronunciationAccent.us,
      );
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

  Future<void> _refreshNotebookIds() async {
    if (_results.isEmpty) return;
    try {
      final starred = await widget.repository.getNotebookWordIds(
        _results.map((w) => w.id).toList(growable: false),
      );
      if (!mounted) return;
      setState(() {
        _notebookIds = starred;
      });
    } catch (_) {
      // Ignore transient refresh failures.
    }
  }

  Future<void> _openWordDetail(WordEntry entry) async {
    _focusNode.unfocus();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => WordDetailScreen(
          entry: entry,
          repository: widget.repository,
          initialIsStarred: _notebookIds.contains(entry.id),
          initialAccent: _accent,
          onSpeak: widget.onSpeak != null
              ? (text, {String language = 'en-US'}) => widget.onSpeak!(text)
              : null,
          onStarChanged: () {
            widget.onNotebookChanged?.call();
            _refreshNotebookIds();
          },
        ),
      ),
    );
    if (!mounted) return;
    await Future.wait([
      _refreshNotebookIds(),
      _loadPronunciationAccent(),
    ]);
  }

  void _applyQuickHint(String hint) {
    _searchController.text = hint;
    _searchController.selection = TextSelection.collapsed(offset: hint.length);
    _onQueryChanged(hint);
  }

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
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
            color: theme.bgDeep.withValues(alpha: 0.97),
            borderRadius: const BorderRadius.vertical(
              bottom: Radius.circular(28),
            ),
            border: Border.all(
              color: theme.borderHighlight,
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
                      Text(
                        '离线秒查词典',
                        style: TextStyle(
                          color: theme.textPrimary,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '本地双库 · 零流量',
                        style: TextStyle(
                          color: theme.textMuted.withValues(alpha: 0.95),
                          fontSize: 11.5,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        key: const Key('offline_dict_close_btn'),
                        onPressed: () => Navigator.of(context).pop(),
                        icon: Icon(
                          Icons.close_rounded,
                          color: theme.textSecondary,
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
                    style: TextStyle(
                      color: theme.textPrimary,
                      fontSize: 15.5,
                    ),
                    decoration: InputDecoration(
                      hintText: '输入英文前缀、完整词或中文释义…',
                      hintStyle: TextStyle(
                        color: theme.textMuted,
                        fontSize: 14,
                      ),
                      prefixIcon: Icon(
                        Icons.search_rounded,
                        color: theme.accentSoft,
                        size: 20,
                      ),
                      suffixIcon: _searchController.text.isNotEmpty
                          ? IconButton(
                              onPressed: () {
                                _searchController.clear();
                                _onQueryChanged('');
                                _focusNode.requestFocus();
                              },
                              icon: Icon(
                                Icons.cancel_rounded,
                                color: theme.textMuted,
                                size: 18,
                              ),
                            )
                          : null,
                      filled: true,
                      fillColor: theme.surfaceCard,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 13,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(18),
                        borderSide: BorderSide(color: theme.borderSubtle),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(18),
                        borderSide: BorderSide(color: theme.borderSubtle),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(18),
                        borderSide: BorderSide(
                          color: theme.accentPrimary,
                          width: 1.2,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Flexible(
                  child: _buildBody(theme),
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
                        color: theme.textMuted.withValues(alpha: 0.45),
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

  Widget _buildBody(AppThemePack theme) {
    if (_lastQuery.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '试试秒查',
              style: TextStyle(
                color: theme.textMuted,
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
                        style: TextStyle(
                          color: theme.accentSoft,
                          fontSize: 12.5,
                        ),
                      ),
                      backgroundColor: theme.surfaceCard,
                      side: BorderSide(color: theme.borderSubtle),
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
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 28),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: theme.accentPrimary,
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
              color: theme.textMuted.withValues(alpha: 0.7),
            ),
            const SizedBox(height: 10),
            Text(
              '词库里没有找到「$_lastQuery」',
              style: TextStyle(
                color: theme.textSecondary,
                fontSize: 13.5,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '试试缩短英文前缀或换一个中文关键词',
              style: TextStyle(
                color: theme.textMuted,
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
        final isSpeaking = _speakingWordId == entry.id;

        return _DictionaryResultCard(
          key: Key('dict_result_${entry.id}'),
          entry: entry,
          isStarred: isStarred,
          isSpeaking: isSpeaking,
          onTap: () => _openWordDetail(entry),
          onSpeak: () => _handleSpeak(entry),
          onToggleNotebook: () => _handleToggleNotebook(entry),
        );
      },
    );
  }
}

class _DictionaryResultCard extends StatelessWidget {
  const _DictionaryResultCard({
    super.key,
    required this.entry,
    required this.isStarred,
    required this.isSpeaking,
    required this.onTap,
    required this.onSpeak,
    required this.onToggleNotebook,
  });

  final WordEntry entry;
  final bool isStarred;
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
    final theme = AppThemeScope.of(context);
    final showSyllable = entry.syllableWord.isNotEmpty;
    final briefText = entry.briefTranslation;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        splashColor: theme.accentPrimary.withValues(alpha: 0.14),
        child: Ink(
          padding: const EdgeInsets.fromLTRB(15, 13, 10, 13),
          decoration: BoxDecoration(
            color: theme.surfaceCard.withValues(alpha: 0.9),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: theme.borderSubtle),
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
                              style: TextStyle(
                                color: theme.textPrimary,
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
                                  color: theme.accentPrimary
                                      .withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  entry.syllableWord,
                                  style: TextStyle(
                                    color: theme.accentSoft,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            if (entry.pos.isNotEmpty)
                              Text(
                                entry.pos,
                                style: TextStyle(
                                  color: theme.accentSecondary,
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
                            style: TextStyle(
                              color: theme.textMuted,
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
                          ? theme.accentSecondary
                          : theme.textSecondary,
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
                          ? theme.accentTertiary
                          : theme.textSecondary,
                      size: 20,
                    ),
                  ),
                ],
              ),
              if (briefText.isNotEmpty) ...[
                const SizedBox(height: 6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Text(
                        briefText,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: theme.textSecondary,
                          fontSize: 13.5,
                          height: 1.45,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: theme.textMuted.withValues(alpha: 0.78),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
