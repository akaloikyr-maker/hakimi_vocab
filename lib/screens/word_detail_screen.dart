import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/user_data_models.dart';
import '../models/vocab_models.dart';
import '../services/tts_service.dart';
import '../services/vocab_repository.dart';
import '../theme/app_theme.dart';
import '../widgets/word_detail_content.dart';

/// Full-page vocabulary detail screen hosting navigation chrome, top-right
/// favorite toggle, scrolling container, and cross-word lookup navigation
/// when tapping synonyms or cognate/derived word capsules.
class WordDetailScreen extends StatefulWidget {
  const WordDetailScreen({
    super.key,
    required this.entry,
    required this.repository,
    this.initialIsStarred,
    this.initialLearningStatus,
    this.onSpeak,
    this.onStarChanged,
  });

  final WordEntry entry;
  final VocabRepository repository;
  final bool? initialIsStarred;
  final WordLearningStatus? initialLearningStatus;
  final WordSpeakCallback? onSpeak;
  final VoidCallback? onStarChanged;

  @override
  State<WordDetailScreen> createState() => _WordDetailScreenState();
}

class _WordDetailScreenState extends State<WordDetailScreen> {
  late bool _isStarred;
  late WordLearningStatus _learningStatus;
  bool _togglingStar = false;
  bool _navigatingRelated = false;

  @override
  void initState() {
    super.initState();
    _isStarred = widget.initialIsStarred ?? false;
    _learningStatus =
        widget.initialLearningStatus ?? WordLearningStatus.unlearned;
    _loadWordProgress();
  }

  Future<void> _loadWordProgress() async {
    try {
      final progress = await widget.repository.getWordProgress(widget.entry.id);
      if (!mounted) return;
      if (progress != null) {
        setState(() {
          _isStarred = progress.isStarred;
          _learningStatus = progress.status;
        });
      } else {
        setState(() {
          _isStarred = false;
          _learningStatus = WordLearningStatus.unlearned;
        });
      }
    } catch (_) {
      // Keep initial fallback values if reading user progress fails.
    }
  }

  Future<void> _handleToggleStar() async {
    if (_togglingStar) return;
    _togglingStar = true;
    HapticFeedback.selectionClick();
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
      await TtsService.instance.speak(text, language: language);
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
            onSpeak: widget.onSpeak,
            onStarChanged: widget.onStarChanged,
          ),
        ),
      );
      if (!mounted) return;
      await _loadWordProgress();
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
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: HakimiColors.bgVoid,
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
                        learningStatus: _learningStatus,
                        isStarred: _isStarred,
                        isTogglingStar: _togglingStar,
                        onToggleStar: _handleToggleStar,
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 10, 4),
      child: Row(
        children: [
          IconButton(
            key: const Key('word_detail_back_btn'),
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(
              Icons.arrow_back_ios_new_rounded,
              size: 19,
              color: HakimiColors.textPrimary,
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
              style: const TextStyle(
                color: HakimiColors.textPrimary,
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
              color: _isStarred
                  ? HakimiColors.starGold
                  : HakimiColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
