import 'package:material_ui/material_ui.dart';

import '../services/vocab_repository.dart';
import '../theme/app_theme.dart';
import 'books_screen.dart';
import 'home_screen.dart';
import 'profile_screen.dart';

/// Root navigation shell providing the dark starry backdrop and a floating
/// minimalist bottom navigation capsule with three primary destinations:
/// 主页 (Home), 词书 (Books), and 我的 (Profile).
class MainShell extends StatefulWidget {
  const MainShell({
    super.key,
    required this.repository,
  });

  final VocabRepository repository;

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _currentIndex = 0;
  int _refreshTick = 0;
  bool _isCheckedInToday = false;

  void _triggerGlobalRefresh() {
    setState(() {
      _refreshTick++;
    });
  }

  void _handleCheckInStateChanged(bool checkedIn) {
    if (_isCheckedInToday != checkedIn) {
      setState(() {
        _isCheckedInToday = checkedIn;
      });
    }
  }

  void _switchTab(int index) {
    if (_currentIndex == index) return;
    setState(() {
      _currentIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: HakimiColors.bgVoid,
      extendBody: true,
      body: StarryNightBackground(
        isCheckedIn: _isCheckedInToday,
        child: SafeArea(
          bottom: false,
          child: Stack(
            children: [
              Positioned.fill(
                child: IndexedStack(
                  index: _currentIndex,
                  children: [
                    HomeScreen(
                      repository: widget.repository,
                      refreshTick: _refreshTick,
                      onCheckInStateChanged: _handleCheckInStateChanged,
                      onDataMutated: _triggerGlobalRefresh,
                      onOpenBooksTab: () => _switchTab(1),
                    ),
                    BooksScreen(
                      repository: widget.repository,
                      refreshTick: _refreshTick,
                      onBookSelected: (_) => _triggerGlobalRefresh(),
                    ),
                    ProfileScreen(
                      repository: widget.repository,
                      refreshTick: _refreshTick,
                      onGoalUpdated: _triggerGlobalRefresh,
                    ),
                  ],
                ),
              ),
              Positioned(
                left: 24,
                right: 24,
                bottom: 16 + bottomInset,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 340),
                    child: _FloatingStarryNavBar(
                      currentIndex: _currentIndex,
                      onSelect: _switchTab,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FloatingStarryNavBar extends StatelessWidget {
  const _FloatingStarryNavBar({
    required this.currentIndex,
    required this.onSelect,
  });

  final int currentIndex;
  final ValueChanged<int> onSelect;

  static const List<(IconData, IconData, String)> _items = [
    (Icons.auto_awesome_outlined, Icons.auto_awesome_rounded, '主页'),
    (Icons.menu_book_outlined, Icons.menu_book_rounded, '词书'),
    (Icons.person_outline_rounded, Icons.person_rounded, '我的'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      decoration: BoxDecoration(
        color: HakimiColors.surfaceCard.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(
          color: HakimiColors.borderHighlight.withValues(alpha: 0.55),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 28,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Row(
        children: List.generate(_items.length, (index) {
          final (icon, activeIcon, label) = _items[index];
          final selected = index == currentIndex;
          return Expanded(
            child: GestureDetector(
              key: Key('nav_tab_$index'),
              onTap: () => onSelect(index),
              behavior: HitTestBehavior.opaque,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.symmetric(vertical: 9),
                decoration: BoxDecoration(
                  color: selected
                      ? HakimiColors.primaryPurple.withValues(alpha: 0.2)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      selected ? activeIcon : icon,
                      size: 19,
                      color: selected
                          ? HakimiColors.softLavender
                          : HakimiColors.textMuted,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      label,
                      style: TextStyle(
                        color: selected
                            ? HakimiColors.textPrimary
                            : HakimiColors.textMuted,
                        fontSize: 13,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}
