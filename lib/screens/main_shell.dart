import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../services/app_update_service.dart';
import '../services/vocab_repository.dart';
import '../theme/app_theme.dart';
import '../utils/app_haptics.dart';
import '../widgets/app_update_dialog.dart';
import '../widgets/unboxing_ceremony_overlay.dart';
import 'books_screen.dart';
import 'home_screen.dart';
import 'profile_screen.dart';

/// Root navigation shell providing:
/// - Fullscreen dark-night Home tab, plus StarryNight Books and Profile tabs
/// - Floating minimalist bottom navigation capsule (`主页` / `词书` / `我的`)
/// - Fullscreen 4-stage parcel unboxing check-in ceremony overlay triggered
///   automatically on launch when not yet checked in today, or on demand via
///   the top-left lit Gemini icon (commits today's check-in when unchecked, or
///   replays without duplicate DB writes when already checked in).
class MainShell extends StatefulWidget {
  const MainShell({
    super.key,
    required this.repository,
    this.enableCeremonyVideo = true,
    this.updateService,
    this.enableAutoUpdateCheck = true,
  });

  final VocabRepository repository;
  final bool enableCeremonyVideo;
  final AppUpdateService? updateService;
  final bool enableAutoUpdateCheck;

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _currentIndex = 0;
  int _refreshTick = 0;
  bool _isCheckedInToday = false;

  bool _initialCheckResolved = false;
  bool _checkingBeforeCeremony = false;
  bool _showCeremony = false;
  bool _ceremonyIsReplay = false;
  int _ceremonySessionId = 0;
  bool _silentUpdateScheduled = false;

  AppUpdateService get _updateService =>
      widget.updateService ?? AppUpdateService.instance;

  @override
  void initState() {
    super.initState();
    _syncHapticPreference();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_updateService.cleanupStaleUpdateApks());
    });
  }

  Future<void> _syncHapticPreference() async {
    try {
      final enabled = await widget.repository.getHapticEnabled();
      AppHaptics.setEnabled(enabled);
    } catch (_) {
      // Keep default off if preference lookup fails.
    }
  }

  void _triggerGlobalRefresh() {
    setState(() {
      _refreshTick++;
    });
  }

  void _handleDashboardLoaded(HomeDashboardData dashboard) {
    final checkedIn = dashboard.isCheckedInToday;
    if (!_initialCheckResolved) {
      setState(() {
        _initialCheckResolved = true;
        _isCheckedInToday = checkedIn;
        if (!checkedIn) {
          _showCeremony = true;
          _ceremonyIsReplay = false;
          _ceremonySessionId++;
        }
      });
      if (checkedIn) {
        _scheduleSilentUpdateCheck();
      }
      return;
    }

    if (_isCheckedInToday != checkedIn) {
      setState(() {
        _isCheckedInToday = checkedIn;
      });
    }
  }

  void _handleInitialLoadFailed() {
    if (!_initialCheckResolved) {
      setState(() {
        _initialCheckResolved = true;
      });
      _scheduleSilentUpdateCheck();
    }
  }

  void _scheduleSilentUpdateCheck() {
    if (_silentUpdateScheduled || !widget.enableAutoUpdateCheck) return;
    _silentUpdateScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _runSilentUpdateCheck();
    });
  }

  Future<void> _runSilentUpdateCheck() async {
    try {
      final release = await _updateService.checkForUpdateSilentlyOnce();
      if (!mounted || release == null || _showCeremony) return;
      await showAppUpdateDialog(
        context,
        release: release,
        updateService: _updateService,
      );
    } catch (_) {
      // Silent cold-start check never disturbs the user on failure.
    }
  }

  Future<void> _handleReplayUnboxing(bool knownCheckedInToday) async {
    if (_showCeremony || _checkingBeforeCeremony) return;
    _checkingBeforeCeremony = true;
    var alreadyCheckedInToday = knownCheckedInToday;
    try {
      final dashboard = await widget.repository.loadHomeDashboard();
      alreadyCheckedInToday = dashboard.isCheckedInToday;
    } catch (_) {
      // Fall back to the latest known check-in state if lookup fails.
    } finally {
      _checkingBeforeCeremony = false;
    }
    if (!mounted || _showCeremony) return;
    setState(() {
      _isCheckedInToday = alreadyCheckedInToday;
      _showCeremony = true;
      _ceremonyIsReplay = alreadyCheckedInToday;
      _ceremonySessionId++;
    });
  }

  Future<void> _commitDailyCheckIn() async {
    await widget.repository.performDailyCheckIn();
    if (!mounted) return;
    setState(() {
      _isCheckedInToday = true;
      _refreshTick++;
    });
  }

  void _handleCeremonyCompleted() {
    if (!mounted) return;
    setState(() {
      _showCeremony = false;
    });
    _scheduleSilentUpdateCheck();
  }

  void _switchTab(int index) {
    if (_currentIndex == index) return;
    setState(() {
      _currentIndex = index;
      _refreshTick++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: theme.bgVoid,
      extendBody: true,
      body: Stack(
        fit: StackFit.expand,
        children: [
          IndexedStack(
            index: _currentIndex,
            children: [
              HomeScreen(
                repository: widget.repository,
                refreshTick: _refreshTick,
                onDashboardLoaded: _handleDashboardLoaded,
                onInitialLoadFailed: _handleInitialLoadFailed,
                onReplayUnboxing: _handleReplayUnboxing,
                onDataMutated: _triggerGlobalRefresh,
              ),
              StarryNightBackground(
                isCheckedIn: _isCheckedInToday,
                child: SafeArea(
                  bottom: false,
                  child: BooksScreen(
                    repository: widget.repository,
                    refreshTick: _refreshTick,
                    onBookSelected: (_) => _triggerGlobalRefresh(),
                  ),
                ),
              ),
              StarryNightBackground(
                isCheckedIn: _isCheckedInToday,
                child: SafeArea(
                  bottom: false,
                  child: ProfileScreen(
                    repository: widget.repository,
                    refreshTick: _refreshTick,
                    onGoalUpdated: _triggerGlobalRefresh,
                  ),
                ),
              ),
            ],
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
          // Prevent momentary Home flash before initial check-in status resolves.
          if (!_initialCheckResolved)
            Positioned.fill(
              child: ColoredBox(color: theme.homeBackdropBase),
            ),
          // Fullscreen 4-stage unboxing check-in / replay ceremony above everything.
          if (_showCeremony)
            Positioned.fill(
              child: UnboxingCeremonyOverlay(
                key: ValueKey<int>(_ceremonySessionId),
                isReplay: _ceremonyIsReplay,
                enableVideo: widget.enableCeremonyVideo,
                onCommitCheckIn: _commitDailyCheckIn,
                onCompleted: _handleCeremonyCompleted,
              ),
            ),
        ],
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
    final theme = AppThemeScope.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      decoration: BoxDecoration(
        color: theme.surfaceCard.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(
          color: theme.borderHighlight.withValues(alpha: 0.55),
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
                      ? theme.accentPrimary.withValues(alpha: 0.2)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      selected ? activeIcon : icon,
                      size: 19,
                      color: selected ? theme.accentSoft : theme.textMuted,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      label,
                      style: TextStyle(
                        color: selected ? theme.textPrimary : theme.textMuted,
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
