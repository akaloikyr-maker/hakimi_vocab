import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hakimi_vocab/services/theme_pack_manager.dart';
import 'package:hakimi_vocab/theme/app_theme_pack.dart';
import 'package:hakimi_vocab/widgets/immersive_home_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('1. 四模块协议与缺省回退 (AppThemePack.fromThemeJson)', () {
    test('仅含 id、name 与未知扩展字段的极简 theme.json 可正常解析并继承默认内置皮肤', () {
      const minimalJson = <String, dynamic>{
        'id': 'minimal_future_pack',
        'name': '极简扩展测试皮肤',
        'schema_version': 1,
        'future_shader_module': <String, dynamic>{
          'bloom_intensity': 0.85,
          'custom_uniforms': <int>[1, 2, 3],
        },
        'core_elements': <String, dynamic>{
          'unknown_core_toggle': true,
        },
        'home_theme': <String, dynamic>{
          'unknown_parallax_depth': 2.5,
        },
        'study_widget': <String, dynamic>{
          'unknown_physics_spring': 'bouncy',
        },
        'checkin_animation': <String, dynamic>{
          'unknown_trail_mode': 'nebula',
        },
      };

      final parsed = AppThemePack.fromThemeJson(
        minimalJson,
        baseDir: '/virtual/theme_packs/minimal_future_pack',
      );
      const defaultPack = AppThemePacks.geminiStarry;

      expect(parsed.id, 'minimal_future_pack');
      expect(parsed.name, '极简扩展测试皮肤');
      expect(parsed.isBuiltIn, isFalse);

      // 缺失颜色字段自动回退继承默认内置皮肤
      expect(parsed.bgVoid, defaultPack.bgVoid);
      expect(parsed.bgDeep, defaultPack.bgDeep);
      expect(parsed.bgIndigo, defaultPack.bgIndigo);
      expect(parsed.accentPrimary, defaultPack.accentPrimary);
      expect(parsed.accentSecondary, defaultPack.accentSecondary);
      expect(parsed.textPrimary, defaultPack.textPrimary);
      expect(parsed.homeLearnCardTints, defaultPack.homeLearnCardTints);
      expect(
        parsed.coreElements.glassOpacity,
        defaultPack.coreElements.glassOpacity,
      );
      expect(
        parsed.coreElements.badgeIconPath,
        defaultPack.coreElements.badgeIconPath,
      );
      expect(
        parsed.coreElements.checkinStampPath,
        defaultPack.coreElements.checkinStampPath,
      );

      // 缺失首页布局 (homeTheme) 字段自动回退
      expect(
        parsed.homeTheme.bgAlignmentX,
        defaultPack.homeTheme.bgAlignmentX,
      );
      expect(
        parsed.homeTheme.bgAlignmentY,
        defaultPack.homeTheme.bgAlignmentY,
      );
      expect(parsed.homeTheme.hitboxX, defaultPack.homeTheme.hitboxX);
      expect(parsed.homeTheme.hitboxY, defaultPack.homeTheme.hitboxY);
      expect(
        parsed.homeTheme.hitboxRadius,
        defaultPack.homeTheme.hitboxRadius,
      );
      expect(
        parsed.homeTheme.showBottomScrim,
        defaultPack.homeTheme.showBottomScrim,
      );
      expect(parsed.homeBgOpenPath, defaultPack.homeBgOpenPath);
      expect(parsed.homeBgBlinkPath, defaultPack.homeBgBlinkPath);

      // 缺失学习小挂件 (studyWidget) 字段自动回退
      expect(parsed.studyWidget.name, defaultPack.studyWidget.name);
      expect(
        parsed.studyWidget.idleImagePath,
        defaultPack.studyWidget.idleImagePath,
      );
      expect(
        parsed.studyWidget.reactImagePath,
        defaultPack.studyWidget.reactImagePath,
      );
      expect(parsed.sleepingCatPath, defaultPack.sleepingCatPath);
      expect(parsed.hissingCatPath, defaultPack.hissingCatPath);
      expect(parsed.companionName, defaultPack.companionName);
      expect(parsed.catHissLines, defaultPack.catHissLines);

      // 缺失签到动画 (checkinAnimation) 字段自动回退
      expect(
        parsed.checkinAnimation.preset,
        defaultPack.checkinAnimation.preset,
      );
    });

    test('缺少必填 id 或 name 字段时抛出 FormatException', () {
      expect(
        () => AppThemePack.fromThemeJson(
          const <String, dynamic>{'id': 'only_id'},
          baseDir: '/virtual/theme_packs/only_id',
        ),
        throwsFormatException,
      );
      expect(
        () => AppThemePack.fromThemeJson(
          const <String, dynamic>{'name': '仅有名称'},
          baseDir: '/virtual/theme_packs/only_name',
        ),
        throwsFormatException,
      );
    });
  });

  group('2. 版本号比对 (ThemePackManager SemVer)', () {
    test('min_app_version 高于当前 App 版本时拦截，兼容或缺省时放行', () {
      expect(
        ThemePackManager.isAppVersionCompatible(
          currentAppVersion: '0.7.0',
          minAppVersion: '0.8.0',
        ),
        isFalse,
      );
      expect(
        ThemePackManager.isAppVersionCompatible(
          currentAppVersion: '0.7.0',
          minAppVersion: '1.0.0',
        ),
        isFalse,
      );
      expect(
        ThemePackManager.isAppVersionCompatible(
          currentAppVersion: 'v0.7.0-beta.1',
          minAppVersion: '0.7.0',
        ),
        isFalse,
      );

      expect(
        ThemePackManager.isAppVersionCompatible(
          currentAppVersion: '0.7.0',
          minAppVersion: '0.7.0',
        ),
        isTrue,
      );
      expect(
        ThemePackManager.isAppVersionCompatible(
          currentAppVersion: '0.7.2',
          minAppVersion: '0.7.0',
        ),
        isTrue,
      );
      expect(
        ThemePackManager.isAppVersionCompatible(
          currentAppVersion: '0.7.0',
          minAppVersion: null,
        ),
        isTrue,
      );
      expect(
        ThemePackManager.isAppVersionCompatible(
          currentAppVersion: '0.7.0',
          minAppVersion: '  ',
        ),
        isTrue,
      );
    });

    test('云端 pack_version 更高时正确检测可更新状态', () {
      expect(
        ThemePackManager.hasNewerPackVersion(
          remotePackVersion: '1.1.0',
          localPackVersion: '1.0.9',
        ),
        isTrue,
      );
      expect(
        ThemePackManager.hasNewerPackVersion(
          remotePackVersion: '2.0.0',
          localPackVersion: '1.9.9',
        ),
        isTrue,
      );
      expect(
        ThemePackManager.hasNewerPackVersion(
          remotePackVersion: '1.0.0',
          localPackVersion: '1.0.0-rc.1',
        ),
        isTrue,
      );

      expect(
        ThemePackManager.hasNewerPackVersion(
          remotePackVersion: '1.0.0',
          localPackVersion: '1.0.0',
        ),
        isFalse,
      );
      expect(
        ThemePackManager.hasNewerPackVersion(
          remotePackVersion: '1.0.0',
          localPackVersion: '1.2.0',
        ),
        isFalse,
      );
    });
  });

  group('3. .hktpack 解包、自动扫描与激活卸载回退', () {
    late Directory tempDocsDir;

    setUp(() async {
      tempDocsDir = await Directory.systemTemp.createTemp('hakimi_v070_theme_');
      SharedPreferences.setMockInitialValues(<String, Object>{});
      AppThemePacks.setExtensionPacks(const <AppThemePack>[]);
      AppThemeController.fallbackInstance.resetToDefault();
    });

    tearDown(() async {
      AppThemePacks.setExtensionPacks(const <AppThemePack>[]);
      AppThemeController.fallbackInstance.resetToDefault();
      if (await tempDocsDir.exists()) {
        await tempDocsDir.delete(recursive: true);
      }
    });

    test('合法 .hktpack 解包落盘、自动扫描合并列表，卸载激活皮肤时安全回切内置默认主题', () async {
      final dummyHeroBytes = Uint8List.fromList(const <int>[
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
      ]);

      final containerPayload = <String, dynamic>{
        'format': ThemePackManager.packFormatV1,
        'theme.json': <String, dynamic>{
          'id': 'mambo_summer',
          'name': '曼波夏日海风',
          'series': '曼波',
          'pack_version': '1.2.0',
          'min_app_version': '0.7.0',
          'assets': <String, dynamic>{
            'home_bg_open_path': 'assets/hero_summer.png',
          },
        },
        'assets': <String, String>{
          'assets/hero_summer.png': base64Encode(dummyHeroBytes),
        },
      };

      final hktBytes = Uint8List.fromList(
        gzip.encode(utf8.encode(jsonEncode(containerPayload))),
      );
      final sha256Hex = ThemePackManager.computeSha256Hex(hktBytes);

      final controller = AppThemeController();
      final manager = ThemePackManager(
        documentsDirectoryProvider: () async => tempDocsDir,
        prefsProvider: SharedPreferences.getInstance,
        themeController: controller,
      );

      // 1. 解包落盘并校验 SHA-256
      final installedPack = await manager.installFromBytes(
        hktBytes,
        expectedSha256: sha256Hex,
      );

      expect(installedPack.id, 'mambo_summer');
      expect(installedPack.name, '曼波夏日海风');
      expect(installedPack.packVersion, '1.2.0');
      expect(installedPack.isBuiltIn, isFalse);

      final extractedDir = Directory(
        p.join(
          tempDocsDir.path,
          ThemePackManager.themePacksDirName,
          'mambo_summer',
        ),
      );
      final extractedThemeJson = File(
        p.join(extractedDir.path, ThemePackManager.themeJsonFileName),
      );
      final extractedHeroFile = File(
        p.join(extractedDir.path, 'assets', 'hero_summer.png'),
      );

      expect(await extractedThemeJson.exists(), isTrue);
      expect(await extractedHeroFile.exists(), isTrue);
      expect(await extractedHeroFile.readAsBytes(), dummyHeroBytes);
      expect(manager.isExtensionPackInstalled('mambo_summer'), isTrue);
      expect(manager.getCachedPackSizeBytes('mambo_summer'), greaterThan(0));

      // 2. 新实例模拟冷启动自动扫描合并到皮肤列表
      final coldStartController = AppThemeController();
      final coldStartManager = ThemePackManager(
        documentsDirectoryProvider: () async => tempDocsDir,
        prefsProvider: SharedPreferences.getInstance,
        themeController: coldStartController,
      );

      final mergedList = await coldStartManager.scanAndLoadInstalledPacks();
      expect(
        mergedList.map((pack) => pack.id),
        containsAll(<String>[
          AppThemePacks.geminiStarryId,
          AppThemePacks.obsidianAmberId,
          'mambo_summer',
        ]),
      );
      expect(AppThemePacks.byId('mambo_summer').name, '曼波夏日海风');

      // 3. 激活该扩展皮肤后执行卸载，验证安全回切至内置默认主题
      final activated = await coldStartManager.activatePackById(
        'mambo_summer',
        controller: coldStartController,
      );
      expect(activated, isTrue);
      expect(coldStartController.currentId, 'mambo_summer');

      final uninstalled = await coldStartManager.uninstallPack(
        'mambo_summer',
        controller: coldStartController,
      );
      expect(uninstalled, isTrue);
      expect(await extractedDir.exists(), isFalse);
      expect(
        coldStartManager.isExtensionPackInstalled('mambo_summer'),
        isFalse,
      );
      expect(coldStartController.currentId, AppThemePacks.defaultId);
      expect(coldStartController.value, AppThemePacks.geminiStarry);

      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString(ThemePackManager.prefThemePackId),
        AppThemePacks.defaultId,
      );
    });
  });

  group('4. ImmersiveHomeView 交互与状态', () {
    testWidgets('Plan 模块默认收拢、点击左侧标签展开、再次点击或点击空白处自动收起', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ImmersiveHomeView(
              todayCompleted: 7,
              dailyTarget: 20,
              streakDays: 5,
              planTitle: '今日计划',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. 默认处于收拢胶囊标签状态
      expect(find.text('7/20'), findsOneWidget);
      expect(find.text('今日计划'), findsNothing);
      expect(find.text('还差 13 词完成今日计划'), findsNothing);

      // 2. 点击左侧 Plan 收拢标签 -> 展开毛玻璃计划卡片
      await tester.tap(find.text('7/20'));
      await tester.pumpAndSettle();

      expect(find.text('今日计划'), findsOneWidget);
      expect(find.text('还差 13 词完成今日计划'), findsOneWidget);
      expect(find.byIcon(Icons.chevron_left_rounded), findsOneWidget);
      expect(find.text('7/20'), findsNothing);

      // 3. 再次点击已展开的 Plan 卡片 -> 收起回左侧标签
      await tester.tap(find.text('今日计划'));
      await tester.pumpAndSettle();

      expect(find.text('7/20'), findsOneWidget);
      expect(find.text('今日计划'), findsNothing);

      // 4. 再次展开后点击右侧空白区域 -> 自动收起
      await tester.tap(find.text('7/20'));
      await tester.pumpAndSettle();
      expect(find.text('今日计划'), findsOneWidget);

      await tester.tapAt(const Offset(360, 200));
      await tester.pumpAndSettle();

      expect(find.text('7/20'), findsOneWidget);
      expect(find.text('今日计划'), findsNothing);
    });
  });
}
