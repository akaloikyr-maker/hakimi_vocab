import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models/user_data_models.dart';
import '../models/vocab_models.dart';
import '../services/audio_manager.dart';
import '../services/focused_drill_engine.dart';
import '../services/vocab_repository.dart';
import '../theme/app_theme.dart';
import '../utils/app_haptics.dart';
import '../widgets/study_session_components.dart';
import '../widgets/word_detail_content.dart';
import 'focused_drill_screen.dart';
import 'word_detail_screen.dart';

/// Mode distinguishing the Starred Wordbook from the Stubborn Wrong-Words book.
enum FocusedWordbookMode {
  starred('星标生词本', '星标突击'),
  stubborn('顽固错词本', '错词突击');

  const FocusedWordbookMode(this.title, this.drillTitle);

  final String title;
  final String drillTitle;
}

class _WordbookRowItem {
  const _WordbookRowItem({
    required this.word,
    required this.isStarred,
    this.wrongCount = 0,
  });

  final WordEntry word;
  final bool isStarred;
  final int wrongCount;

  _WordbookRowItem copyWith({bool? isStarred}) {
    return _WordbookRowItem(
      word: word,
      isStarred: isStarred ?? this.isStarred,
      wrongCount: wrongCount,
    );
  }
}

/// Focused wordbook browser for either Starred words (`星标生词本`) or Stubborn
/// wrong words (`顽固错词本`, sorted by `wrong_count DESC`), featuring one-tap
/// pronunciation, quick star toggling, detail inspection, and a pinned
/// `开始专项突击` button.
class FocusedWordbookScreen extends StatefulWidget {
  const FocusedWordbookScreen({
    super.key,
    required this.mode,
    required this.repository,
    this.onDataMutated,
    this.onSpeak,
  });

  final FocusedWordbookMode mode;
  final VocabRepository repository;
  final VoidCallback? onDataMutated;
  final WordSpeakCallback? onSpeak;

  @override
  State<FocusedWordbookScreen> createState() => _FocusedWordbookScreenState();
}

class _FocusedWordbookScreenState extends State<FocusedWordbookScreen> {
  bool _loading = true;
  PronunciationAccent _accent = UserPreferences.defaultPronunciationAccent;
  List<_WordbookRowItem> _items = const [];

  @override
  void initState() {
    super.initState();
    _loadWords();
  }

  Future<void> _loadWords() async {
    setState(() => _loading = true);
    try {
      final accent = await widget.repository.getPronunciationAccent();
      final analytics = widget.repository.analytics;
      final loaded = <_WordbookRowItem>[];

      if (analytics != null) {
        if (widget.mode == FocusedWordbookMode.starred) {
          final entries = await analytics.getStarredWordEntries();
          for (final entry in entries) {
            loaded.add(_WordbookRowItem(word: entry, isStarred: true));
          }
        } else {
          final stubborn = await analytics.getStubbornWordEntries();
          for (final item in stubborn) {
            loaded.add(
              _WordbookRowItem(
                word: item.word,
                isStarred: item.isStarred,
                wrongCount: item.wrongCount,
              ),
            );
          }
        }
      }

      if (!mounted) return;
      setState(() {
        _accent = accent;
        _items = loaded;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _items = const [];
        _loading = false;
      });
    }
  }

  Future<void> _handleSpeak(WordEntry word) async {
    AppHaptics.selectionClick();
    final resolved = resolveWordPhonetic(word, _accent);
    if (widget.onSpeak != null) {
      await widget.onSpeak!(
        word.word,
        language: resolved.displayAccent.ttsLanguage,
      );
    } else {
      await AudioManager.instance.playWordAudio(
        word.word,
        isUs: resolved.displayAccent == PronunciationAccent.us,
      );
    }
  }

  Future<void> _handleToggleStar(_WordbookRowItem item) async {
    AppHaptics.selectionClick();
    final nextStarred = await widget.repository.toggleStar(item.word);
    if (!mounted) return;
    setState(() {
      if (widget.mode == FocusedWordbookMode.starred && !nextStarred) {
        _items = _items.where((e) => e.word.id != item.word.id).toList();
      } else {
        _items = [
          for (final row in _items)
            if (row.word.id == item.word.id)
              row.copyWith(isStarred: nextStarred)
            else
              row,
        ];
      }
    });
    widget.onDataMutated?.call();
  }

  Future<void> _openWordDetail(_WordbookRowItem item) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => WordDetailScreen(
          entry: item.word,
          repository: widget.repository,
          initialIsStarred: item.isStarred,
          initialAccent: _accent,
          onSpeak: widget.onSpeak,
          onStarChanged: widget.onDataMutated,
        ),
      ),
    );
    if (!mounted) return;
    await _loadWords();
  }

  Future<void> _startFocusedDrill() async {
    if (_items.isEmpty) return;
    AppHaptics.selectionClick();
    final drillWords = _items
        .take(FocusedDrillEngine.defaultMaxBatchSize)
        .map((e) => e.word)
        .toList(growable: false);

    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FocusedDrillScreen(
          title: widget.mode.drillTitle,
          words: drillWords,
          repository: widget.repository,
          onDataMutated: widget.onDataMutated,
          onSpeak: widget.onSpeak,
        ),
      ),
    );
    if (!mounted) return;
    await _loadWords();
    widget.onDataMutated?.call();
  }

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final drillCount =
        math.min(_items.length, FocusedDrillEngine.defaultMaxBatchSize);

    return Scaffold(
      key: Key('focused_wordbook_${widget.mode.name}_screen'),
      backgroundColor: theme.bgVoid,
      body: StarryNightBackground(
        isCheckedIn: true,
        child: SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 6, 16, 4),
                    child: Row(
                      children: [
                        IconButton(
                          key: const Key('focused_wordbook_back_btn'),
                          onPressed: () => Navigator.of(context).pop(),
                          icon: Icon(
                            Icons.arrow_back_ios_new_rounded,
                            size: 19,
                            color: theme.textPrimary,
                          ),
                          tooltip: '返回',
                        ),
                        Expanded(
                          child: Text(
                            widget.mode.title,
                            style: TextStyle(
                              color: theme.textPrimary,
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (!_loading && _items.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: theme.surfaceCard.withValues(alpha: 0.85),
                              borderRadius: BorderRadius.circular(99),
                              border: Border.all(color: theme.borderSubtle),
                            ),
                            child: Text(
                              '共 ${_items.length} 词',
                              style: TextStyle(
                                color: theme.textSecondary,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: _loading
                        ? Center(
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: theme.accentPrimary,
                            ),
                          )
                        : _items.isEmpty
                            ? _buildEmptyView(theme)
                            : ListView.separated(
                                key: const Key('focused_wordbook_list'),
                                padding:
                                    const EdgeInsets.fromLTRB(20, 8, 20, 20),
                                itemCount: _items.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: 10),
                                itemBuilder: (context, index) {
                                  return _buildWordTile(_items[index], theme);
                                },
                              ),
                  ),
                  if (!_loading && _items.isNotEmpty)
                    Container(
                      padding: EdgeInsets.fromLTRB(
                        20,
                        12,
                        20,
                        18 + bottomInset,
                      ),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            theme.bgVoid.withValues(alpha: 0.0),
                            theme.bgVoid.withValues(alpha: 0.92),
                          ],
                        ),
                      ),
                      child: FilledButton.icon(
                        key: const Key('focused_wordbook_start_drill_btn'),
                        onPressed: _startFocusedDrill,
                        style: FilledButton.styleFrom(
                          backgroundColor: theme.accentPrimary,
                          foregroundColor: theme.onAccentPrimary,
                          padding: const EdgeInsets.symmetric(vertical: 15),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        icon: const Icon(Icons.bolt_rounded, size: 19),
                        label: Text(
                          '开始专项突击（$drillCount 词）',
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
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

  Widget _buildWordTile(_WordbookRowItem item, AppThemePack theme) {
    final resolved = resolveWordPhonetic(item.word, _accent);
    final meaningLines = extractCoreMeaningLines(item.word, maxLines: 1);
    final meaning = meaningLines.isNotEmpty
        ? meaningLines.first
        : item.word.briefTranslation;

    return StarryGlassCard(
      key: Key('focused_word_tile_${item.word.id}'),
      borderRadius: 18,
      padding: const EdgeInsets.fromLTRB(16, 13, 10, 13),
      onTap: () => _openWordDetail(item),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        item.word.word,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: theme.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (widget.mode == FocusedWordbookMode.stubborn &&
                        item.wrongCount > 0) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: theme.dangerColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(
                            color: theme.dangerColor.withValues(alpha: 0.36),
                            width: 0.8,
                          ),
                        ),
                        child: Text(
                          '错 ${item.wrongCount} 次',
                          style: TextStyle(
                            color: theme.dangerColor,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (resolved.phonetic.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    '/${resolved.phonetic}/',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: theme.textMuted,
                      fontSize: 12,
                    ),
                  ),
                ],
                if (meaning.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(
                    meaning,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: theme.textSecondary,
                      fontSize: 13,
                      height: 1.3,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            key: Key('focused_word_speak_${item.word.id}'),
            tooltip: '发音',
            onPressed: () => _handleSpeak(item.word),
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            padding: EdgeInsets.zero,
            icon: Icon(
              Icons.volume_up_rounded,
              size: 19,
              color: theme.accentSoft.withValues(alpha: 0.9),
            ),
          ),
          IconButton(
            key: Key('focused_word_star_${item.word.id}'),
            tooltip: item.isStarred ? '取消星标' : '加入星标',
            onPressed: () => _handleToggleStar(item),
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            padding: EdgeInsets.zero,
            icon: Icon(
              item.isStarred
                  ? Icons.star_rounded
                  : Icons.star_outline_rounded,
              size: 20,
              color: item.isStarred ? theme.accentTertiary : theme.textMuted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyView(AppThemePack theme) {
    final isStarred = widget.mode == FocusedWordbookMode.starred;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: theme.surfaceCard.withValues(alpha: 0.9),
                border: Border.all(color: theme.borderSubtle),
              ),
              child: Icon(
                isStarred
                    ? Icons.star_outline_rounded
                    : Icons.verified_outlined,
                size: 26,
                color: isStarred ? theme.accentTertiary : theme.successColor,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              isStarred ? '还没有星标生词' : '暂无顽固错词',
              key: const Key('focused_wordbook_empty_title'),
              style: TextStyle(
                color: theme.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              isStarred
                  ? '在背词、复习或查词详情页点击右上角星标，即可将重点生词收入这里随时突击。'
                  : '在背词或复习中答错、选「不认识」或「模糊」的词条会自动按错题次数汇总到这里。',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: theme.textSecondary,
                fontSize: 13,
                height: 1.55,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
