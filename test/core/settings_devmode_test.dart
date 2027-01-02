import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:starfolio/app/providers.dart';
import 'package:starfolio/core/constants/system_categories.dart';
import 'package:starfolio/core/theme/app_theme.dart';
import 'package:starfolio/data/database/app_database.dart';
import 'package:starfolio/data/models/domain_models.dart';
import 'package:starfolio/data/repositories/settings_repository.dart';
import 'package:starfolio/data/services/background_sync_service.dart';
import 'package:starfolio/features/albums/albums_page.dart';
import 'package:starfolio/features/pipeline/classification_pipeline.dart';
import 'package:starfolio/features/settings/settings_page.dart';
import 'package:workmanager/workmanager.dart';

class _MemorySecureStorage extends FlutterSecureStorage {
  _MemorySecureStorage([Map<String, String>? initial]) {
    if (initial != null) _store.addAll(initial);
  }

  final Map<String, String> _store = {};

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    return _store[key];
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      _store.remove(key);
    } else {
      _store[key] = value;
    }
  }
}

void main() {
  group('自动物理整理无 85% 门槛校验', () {
    test('开启开关且归入非系统自定义分类即允许自动物理整理，系统兜底类始终跳过', () {
      // 只要归入非系统自定义分类即触发（不再要求 confidence >= 0.85）
      expect(
        ClassificationPipelineNotifier.shouldAutoPhysicalOrganize(
          canAutoPhysical: true,
          categoryId: 'custom_food',
        ),
        isTrue,
      );
      expect(
        ClassificationPipelineNotifier.shouldAutoPhysicalOrganize(
          canAutoPhysical: false,
          categoryId: 'custom_food',
        ),
        isFalse,
      );
      // 系统兜底类与空 ID 严禁自动物理整理
      expect(
        ClassificationPipelineNotifier.shouldAutoPhysicalOrganize(
          canAutoPhysical: true,
          categoryId: SystemCategories.uncategorized,
        ),
        isFalse,
      );
      expect(
        ClassificationPipelineNotifier.shouldAutoPhysicalOrganize(
          canAutoPhysical: true,
          categoryId: SystemCategories.duplicates,
        ),
        isFalse,
      );
      expect(
        ClassificationPipelineNotifier.shouldAutoPhysicalOrganize(
          canAutoPhysical: true,
          categoryId: SystemCategories.excluded,
        ),
        isFalse,
      );
      expect(
        ClassificationPipelineNotifier.shouldAutoPhysicalOrganize(
          canAutoPhysical: true,
          categoryId: '   ',
        ),
        isFalse,
      );
    });
  });

  group('后台自动整理独立调度（不依赖旧版定时扫描开关）', () {
    test('backgroundScanEnabled == false 时，充电+Wi-Fi 与实时模式均可正常调度执行', () async {
      const chargingSettings = AppSettings(
        apiKey: 'sk-test-valid',
        backgroundScanEnabled: false,
        backgroundAutoClassifyMode: BackgroundAutoClassifyMode.chargingWifi,
      );
      const realtimeSettings = AppSettings(
        apiKey: 'sk-test-valid',
        backgroundScanEnabled: false,
        backgroundAutoClassifyMode: BackgroundAutoClassifyMode.realtime,
      );
      const offSettings = AppSettings(
        apiKey: 'sk-test-valid',
        backgroundScanEnabled: true,
        backgroundAutoClassifyMode: BackgroundAutoClassifyMode.off,
      );
      const noKeySettings = AppSettings(
        apiKey: '',
        backgroundScanEnabled: false,
        backgroundAutoClassifyMode: BackgroundAutoClassifyMode.realtime,
      );

      expect(
        BackgroundSyncService.shouldRunBackgroundClassify(chargingSettings),
        isTrue,
      );
      expect(
        BackgroundSyncService.shouldRunBackgroundClassify(realtimeSettings),
        isTrue,
      );
      expect(
        BackgroundSyncService.shouldRunBackgroundClassify(offSettings),
        isFalse,
      );
      expect(
        BackgroundSyncService.shouldRunBackgroundClassify(noKeySettings),
        isFalse,
      );

      final cancelled = <String>[];
      final registered = <({
        String uniqueName,
        String taskName,
        Duration frequency,
        Constraints constraints,
      })>[];

      final service = BackgroundSyncService(
        onCancel: (name) async => cancelled.add(name),
        onRegister: ({
          required uniqueName,
          required taskName,
          required frequency,
          required constraints,
        }) async {
          registered.add((
            uniqueName: uniqueName,
            taskName: taskName,
            frequency: frequency,
            constraints: constraints,
          ));
        },
      );

      // 1. 充电+Wi-Fi：取消旧定时扫描，注册 1 小时 unmetered + charging 的自动整理任务
      await service.syncSchedules(
        autoClassifyMode: BackgroundAutoClassifyMode.chargingWifi,
      );
      expect(cancelled, [kBackgroundScanUniqueName]);
      expect(registered.length, 1);
      expect(registered.first.uniqueName, kBackgroundClassifyUniqueName);
      expect(registered.first.taskName, kBackgroundClassifyTaskName);
      expect(registered.first.frequency, const Duration(hours: 1));
      expect(registered.first.constraints.networkType, NetworkType.unmetered);
      expect(registered.first.constraints.requiresCharging, isTrue);
      expect(registered.first.constraints.requiresBatteryNotLow, isTrue);

      cancelled.clear();
      registered.clear();

      // 2. 实时模式：取消旧定时扫描，注册 30 分钟 connected + batteryNotLow 的自动整理兜底任务
      await service.syncSchedules(
        autoClassifyMode: BackgroundAutoClassifyMode.realtime,
      );
      expect(cancelled, [kBackgroundScanUniqueName]);
      expect(registered.length, 1);
      expect(registered.first.uniqueName, kBackgroundClassifyUniqueName);
      expect(registered.first.frequency, const Duration(minutes: 30));
      expect(registered.first.constraints.networkType, NetworkType.connected);
      expect(registered.first.constraints.requiresCharging, isNot(isTrue));
      expect(registered.first.constraints.requiresBatteryNotLow, isTrue);

      cancelled.clear();
      registered.clear();

      // 3. 关闭模式：两个后台任务均取消
      await service.syncSchedules(
        autoClassifyMode: BackgroundAutoClassifyMode.off,
      );
      expect(
        cancelled,
        containsAll([kBackgroundScanUniqueName, kBackgroundClassifyUniqueName]),
      );
      expect(registered, isEmpty);
    });
  });

  group('开发者模式持久化与版本展示', () {
    test('SettingsRepository 持久化 developerModeEnabled 且默认为 false', () async {
      SharedPreferences.setMockInitialValues({});
      final repo = SettingsRepository(secureStorage: _MemorySecureStorage());
      final initial = await repo.load();
      expect(initial.developerModeEnabled, isFalse);
      expect(AppDefaults.appVersionDisplay, 'v1.0.0 (1)');

      await repo.save(initial.copyWith(developerModeEnabled: true));
      final reloaded = await repo.load();
      expect(reloaded.developerModeEnabled, isTrue);

      await repo.save(reloaded.copyWith(developerModeEnabled: false));
      final exited = await repo.load();
      expect(exited.developerModeEnabled, isFalse);
    });

    testWidgets('设置页连点版本号 5 次解锁开发者选项，退出时同步关闭首次使用预览',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final secure = _MemorySecureStorage({'starfolio_api_key': 'sk-real-key'});
      final repo = SettingsRepository(secureStorage: secure);
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      tester.view.devicePixelRatio = 2.75;
      tester.view.physicalSize = const Size(1080, 2340);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            settingsRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(body: SettingsPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 普通模式下不显示开发者选项及 AI 诊断日志入口
      expect(find.text('开发者选项'), findsNothing);
      expect(find.text('开发者 AI 诊断日志'), findsNothing);
      expect(find.text('查看与导出诊断日志'), findsNothing);

      // 滚动到底部展开「关于我们」并查看「当前版本」行
      final aboutCard = find.byKey(const ValueKey('settings_about_card'));
      await tester.scrollUntilVisible(
        aboutCard,
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('关于我们'));
      await tester.pumpAndSettle();

      final versionTile = find.byKey(const ValueKey('settings_version_tile'));
      await tester.ensureVisible(versionTile);
      await tester.pumpAndSettle();
      expect(find.text('当前版本'), findsOneWidget);
      expect(find.text(AppDefaults.appVersionDisplay), findsOneWidget);

      // 第 1、2 次点击无提示，第 3、4 次给出倒数轻提示，第 5 次进入开发者模式
      await tester.tap(versionTile);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(versionTile);
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.textContaining('再点'), findsNothing);

      await tester.tap(versionTile);
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.text('再点 2 次进入开发者模式'), findsOneWidget);

      await tester.tap(versionTile);
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.text('再点 1 次进入开发者模式'), findsOneWidget);

      await tester.tap(versionTile);
      await tester.pumpAndSettle();
      expect(find.text('已进入开发者模式'), findsOneWidget);

      // 开发者选项卡片现身，包含首次使用预览开关、诊断日志与退出按钮
      expect(find.text('开发者选项'), findsOneWidget);
      await tester.ensureVisible(find.text('切换为首次使用状态（预览新手引导）'));
      expect(find.text('切换为首次使用状态（预览新手引导）'), findsOneWidget);
      expect(find.text('开发者 AI 诊断日志'), findsOneWidget);
      expect(find.text('查看与导出诊断日志'), findsOneWidget);
      expect(find.text('退出开发者模式'), findsOneWidget);

      // 开启首次使用预览后，等待前一轮 SnackBar 自动关闭（1.5s）再连点版本号 5 次退出开发者模式
      await tester.tap(find.text('切换为首次使用状态（预览新手引导）'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pumpAndSettle();

      await tester.ensureVisible(versionTile);
      await tester.pumpAndSettle();
      await tester.tap(versionTile);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(versionTile);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('再点'), findsNothing);

      await tester.tap(versionTile);
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('再点 2 次退出开发者模式'), findsOneWidget);

      await tester.tap(versionTile);
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('再点 1 次退出开发者模式'), findsOneWidget);

      await tester.tap(versionTile);
      await tester.pumpAndSettle();
      expect(find.text('已退出开发者模式'), findsOneWidget);

      expect(find.text('开发者选项'), findsNothing);
      final persisted = await repo.load();
      expect(persisted.developerModeEnabled, isFalse);
      expect(persisted.apiKey, 'sk-real-key');
      expect(tester.takeException(), isNull);
    });
  });

  group('首次使用预览非破坏性验证', () {
    testWidgets('开启首次使用预览后首页显示引导与退出条，绝不删除真实 API Key、规则与照片',
        (tester) async {
      SharedPreferences.setMockInitialValues({
        'developer_mode_enabled': true,
      });
      final secure = _MemorySecureStorage({'starfolio_api_key': 'sk-keep-me'});
      final repo = SettingsRepository(secureStorage: secure);
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      // 预置真实自定义规则与真实照片记录
      await db.upsertCategory(
        CategoryRuleModel(
          id: 'real_cat_1',
          name: '二次元收藏',
          description: '动漫插画',
          priority: 1,
          targetFolder: 'Pictures/Sorted/二次元收藏',
          colorValue: 0xFF7C3AED,
          sortOrder: 1,
          updatedAt: DateTime(2026, 4, 1),
        ),
      );
      final ts = DateTime(2026, 4, 1).millisecondsSinceEpoch;
      await db.upsertPhoto(
        PhotosCompanion.insert(
          id: 'photo_1',
          mediaStoreId: 'ms_1',
          contentUri: const Value('content://media/external/images/media/1'),
          relativePath: const Value('Pictures/Test'),
          displayName: 'demo.jpg',
          fileSize: const Value(2048),
          dateTaken: Value(ts),
          dateModified: ts,
          width: const Value(1080),
          height: const Value(1920),
          mimeType: const Value('image/jpeg'),
          status: const Value(PhotoStatus.classified),
          updatedAt: ts,
        ),
      );
      await db.saveClassificationResult(
        photoId: 'photo_1',
        categoryId: 'real_cat_1',
        confidence: 0.91,
        secondaryCategoryId: null,
        suggestedName: '测试插画',
        reason: '测试',
        tags: const ['插画'],
        ruleSetHash: 'hash1',
        modelName: 'qwen3.5-flash',
      );

      tester.view.devicePixelRatio = 2.75;
      tester.view.physicalSize = const Size(1080, 2340);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          settingsRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: AlbumsPage(onNavigateTab: (_) {}),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 初始状态：有 API Key 且有自定义分类，不展示新手引导，展示真实分类
      expect(find.text('二次元收藏'), findsOneWidget);
      expect(find.text('开始你的智能相册'), findsNothing);

      // 开启非破坏性「首次使用预览」
      container.read(previewFirstLaunchProvider.notifier).state = true;
      await tester.pumpAndSettle();

      expect(find.text('当前处于首次使用预览 · 点此退出'), findsOneWidget);
      expect(find.text('开始你的智能相册'), findsOneWidget);
      expect(find.text('二次元收藏'), findsNothing);

      // 核验真实数据 100% 未被删除或篡改
      final rulesDuringPreview = await db.getAllCategories(includeSystem: false);
      final statsDuringPreview = await db.getLibraryStats();
      final settingsDuringPreview = await repo.load();
      expect(rulesDuringPreview.map((r) => r.name), ['二次元收藏']);
      expect(statsDuringPreview.totalPhotos, 1);
      expect(settingsDuringPreview.apiKey, 'sk-keep-me');

      // 点击顶部预览条一键退出，立即恢复真实相册视图
      await tester.tap(find.byKey(const ValueKey('first_launch_preview_banner')));
      await tester.pumpAndSettle();

      expect(container.read(previewFirstLaunchProvider), isFalse);
      expect(find.text('开始你的智能相册'), findsNothing);
      expect(find.text('二次元收藏'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('精简后台自动化与单行物理整理分段按钮（4 视口无溢出）', () {
    const viewports = <(String, Size, double)>[
      ('phone_portrait', Size(1080 / 2.75, 2340 / 2.75), 2.75),
      ('tablet_portrait', Size(1600 / 2.0, 2560 / 2.0), 2.0),
      ('tablet_landscape_16_10', Size(2560 / 2.0, 1600 / 2.0), 2.0),
      ('tablet_landscape_4_3', Size(2048 / 2.0, 1536 / 2.0), 2.0),
    ];

    for (final (label, logicalSize, dpr) in viewports) {
      testWidgets('设置页自动化区在 $label 移除定时扫描且物理整理三模式单行无溢出',
          (tester) async {
        SharedPreferences.setMockInitialValues({
          'auto_physical_organize': true,
        });
        final repo = SettingsRepository(secureStorage: _MemorySecureStorage());
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);

        tester.view.devicePixelRatio = dpr;
        tester.view.physicalSize = Size(
          logicalSize.width * dpr,
          logicalSize.height * dpr,
        );
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              settingsRepositoryProvider.overrideWithValue(repo),
            ],
            child: MaterialApp(
              theme: label.contains('landscape')
                  ? AppTheme.dark()
                  : AppTheme.light(),
              home: const Scaffold(body: SettingsPage()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('整理、命名与角色词典'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('物理整理与后台自动化'),
          240,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.text('物理整理与后台自动化'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('物理整理与后台自动化'));
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('后台自动整理（AI 分类）'),
          160,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        // 已移除「后台定时自动扫描」及 15分钟/1小时/6小时选项
        expect(find.text('后台定时自动扫描'), findsNothing);
        expect(find.text('15 分钟'), findsNothing);
        expect(find.text('6 小时'), findsNothing);

        // 保留「后台自动整理（AI 分类）」三档及「待归类」明确副标题
        expect(find.text('后台自动整理（AI 分类）'), findsOneWidget);
        expect(find.textContaining('待归类'), findsWidgets);
        expect(find.text('关闭'), findsOneWidget);
        expect(find.text('充电+Wi-Fi'), findsOneWidget);
        expect(find.text('实时'), findsOneWidget);

        // 改名为「自动物理整理」，无「高把握度」字样，3 模式为单行 SegmentedButton
        expect(find.text('高把握度自动物理整理'), findsNothing);
        expect(find.text('自动物理整理'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('physical_action_mode_segmented')),
          findsOneWidget,
        );
        final moveRenameRect = tester.getRect(find.text('移动并重命名'));
        final moveOnlyRect = tester.getRect(find.text('仅移动'));
        final renameOnlyRect = tester.getRect(find.text('仅重命名'));
        expect((moveRenameRect.top - moveOnlyRect.top).abs(), lessThan(2.0));
        expect((moveOnlyRect.top - renameOnlyRect.top).abs(), lessThan(2.0));
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('设置页默认折叠与「关于我们」栏（4 视口无溢出）', () {
    const viewports = <(String, Size, double)>[
      ('phone_portrait', Size(1080 / 2.75, 2340 / 2.75), 2.75),
      ('tablet_portrait', Size(1600 / 2.0, 2560 / 2.0), 2.0),
      ('tablet_landscape_16_10', Size(2560 / 2.0, 1600 / 2.0), 2.0),
      ('tablet_landscape_4_3', Size(2048 / 2.0, 1536 / 2.0), 2.0),
    ];

    testWidgets('全部大模块（含已开启的开发者选项）初始均默认折叠', (tester) async {
      SharedPreferences.setMockInitialValues({
        'developer_mode_enabled': true,
      });
      final repo = SettingsRepository(secureStorage: _MemorySecureStorage());
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            settingsRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(body: SettingsPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 外层大模块标题均可见
      expect(find.text('AI 服务连接'), findsOneWidget);
      expect(find.text('扫描与隐私安全'), findsOneWidget);
      expect(find.text('整理、命名与角色词典'), findsOneWidget);
      expect(find.text('外观风格与识别偏好'), findsOneWidget);
      expect(find.text('用量与模型对比'), findsOneWidget);
      expect(find.textContaining('已索引'), findsNothing);
      expect(find.text('开发者选项'), findsOneWidget);
      expect(find.text('关于我们'), findsOneWidget);

      // 所有模块内部控件初始均为折叠不可命中态（SizedBox.shrink）
      expect(find.text('阿里云百炼 API Key').hitTestable(), findsNothing);
      expect(find.text('仅扫描常用用户目录').hitTestable(), findsNothing);
      expect(find.text('配置备份与恢复').hitTestable(), findsNothing);
      expect(find.text('晴空浅').hitTestable(), findsNothing);
      expect(find.text('退出开发者模式').hitTestable(), findsNothing);
      expect(find.text('隐私使用声明').hitTestable(), findsNothing);
      expect(find.text('反馈与贡献').hitTestable(), findsNothing);
      expect(tester.takeException(), isNull);
    });

    for (final (label, logicalSize, dpr) in viewports) {
      testWidgets('关于我们及其弹窗在 $label 渲染无溢出', (tester) async {
        SharedPreferences.setMockInitialValues({});
        final repo = SettingsRepository(secureStorage: _MemorySecureStorage());
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);

        tester.view.devicePixelRatio = dpr;
        tester.view.physicalSize = Size(
          logicalSize.width * dpr,
          logicalSize.height * dpr,
        );
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              settingsRepositoryProvider.overrideWithValue(repo),
            ],
            child: MaterialApp(
              theme: label.contains('landscape')
                  ? AppTheme.dark()
                  : AppTheme.light(),
              home: const Scaffold(body: SettingsPage()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('关于我们'),
          240,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('关于我们'));
        await tester.pumpAndSettle();

        expect(find.textContaining('纯客户端智能相册整理与检索工具'), findsOneWidget);
        expect(find.text('当前版本'), findsOneWidget);
        expect(find.text(AppDefaults.appVersionDisplay), findsOneWidget);
        expect(find.text('隐私使用声明'), findsOneWidget);
        expect(find.text('反馈与贡献'), findsOneWidget);

        await tester.ensureVisible(find.text('隐私使用声明'));
        await tester.tap(find.text('隐私使用声明'));
        await tester.pumpAndSettle();
        expect(find.text('零自建后端，数据纯本机存储'), findsOneWidget);
        await tester.tap(find.text('我知道了'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('反馈与贡献'));
        await tester.tap(find.text('反馈与贡献'));
        await tester.pumpAndSettle();
        expect(find.text('开源仓库'), findsOneWidget);
        expect(find.text('问题反馈（Issue）'), findsOneWidget);
        await tester.tap(find.text('关闭'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
      });
    }
  });
}
