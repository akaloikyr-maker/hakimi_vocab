import 'package:material_ui/material_ui.dart';

import '../models/user_data_models.dart';
import '../models/vocab_models.dart';
import '../services/audio_manager.dart';
import '../services/vocab_repository.dart';
import '../theme/app_theme.dart';
import '../utils/app_haptics.dart';
import '../widgets/word_detail_content.dart';

/// Full-page minimalist vocabulary detail screen hosting navigation chrome,
/// single top-right favorite star toggle, persisted pronunciation accent
/// switching, and cross-word lookup navigation for derived words & synonyms.
class WordDetailScreen extends StatefulWidget {
  const WordDetailScreen({
    super.key,
    required this.entry,
    required this.repository,
    this.initialIsStarred,
    this.initialLearningStatus,
    this.initialAccent,
    this.onSpeak,
    this.onStarChanged,
  });

  final WordEntry entry;
  final VocabRepository repository;
  final bool? initialIsStarred;
  final WordLearningStatus? initialLearningStatus;
  final PronunciationAccent? initialAccent;
  final WordSpeakCallback? onSpeak;
  final VoidCallback? onStarChanged;

  @override
  State<WordDetailScreen> createState() => _WordDetailScreenState();
}

class _WordDetailScreenState extends State<WordDetailScreen> {
  late bool _isStarred;
  late PronunciationAccent _accent;
  bool _togglingStar = false;
  bool _navigatingRelated = false;

  @override
  void initState() {
    super.initState();
    _isStarred = widget.initialIsStarred ?? false;
    _accent =
        widget.initialAccent ?? UserPreferences.defaultPronunciationAccent;
    _loadInitialState();
  }

  Future<void> _loadInitialState() async {
    await Future.wait([
      _loadWordProgress(),
      _loadPronunciationAccent(),
    ]);
  }

  Future<void> _loadWordProgress() async {
    try {
      final progress = await widget.repository.getWordProgress(widget.entry.id);
      if (!mounted) return;
      setState(() {
        _isStarred = progress?.isStarred ?? false;
      });
    } catch (_) {
      // Keep initial fallback values if reading user progress fails.
    }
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
      // Keep default/initial accent if reading preferences fails.
    }
  }

  Future<void> _handleAccentChanged(PronunciationAccent nextAccent) async {
    if (_accent == nextAccent) return;
    AppHaptics.selectionClick();
    setState(() {
      _accent = nextAccent;
    });
    try {
      await widget.repository.updatePronunciationAccent(nextAccent);
    } catch (_) {
      // Ignore transient preference write failure.
    }
  }

  Future<void> _handleToggleStar() async {
    if (_togglingStar) return;
    _togglingStar = true;
    AppHaptics.selectionClick();
    try {
      final nextStarred = await widget.repository.toggleStar(widget.entry);
      if (!mounted) return;
      setState(() {
        _isStarred = nextStarred;
      });
      widget.onStarChanged?.call();
      _showToast(
        nextStarred
            ? '已加入生词本：${widget.entry.word}'
            : '已移出生词本：${widget.entry.word}',
      );
    } finally {
      _togglingStar = false;
    }
  }

  Future<void> _handleSpeak(String text, {String language = 'en-US'}) async {
    if (widget.onSpeak != null) {
      await widget.onSpeak!(text, language: language);
    } else {
      await AudioManager.instance.playWordAudio(
        text,
        isUs: AudioManager.isUsFromLanguage(language),
      );
    }
  }

  Future<void> _handleRelatedWordTap(String rawWord) async {
    final query = rawWord.trim();
    if (query.isEmpty || _navigatingRelated) return;

    if (query.toLowerCase() == widget.entry.wordLower) {
      _showToast('已在当前词条「${widget.entry.word}」');
      return;
    }

    _navigatingRelated = true;
    try {
      final target = await widget.repository.getWordByText(query);
      if (!mounted) return;
      if (target == null) {
        _showToast('本地词库暂未收录「$query」');
        return;
      }

      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => WordDetailScreen(
            entry: target,
            repository: widget.repository,
            initialAccent: _accent,
            onSpeak: widget.onSpeak,
            onStarChanged: widget.onStarChanged,
          ),
        ),
      );
      if (!mounted) return;
      await _loadInitialState();
    } finally {
      _navigatingRelated = false;
    }
  }

  void _showToast(String message) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        duration: const Duration(milliseconds: 1400),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        content: Text(message),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: theme.bgVoid,
      body: StarryNightBackground(
        isCheckedIn: true,
        child: SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildTopBar(context),
                  Expanded(
                    child: SingleChildScrollView(
                      key: const Key('word_detail_scroll_view'),
                      padding: EdgeInsets.fromLTRB(
                        18,
                        6,
                        18,
                        28 + bottomInset,
                      ),
                      child: WordDetailContent(
                        entry: widget.entry,
                        accent: _accent,
                        onAccentChanged: _handleAccentChanged,
                        onSpeak: _handleSpeak,
                        onWordTap: _handleRelatedWordTap,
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

  Widget _buildTopBar(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 10, 4),
      child: Row(
        children: [
          IconButton(
            key: const Key('word_detail_back_btn'),
            onPressed: () => Navigator.of(context).pop(),
            icon: Icon(
              Icons.arrow_back_ios_new_rounded,
              size: 19,
              color: theme.textPrimary,
            ),
            tooltip: '返回',
          ),
          const SizedBox(width: 2),
          const GeminiStarEmblem(size: 16, glowIntensity: 0.85),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '单词详情',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: theme.textPrimary,
                fontSize: 16.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.2,
              ),
            ),
          ),
          IconButton(
            key: const Key('word_detail_appbar_star_btn'),
            onPressed: _handleToggleStar,
            tooltip: _isStarred ? '移出生词本' : '加入生词本',
            icon: Icon(
              _isStarred ? Icons.star_rounded : Icons.star_outline_rounded,
              size: 22,
              color: _isStarred ? theme.accentTertiary : theme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
