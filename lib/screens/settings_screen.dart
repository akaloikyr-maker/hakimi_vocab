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
import '../services/theme_pack_manager.dart';
import '../services/user_data_backup.dart';
import '../services/vocab_repository.dart';
import '../services/voice_pack_manager.dart';
import '../theme/app_theme.dart';
import '../utils/app_haptics.dart';
import '../widgets/app_update_dialog.dart';
import '../widgets/checkin_celebration_overlay.dart';
import 'plan_history_screen.dart';
import 'theme_store_screen.dart';

/// Independent Settings screen hosting all low-frequency preferences, visual &
/// voice pack selectors, backup/restore utilities, offline dictionary metadata,
/// update checks, and the protected data-clear danger zone.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.repository,
    required this.onSettingsMutated,
  });

  final VocabRepository repository;
  final VoidCallback onSettingsMutated;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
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
    _initThemePacksAndOverview();
    _loadAppVersion();
    unawaited(VoicePackManager.instance.initialize());
  }

  Future<void> _initThemePacksAndOverview() async {
    if (!ThemePackManager.instance.isInitialized) {
      try {
        await ThemePackManager.instance.scanAndLoadInstalledPacks();
      } catch (_) {
        // Ignore scan errors and proceed with built-in packs.
      }
    }
    if (!mounted) return;
    await _loadOverview();
  }

  Future<void> _loadAppVersion() async {
    final info = await AppUpdateService.instance.getCurrentVersionInfo();
    if (!mounted || info == null) return;
    setState(() => _appVersion = info);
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

  ProfileOverviewData _copyOverview(
    ProfileOverviewData current, {
    String? nickname,
    PronunciationAccent? pronunciationAccent,
    bool? hapticEnabled,
    String? themePackId,
    bool? showCatTree,
  }) {
    return ProfileOverviewData(
      userStats: current.userStats,
      metadata: current.metadata,
      currentBook: current.currentBook,
      currentBookProgress: current.currentBookProgress,
      nickname: nickname ?? current.nickname,
      dailyNewGoal: current.dailyNewGoal,
      dailyReviewCap: current.dailyReviewCap,
      completedPlanCount: current.completedPlanCount,
      pronunciationAccent: pronunciationAccent ?? current.pronunciationAccent,
      hapticEnabled: hapticEnabled ?? current.hapticEnabled,
      themePackId: themePackId ?? current.themePackId,
      showCatTree: showCatTree ?? current.showCatTree,
      todayLearnCount: current.todayLearnCount,
      todayReviewCount: current.todayReviewCount,
      totalLearnedWords: current.totalLearnedWords,
      todayDurationSeconds: current.todayDurationSeconds,
      totalDurationSeconds: current.totalDurationSeconds,
      starredWordCount: current.starredWordCount,
      stubbornWordCount: current.stubbornWordCount,
      currentWeekCheckedInDates: current.currentWeekCheckedInDates,
    );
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
    widget.onSettingsMutated();
  }

  Future<void> _openPlanHistory() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlanHistoryScreen(
          repository: widget.repository,
          onHistoryMutated: () {
            _loadOverview(silent: true);
            widget.onSettingsMutated();
          },
        ),
      ),
    );
    if (!mounted) return;
    await _loadOverview(silent: true);
  }

  Future<void> _handleSelectAccent(PronunciationAccent accent) async {
    final current = _overview;
    if (current == null || current.pronunciationAccent == accent) return;
    AppHaptics.selectionClick();
    setState(() {
      _overview = _copyOverview(current, pronunciationAccent: accent);
    });
    await widget.repository.updatePronunciationAccent(accent);
    if (!mounted) return;
    await _loadOverview(silent: true);
    widget.onSettingsMutated();
  }

  Future<void> _handleToggleHaptic(bool enabled) async {
    final current = _overview;
    if (current == null || current.hapticEnabled == enabled) return;
    AppHaptics.setEnabled(enabled);
    if (enabled) {
      AppHaptics.selectionClick();
    }
    setState(() {
      _overview = _copyOverview(current, hapticEnabled: enabled);
    });
    await widget.repository.updateHapticEnabled(enabled);
    if (!mounted) return;
    await _loadOverview(silent: true);
    widget.onSettingsMutated();
  }

  Future<void> _handleToggleShowCatTree(bool show) async {
    final current = _overview;
    if (current == null || current.showCatTree == show) return;
    AppHaptics.selectionClick();
    setState(() {
      _overview = _copyOverview(current, showCatTree: show);
    });
    await widget.repository.updateShowCatTree(show);
    if (!mounted) return;
    await _loadOverview(silent: true);
    widget.onSettingsMutated();
  }

  Future<void> _handleSelectThemePack(AppThemePack pack) async {
    AppHaptics.selectionClick();
    final controller = AppThemeScope.controllerOf(context);
    controller.selectPack(pack);
    unawaited(
      ThemePackManager.instance.activatePack(pack, controller: controller),
    );
    final current = _overview;
    if (current != null && current.themePackId != pack.id) {
      setState(() {
        _overview = _copyOverview(current, themePackId: pack.id);
      });
    }
    await widget.repository.updateThemePackId(pack.id);
    if (!mounted) return;
    await _loadOverview(silent: true);
    widget.onSettingsMutated();
  }

  Future<void> _openThemePackSheet() async {
    final streakDays = (_overview?.currentWeekCheckedInDates.length ?? 0) > 0
        ? _overview!.currentWeekCheckedInDates.length
        : 1;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.68),
      builder: (_) => _ThemePackPickerSheet(
        onSelectPack: _handleSelectThemePack,
        onNotify: _showSnack,
        previewStreakDays: streakDays,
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
      widget.onSettingsMutated();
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
      widget.onSettingsMutated();
      _showSnack('已清除所有用户学习数据');
    } finally {
      if (mounted) {
        setState(() => _clearingUserData = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      key: const Key('settings_screen'),
      backgroundColor: theme.bgVoid,
      body: StarryNightBackground(
        isCheckedIn: true,
        child: SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 580),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 6, 16, 4),
                    child: Row(
                      children: [
                        IconButton(
                          key: const Key('settings_back_btn'),
                          onPressed: () => Navigator.of(context).pop(),
                          icon: Icon(
                            Icons.arrow_back_ios_new_rounded,
                            size: 19,
                            color: theme.textPrimary,
                          ),
                          tooltip: '返回',
                        ),
                        Text(
                          '设置',
                          style: TextStyle(
                            color: theme.textPrimary,
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: _buildBody(theme, bottomInset),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(AppThemePack theme, double bottomInset) {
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
          child: const Text('重新加载设置'),
        ),
      );
    }

    final meta = data.metadata;
    final dangerBg = Color.alphaBlend(
      theme.dangerColor.withValues(alpha: 0.11),
      theme.surfaceCard,
    );

    return SingleChildScrollView(
      key: const Key('settings_scroll_view'),
      padding: EdgeInsets.fromLTRB(20, 8, 20, 36 + bottomInset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // =================================================================
          // Group 1: 学习与交互
          // =================================================================
          _SettingsSectionLabel(title: '学习与交互'),
          StarryGlassCard(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            borderRadius: 20,
            child: Column(
              children: [
                // Default pronunciation accent (US / UK).
                Padding(
                  key: const Key('profile_pronunciation_card'),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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
                _SettingsDivider(),
                // Interactive haptic feedback toggle.
                Padding(
                  key: const Key('profile_haptic_card'),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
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
                      _ThemedSettingsSwitch(
                        switchKey: const Key('profile_haptic_switch'),
                        value: data.hapticEnabled,
                        onChanged: _handleToggleHaptic,
                      ),
                    ],
                  ),
                ),
                _SettingsDivider(),
                // Sleeping cat tree companion toggle.
                Padding(
                  key: const Key('profile_cat_tree_card'),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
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
                          '背词界面陪伴挂件',
                          style: TextStyle(
                            color: theme.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      _ThemedSettingsSwitch(
                        switchKey: const Key('profile_cat_tree_switch'),
                        value: data.showCatTree,
                        onChanged: _handleToggleShowCatTree,
                      ),
                    ],
                  ),
                ),
                _SettingsDivider(),
                // Nickname editing row.
                _SettingsNavRow(
                  rowKey: const Key('profile_edit_nickname_btn'),
                  icon: Icons.badge_outlined,
                  title: '学习昵称',
                  trailingText: data.nickname,
                  trailingTextKey: const Key('profile_nickname_text'),
                  onTap: () => _openNicknameEditor(data.nickname),
                ),
                _SettingsDivider(),
                // Completed short-term plans ("星光足迹").
                _SettingsNavRow(
                  rowKey: const Key('profile_plan_history_card'),
                  icon: Icons.auto_awesome_outlined,
                  title: '星光足迹 · 已完成 Plan',
                  trailingText: '累计 ${data.completedPlanCount} 项',
                  trailingTextKey: const Key('profile_plan_history_count'),
                  onTap: _openPlanHistory,
                ),
              ],
            ),
          ),

          const SizedBox(height: 18),

          // =================================================================
          // Group 2: 外观与声音
          // =================================================================
          _SettingsSectionLabel(title: '外观与声音'),
          StarryGlassCard(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            borderRadius: 20,
            child: Column(
              children: [
                Material(
                  color: Colors.transparent,
                  child: InkWell(
                    key: const Key('profile_theme_pack_card'),
                    onTap: _openThemePackSheet,
                    borderRadius: BorderRadius.circular(16),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 13,
                      ),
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
                  ),
                ),
                _SettingsDivider(),
                ListenableBuilder(
                  listenable: VoicePackManager.instance,
                  builder: (context, _) {
                    final activeVoicePack =
                        VoicePackManager.instance.activePack;
                    return Material(
                      color: Colors.transparent,
                      child: InkWell(
                        key: const Key('profile_voice_pack_card'),
                        onTap: _openVoicePackSheet,
                        borderRadius: BorderRadius.circular(16),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 13,
                          ),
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
                                  key: const Key(
                                    'profile_current_voice_pack_name',
                                  ),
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
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),

          const SizedBox(height: 18),

          // =================================================================
          // Group 3: 数据与系统
          // =================================================================
          _SettingsSectionLabel(title: '数据与系统'),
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
                  subtitle: '将学习进度、按日统计、打卡、生词收藏与偏好导出为 JSON',
                  loading: _exportingBackup,
                  onTap: _exportingBackup ? null : _handleExportBackup,
                ),
                _SettingsDivider(),
                _DataActionRow(
                  rowKey: const Key('profile_import_backup_btn'),
                  icon: Icons.file_download_outlined,
                  iconColor: theme.successColor,
                  title: '导入学习备份',
                  subtitle: '从本地 JSON 备份文件一键还原学习记录与偏好',
                  loading: _importingBackup,
                  onTap: _importingBackup ? null : _handleImportBackup,
                ),
                _SettingsDivider(),
                ValueListenableBuilder<AppUpdateReleaseInfo?>(
                  valueListenable:
                      AppUpdateService.instance.availableUpdateNotifier,
                  builder: (context, availableRelease, _) {
                    final versionSubtitle = _appVersion != null
                        ? '当前版本 ${_appVersion!.displayLabel}'
                        : '当前版本检测中';
                    return Material(
                      color: Colors.transparent,
                      child: InkWell(
                        key: const Key('profile_check_update_card'),
                        onTap: _checkingUpdate ? null : _handleCheckUpdate,
                        borderRadius: BorderRadius.circular(16),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 13,
                          ),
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
                                  color:
                                      theme.accentSoft.withValues(alpha: 0.72),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Offline dictionary metadata card.
          StarryGlassCard(
            padding: const EdgeInsets.all(18),
            borderRadius: 20,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '离线词库信息',
                  style: TextStyle(
                    color: theme.textPrimary,
                    fontSize: 14,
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

          const SizedBox(height: 22),

          // =================================================================
          // Group 4: 危险区域
          // =================================================================
          _SettingsSectionLabel(
            title: '危险区域',
            color: theme.dangerColor.withValues(alpha: 0.85),
          ),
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
                  color: dangerBg.withValues(alpha: 0.88),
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
                          Text(
                            '清除所有学习数据',
                            style: TextStyle(
                              color: theme.dangerColor,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '清空打卡、学习统计、背词与复习进度、生词本与计划，不影响词库与基础偏好',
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
    );
  }
}

class _SettingsSectionLabel extends StatelessWidget {
  const _SettingsSectionLabel({
    required this.title,
    this.color,
  });

  final String title;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title,
        style: TextStyle(
          color: color ?? theme.textMuted,
          fontSize: 12,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

class _SettingsDivider extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Divider(height: 1, color: theme.borderSubtle),
    );
  }
}

class _ThemedSettingsSwitch extends StatelessWidget {
  const _ThemedSettingsSwitch({
    required this.switchKey,
    required this.value,
    required this.onChanged,
  });

  final Key switchKey;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return Switch(
      key: switchKey,
      value: value,
      onChanged: onChanged,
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
      trackOutlineColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return theme.accentSoft.withValues(alpha: 0.55);
        }
        return theme.borderSubtle;
      }),
    );
  }
}

class _SettingsNavRow extends StatelessWidget {
  const _SettingsNavRow({
    required this.rowKey,
    required this.icon,
    required this.title,
    required this.trailingText,
    this.trailingTextKey,
    required this.onTap,
  });

  final Key rowKey;
  final IconData icon;
  final String title;
  final String trailingText;
  final Key? trailingTextKey;
  final VoidCallback onTap;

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
              Icon(
                icon,
                size: 18,
                color: theme.accentSoft.withValues(alpha: 0.88),
              ),
              const SizedBox(width: 10),
              Text(
                title,
                style: TextStyle(
                  color: theme.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  trailingText,
                  key: trailingTextKey,
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: theme.textSecondary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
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

class _ThemePackPickerSheet extends StatefulWidget {
  const _ThemePackPickerSheet({
    required this.onSelectPack,
    required this.onNotify,
    required this.previewStreakDays,
  });

  final Future<void> Function(AppThemePack pack) onSelectPack;
  final ValueChanged<String> onNotify;
  final int previewStreakDays;

  @override
  State<_ThemePackPickerSheet> createState() => _ThemePackPickerSheetState();
}

class _ThemePackPickerSheetState extends State<_ThemePackPickerSheet> {
  bool _importing = false;
  String? _uninstallingId;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    if (!ThemePackManager.instance.isInitialized) {
      unawaited(
        ThemePackManager.instance
            .scanAndLoadInstalledPacks()
            .catchError((_) => const <AppThemePack>[]),
      );
    }
  }

  void _setFeedback(String message, {bool alsoNotifyParent = false}) {
    if (mounted) {
      setState(() => _statusMessage = message);
    }
    if (alsoNotifyParent) {
      widget.onNotify(message);
    }
  }

  void _handlePreviewCheckin(AppThemePack activeTheme) {
    AppHaptics.selectionClick();
    unawaited(
      CheckinCelebrationOverlay.show(
        context,
        theme: activeTheme,
        streakDays: widget.previewStreakDays,
      ),
    );
  }

  Future<void> _handleOpenThemeStore() async {
    AppHaptics.selectionClick();
    final controller = AppThemeScope.controllerOf(context);
    final beforeId = controller.currentId;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const ThemeStoreScreen(),
      ),
    );
    if (!mounted) return;
    final afterPack = controller.value;
    if (afterPack.id != beforeId) {
      await widget.onSelectPack(afterPack);
    }
  }

  Future<void> _handleImportHktPack() async {
    if (_importing) return;
    setState(() {
      _importing = true;
      _statusMessage = null;
    });
    try {
      PlatformFile? picked;
      try {
        picked = await FilePicker.pickFile(
          dialogTitle: '选择 .hktpack 主题皮肤包',
          type: FileType.custom,
          allowedExtensions: const [ThemePackManager.packFileExtension],
        );
      } on PlatformException {
        picked = await FilePicker.pickFile(
          dialogTitle: '选择 .hktpack 主题皮肤包',
          type: FileType.any,
        );
      }

      if (picked == null || !mounted) return;

      final bytes = await picked.readAsBytes();
      final imported =
          await ThemePackManager.instance.installFromBytes(bytes);
      if (!mounted) return;
      await widget.onSelectPack(imported);
      if (!mounted) return;
      _setFeedback(
        '已导入并启用皮肤「${imported.name}」',
        alsoNotifyParent: true,
      );
    } on ThemePackException catch (e) {
      _setFeedback('导入失败：${e.message}', alsoNotifyParent: true);
    } catch (_) {
      _setFeedback(
        '导入 .hktpack 失败，请确认文件可读且未损坏',
        alsoNotifyParent: true,
      );
    } finally {
      if (mounted) {
        setState(() => _importing = false);
      }
    }
  }

  Future<void> _handleUninstallPack(AppThemePack pack) async {
    if (pack.isBuiltIn || _importing || _uninstallingId != null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.72),
      builder: (_) => _UninstallThemePackConfirmDialog(packName: pack.name),
    );
    if (confirmed != true || !mounted) return;

    final controller = AppThemeScope.controllerOf(context);
    final wasActive = controller.currentId == pack.id;
    setState(() => _uninstallingId = pack.id);
    try {
      final removed = await ThemePackManager.instance.uninstallPack(
        pack.id,
        controller: controller,
      );
      if (!mounted) return;
      if (removed) {
        if (wasActive) {
          await widget.onSelectPack(controller.value);
        }
        if (!mounted) return;
        _setFeedback(
          wasActive
              ? '已卸载「${pack.name}」，已自动切回默认皮肤'
              : '已卸载皮肤「${pack.name}」',
          alsoNotifyParent: true,
        );
      } else {
        _setFeedback('卸载皮肤失败，请重试', alsoNotifyParent: true);
      }
    } finally {
      if (mounted) {
        setState(() => _uninstallingId = null);
      }
    }
  }

  static String _formatSizeBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final activeTheme = AppThemeScope.of(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final maxSheetHeight = MediaQuery.sizeOf(context).height * 0.82;

    return Container(
      key: const Key('theme_pack_picker_sheet'),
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
        listenable: ThemePackManager.instance,
        builder: (context, _) {
          final manager = ThemePackManager.instance;
          final availablePacks = manager.availablePacks;
          final packSizes = manager.installedPackSizes;

          final groupedBySeries = <String, List<AppThemePack>>{};
          for (final pack in availablePacks) {
            final trimmedSeries = pack.series.trim();
            final seriesName = trimmedSeries.isEmpty ? '其他' : trimmedSeries;
            (groupedBySeries[seriesName] ??= <AppThemePack>[]).add(pack);
          }
          final seriesEntries = groupedBySeries.entries.toList(growable: false);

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
              const SizedBox(height: 4),
              Text(
                '点击即刻切换全站配色与氛围，无需重启应用',
                style: TextStyle(
                  color: activeTheme.textMuted,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: activeTheme.bgDeep.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: activeTheme.borderSubtle),
                ),
                child: Row(
                  children: [
                    _ThemePreviewDots(colors: activeTheme.previewColors),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '当前：${activeTheme.name}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: activeTheme.textPrimary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      key: const Key('theme_pack_preview_checkin_btn'),
                      onPressed: () => _handlePreviewCheckin(activeTheme),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: activeTheme.accentSoft,
                        side: BorderSide(
                          color:
                              activeTheme.borderHighlight.withValues(alpha: 0.7),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        minimumSize: const Size(0, 32),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      icon: const Icon(Icons.auto_awesome_rounded, size: 14),
                      label: const Text(
                        '预览签到动画',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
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
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var s = 0; s < seriesEntries.length; s++) ...[
                        if (s > 0) const SizedBox(height: 16),
                        Padding(
                          padding: const EdgeInsets.only(
                            left: 2,
                            right: 2,
                            bottom: 8,
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 4,
                                height: 13,
                                decoration: BoxDecoration(
                                  color: activeTheme.accentPrimary,
                                  borderRadius: BorderRadius.circular(99),
                                ),
                              ),
                              const SizedBox(width: 7),
                              Text(
                                seriesEntries[s].key,
                                style: TextStyle(
                                  color: activeTheme.textSecondary,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.3,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '(${seriesEntries[s].value.length})',
                                style: TextStyle(
                                  color: activeTheme.textMuted,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                        for (var i = 0;
                            i < seriesEntries[s].value.length;
                            i++) ...[
                          if (i > 0) const SizedBox(height: 10),
                          Builder(
                            builder: (context) {
                              final pack = seriesEntries[s].value[i];
                              final sizeLabel = pack.isBuiltIn
                                  ? null
                                  : _formatSizeBytes(packSizes[pack.id] ?? 0);
                              return _ThemePackOptionTile(
                                pack: pack,
                                selected: pack.id == activeTheme.id,
                                activeTheme: activeTheme,
                                sizeLabel: sizeLabel,
                                uninstalling: _uninstallingId == pack.id,
                                onTap: () => unawaited(widget.onSelectPack(pack)),
                                onUninstall: pack.isBuiltIn
                                    ? null
                                    : () => _handleUninstallPack(pack),
                              );
                            },
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      key: const Key('theme_pack_open_store_btn'),
                      onPressed: _handleOpenThemeStore,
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
                      icon: const Icon(Icons.storefront_outlined, size: 17),
                      label: const Text(
                        '获取更多皮肤',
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
                      key: const Key('theme_pack_import_hktpack_btn'),
                      onPressed: _importing ? null : _handleImportHktPack,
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
                      icon: _importing
                          ? SizedBox(
                              width: 15,
                              height: 15,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: activeTheme.accentSoft,
                              ),
                            )
                          : const Icon(Icons.inventory_2_outlined, size: 17),
                      label: const Text(
                        '本地导入 .hktpack',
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

class _ThemePackOptionTile extends StatelessWidget {
  const _ThemePackOptionTile({
    required this.pack,
    required this.selected,
    required this.activeTheme,
    required this.onTap,
    this.sizeLabel,
    this.uninstalling = false,
    this.onUninstall,
  });

  final AppThemePack pack;
  final bool selected;
  final AppThemePack activeTheme;
  final VoidCallback onTap;
  final String? sizeLabel;
  final bool uninstalling;
  final VoidCallback? onUninstall;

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
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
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
                                  color: pack.accentSoft.withValues(alpha: 0.35),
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
                          ] else if (sizeLabel != null) ...[
                            const SizedBox(width: 7),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: pack.bgVoid.withValues(alpha: 0.55),
                                borderRadius: BorderRadius.circular(99),
                                border: Border.all(
                                  color: pack.accentSoft.withValues(alpha: 0.3),
                                  width: 0.7,
                                ),
                              ),
                              child: Text(
                                sizeLabel!,
                                style: TextStyle(
                                  color: pack.textSecondary,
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
                        pack.subtitle.trim().isNotEmpty
                            ? pack.subtitle
                            : (pack.description.trim().isNotEmpty
                                ? pack.description
                                : 'v${pack.packVersion} 扩展主题皮肤'),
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
                if (onUninstall != null) ...[
                  const SizedBox(width: 4),
                  IconButton(
                    key: Key('theme_pack_uninstall_${pack.id}'),
                    tooltip: '卸载皮肤',
                    onPressed: uninstalling ? null : onUninstall,
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 34,
                      minHeight: 34,
                    ),
                    padding: EdgeInsets.zero,
                    icon: uninstalling
                        ? SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: pack.textSecondary,
                            ),
                          )
                        : Icon(
                            Icons.delete_outline_rounded,
                            size: 19,
                            color: pack.dangerColor.withValues(alpha: 0.86),
                          ),
                  ),
                ],
                const SizedBox(width: 6),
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

class _UninstallThemePackConfirmDialog extends StatelessWidget {
  const _UninstallThemePackConfirmDialog({required this.packName});

  final String packName;

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.of(context);
    return Dialog(
      key: const Key('uninstall_theme_pack_dialog'),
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
              '卸载扩展皮肤？',
              style: TextStyle(
                color: theme.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              '确认卸载「$packName」并清理其本地资源文件吗？若当前正在使用该皮肤，将自动切回默认皮肤「星穹 Gemini」。',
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
                  key: const Key('uninstall_theme_pack_confirm_btn'),
                  onPressed: () => Navigator.of(context).pop(true),
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.dangerColor,
                    foregroundColor: theme.textPrimary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    '卸载',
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
              '导入将以原子事务覆盖当前设备上的背词进度、打卡与按日统计、生词本、短期计划与基础偏好设置（不影响离线词库本体）。',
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
                    '确认清除所有学习数据？',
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
              '此操作将清空累计与连续打卡天数、按日学习统计、所有背词与复习进度、生词本收藏以及短期计划记录，且无法恢复。\n\n不会影响离线词库本体，也不会清除你的昵称、主题皮肤、默认发音、震动反馈、词书排序与每日学习目标设置。',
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
                    backgroundColor: theme.dangerColor,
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
                    backgroundColor: theme.dangerColor,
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
