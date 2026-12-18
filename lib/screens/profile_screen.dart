import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/user_data_models.dart';
import '../services/app_update_service.dart';
import '../services/audio_manager.dart';
import '../services/study_session_persistence.dart';
import '../services/user_data_backup.dart';
import '../services/vocab_repository.dart';
import '../services/voice_pack_manager.dart';
import '../theme/app_theme.dart';
import '../utils/app_haptics.dart';
import '../widgets/app_update_dialog.dart';
import '../widgets/hakimi_mascot.dart';
import 'plan_history_screen.dart';

/// Computes the estimated completion date label for the active wordbook
/// based on [remainingUnlearned] words and [dailyNewGoal] words per day.
String formatEstimatedFinishDate({
  required int remainingUnlearned,
  required int dailyNewGoal,
  DateTime? now,
}) {
  if (remainingUnlearned <= 0) {
    return '当前词书已学完';
  }
  final safeDaily = dailyNewGoal <= 0 ? 1 : dailyNewGoal;
  final daysNeeded = (remainingUnlearned / safeDaily).ceil();
  final base = now ?? DateTime.now();
  final today = DateTime(base.year, base.month, base.day);
  final finishDate = today.add(Duration(days: daysNeeded));
  return '${finishDate.year}年${finishDate.month}月${finishDate.day}日 学完';
}

/// Minimalist profile overview screen displaying editable user identity,
/// check-in streaks, word mastery statistics, dual-wheel study plan card,
/// offline dictionary metadata, and reserved extension slots.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.repository,
    required this.refreshTick,
    required this.onGoalUpdated,
  });

  final VocabRepository repository;
  final int refreshTick;
  final VoidCallback onGoalUpdated;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  ProfileOverviewData? _overview;
  AppVersionInfo? _appVersion;
  bool _loading = true;
  bool _checkingUpdate = false;
  bool _exportingBackup = false;
  bool _importingBackup = false;
  bool _clearingUserData = false;

  @override
  void initState() {
    super.initState();
    _loadOverview();
    _loadAppVersion();
    unawaited(VoicePackManager.instance.initialize());
  }

  Future<void> _loadAppVersion() async {
    final info = await AppUpdateService.instance.getCurrentVersionInfo();
    if (!mounted || info == null) return;
    setState(() => _appVersion = info);
  }

  void _showSnack(String message) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        duration: const Duration(milliseconds: 2400),
        content: Text(message),
      ),
    );
  }

  Future<void> _handleCheckUpdate() async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    try {
      final result = await AppUpdateService.instance.checkForUpdate();
      if (!mounted) return;
      if (result.currentVersion != null && _appVersion == null) {
        setState(() => _appVersion = result.currentVersion);
      }
      if (result.isError) {
        _showSnack(result.errorMessage ?? '检查更新失败，请稍后重试');
        return;
      }
      if (result.hasUpdate && result.latestRelease != null) {
        await showAppUpdateDialog(
          context,
          release: result.latestRelease!,
        );
        return;
      }
      final versionText =
          result.currentVersion?.displayLabel ?? _appVersion?.displayLabel;
      _showSnack(
        versionText != null ? '当前已是最新版本 ($versionText)' : '当前已是最新版本',
      );
    } finally {
      if (mounted) {
        setState(() => _checkingUpdate = false);
      }
    }
  }

  Future<void> _handleExportBackup() async {
    if (_exportingBackup || _importingBackup || _clearingUserData) return;
    setState(() => _exportingBackup = true);
    try {
      final jsonContent = await widget.repository.exportUserDataBackupJson();
      final bytes = Uint8List.fromList(utf8.encode(jsonContent));
      final fileName = UserDataBackup.defaultBackupFileName();

      try {
        final savedUri = await FilePicker.saveFile(
          fileName: fileName,
          bytes: bytes,
          mimeType: 'application/json',
          dialogTitle: '导出学习数据备份',
          windowsOptions: const WindowsOptions(
            saveExtensions: ['json'],
          ),
          darwinOptions: const DarwinOptions(
            saveExtensions: ['json'],
          ),
          linuxOptions: const LinuxOptions(
            saveExtensions: ['json'],
          ),
        );
        if (!mounted) return;
        if (savedUri == null) {
          _showSnack('已取消导出备份');
          return;
        }
        _showSnack('学习备份已导出：$fileName');
      } on UnsupportedError {
        await _exportBackupToFallbackDirectory(fileName, bytes);
      } on MissingPluginException {
        await _exportBackupToFallbackDirectory(fileName, bytes);
      } on PlatformException {
        await _exportBackupToFallbackDirectory(fileName, bytes);
      }
    } catch (_) {
      if (!mounted) return;
      _showSnack('导出学习备份失败，请稍后重试');
    } finally {
      if (mounted) {
        setState(() => _exportingBackup = false);
      }
    }
  }

  Future<void> _exportBackupToFallbackDirectory(
    String fileName,
    Uint8List bytes,
  ) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final fallbackFile = File(p.join(dir.path, fileName));
      await fallbackFile.parent.create(recursive: true);
      await fallbackFile.writeAsBytes(bytes, flush: true);
      if (!mounted) return;
      _showSnack('已保存备份至：${fallbackFile.path}');
    } catch (_) {
      if (!mounted) return;
      _showSnack('当前平台暂不支持文件保存对话框，导出失败');
    }
  }

  Future<void> _handleImportBackup() async {
    if (_importingBackup || _exportingBackup || _clearingUserData) return;
    setState(() => _importingBackup = true);
    try {
      PlatformFile? picked;
      try {
        picked = await FilePicker.pickFile(
          dialogTitle: '选择学习备份文件 (JSON)',
          type: FileType.custom,
          allowedExtensions: const ['json'],
        );
      } on PlatformException {
        picked = await FilePicker.pickFile(
          dialogTitle: '选择学习备份文件 (JSON)',
          type: FileType.any,
        );
      }

      if (picked == null || !mounted) return;

      final bytes = await picked.readAsBytes();
      final String jsonContent;
      try {
        jsonContent = utf8.decode(bytes, allowMalformed: false);
      } on FormatException {
        if (!mounted) return;
        _showSnack('备份文件编码无效或已损坏，请选择正确的 JSON 备份文件');
        return;
      }

      final UserDataBackup parsed;
      try {
        parsed = UserDataBackup.parseAndValidate(jsonContent);
      } on BackupValidationException catch (e) {
        if (!mounted) return;
        _showSnack('无法导入：${e.message}');
        return;
      }

      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        barrierColor: Colors.black.withValues(alpha: 0.72),
        builder: (_) => _ImportBackupConfirmDialog(
          fileName: picked!.name,
          summary: parsed.summary,
        ),
      );
      if (confirmed != true || !mounted) return;

      final summary =
          await widget.repository.importUserDataBackupJson(jsonContent);
      await StudySessionPersistence.clearAllSnapshots();
      if (!mounted) return;
      await _loadOverview(silent: true);
      if (!mounted) return;
      final restoredThemeId = _overview?.themePackId;
      if (restoredThemeId != null) {
        AppThemeScope.controllerOf(context).selectById(restoredThemeId);
      }
      widget.onGoalUpdated();
      _showSnack(
        '恢复成功：${summary.wordProgressCount} 个学习词条，${summary.dailyLogCount} 天打卡记录',
      );
    } on BackupValidationException catch (e) {
      if (!mounted) return;
      _showSnack('导入失败：${e.message}');
    } catch (_) {
      if (!mounted) return;
      _showSnack('导入学习备份失败，请确认文件可读且未损坏');
    } finally {
      if (mounted) {
        setState(() => _importingBackup = false);
      }
    }
  }

  @override
  void didUpdateWidget(covariant ProfileScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshTick != oldWidget.refreshTick) {
      _loadOverview(silent: true);
    }
  }

  Future<void> _loadOverview({bool silent = false}) async {
    if (!silent && mounted) {
      setState(() => _loading = true);
    }
    try {
      final data = await widget.repository.loadProfileOverview();
      AppHaptics.setEnabled(data.hapticEnabled);
      if (!mounted) return;
      AppThemeScope.controllerOf(context).selectById(data.themePackId);
      setState(() {
        _overview = data;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _openNicknameEditor(String currentNickname) async {
    final updated = await showDialog<String>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.68),
      builder: (_) => _NicknameEditorDialog(initialNickname: currentNickname),
    );
    if (updated == null || !mounted) return;
    final trimmed = updated.trim();
    if (trimmed.isEmpty || trimmed == currentNickname) return;

    await widget.repository.updateNickname(trimmed);
    if (!mounted) return;
    await _loadOverview(silent: true);
    widget.onGoalUpdated();
  }

  Future<void> _openStudyPlanSheet(ProfileOverviewData data) async {
    final result = await showModalBottomSheet<
        ({int dailyNewGoal, int dailyReviewCap})>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.68),
      builder: (_) => _StudyPlanPickerSheet(
        initialDailyNewGoal: data.dailyNewGoal,
        initialDailyReviewCap: data.dailyReviewCap,
        remainingUnlearned: data.remainingUnlearnedInCurrentBook,
        currentBookName: data.currentBook?.name,
      ),
    );
    if (result == null || !mounted) return;

    await widget.repository.updateStudyPlanGoals(
      dailyNewGoal: result.dailyNewGoal,
      dailyReviewCap: result.dailyReviewCap,
    );
    if (!mounted) return;
    await _loadOverview(silent: true);
    widget.onGoalUpdated();
  }

  Future<void> _handleSelectAccent(PronunciationAccent accent) async {
    final current = _overview;
    if (current == null || current.pronunciationAccent == accent) return;
    AppHaptics.selectionClick();
    setState(() {
      _overview = ProfileOverviewData(
        userStats: current.userStats,
        metadata: current.metadata,
        currentBook: current.currentBook,
        currentBookProgress: current.currentBookProgress,
        nickname: current.nickname,
        dailyNewGoal: current.dailyNewGoal,
        dailyReviewCap: current.dailyReviewCap,
        completedPlanCount: current.completedPlanCount,
        pronunciationAccent: accent,
        hapticEnabled: current.hapticEnabled,
        themePackId: current.themePackId,
        showCatTree: current.showCatTree,
      );
    });
    await widget.repository.updatePronunciationAccent(accent);
    if (!mounted) return;
    await _loadOverview(silent: true);
  }

  Future<void> _handleToggleHaptic(bool enabled) async {
    final current = _overview;
    if (current == null || current.hapticEnabled == enabled) return;
    AppHaptics.setEnabled(enabled);
    if (enabled) {
      AppHaptics.selectionClick();
    }
    setState(() {
      _overview = ProfileOverviewData(
        userStats: current.userStats,
        metadata: current.metadata,
        currentBook: current.currentBook,
        currentBookProgress: current.currentBookProgress,
        nickname: current.nickname,
        dailyNewGoal: current.dailyNewGoal,
        dailyReviewCap: current.dailyReviewCap,
        completedPlanCount: current.completedPlanCount,
        pronunciationAccent: current.pronunciationAccent,
        hapticEnabled: enabled,
        themePackId: current.themePackId,
        showCatTree: current.showCatTree,
      );
    });
    await widget.repository.updateHapticEnabled(enabled);
    if (!mounted) return;
    await _loadOverview(silent: true);
  }

  Future<void> _handleToggleShowCatTree(bool show) async {
    final current = _overview;
    if (current == null || current.showCatTree == show) return;
    AppHaptics.selectionClick();
    setState(() {
      _overview = ProfileOverviewData(
        userStats: current.userStats,
        metadata: current.metadata,
        currentBook: current.currentBook,
        currentBookProgress: current.currentBookProgress,
        nickname: current.nickname,
        dailyNewGoal: current.dailyNewGoal,
        dailyReviewCap: current.dailyReviewCap,
        completedPlanCount: current.completedPlanCount,
        pronunciationAccent: current.pronunciationAccent,
        hapticEnabled: current.hapticEnabled,
        themePackId: current.themePackId,
        showCatTree: show,
      );
    });
    await widget.repository.updateShowCatTree(show);
    if (!mounted) return;
    await _loadOverview(silent: true);
  }

  Future<void> _handleSelectThemePack(AppThemePack pack) async {
    AppHaptics.selectionClick();
    AppThemeScope.controllerOf(context).selectPack(pack);
    final current = _overview;
    if (current != null && current.themePackId != pack.id) {
      setState(() {
        _overview = ProfileOverviewData(
          userStats: current.userStats,
          metadata: current.metadata,
          currentBook: current.currentBook,
          currentBookProgress: current.currentBookProgress,
          nickname: current.nickname,
          dailyNewGoal: current.dailyNewGoal,
          dailyReviewCap: current.dailyReviewCap,
          completedPlanCount: current.completedPlanCount,
          pronunciationAccent: current.pronunciationAccent,
          hapticEnabled: current.hapticEnabled,
          themePackId: pack.id,
          showCatTree: current.showCatTree,
        );
      });
    }
    await widget.repository.updateThemePackId(pack.id);
    if (!mounted) return;
    await _loadOverview(silent: true);
  }

  Future<void> _openThemePackSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.68),
      builder: (_) => _ThemePackPickerSheet(
        onSelectPack: _handleSelectThemePack,
      ),
    );
  }

  Future<void> _openVoicePackSheet() async {
    unawaited(VoicePackManager.instance.initialize());
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.68),
      builder: (_) => _VoicePackPickerSheet(
        onNotify: _showSnack,
      ),
    );
  }

  Future<void> _handleClearUserData() async {
    if (_clearingUserData) return;
    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.72),
      builder: (_) => const _ClearUserDataConfirmDialog(),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _clearingUserData = true);
    try {
      await widget.repository.clearAllUserData();
      await StudySessionPersistence.clearAllSnapshots();
      if (!mounted) return;
      await _loadOverview(silent: true);
      if (!mounted) return;
      widget.onGoalUpdated();
      final messenger = ScaffoldMessenger.maybeOf(context);
      messenger?.hideCurrentSnackBar();
      messenger?.showSnackBar(
        const SnackBar(
          duration: Duration(milliseconds: 2200),
          content: Text('已清除所有用户学习数据'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _clearingUserData = false);
      }
    }
  }

  Future<void> _openPlanHistory() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlanHistoryScreen(
          repository: widget.repository,
          onHistoryMutated: () {
            _loadOverview(silent: true);
            widget.onGoalUpdated();
          },
        ),
      ),
    );
    if (!mounted) return;
    await _loadOverview(silent: true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    if (_loading) {
      return Center(
        child: CircularProgressIndicator(
          strokeWidth: 2.2,
          color: theme.accentPrimary,
        ),
      );
    }

    final data = _overview;
    if (data == null) {
      return Center(
        child: FilledButton(
          onPressed: _loadOverview,
          child: const Text('重新加载统计'),
        ),
      );
    }

    final stats = data.userStats;
    final meta = data.metadata;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final remainingUnlearned = data.remainingUnlearnedInCurrentBook;
    final estimatedFinishText = formatEstimatedFinishDate(
      remainingUnlearned: remainingUnlearned,
      dailyNewGoal: data.dailyNewGoal,
    );

    return SingleChildScrollView(
      key: const Key('profile_scroll_view'),
      padding: EdgeInsets.fromLTRB(20, 14, 20, 156 + bottomInset),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '我的星穹档案',
                style: TextStyle(
                  color: theme.textPrimary,
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 18),
              // Summary identity & streak banner.
              StarryGlassCard(
                highlighted: true,
                padding: const EdgeInsets.all(20),
                child: Row(
                  children: [
                    HakimiAvatarSlot(
                      variant: stats.checkedInStreak > 0
                          ? HakimiSpriteVariant.boxCheer
                          : HakimiSpriteVariant.idle,
                      width: 58,
                      height: 76,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  data.nickname,
                                  key: const Key('profile_nickname_text'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: theme.textPrimary,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Material(
                                color: Colors.transparent,
                                child: InkWell(
                                  key: const Key('profile_edit_nickname_btn'),
                                  onTap: () =>
                                      _openNicknameEditor(data.nickname),
                                  borderRadius: BorderRadius.circular(99),
                                  child: Tooltip(
                                    message: '编辑昵称',
                                    child: Container(
                                      padding: const EdgeInsets.all(5),
                                      decoration: BoxDecoration(
                                        color: theme.accentPrimary
                                            .withValues(alpha: 0.14),
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: theme.accentSoft
                                              .withValues(alpha: 0.28),
                                          width: 0.8,
                                        ),
                                      ),
                                      child: Icon(
                                        Icons.edit_rounded,
                                        size: 13,
                                        color: theme.accentSoft,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          Text(
                            data.currentBook != null
                                ? '当前在学：${data.currentBook!.name}'
                                : '离线词库已就绪',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: theme.textSecondary,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const GeminiStarEmblem(size: 16, glowIntensity: 0.9),
                            const SizedBox(width: 5),
                            Text(
                              '${stats.checkedInStreak} 天',
                              style: TextStyle(
                                color: theme.accentTertiary,
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '连续打卡',
                          style: TextStyle(
                            color: theme.textMuted,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              // Study statistics grid.
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 1.75,
                children: [
                  _ProfileStatCard(
                    label: '累计打卡',
                    value: '${stats.totalCheckedInDays}',
                    suffix: '天',
                    accent: theme.accentTertiary,
                  ),
                  _ProfileStatCard(
                    label: '累计已掌握',
                    value: '${stats.totalCompletedCount}',
                    suffix: '词',
                    accent: theme.successColor,
                  ),
                  _ProfileStatCard(
                    label: '正在学习',
                    value: '${stats.learningCount}',
                    suffix: '词',
                    accent: theme.accentSecondary,
                  ),
                  _ProfileStatCard(
                    label: '生词本收藏',
                    value: '${stats.notebookCount}',
                    suffix: '词',
                    accent: theme.accentSoft,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              // Dedicated entry to completed short-term plans ("星光足迹").
              StarryGlassCard(
                key: const Key('profile_plan_history_card'),
                highlighted: true,
                borderRadius: 22,
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 16,
                ),
                onTap: _openPlanHistory,
                child: Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: theme.accentPrimary.withValues(alpha: 0.14),
                        border: Border.all(
                          color: theme.accentSoft.withValues(alpha: 0.34),
                        ),
                      ),
                      child: const Center(
                        child: GeminiStarEmblem(size: 20, glowIntensity: 0.95),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '星光足迹 · 已完成 Plan',
                            style: TextStyle(
                              color: theme.textPrimary,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '回顾每一次专注兑现的短期目标',
                            style: TextStyle(
                              color: theme.textMuted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      key: const Key('profile_plan_history_count'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: theme.accentPrimary.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(
                          color: theme.accentSoft.withValues(alpha: 0.38),
                          width: 0.9,
                        ),
                      ),
                      child: Text(
                        '累计 ${data.completedPlanCount} 项',
                        style: TextStyle(
                          color: theme.accentSoft,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      Icons.arrow_forward_ios_rounded,
                      size: 13,
                      color: theme.accentSoft.withValues(alpha: 0.72),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              // Clickable Study Plan card opening dual-wheel bottom sheet.
              StarryGlassCard(
                key: const Key('profile_study_plan_card'),
                highlighted: true,
                padding: const EdgeInsets.all(18),
                borderRadius: 22,
                onTap: () => _openStudyPlanSheet(data),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          '学习计划',
                          style: TextStyle(
                            color: theme.textPrimary,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '点击调整',
                          style: TextStyle(
                            color: theme.textMuted,
                            fontSize: 11.5,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.arrow_forward_ios_rounded,
                          size: 12,
                          color: theme.accentSoft.withValues(alpha: 0.72),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: _StudyPlanMetricTile(
                            key: const Key('profile_daily_new_tile'),
                            label: '每日新学',
                            valueText: '${data.dailyNewGoal} 词',
                            accent: theme.accentSoft,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _StudyPlanMetricTile(
                            key: const Key('profile_daily_review_tile'),
                            label: '每日复习上限',
                            valueText: '${data.dailyReviewCap} 词',
                            accent: theme.accentSecondary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: theme.bgDeep.withValues(alpha: 0.78),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: theme.borderSubtle,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.event_available_rounded,
                            size: 15,
                            color: theme.accentTertiary.withValues(alpha: 0.9),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              remainingUnlearned > 0
                                  ? '预计 $estimatedFinishText'
                                  : estimatedFinishText,
                              key: const Key('profile_estimated_finish_date'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: theme.textPrimary,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          if (remainingUnlearned > 0) ...[
                            const SizedBox(width: 8),
                            Text(
                              '剩余 $remainingUnlearned 词',
                              style: TextStyle(
                                color: theme.textMuted,
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              // Compact default pronunciation accent preference (US / UK).
              StarryGlassCard(
                key: const Key('profile_pronunciation_card'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 13,
                ),
                borderRadius: 20,
                child: Row(
                  children: [
                    Icon(
                      Icons.volume_up_rounded,
                      size: 18,
                      color: theme.accentSoft.withValues(alpha: 0.88),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '默认发音',
                        style: TextStyle(
                          color: theme.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    _AccentSegmentedSwitch(
                      selected: data.pronunciationAccent,
                      onChanged: _handleSelectAccent,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              // Interactive haptic feedback preference (disabled by default).
              StarryGlassCard(
                key: const Key('profile_haptic_card'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 9,
                ),
                borderRadius: 20,
                child: Row(
                  children: [
                    Icon(
                      Icons.vibration_rounded,
                      size: 18,
                      color: theme.accentSoft.withValues(alpha: 0.88),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '交互震动反馈',
                        style: TextStyle(
                          color: theme.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Switch(
                      key: const Key('profile_haptic_switch'),
                      value: data.hapticEnabled,
                      onChanged: _handleToggleHaptic,
                      thumbColor: WidgetStateProperty.resolveWith((states) {
                        if (states.contains(WidgetState.selected)) {
                          return theme.textPrimary;
                        }
                        return theme.textSecondary;
                      }),
                      trackColor: WidgetStateProperty.resolveWith((states) {
                        if (states.contains(WidgetState.selected)) {
                          return theme.accentPrimary.withValues(alpha: 0.65);
                        }
                        return theme.bgDeep.withValues(alpha: 0.9);
                      }),
                      trackOutlineColor:
                          WidgetStateProperty.resolveWith((states) {
                        if (states.contains(WidgetState.selected)) {
                          return theme.accentSoft.withValues(alpha: 0.55);
                        }
                        return theme.borderSubtle;
                      }),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              // Study screen sleeping cat tree companion toggle (enabled by default).
              StarryGlassCard(
                key: const Key('profile_cat_tree_card'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 9,
                ),
                borderRadius: 20,
                child: Row(
                  children: [
                    Icon(
                      Icons.pets_rounded,
                      size: 18,
                      color: theme.accentSoft.withValues(alpha: 0.88),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '背词界面猫爬架小猫',
                        style: TextStyle(
                          color: theme.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Switch(
                      key: const Key('profile_cat_tree_switch'),
                      value: data.showCatTree,
                      onChanged: _handleToggleShowCatTree,
                      thumbColor: WidgetStateProperty.resolveWith((states) {
                        if (states.contains(WidgetState.selected)) {
                          return theme.textPrimary;
                        }
                        return theme.textSecondary;
                      }),
                      trackColor: WidgetStateProperty.resolveWith((states) {
                        if (states.contains(WidgetState.selected)) {
                          return theme.accentPrimary.withValues(alpha: 0.65);
                        }
                        return theme.bgDeep.withValues(alpha: 0.9);
                      }),
                      trackOutlineColor:
                          WidgetStateProperty.resolveWith((states) {
                        if (states.contains(WidgetState.selected)) {
                          return theme.accentSoft.withValues(alpha: 0.55);
                        }
                        return theme.borderSubtle;
                      }),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              // Theme skin switcher preference opening instant live theme sheet.
              StarryGlassCard(
                key: const Key('profile_theme_pack_card'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 14,
                ),
                borderRadius: 20,
                onTap: _openThemePackSheet,
                child: Row(
                  children: [
                    Icon(
                      Icons.palette_outlined,
                      size: 18,
                      color: theme.accentSoft.withValues(alpha: 0.88),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '主题皮肤',
                        style: TextStyle(
                          color: theme.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    _ThemePreviewDots(colors: theme.previewColors),
                    const SizedBox(width: 8),
                    Text(
                      theme.name,
                      key: const Key('profile_current_theme_name'),
                      style: TextStyle(
                        color: theme.accentSoft,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      Icons.arrow_forward_ios_rounded,
                      size: 13,
                      color: theme.accentSoft.withValues(alpha: 0.72),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              // Character voice pack selector opening dark voice pack sheet.
              ListenableBuilder(
                listenable: VoicePackManager.instance,
                builder: (context, _) {
                  final activeVoicePack = VoicePackManager.instance.activePack;
                  return StarryGlassCard(
                    key: const Key('profile_voice_pack_card'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 14,
                    ),
                    borderRadius: 20,
                    onTap: _openVoicePackSheet,
                    child: Row(
                      children: [
                        Icon(
                          Icons.record_voice_over_outlined,
                          size: 18,
                          color: theme.accentSoft.withValues(alpha: 0.88),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          '角色音色',
                          style: TextStyle(
                            color: theme.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            activeVoicePack.name,
                            key: const Key('profile_current_voice_pack_name'),
                            textAlign: TextAlign.right,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: theme.accentSoft,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Icon(
                          Icons.arrow_forward_ios_rounded,
                          size: 13,
                          color: theme.accentSoft.withValues(alpha: 0.72),
                        ),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 16),
              // Offline database overview card.
              StarryGlassCard(
                padding: const EdgeInsets.all(18),
                borderRadius: 22,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '离线词库信息',
                      style: TextStyle(
                        color: theme.textPrimary,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _InfoRow(
                      label: '本地总词条',
                      value: '${meta.totalWords} 词',
                    ),
                    const SizedBox(height: 8),
                    _InfoRow(
                      label: '内置词书',
                      value: '${meta.totalBooks} 本',
                    ),
                    const SizedBox(height: 8),
                    _InfoRow(
                      label: '词库架构版本',
                      value: 'v${meta.schemaVersion} · 双库分离',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              // Reserved extension slots for subsequent stages.
              StarryGlassCard(
                key: const Key('profile_reserved_slots_card'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 8,
                ),
                borderRadius: 22,
                child: Column(
                  children: [
                    const _ReservedSlotRow(
                      icon: Icons.bookmark_border_rounded,
                      title: '我的生词本与自建词卡',
                      tag: '即将上线',
                    ),
                    Divider(height: 1, color: theme.borderSubtle),
                    const _ReservedSlotRow(
                      icon: Icons.calendar_month_outlined,
                      title: '星芒打卡日历与学习热力图',
                      tag: '即将上线',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              // Application version & in-app update check card.
              ValueListenableBuilder<AppUpdateReleaseInfo?>(
                valueListenable:
                    AppUpdateService.instance.availableUpdateNotifier,
                builder: (context, availableRelease, _) {
                  final versionSubtitle = _appVersion != null
                      ? '当前版本 ${_appVersion!.displayLabel}'
                      : '当前版本检测中';
                  return StarryGlassCard(
                    key: const Key('profile_check_update_card'),
                    highlighted: availableRelease != null,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 15,
                    ),
                    borderRadius: 20,
                    onTap: _checkingUpdate ? null : _handleCheckUpdate,
                    child: Row(
                      children: [
                        Icon(
                          Icons.system_update_outlined,
                          size: 19,
                          color: availableRelease != null
                              ? theme.accentTertiary
                              : theme.accentSoft.withValues(alpha: 0.88),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '检查更新',
                                style: TextStyle(
                                  color: theme.textPrimary,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                versionSubtitle,
                                key: const Key('profile_app_version_text'),
                                style: TextStyle(
                                  color: theme.textMuted,
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (_checkingUpdate)
                          SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: theme.accentPrimary,
                            ),
                          )
                        else ...[
                          if (availableRelease != null) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: theme.accentTertiary
                                    .withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(99),
                                border: Border.all(
                                  color: theme.accentTertiary
                                      .withValues(alpha: 0.42),
                                  width: 0.8,
                                ),
                              ),
                              child: Text(
                                '新版 ${availableRelease.versionLabel}',
                                style: TextStyle(
                                  color: theme.accentTertiary,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                          Icon(
                            Icons.arrow_forward_ios_rounded,
                            size: 13,
                            color: theme.accentSoft.withValues(alpha: 0.72),
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 16),
              // Data management: JSON backup export & import.
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 8),
                child: Text(
                  '数据管理',
                  style: TextStyle(
                    color: theme.textMuted,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              StarryGlassCard(
                key: const Key('profile_backup_card'),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                borderRadius: 20,
                child: Column(
                  children: [
                    _DataActionRow(
                      rowKey: const Key('profile_export_backup_btn'),
                      icon: Icons.file_upload_outlined,
                      iconColor: theme.accentSecondary,
                      title: '导出学习备份',
                      subtitle: '将学习进度、打卡记录、生词收藏与偏好导出为 JSON',
                      loading: _exportingBackup,
                      onTap: _exportingBackup ? null : _handleExportBackup,
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Divider(
                        height: 1,
                        color: theme.borderSubtle,
                      ),
                    ),
                    _DataActionRow(
                      rowKey: const Key('profile_import_backup_btn'),
                      icon: Icons.file_download_outlined,
                      iconColor: theme.successColor,
                      title: '导入学习备份',
                      subtitle: '从本地 JSON 备份文件一键还原学习记录与偏好',
                      loading: _importingBackup,
                      onTap: _importingBackup ? null : _handleImportBackup,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              // Permanent danger action: clear all user-generated study data.
              Material(
                color: Colors.transparent,
                child: InkWell(
                  key: const Key('profile_clear_user_data_btn'),
                  onTap: _clearingUserData ? null : _handleClearUserData,
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 15,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF23131E).withValues(alpha: 0.84),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: theme.dangerColor.withValues(alpha: 0.34),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.delete_outline_rounded,
                          size: 19,
                          color: theme.dangerColor.withValues(alpha: 0.92),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                '清除用户学习数据',
                                style: TextStyle(
                                  color: Color(0xFFFCA5A5),
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '清空打卡、背词与复习进度、生词本与计划，不影响词库与基础偏好',
                                style: TextStyle(
                                  color: theme.textMuted,
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (_clearingUserData)
                          SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: theme.dangerColor,
                            ),
                          )
                        else
                          Icon(
                            Icons.arrow_forward_ios_rounded,
                            size: 13,
                            color: theme.dangerColor.withValues(alpha: 0.72),
                          ),
                      ],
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

class _ThemePreviewDots extends StatelessWidget {
  const _ThemePreviewDots({required this.colors});

  final List<Color> colors;

  @override
  Widget build(BuildContext context) {
    final visible = colors.length > 3 ? colors.sublist(1) : colors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < visible.length; i++) ...[
          if (i > 0) const SizedBox(width: 4),
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: visible[i],
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.22),
                width: 0.8,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _ThemePackPickerSheet extends StatelessWidget {
  const _ThemePackPickerSheet({
    required this.onSelectPack,
  });

  final ValueChanged<AppThemePack> onSelectPack;

  @override
  Widget build(BuildContext context) {
    final activeTheme = AppThemeScope.of(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Container(
      key: const Key('theme_pack_picker_sheet'),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            activeTheme.surfaceElevated,
            activeTheme.bgDeep,
          ],
        ),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(
          top: BorderSide(
            color: activeTheme.borderHighlight.withValues(alpha: 0.72),
            width: 1,
          ),
        ),
      ),
      padding: EdgeInsets.fromLTRB(20, 12, 20, 20 + bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: activeTheme.textMuted.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              const GeminiStarEmblem(size: 16, glowIntensity: 0.85),
              const SizedBox(width: 8),
              Text(
                '选择主题皮肤',
                style: TextStyle(
                  color: activeTheme.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              TextButton(
                key: const Key('theme_pack_picker_close_btn'),
                onPressed: () => Navigator.of(context).pop(),
                style: TextButton.styleFrom(
                  foregroundColor: activeTheme.textSecondary,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  minimumSize: const Size(0, 34),
                ),
                child: const Text('完成'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '点击即刻切换全站配色与氛围，无需重启应用',
            style: TextStyle(
              color: activeTheme.textMuted,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 16),
          for (var i = 0; i < AppThemePacks.builtIn.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            _ThemePackOptionTile(
              pack: AppThemePacks.builtIn[i],
              selected: AppThemePacks.builtIn[i].id == activeTheme.id,
              activeTheme: activeTheme,
              onTap: () => onSelectPack(AppThemePacks.builtIn[i]),
            ),
          ],
        ],
      ),
    );
  }
}

class _ThemePackOptionTile extends StatelessWidget {
  const _ThemePackOptionTile({
    required this.pack,
    required this.selected,
    required this.activeTheme,
    required this.onTap,
  });

  final AppThemePack pack;
  final bool selected;
  final AppThemePack activeTheme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(20);
    return Material(
      color: Colors.transparent,
      borderRadius: radius,
      child: Ink(
        decoration: BoxDecoration(
          borderRadius: radius,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              pack.bgDeep.withValues(alpha: 0.96),
              pack.bgIndigo.withValues(alpha: 0.92),
            ],
          ),
          border: Border.all(
            color: selected
                ? pack.accentPrimary.withValues(alpha: 0.85)
                : activeTheme.borderSubtle,
            width: selected ? 1.5 : 1.0,
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: pack.accentPrimary.withValues(alpha: 0.18),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ]
              : null,
        ),
        child: InkWell(
          key: Key('theme_pack_option_${pack.id}'),
          onTap: onTap,
          borderRadius: radius,
          splashColor: pack.accentPrimary.withValues(alpha: 0.18),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
            child: Row(
              children: [
                // Mini swatch capsule showcasing the pack's gradient & accents.
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        pack.bgVoid,
                        pack.bgIndigo,
                        pack.accentPrimary.withValues(alpha: 0.75),
                      ],
                    ),
                    border: Border.all(
                      color: pack.accentSoft.withValues(alpha: 0.45),
                      width: 1,
                    ),
                  ),
                  child: Center(
                    child: Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: pack.accentSoft,
                        boxShadow: [
                          BoxShadow(
                            color: pack.accentPrimary.withValues(alpha: 0.75),
                            blurRadius: 8,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              pack.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: pack.textPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (pack.isDefault) ...[
                            const SizedBox(width: 7),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: pack.accentPrimary.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(99),
                                border: Border.all(
                                  color:
                                      pack.accentSoft.withValues(alpha: 0.35),
                                  width: 0.7,
                                ),
                              ),
                              child: Text(
                                '默认',
                                style: TextStyle(
                                  color: pack.accentSoft,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        pack.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: pack.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                if (selected)
                  Container(
                    key: Key('theme_pack_selected_${pack.id}'),
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: pack.accentPrimary,
                    ),
                    child: Icon(
                      Icons.check_rounded,
                      size: 16,
                      color: pack.onAccentPrimary,
                    ),
                  )
                else
                  Icon(
                    Icons.radio_button_unchecked_rounded,
                    size: 22,
                    color: pack.textMuted.withValues(alpha: 0.75),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AccentSegmentedSwitch extends StatelessWidget {
  const _AccentSegmentedSwitch({
    required this.selected,
    required this.onChanged,
  });

  final PronunciationAccent selected;
  final ValueChanged<PronunciationAccent> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: theme.bgDeep.withValues(alpha: 0.82),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildOption(
            key: const Key('profile_accent_us_btn'),
            accent: PronunciationAccent.us,
            theme: theme,
          ),
          _buildOption(
            key: const Key('profile_accent_uk_btn'),
            accent: PronunciationAccent.uk,
            theme: theme,
          ),
        ],
      ),
    );
  }

  Widget _buildOption({
    required Key key,
    required PronunciationAccent accent,
    required AppThemePack theme,
  }) {
    final active = selected == accent;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: key,
        onTap: () => onChanged(accent),
        borderRadius: BorderRadius.circular(9),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: active
                ? theme.accentPrimary.withValues(alpha: 0.24)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Text(
            accent.label,
            style: TextStyle(
              color: active ? theme.textPrimary : theme.textMuted,
              fontSize: 12.5,
              fontWeight: active ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

class _StudyPlanMetricTile extends StatelessWidget {
  const _StudyPlanMetricTile({
    super.key,
    required this.label,
    required this.valueText,
    required this.accent,
  });

  final String label;
  final String valueText;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: theme.bgDeep.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: theme.textMuted,
              fontSize: 11.5,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            valueText,
            style: TextStyle(
              color: accent,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _NicknameEditorDialog extends StatefulWidget {
  const _NicknameEditorDialog({required this.initialNickname});

  final String initialNickname;

  @override
  State<_NicknameEditorDialog> createState() => _NicknameEditorDialogState();
}

class _NicknameEditorDialogState extends State<_NicknameEditorDialog> {
  late final TextEditingController _controller;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialNickname);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _controller.text.trim();
    if (trimmed.isEmpty) {
      setState(() => _errorText = '昵称不能为空');
      return;
    }
    Navigator.of(context).pop(trimmed);
  }

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28),
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        decoration: BoxDecoration(
          color: theme.surfaceElevated,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: theme.borderHighlight),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.52),
              blurRadius: 28,
              offset: const Offset(0, 14),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '修改昵称',
              style: TextStyle(
                color: theme.textPrimary,
                fontSize: 16.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const Key('nickname_editor_input'),
              controller: _controller,
              autofocus: true,
              maxLength: 20,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              onChanged: (_) {
                if (_errorText != null) {
                  setState(() => _errorText = null);
                }
              },
              style: TextStyle(
                color: theme.textPrimary,
                fontSize: 14.5,
              ),
              decoration: InputDecoration(
                hintText: '输入你的星穹昵称',
                hintStyle: TextStyle(color: theme.textMuted),
                errorText: _errorText,
                filled: true,
                fillColor: theme.bgDeep,
                counterStyle: TextStyle(
                  color: theme.textMuted,
                  fontSize: 11,
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: theme.borderSubtle),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: theme.borderSubtle),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: theme.accentPrimary),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: TextButton.styleFrom(
                    foregroundColor: theme.textSecondary,
                  ),
                  child: const Text('取消'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const Key('nickname_editor_save_btn'),
                  onPressed: _submit,
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.accentPrimary,
                    foregroundColor: theme.onAccentPrimary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    '保存',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CustomNumberDialog extends StatefulWidget {
  const _CustomNumberDialog({
    required this.title,
    required this.subtitle,
    required this.min,
    required this.max,
    this.initialValue,
  });

  final String title;
  final String subtitle;
  final int min;
  final int max;
  final int? initialValue;

  @override
  State<_CustomNumberDialog> createState() => _CustomNumberDialogState();
}

class _CustomNumberDialogState extends State<_CustomNumberDialog> {
  late final TextEditingController _controller;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.initialValue != null ? '${widget.initialValue}' : '',
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final parsed = int.tryParse(_controller.text.trim());
    if (parsed == null || parsed < widget.min || parsed > widget.max) {
      setState(() {
        _errorText = '请输入 ${widget.min} ~ ${widget.max} 之间的正整数';
      });
      return;
    }
    Navigator.of(context).pop(parsed);
  }

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28),
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        decoration: BoxDecoration(
          color: theme.surfaceElevated,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: theme.borderHighlight),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.52),
              blurRadius: 28,
              offset: const Offset(0, 14),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.title,
              style: TextStyle(
                color: theme.textPrimary,
                fontSize: 16.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              widget.subtitle,
              style: TextStyle(
                color: theme.textSecondary,
                fontSize: 12.5,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const Key('study_plan_custom_number_input'),
              controller: _controller,
              autofocus: true,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onSubmitted: (_) => _submit(),
              onChanged: (_) {
                if (_errorText != null) {
                  setState(() => _errorText = null);
                }
              },
              style: TextStyle(
                color: theme.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
              decoration: InputDecoration(
                hintText: '${widget.min} ~ ${widget.max}',
                hintStyle: TextStyle(color: theme.textMuted),
                suffixText: '词 / 天',
                suffixStyle: TextStyle(
                  color: theme.textMuted,
                  fontSize: 12.5,
                ),
                errorText: _errorText,
                filled: true,
                fillColor: theme.bgDeep,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: theme.borderSubtle),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: theme.borderSubtle),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: theme.accentPrimary),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: TextButton.styleFrom(
                    foregroundColor: theme.textSecondary,
                  ),
                  child: const Text('取消'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const Key('study_plan_custom_number_save_btn'),
                  onPressed: _submit,
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.accentPrimary,
                    foregroundColor: theme.onAccentPrimary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    '确定',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StudyPlanPickerSheet extends StatefulWidget {
  const _StudyPlanPickerSheet({
    required this.initialDailyNewGoal,
    required this.initialDailyReviewCap,
    required this.remainingUnlearned,
    this.currentBookName,
  });

  final int initialDailyNewGoal;
  final int initialDailyReviewCap;
  final int remainingUnlearned;
  final String? currentBookName;

  @override
  State<_StudyPlanPickerSheet> createState() => _StudyPlanPickerSheetState();
}

class _StudyPlanPickerSheetState extends State<_StudyPlanPickerSheet> {
  static final List<int> _newPresets = List<int>.generate(
    20,
    (index) => (index + 1) * 5,
  );
  static final List<int> _reviewPresets = List<int>.generate(
    14,
    (index) => 40 + index * 20,
  );

  static int get _customNewIndex => _newPresets.length; // 20
  static int get _customReviewIndex => _reviewPresets.length; // 14

  late final FixedExtentScrollController _newController;
  late final FixedExtentScrollController _reviewController;

  int _activeTab = 0;
  late int _newIndex;
  late int _reviewIndex;
  int? _customNewGoal;
  int? _customReviewCap;

  @override
  void initState() {
    super.initState();
    if (widget.initialDailyNewGoal > 100) {
      _newIndex = _customNewIndex;
      _customNewGoal = widget.initialDailyNewGoal.clamp(101, 500);
    } else {
      final presetIdx = _newPresets.indexOf(widget.initialDailyNewGoal);
      if (presetIdx != -1) {
        _newIndex = presetIdx;
      } else {
        _newIndex =
            ((widget.initialDailyNewGoal / 5).round() - 1).clamp(0, 19);
      }
    }

    if (widget.initialDailyReviewCap > 300) {
      _reviewIndex = _customReviewIndex;
      _customReviewCap = widget.initialDailyReviewCap.clamp(301, 1000);
    } else {
      final presetIdx = _reviewPresets.indexOf(widget.initialDailyReviewCap);
      if (presetIdx != -1) {
        _reviewIndex = presetIdx;
      } else {
        _reviewIndex =
            (((widget.initialDailyReviewCap - 40) / 20).round()).clamp(0, 13);
      }
    }

    _newController = FixedExtentScrollController(initialItem: _newIndex);
    _reviewController = FixedExtentScrollController(initialItem: _reviewIndex);
  }

  @override
  void dispose() {
    _newController.dispose();
    _reviewController.dispose();
    super.dispose();
  }

  int get _effectiveNewGoal {
    if (_newIndex == _customNewIndex) {
      return _customNewGoal ?? widget.initialDailyNewGoal;
    }
    return _newPresets[_newIndex];
  }

  int get _effectiveReviewCap {
    if (_reviewIndex == _customReviewIndex) {
      return _customReviewCap ?? widget.initialDailyReviewCap;
    }
    return _reviewPresets[_reviewIndex];
  }

  bool get _needsReviewWarning => _effectiveReviewCap < _effectiveNewGoal * 2;

  Future<bool> _promptCustomNewGoal() async {
    final value = await showDialog<int>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.68),
      builder: (_) => _CustomNumberDialog(
        title: '自定义每日新学',
        subtitle: '请输入 101 ~ 500 之间的正整数',
        min: 101,
        max: 500,
        initialValue: _customNewGoal,
      ),
    );
    if (value == null || !mounted) return false;
    setState(() {
      _customNewGoal = value;
      _newIndex = _customNewIndex;
    });
    return true;
  }

  Future<bool> _promptCustomReviewCap() async {
    final value = await showDialog<int>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.68),
      builder: (_) => _CustomNumberDialog(
        title: '自定义每日复习上限',
        subtitle: '请输入 301 ~ 1000 之间的正整数',
        min: 301,
        max: 1000,
        initialValue: _customReviewCap,
      ),
    );
    if (value == null || !mounted) return false;
    setState(() {
      _customReviewCap = value;
      _reviewIndex = _customReviewIndex;
    });
    return true;
  }

  Future<void> _handleConfirm() async {
    if (_newIndex == _customNewIndex && _customNewGoal == null) {
      setState(() => _activeTab = 0);
      final ok = await _promptCustomNewGoal();
      if (!ok || !mounted) return;
    }
    if (_reviewIndex == _customReviewIndex && _customReviewCap == null) {
      setState(() => _activeTab = 1);
      final ok = await _promptCustomReviewCap();
      if (!ok || !mounted) return;
    }

    Navigator.of(context).pop((
      dailyNewGoal: _effectiveNewGoal,
      dailyReviewCap: _effectiveReviewCap,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final finishText = formatEstimatedFinishDate(
      remainingUnlearned: widget.remainingUnlearned,
      dailyNewGoal: _effectiveNewGoal,
    );
    final daysNeeded = widget.remainingUnlearned > 0
        ? (widget.remainingUnlearned / _effectiveNewGoal).ceil()
        : 0;

    final newLabels = [
      for (final preset in _newPresets) '$preset 词',
      _customNewGoal != null ? '自定义 ($_customNewGoal 词)' : '自定义 (>100)',
    ];
    final reviewLabels = [
      for (final preset in _reviewPresets) '$preset 词',
      _customReviewCap != null ? '自定义 ($_customReviewCap 词)' : '自定义 (>300)',
    ];

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            theme.surfaceElevated,
            theme.bgDeep,
          ],
        ),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(
          top: BorderSide(
            color: theme.borderHighlight.withValues(alpha: 0.72),
            width: 1,
          ),
        ),
      ),
      padding: EdgeInsets.fromLTRB(20, 12, 20, 18 + bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: theme.textMuted.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Text(
                '调整学习计划',
                style: TextStyle(
                  color: theme.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                style: TextButton.styleFrom(
                  foregroundColor: theme.textSecondary,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  minimumSize: const Size(0, 34),
                ),
                child: const Text('取消'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Top segmented tab switcher.
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: theme.bgVoid.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: theme.borderSubtle),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _SegmentedPlanTab(
                    key: const Key('study_plan_tab_new'),
                    title: '每日新学',
                    valueBadge: _newIndex == _customNewIndex &&
                            _customNewGoal == null
                        ? '>100'
                        : '$_effectiveNewGoal 词',
                    selected: _activeTab == 0,
                    accent: theme.accentSoft,
                    onTap: () => setState(() => _activeTab = 0),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _SegmentedPlanTab(
                    key: const Key('study_plan_tab_review'),
                    title: '每日复习上限',
                    valueBadge: _reviewIndex == _customReviewIndex &&
                            _customReviewCap == null
                        ? '>300'
                        : '$_effectiveReviewCap 词',
                    selected: _activeTab == 1,
                    accent: theme.accentSecondary,
                    onTap: () => setState(() => _activeTab = 1),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          // Dual wheel panels kept alive via IndexedStack.
          IndexedStack(
            index: _activeTab,
            children: [
              // Panel 0: Daily New Goal Wheel.
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _DarkWheelPicker(
                    wheelKey: const Key('study_plan_new_wheel'),
                    controller: _newController,
                    labels: newLabels,
                    selectedIndex: _newIndex,
                    accentColor: theme.accentSoft,
                    onSelectedIndexChanged: (index) {
                      AppHaptics.selectionClick();
                      setState(() => _newIndex = index);
                    },
                    onSelectedItemTap: (index) {
                      if (index == _customNewIndex) {
                        _promptCustomNewGoal();
                      }
                    },
                  ),
                  if (_newIndex == _customNewIndex) ...[
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      key: const Key('study_plan_custom_new_btn'),
                      onPressed: _promptCustomNewGoal,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: theme.accentSoft,
                        side: BorderSide(color: theme.borderHighlight),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                      ),
                      icon: const Icon(Icons.edit_outlined, size: 15),
                      label: Text(
                        _customNewGoal != null
                            ? '编辑自定义词数 ($_customNewGoal 词)'
                            : '输入自定义词数 (101~500)',
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color: theme.surfaceCard.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: theme.borderSubtle),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.auto_awesome_rounded,
                          size: 16,
                          color: theme.accentTertiary.withValues(alpha: 0.92),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                finishText,
                                key: const Key('study_plan_sheet_finish_date'),
                                style: TextStyle(
                                  color: theme.textPrimary,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (widget.remainingUnlearned > 0) ...[
                                const SizedBox(height: 2),
                                Text(
                                  '${widget.currentBookName ?? '当前词书'} · 剩余 ${widget.remainingUnlearned} 词（约 $daysNeeded 天）',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: theme.textMuted,
                                    fontSize: 11.5,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              // Panel 1: Daily Review Cap Wheel.
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _DarkWheelPicker(
                    wheelKey: const Key('study_plan_review_wheel'),
                    controller: _reviewController,
                    labels: reviewLabels,
                    selectedIndex: _reviewIndex,
                    accentColor: theme.accentSecondary,
                    onSelectedIndexChanged: (index) {
                      AppHaptics.selectionClick();
                      setState(() => _reviewIndex = index);
                    },
                    onSelectedItemTap: (index) {
                      if (index == _customReviewIndex) {
                        _promptCustomReviewCap();
                      }
                    },
                  ),
                  if (_reviewIndex == _customReviewIndex) ...[
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      key: const Key('study_plan_custom_review_btn'),
                      onPressed: _promptCustomReviewCap,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: theme.accentSecondary,
                        side: BorderSide(
                          color: theme.accentSecondary.withValues(alpha: 0.45),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                      ),
                      icon: const Icon(Icons.edit_outlined, size: 15),
                      label: Text(
                        _customReviewCap != null
                            ? '编辑自定义上限 ($_customReviewCap 词)'
                            : '输入自定义上限 (301~1000)',
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color: _needsReviewWarning
                          ? theme.warningColor.withValues(alpha: 0.12)
                          : theme.surfaceCard.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: _needsReviewWarning
                            ? theme.warningColor.withValues(alpha: 0.42)
                            : theme.borderSubtle,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          _needsReviewWarning
                              ? Icons.tips_and_updates_outlined
                              : Icons.verified_outlined,
                          size: 16,
                          color: _needsReviewWarning
                              ? theme.warningColor
                              : theme.successColor,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _needsReviewWarning
                                ? '新学较多，建议适当提高复习上限'
                                : '复习上限充足，可稳定承接每日新学 $_effectiveNewGoal 词的记忆巩固',
                            key: _needsReviewWarning
                                ? const Key('study_plan_review_warning')
                                : const Key('study_plan_review_ok'),
                            style: TextStyle(
                              color: _needsReviewWarning
                                  ? theme.warningColor
                                  : theme.textSecondary,
                              fontSize: 12.5,
                              fontWeight: _needsReviewWarning
                                  ? FontWeight.w500
                                  : FontWeight.w400,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 18),
          FilledButton(
            key: const Key('study_plan_confirm_btn'),
            onPressed: _handleConfirm,
            style: FilledButton.styleFrom(
              backgroundColor: theme.accentPrimary,
              foregroundColor: theme.onAccentPrimary,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: const Text(
              '确认',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SegmentedPlanTab extends StatelessWidget {
  const _SegmentedPlanTab({
    super.key,
    required this.title,
    required this.valueBadge,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final String title;
  final String valueBadge;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
        decoration: BoxDecoration(
          color: selected
              ? accent.withValues(alpha: 0.16)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected
                ? accent.withValues(alpha: 0.45)
                : Colors.transparent,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              style: TextStyle(
                color: selected ? theme.textPrimary : theme.textSecondary,
                fontSize: 13,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              valueBadge,
              style: TextStyle(
                color: selected ? accent : theme.textMuted,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DarkWheelPicker extends StatelessWidget {
  const _DarkWheelPicker({
    required this.wheelKey,
    required this.controller,
    required this.labels,
    required this.selectedIndex,
    required this.accentColor,
    required this.onSelectedIndexChanged,
    required this.onSelectedItemTap,
  });

  final Key wheelKey;
  final FixedExtentScrollController controller;
  final List<String> labels;
  final int selectedIndex;
  final Color accentColor;
  final ValueChanged<int> onSelectedIndexChanged;
  final ValueChanged<int> onSelectedItemTap;

  static const double _itemExtent = 44.0;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return Container(
      height: 208,
      decoration: BoxDecoration(
        color: theme.bgVoid.withValues(alpha: 0.56),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Highlighted center selection band.
          IgnorePointer(
            child: Container(
              height: _itemExtent,
              margin: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: 0.13),
                borderRadius: BorderRadius.circular(13),
                border: Border.all(
                  color: accentColor.withValues(alpha: 0.42),
                  width: 1,
                ),
              ),
            ),
          ),
          // Smooth dark wheel list.
          ListWheelScrollView.useDelegate(
            key: wheelKey,
            controller: controller,
            itemExtent: _itemExtent,
            diameterRatio: 1.45,
            perspective: 0.0028,
            squeeze: 1.05,
            physics: const FixedExtentScrollPhysics(),
            onSelectedItemChanged: onSelectedIndexChanged,
            childDelegate: ListWheelChildBuilderDelegate(
              childCount: labels.length,
              builder: (context, index) {
                final isSelected = index == selectedIndex;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    if (isSelected) {
                      onSelectedItemTap(index);
                    } else {
                      controller.animateToItem(
                        index,
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                      );
                    }
                  },
                  child: Center(
                    child: Text(
                      labels[index],
                      style: TextStyle(
                        color: isSelected ? theme.textPrimary : theme.textMuted,
                        fontSize: isSelected ? 17.5 : 14.5,
                        fontWeight:
                            isSelected ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          // Top fade mask.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 52,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(20)),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      theme.bgVoid.withValues(alpha: 0.88),
                      theme.bgVoid.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
          ),
          // Bottom fade mask.
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            height: 52,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius:
                      const BorderRadius.vertical(bottom: Radius.circular(20)),
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [
                      theme.bgVoid.withValues(alpha: 0.88),
                      theme.bgVoid.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileStatCard extends StatelessWidget {
  const _ProfileStatCard({
    required this.label,
    required this.value,
    required this.suffix,
    required this.accent,
  });

  final String label;
  final String value;
  final String suffix;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return StarryGlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      borderRadius: 20,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label,
            style: TextStyle(
              color: theme.textMuted,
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
                  color: accent,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 4),
              Text(
                suffix,
                style: TextStyle(
                  color: theme.textMuted,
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

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return Row(
      children: [
        Text(
          label,
          style: TextStyle(
            color: theme.textSecondary,
            fontSize: 13,
          ),
        ),
        const Spacer(),
        Text(
          value,
          style: TextStyle(
            color: theme.textPrimary,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

class _ReservedSlotRow extends StatelessWidget {
  const _ReservedSlotRow({
    required this.icon,
    required this.title,
    required this.tag,
  });

  final IconData icon;
  final String title;
  final String tag;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        children: [
          Icon(icon, size: 19, color: theme.accentSoft),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                color: theme.textSecondary,
                fontSize: 13.5,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: theme.bgDeep.withValues(alpha: 0.75),
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: theme.borderSubtle),
            ),
            child: Text(
              tag,
              style: TextStyle(
                color: theme.textMuted,
                fontSize: 10.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ClearUserDataConfirmDialog extends StatelessWidget {
  const _ClearUserDataConfirmDialog();

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return Dialog(
      key: const Key('clear_user_data_dialog'),
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28),
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        decoration: BoxDecoration(
          color: theme.surfaceElevated,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: theme.dangerColor.withValues(alpha: 0.42),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.56),
              blurRadius: 28,
              offset: const Offset(0, 14),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: theme.dangerColor.withValues(alpha: 0.14),
                    border: Border.all(
                      color: theme.dangerColor.withValues(alpha: 0.36),
                    ),
                  ),
                  child: Icon(
                    Icons.warning_amber_rounded,
                    size: 18,
                    color: theme.dangerColor,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '确认清除用户学习数据？',
                    style: TextStyle(
                      color: theme.textPrimary,
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              '此操作将清空累计与连续打卡天数、所有背词与复习进度、生词本收藏以及短期计划记录，且无法恢复。\n\n不会影响离线词库本体，也不会清除你的昵称、主题皮肤、默认发音、震动反馈、词书排序与每日学习目标设置。',
              style: TextStyle(
                color: theme.textSecondary,
                fontSize: 13,
                height: 1.55,
              ),
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  key: const Key('clear_user_data_cancel_btn'),
                  onPressed: () => Navigator.of(context).pop(false),
                  style: TextButton.styleFrom(
                    foregroundColor: theme.textSecondary,
                  ),
                  child: const Text('取消'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const Key('clear_user_data_confirm_btn'),
                  onPressed: () => Navigator.of(context).pop(true),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFEF4444),
                    foregroundColor: theme.textPrimary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    '确认清除',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DataActionRow extends StatelessWidget {
  const _DataActionRow({
    required this.rowKey,
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.loading,
    required this.onTap,
  });

  final Key rowKey;
  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final bool loading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: rowKey,
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
          child: Row(
            children: [
              Icon(icon, size: 19, color: iconColor.withValues(alpha: 0.92)),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: theme.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: theme.textMuted,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (loading)
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: iconColor,
                  ),
                )
              else
                Icon(
                  Icons.arrow_forward_ios_rounded,
                  size: 13,
                  color: theme.accentSoft.withValues(alpha: 0.72),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ImportBackupConfirmDialog extends StatelessWidget {
  const _ImportBackupConfirmDialog({
    required this.fileName,
    required this.summary,
  });

  final String fileName;
  final UserDataBackupSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    final exportedAtText = summary.formattedExportedAt;
    return Dialog(
      key: const Key('import_backup_dialog'),
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28),
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        decoration: BoxDecoration(
          color: theme.surfaceElevated,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: theme.borderHighlight),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.56),
              blurRadius: 28,
              offset: const Offset(0, 14),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: theme.successColor.withValues(alpha: 0.14),
                    border: Border.all(
                      color: theme.successColor.withValues(alpha: 0.36),
                    ),
                  ),
                  child: Icon(
                    Icons.restore_rounded,
                    size: 18,
                    color: theme.successColor,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '确认导入学习备份？',
                    style: TextStyle(
                      color: theme.textPrimary,
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: theme.bgDeep.withValues(alpha: 0.78),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: theme.borderSubtle),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    summary.overviewText,
                    style: TextStyle(
                      color: theme.textPrimary,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    exportedAtText != null
                        ? '文件：$fileName\n导出时间：$exportedAtText'
                        : '文件：$fileName',
                    style: TextStyle(
                      color: theme.textMuted,
                      fontSize: 11.5,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '导入将以原子事务覆盖当前设备上的背词进度、打卡日志、生词本、短期计划与基础偏好设置（不影响离线词库本体）。',
              style: TextStyle(
                color: theme.textSecondary,
                fontSize: 12.5,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  key: const Key('import_backup_cancel_btn'),
                  onPressed: () => Navigator.of(context).pop(false),
                  style: TextButton.styleFrom(
                    foregroundColor: theme.textSecondary,
                  ),
                  child: const Text('取消'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const Key('import_backup_confirm_btn'),
                  onPressed: () => Navigator.of(context).pop(true),
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.accentPrimary,
                    foregroundColor: theme.onAccentPrimary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    '确认恢复',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _VoicePackPickerSheet extends StatefulWidget {
  const _VoicePackPickerSheet({
    required this.onNotify,
  });

  final ValueChanged<String> onNotify;

  @override
  State<_VoicePackPickerSheet> createState() => _VoicePackPickerSheetState();
}

class _VoicePackPickerSheetState extends State<_VoicePackPickerSheet> {
  bool _importing = false;
  String? _previewingPackId;
  String? _statusMessage;

  void _setFeedback(String message, {bool alsoNotifyParent = false}) {
    if (!mounted) return;
    setState(() => _statusMessage = message);
    if (alsoNotifyParent) {
      widget.onNotify(message);
    }
  }

  Future<void> _handleSelectPack(VoicePackInfo pack) async {
    AppHaptics.selectionClick();
    await VoicePackManager.instance.selectPack(pack.id);
    _setFeedback('已切换至「${pack.name}」');
  }

  Future<void> _handlePreviewPack(
    VoicePackInfo pack,
    AppThemePack activeTheme,
  ) async {
    if (_previewingPackId != null) return;
    AppHaptics.selectionClick();
    setState(() => _previewingPackId = pack.id);
    try {
      final played = await AudioManager.instance.previewVoicePack(
        pack.id,
        fallbackPack: activeTheme,
      );
      if (!mounted) return;
      if (played) {
        _setFeedback('正在试听「${pack.name}」');
      } else if (pack.isBuiltIn) {
        _setFeedback('默认静默模式：未内置短音效，保持安静背词');
      } else {
        _setFeedback('「${pack.name}」暂无可播放的音频文件');
      }
    } finally {
      if (mounted) {
        setState(() => _previewingPackId = null);
      }
    }
  }

  Future<void> _handleDeletePack(VoicePackInfo pack) async {
    if (pack.isBuiltIn || _importing) return;
    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.72),
      builder: (_) => _DeleteVoicePackConfirmDialog(packName: pack.name),
    );
    if (confirmed != true || !mounted) return;

    final deleted = await VoicePackManager.instance.deletePack(pack.id);
    if (!mounted) return;
    if (deleted) {
      _setFeedback('已删除音色「${pack.name}」', alsoNotifyParent: true);
    } else {
      _setFeedback('删除音色失败，请重试');
    }
  }

  Future<void> _handleImportHkvPack() async {
    if (_importing) return;
    setState(() {
      _importing = true;
      _statusMessage = null;
    });
    try {
      PlatformFile? picked;
      try {
        picked = await FilePicker.pickFile(
          dialogTitle: '选择 .hkvpack 音色包',
          type: FileType.custom,
          allowedExtensions: const [VoicePacks.packFileExtension],
        );
      } on PlatformException {
        picked = await FilePicker.pickFile(
          dialogTitle: '选择 .hkvpack 音色包',
          type: FileType.any,
        );
      }

      if (picked == null || !mounted) return;

      final bytes = await picked.readAsBytes();
      final imported =
          await VoicePackManager.instance.importFromHkvPackBytes(bytes);
      if (!mounted) return;
      _setFeedback(
        '已导入并启用「${imported.name}」（${imported.audioCount} 条语音）',
        alsoNotifyParent: true,
      );
    } on VoicePackImportException catch (e) {
      _setFeedback('导入失败：${e.message}');
    } catch (_) {
      _setFeedback('导入 .hkvpack 失败，请确认文件可读且未损坏');
    } finally {
      if (mounted) {
        setState(() => _importing = false);
      }
    }
  }

  Future<void> _handleImportMultipleAudioFiles() async {
    if (_importing) return;
    setState(() {
      _importing = true;
      _statusMessage = null;
    });
    try {
      List<PlatformFile> pickedFiles;
      try {
        pickedFiles = await FilePicker.pickFiles(
          dialogTitle: '多选按语音 ID 命名的音频文件',
          type: FileType.custom,
          allowedExtensions: VoicePacks.supportedAudioExtensions,
        );
      } on PlatformException {
        try {
          pickedFiles = await FilePicker.pickFiles(
            dialogTitle: '多选按语音 ID 命名的音频文件',
            type: FileType.audio,
          );
        } on PlatformException {
          pickedFiles = await FilePicker.pickFiles(
            dialogTitle: '多选按语音 ID 命名的音频文件',
            type: FileType.any,
          );
        }
      }

      if (pickedFiles.isEmpty || !mounted) return;

      final packName = await showDialog<String>(
        context: context,
        barrierColor: Colors.black.withValues(alpha: 0.72),
        builder: (_) => _VoicePackNameDialog(fileCount: pickedFiles.length),
      );
      if (packName == null || packName.trim().isEmpty || !mounted) return;

      final inputs = <VoicePackAudioInput>[];
      for (final file in pickedFiles) {
        final bytes = await file.readAsBytes();
        inputs.add(VoicePackAudioInput(fileName: file.name, bytes: bytes));
      }

      final imported = await VoicePackManager.instance.importFromAudioFiles(
        name: packName.trim(),
        files: inputs,
      );
      if (!mounted) return;
      _setFeedback(
        '已创建并启用「${imported.name}」（${imported.audioCount} 条语音）',
        alsoNotifyParent: true,
      );
    } on VoicePackImportException catch (e) {
      _setFeedback('导入失败：${e.message}');
    } catch (_) {
      _setFeedback('多选音频导入失败，请确认文件格式为 mp3 / wav / m4a');
    } finally {
      if (mounted) {
        setState(() => _importing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeTheme = AppThemeScope.of(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final maxSheetHeight = MediaQuery.sizeOf(context).height * 0.78;

    return Container(
      key: const Key('voice_pack_picker_sheet'),
      constraints: BoxConstraints(maxHeight: maxSheetHeight),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            activeTheme.surfaceElevated,
            activeTheme.bgDeep,
          ],
        ),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(
          top: BorderSide(
            color: activeTheme.borderHighlight.withValues(alpha: 0.72),
            width: 1,
          ),
        ),
      ),
      padding: EdgeInsets.fromLTRB(20, 12, 20, 20 + bottomInset),
      child: ListenableBuilder(
        listenable: VoicePackManager.instance,
        builder: (context, _) {
          final manager = VoicePackManager.instance;
          final packs = manager.packs;
          final activeId = manager.activePackId;

          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: activeTheme.textMuted.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  const GeminiStarEmblem(size: 16, glowIntensity: 0.85),
                  const SizedBox(width: 8),
                  Text(
                    '选择角色音色',
                    style: TextStyle(
                      color: activeTheme.textPrimary,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    key: const Key('voice_pack_picker_close_btn'),
                    onPressed: () => Navigator.of(context).pop(),
                    style: TextButton.styleFrom(
                      foregroundColor: activeTheme.textSecondary,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      minimumSize: const Size(0, 34),
                    ),
                    child: const Text('完成'),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '本地导入后即刻生效，主页冒泡、猫爬架哈气与结课鼓励一对一配音',
                style: TextStyle(
                  color: activeTheme.textMuted,
                  fontSize: 12,
                ),
              ),
              if (_statusMessage != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: activeTheme.accentPrimary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: activeTheme.accentSoft.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Text(
                    _statusMessage!,
                    style: TextStyle(
                      color: activeTheme.accentSoft,
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: packs.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final pack = packs[index];
                    return _VoicePackOptionTile(
                      pack: pack,
                      selected: pack.id == activeId,
                      previewing: _previewingPackId == pack.id,
                      activeTheme: activeTheme,
                      onSelect: () => _handleSelectPack(pack),
                      onPreview: () => _handlePreviewPack(pack, activeTheme),
                      onDelete: pack.isBuiltIn
                          ? null
                          : () => _handleDeletePack(pack),
                    );
                  },
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      key: const Key('voice_pack_import_hkvpack_btn'),
                      onPressed: _importing ? null : _handleImportHkvPack,
                      style: FilledButton.styleFrom(
                        backgroundColor: activeTheme.accentPrimary,
                        foregroundColor: activeTheme.onAccentPrimary,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 13,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      icon: _importing
                          ? SizedBox(
                              width: 15,
                              height: 15,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: activeTheme.onAccentPrimary,
                              ),
                            )
                          : const Icon(Icons.inventory_2_outlined, size: 17),
                      label: const Text(
                        '导入 .hkvpack 音色包',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('voice_pack_import_files_btn'),
                      onPressed:
                          _importing ? null : _handleImportMultipleAudioFiles,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: activeTheme.textPrimary,
                        side: BorderSide(
                          color: activeTheme.borderHighlight
                              .withValues(alpha: 0.72),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 13,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      icon: const Icon(Icons.audio_file_outlined, size: 17),
                      label: const Text(
                        '多选音频导入',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _VoicePackOptionTile extends StatelessWidget {
  const _VoicePackOptionTile({
    required this.pack,
    required this.selected,
    required this.previewing,
    required this.activeTheme,
    required this.onSelect,
    required this.onPreview,
    this.onDelete,
  });

  final VoicePackInfo pack;
  final bool selected;
  final bool previewing;
  final AppThemePack activeTheme;
  final VoidCallback onSelect;
  final VoidCallback onPreview;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(18);
    return Material(
      color: Colors.transparent,
      borderRadius: radius,
      child: Ink(
        decoration: BoxDecoration(
          borderRadius: radius,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              activeTheme.surfaceCard.withValues(alpha: selected ? 0.98 : 0.88),
              activeTheme.bgDeep.withValues(alpha: 0.94),
            ],
          ),
          border: Border.all(
            color: selected
                ? activeTheme.accentPrimary.withValues(alpha: 0.85)
                : activeTheme.borderSubtle,
            width: selected ? 1.4 : 1.0,
          ),
        ),
        child: InkWell(
          key: Key('voice_pack_option_${pack.id}'),
          onTap: onSelect,
          borderRadius: radius,
          splashColor: activeTheme.accentPrimary.withValues(alpha: 0.14),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    color: selected
                        ? activeTheme.accentPrimary.withValues(alpha: 0.2)
                        : activeTheme.bgDeep.withValues(alpha: 0.78),
                    border: Border.all(
                      color: selected
                          ? activeTheme.accentSoft.withValues(alpha: 0.55)
                          : activeTheme.borderSubtle,
                    ),
                  ),
                  child: Icon(
                    pack.isBuiltIn
                        ? Icons.volume_off_rounded
                        : Icons.graphic_eq_rounded,
                    size: 18,
                    color: selected
                        ? activeTheme.accentSoft
                        : activeTheme.textSecondary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              pack.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: activeTheme.textPrimary,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: activeTheme.bgDeep.withValues(alpha: 0.78),
                              borderRadius: BorderRadius.circular(99),
                              border: Border.all(
                                color: selected
                                    ? activeTheme.accentSoft
                                        .withValues(alpha: 0.45)
                                    : activeTheme.borderSubtle,
                                width: 0.8,
                              ),
                            ),
                            child: Text(
                              pack.isBuiltIn
                                  ? '内置'
                                  : '${pack.audioCount} 条语音',
                              style: TextStyle(
                                color: selected
                                    ? activeTheme.accentSoft
                                    : activeTheme.textMuted,
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        pack.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: activeTheme.textMuted,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                IconButton(
                  key: Key('voice_pack_preview_${pack.id}'),
                  tooltip: '试听',
                  onPressed: onPreview,
                  constraints: const BoxConstraints(
                    minWidth: 34,
                    minHeight: 34,
                  ),
                  padding: EdgeInsets.zero,
                  icon: previewing
                      ? SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: activeTheme.accentSoft,
                          ),
                        )
                      : Icon(
                          Icons.play_circle_outline_rounded,
                          size: 20,
                          color: activeTheme.accentSoft,
                        ),
                ),
                if (onDelete != null)
                  IconButton(
                    key: Key('voice_pack_delete_${pack.id}'),
                    tooltip: '删除音色',
                    onPressed: onDelete,
                    constraints: const BoxConstraints(
                      minWidth: 34,
                      minHeight: 34,
                    ),
                    padding: EdgeInsets.zero,
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      size: 19,
                      color: activeTheme.dangerColor.withValues(alpha: 0.85),
                    ),
                  ),
                if (selected)
                  Padding(
                    padding: const EdgeInsets.only(left: 2),
                    child: Icon(
                      Icons.check_circle_rounded,
                      size: 19,
                      color: activeTheme.accentPrimary,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _VoicePackNameDialog extends StatefulWidget {
  const _VoicePackNameDialog({required this.fileCount});

  final int fileCount;

  @override
  State<_VoicePackNameDialog> createState() => _VoicePackNameDialogState();
}

class _VoicePackNameDialogState extends State<_VoicePackNameDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: '自定义角色音色');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _controller.text.trim();
    if (value.isEmpty) return;
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return Dialog(
      key: const Key('voice_pack_name_dialog'),
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28),
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        decoration: BoxDecoration(
          color: theme.surfaceElevated,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: theme.borderHighlight),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.56),
              blurRadius: 28,
              offset: const Offset(0, 14),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '命名新音色包',
              style: TextStyle(
                color: theme.textPrimary,
                fontSize: 16.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '已选择 ${widget.fileCount} 个文件，请输入易于辨识的角色音色名称',
              style: TextStyle(
                color: theme.textSecondary,
                fontSize: 12.5,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const Key('voice_pack_name_input'),
              controller: _controller,
              autofocus: true,
              maxLength: 24,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              style: TextStyle(color: theme.textPrimary, fontSize: 14),
              decoration: InputDecoration(
                hintText: '例如：傲娇哈基米',
                hintStyle: TextStyle(color: theme.textMuted),
                filled: true,
                fillColor: theme.bgDeep.withValues(alpha: 0.8),
                counterStyle: TextStyle(color: theme.textMuted, fontSize: 11),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: theme.borderSubtle),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: theme.accentPrimary),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: TextButton.styleFrom(
                    foregroundColor: theme.textSecondary,
                  ),
                  child: const Text('取消'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const Key('voice_pack_name_confirm_btn'),
                  onPressed: _submit,
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.accentPrimary,
                    foregroundColor: theme.onAccentPrimary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    '确认导入',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DeleteVoicePackConfirmDialog extends StatelessWidget {
  const _DeleteVoicePackConfirmDialog({required this.packName});

  final String packName;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return Dialog(
      key: const Key('delete_voice_pack_dialog'),
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28),
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        decoration: BoxDecoration(
          color: theme.surfaceElevated,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: theme.dangerColor.withValues(alpha: 0.42),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '删除本地音色包？',
              style: TextStyle(
                color: theme.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              '确认删除「$packName」及其本地音频文件吗？若当前正在使用该音色，将自动切回默认静音/主题原声。',
              style: TextStyle(
                color: theme.textSecondary,
                fontSize: 13,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  style: TextButton.styleFrom(
                    foregroundColor: theme.textSecondary,
                  ),
                  child: const Text('取消'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const Key('delete_voice_pack_confirm_btn'),
                  onPressed: () => Navigator.of(context).pop(true),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFEF4444),
                    foregroundColor: theme.textPrimary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    '删除',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
