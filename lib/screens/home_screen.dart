import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models/user_data_models.dart';
import '../services/vocab_repository.dart';
import '../theme/app_theme.dart';
import '../widgets/daily_checkin_card.dart';
import '../widgets/hakimi_mascot.dart';
import '../widgets/offline_dict_sheet.dart';
import 'study_placeholder_screen.dart';

/// Minimalist starry-night Home dashboard with:
/// - Pull-down gesture & top search capsule to launch the offline instant dictionary
/// - Interactive Hakimi mascot & tsundere speech bubble
/// - Daily parcel unboxing + Gemini Starlight check-in card
/// - Active wordbook card (defaulting to `cet46_core`) with quick switcher and
///   prominent primary study CTA.
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.repository,
    required this.refreshTick,
    required this.onCheckInStateChanged,
    required this.onDataMutated,
    required this.onOpenBooksTab,
  });

  final VocabRepository repository;
  final int refreshTick;
  final ValueChanged<bool> onCheckInStateChanged;
  final VoidCallback onDataMutated;
  final VoidCallback onOpenBooksTab;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final math.Random _random = math.Random();

  HomeDashboardData? _data;
  bool _loading = true;
  String? _errorMessage;

  bool _dictSheetOpen = false;
  double _pullDownDistance = 0;

  String? _mascotOverrideQuote;
  int _mascotQuoteVersion = 0;

  @override
  void initState() {
    super.initState();
    _loadDashboard();
  }

  @override
  void didUpdateWidget(covariant HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshTick != oldWidget.refreshTick) {
      _loadDashboard(silent: true);
    }
  }

  Future<void> _loadDashboard({bool silent = false}) async {
    if (!silent && mounted) {
      setState(() {
        _loading = true;
        _errorMessage = null;
      });
    }
    try {
      final dashboard = await widget.repository.loadHomeDashboard();
      if (!mounted) return;
      setState(() {
        _data = dashboard;
        _loading = false;
        _errorMessage = null;
      });
      widget.onCheckInStateChanged(dashboard.isCheckedInToday);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorMessage = '数据加载失败，请重试';
      });
    }
  }

  Future<CheckInResult?> _handleCheckIn() async {
    try {
      final result = await widget.repository.performDailyCheckIn();
      if (!mounted) return result;
      setState(() {
        if (_data != null) {
          _data = _data!.copyWith(
            todayLog: result.dailyLog,
            checkedInStreak: result.streakDays,
          );
        }
        if (result.newlyCheckedIn) {
          final praiseList = HakimiMascot.checkInPraiseQuotes;
          _mascotOverrideQuote =
              praiseList[_random.nextInt(praiseList.length)];
          _mascotQuoteVersion++;
        }
      });
      widget.onCheckInStateChanged(true);
      widget.onDataMutated();
      return result;
    } catch (_) {
      return null;
    }
  }

  void _handleCheckInReplay() {
    setState(() {
      _mascotOverrideQuote = '今天已经点亮星芒啦，别光顾着戳徽章，快去背词！';
      _mascotQuoteVersion++;
    });
  }

  Future<void> _openOfflineDictionary() async {
    if (_dictSheetOpen || !mounted) return;
    _dictSheetOpen = true;
    _pullDownDistance = 0;
    await showOfflineDictSheet(
      context,
      repository: widget.repository,
      onNotebookChanged: widget.onDataMutated,
    );
    _dictSheetOpen = false;
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (_dictSheetOpen) return false;

    if (notification is OverscrollNotification && notification.overscroll < 0) {
      _pullDownDistance += -notification.overscroll;
      if (_pullDownDistance > 54) {
        _openOfflineDictionary();
      }
    } else if (notification is ScrollUpdateNotification) {
      if (notification.metrics.pixels < -56) {
        _openOfflineDictionary();
      } else if (notification.metrics.pixels >= 0) {
        _pullDownDistance = 0;
      }
    } else if (notification is ScrollEndNotification) {
      _pullDownDistance = 0;
    }
    return false;
  }

  Future<void> _openQuickBookSwitcher() async {
    final currentId = _data?.currentBook.id ?? '';
    final books = await widget.repository.getAllBooks();
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: HakimiColors.bgDeep,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.72,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: HakimiColors.textMuted.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 14, 10),
                  child: Row(
                    children: [
                      const Text(
                        '快速切换词书',
                        style: TextStyle(
                          color: HakimiColors.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () {
                          Navigator.of(sheetContext).pop();
                          widget.onOpenBooksTab();
                        },
                        child: const Text(
                          '全部词书',
                          style: TextStyle(
                            color: HakimiColors.softLavender,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                    itemCount: books.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final book = books[index];
                      final isSelected = book.id == currentId;
                      return Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () async {
                            Navigator.of(sheetContext).pop();
                            if (!isSelected) {
                              await widget.repository.selectBook(book.id);
                              await _loadDashboard(silent: true);
                              widget.onDataMutated();
                            }
                          },
                          child: Ink(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 15,
                              vertical: 13,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? HakimiColors.primaryPurple
                                      .withValues(alpha: 0.16)
                                  : HakimiColors.surfaceCard,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: isSelected
                                    ? HakimiColors.borderHighlight
                                    : HakimiColors.borderSubtle,
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        book.name,
                                        style: const TextStyle(
                                          color: HakimiColors.textPrimary,
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        '${book.wordCount} 词',
                                        style: const TextStyle(
                                          color: HakimiColors.textMuted,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (isSelected)
                                  const Icon(
                                    Icons.check_circle_rounded,
                                    color: HakimiColors.softLavender,
                                    size: 20,
                                  ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _openStudySession(HomeDashboardData data) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => StudyPlaceholderScreen(
          book: data.currentBook,
          dueReviewCount: data.dueReviewCount,
          dailyNewGoal: data.dailyNewGoal,
          todayNewCount: data.todayLog.newCount,
        ),
      ),
    );
  }

  String get _greetingSubtitle {
    final hour = DateTime.now().hour;
    if (hour >= 5 && hour < 11) return '早安 · 晨光背词时间';
    if (hour >= 11 && hour < 14) return '午安 · 轻刷几组核心词';
    if (hour >= 14 && hour < 18) return '午后 · 稳步推进记忆曲线';
    if (hour >= 18 && hour < 23) return '晚安星穹 · 静心记忆时刻';
    return '深夜星穹 · 记完这组早点休息';
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(
          strokeWidth: 2.2,
          color: HakimiColors.primaryPurple,
        ),
      );
    }

    if (_errorMessage != null || _data == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _errorMessage ?? '暂时无法读取学习数据',
                style: const TextStyle(
                  color: HakimiColors.textSecondary,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _loadDashboard,
                child: const Text('重新加载'),
              ),
            ],
          ),
        ),
      );
    }

    final data = _data!;

    return NotificationListener<ScrollNotification>(
      onNotification: _handleScrollNotification,
      child: SingleChildScrollView(
        key: const Key('home_scroll_view'),
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 124),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildTopBar(),
                const SizedBox(height: 16),
                _buildSearchCapsule(),
                const SizedBox(height: 22),
                HakimiMascot(
                  externalQuote: _mascotOverrideQuote,
                  externalQuoteVersion: _mascotQuoteVersion,
                  isCheckedIn: data.isCheckedInToday,
                ),
                const SizedBox(height: 18),
                DailyCheckinCard(
                  isCheckedIn: data.isCheckedInToday,
                  streakDays: data.checkedInStreak,
                  onCheckIn: _handleCheckIn,
                  onReplayInteraction: _handleCheckInReplay,
                ),
                const SizedBox(height: 10),
                _buildBookDashboardCard(data),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Text(
                  'HakimiVocab',
                  style: TextStyle(
                    color: HakimiColors.textPrimary,
                    fontSize: 21,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.3,
                  ),
                ),
                SizedBox(width: 7),
                GeminiStarEmblem(size: 16, glowIntensity: 0.9),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              _greetingSubtitle,
              style: const TextStyle(
                color: HakimiColors.textMuted,
                fontSize: 12,
              ),
            ),
          ],
        ),
        const Spacer(),
        Tooltip(
          message: '下滑也可唤出词典',
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: HakimiColors.surfaceCard.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: HakimiColors.borderSubtle),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 15,
                  color: HakimiColors.softLavender,
                ),
                SizedBox(width: 3),
                Text(
                  '下滑秒查',
                  style: TextStyle(
                    color: HakimiColors.textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSearchCapsule() {
    return GestureDetector(
      key: const Key('home_search_capsule'),
      onTap: _openOfflineDictionary,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: HakimiColors.surfaceCard.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: HakimiColors.borderSubtle),
        ),
        child: const Row(
          children: [
            Icon(
              Icons.search_rounded,
              size: 18,
              color: HakimiColors.softLavender,
            ),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                '秒查离线词典 · 输入英文或中文释义',
                style: TextStyle(
                  color: HakimiColors.textMuted,
                  fontSize: 13.5,
                ),
              ),
            ),
            Text(
              'OFFLINE',
              style: TextStyle(
                color: HakimiColors.textMuted,
                fontSize: 10,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.0,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBookDashboardCard(HomeDashboardData data) {
    final total = data.bookProgress.totalWords > 0
        ? data.bookProgress.totalWords
        : data.currentBook.wordCount;
    final mastered = data.bookProgress.completedCount;
    final ratio = total == 0 ? 0.0 : (mastered / total).clamp(0.0, 1.0);
    final percentText =
        '${(ratio * 100).toStringAsFixed(ratio > 0 && ratio < 0.01 ? 1 : 0)}%';

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 56),
          child: StarryGlassCard(
            padding: const EdgeInsets.all(22),
            borderRadius: 26,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
          // Clickable book title header for quick switching.
          InkWell(
            key: const Key('home_book_title_switcher'),
            onTap: _openQuickBookSwitcher,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '当前在学词书',
                          style: TextStyle(
                            color: HakimiColors.textMuted,
                            fontSize: 11.5,
                            letterSpacing: 0.4,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                data.currentBook.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: HakimiColors.textPrimary,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            const Icon(
                              Icons.unfold_more_rounded,
                              size: 18,
                              color: HakimiColors.softLavender,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: HakimiColors.primaryPurple.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      percentText,
                      style: const TextStyle(
                        color: HakimiColors.softLavender,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          // Mastery progress bar.
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: Container(
              height: 7,
              color: HakimiColors.bgVoid.withValues(alpha: 0.72),
              child: Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: ratio.clamp(0.0, 1.0),
                  child: Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          HakimiColors.deepPurple,
                          HakimiColors.primaryPurple,
                          HakimiColors.starCyan,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              Text(
                '已掌握 $mastered / $total 词',
                style: const TextStyle(
                  color: HakimiColors.textSecondary,
                  fontSize: 12.5,
                ),
              ),
              const Spacer(),
              if (data.bookProgress.learningCount > 0)
                Text(
                  '学习中 ${data.bookProgress.learningCount}',
                  style: const TextStyle(
                    color: HakimiColors.textMuted,
                    fontSize: 12,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 20),
          // Today's due review & new-word target metrics.
          Row(
            children: [
              Expanded(
                child: _StudyStatTile(
                  label: '今日待复习',
                  value: '${data.dueReviewCount}',
                  unit: '词',
                  accentColor: HakimiColors.starCyan,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _StudyStatTile(
                  label: '新词目标',
                  value: '${data.todayLog.newCount}/${data.dailyNewGoal}',
                  unit: '词',
                  accentColor: HakimiColors.softLavender,
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          // Primary CTA button.
          SizedBox(
            width: double.infinity,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                gradient: const LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [
                    HakimiColors.deepPurple,
                    Color(0xFF936BFF),
                  ],
                ),
                boxShadow: [
                  BoxShadow(
                    color: HakimiColors.deepPurple.withValues(alpha: 0.36),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  key: const Key('home_start_study_btn'),
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => _openStudySession(data),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        GeminiStarEmblem(size: 18, glowIntensity: 0.7),
                        SizedBox(width: 9),
                        Text(
                          '开始今日背词',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
        ),
        // Cute edge-peeking Hakimi resting directly on the top border of the card.
        const Positioned(
          top: -11,
          right: 24,
          child: IgnorePointer(
            child: HakimiAvatarSlot(
              key: Key('home_card_edge_peek'),
              variant: HakimiSpriteVariant.edgePeek,
              width: 80,
              height: 72,
              alignment: Alignment.bottomCenter,
            ),
          ),
        ),
      ],
    );
  }
}

class _StudyStatTile extends StatelessWidget {
  const _StudyStatTile({
    required this.label,
    required this.value,
    required this.unit,
    required this.accentColor,
  });

  final String label;
  final String value;
  final String unit;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
      decoration: BoxDecoration(
        color: HakimiColors.bgDeep.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: HakimiColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: HakimiColors.textMuted,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                value,
                style: TextStyle(
                  color: accentColor,
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 4),
              Text(
                unit,
                style: const TextStyle(
                  color: HakimiColors.textMuted,
                  fontSize: 11.5,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
