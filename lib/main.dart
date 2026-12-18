import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'screens/main_shell.dart';
import 'services/vocab_repository.dart';
import 'services/voice_pack_manager.dart';
import 'theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: AppThemePacks.geminiStarry.bgVoid,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  runApp(const HakimiVocabApp());
}

class HakimiVocabApp extends StatefulWidget {
  const HakimiVocabApp({
    super.key,
    this.repository,
    this.themeController,
    this.enableCeremonyVideo = true,
  });

  final VocabRepository? repository;
  final AppThemeController? themeController;
  final bool enableCeremonyVideo;

  @override
  State<HakimiVocabApp> createState() => _HakimiVocabAppState();
}

class _HakimiVocabAppState extends State<HakimiVocabApp> {
  late VocabRepository _repository;
  late AppThemeController _themeController;
  late bool _ownsThemeController;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? SqliteVocabRepository();
    _ownsThemeController = widget.themeController == null;
    _themeController = widget.themeController ?? AppThemeController();
    _themeController.addListener(_syncSystemUiStyle);
    _syncPersistedThemePack();
    unawaited(VoicePackManager.instance.initialize());
  }

  @override
  void didUpdateWidget(covariant HakimiVocabApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.repository != oldWidget.repository) {
      _repository = widget.repository ?? SqliteVocabRepository();
      _syncPersistedThemePack();
    }
    if (widget.themeController != oldWidget.themeController) {
      _themeController.removeListener(_syncSystemUiStyle);
      if (_ownsThemeController) {
        _themeController.dispose();
      }
      _ownsThemeController = widget.themeController == null;
      _themeController = widget.themeController ?? AppThemeController();
      _themeController.addListener(_syncSystemUiStyle);
      _syncSystemUiStyle();
    }
  }

  @override
  void dispose() {
    _themeController.removeListener(_syncSystemUiStyle);
    if (_ownsThemeController) {
      _themeController.dispose();
    }
    super.dispose();
  }

  void _syncSystemUiStyle() {
    SystemChrome.setSystemUIOverlayStyle(
      SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        systemNavigationBarColor: _themeController.value.bgVoid,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
    );
  }

  Future<void> _syncPersistedThemePack() async {
    try {
      final persistedId = await _repository.getThemePackId();
      if (!mounted) return;
      _themeController.selectById(persistedId);
    } catch (_) {
      // Fall back to default theme pack if storage lookup fails.
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppThemeScope(
      controller: _themeController,
      child: ValueListenableBuilder<AppThemePack>(
        valueListenable: _themeController,
        builder: (context, themePack, _) {
          return MaterialApp(
            title: 'HakimiVocab',
            debugShowCheckedModeBanner: false,
            theme: HakimiTheme.darkThemeFor(themePack),
            home: MainShell(
              repository: _repository,
              enableCeremonyVideo: widget.enableCeremonyVideo,
            ),
          );
        },
      ),
    );
  }
}
