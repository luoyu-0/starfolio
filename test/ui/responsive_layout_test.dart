import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:starfolio/app/app.dart';
import 'package:starfolio/app/providers.dart';
import 'package:starfolio/core/constants/system_categories.dart';
import 'package:starfolio/core/theme/app_theme.dart';
import 'package:starfolio/data/database/app_database.dart';
import 'package:starfolio/data/models/domain_models.dart';
import 'package:starfolio/features/albums/category_photos_page.dart';
import 'package:starfolio/features/albums/duplicates_page.dart';
import 'package:starfolio/features/albums/photo_detail_page.dart';
import 'package:starfolio/features/pipeline/classification_pipeline.dart';
import 'package:starfolio/features/rules/rule_editor_page.dart';
import 'package:starfolio/features/rules/rules_page.dart';
import 'package:starfolio/features/settings/move_ledger_page.dart';
import 'package:starfolio/features/settings/usage_stats_page.dart';

class _FakeScanningPipeline extends ClassificationPipelineNotifier {
  _FakeScanningPipeline(super.ref) {
    state = const PipelineState(phase: PipelinePhase.scanning);
  }
}

void main() {
  const viewports = <(String, Size, double)>[
    ('phone_portrait', Size(1080 / 2.75, 2340 / 2.75), 2.75),
    ('tablet_portrait', Size(1600 / 2.0, 2560 / 2.0), 2.0),
    ('tablet_landscape_16_10', Size(2560 / 2.0, 1600 / 2.0), 2.0),
    ('tablet_landscape_4_3', Size(2048 / 2.0, 1536 / 2.0), 2.0),
  ];

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  for (final (label, logicalSize, dpr) in viewports) {
    testWidgets('renders all 3 liquid glass tabs without overflow on $label',
        (tester) async {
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
          overrides: [appDatabaseProvider.overrideWithValue(db)],
          child: const StarfolioApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('星匣相册'), findsOneWidget);
      expect(find.text('全部照片'), findsOneWidget);
      expect(find.text('重复与相似'), findsOneWidget);
      expect(find.text('待审'), findsNothing);
      expect(tester.takeException(), isNull);

      for (final tabLabel in ['规则', '设置', '相册']) {
        await tester.tap(find.text(tabLabel).last);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    });
  }

  testWidgets('supports horizontal swipe across 3 tabs and onboarding navigation',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    tester.view.devicePixelRatio = 2.75;
    tester.view.physicalSize = const Size(1080, 2340);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: const StarfolioApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('星匣相册'), findsOneWidget);
    // 向左滑动上方区域切换至「规则」
    await tester.fling(find.byType(PageView), const Offset(-320, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('分类规则'), findsOneWidget);

    // 再向左滑动切换至「设置」
    await tester.fling(find.byType(PageView), const Offset(-320, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('AI 服务连接'), findsOneWidget);

    // 切回「相册」，校验冷启动引导卡「去连接」「去创建」新 Tab 索引正确
    await tester.tap(find.text('相册').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('去连接'));
    await tester.pumpAndSettle();
    expect(find.text('AI 服务连接'), findsOneWidget);

    await tester.tap(find.text('相册').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('去创建'));
    await tester.pumpAndSettle();
    expect(find.text('分类规则'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hides scanning banner when pipeline phase is scanning',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          classificationPipelineProvider
              .overrideWith((ref) => _FakeScanningPipeline(ref)),
        ],
        child: const StarfolioApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('处理中'), findsOneWidget);
    expect(find.textContaining('正在扫描新照片'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('RulesPage switch toggles optimistically without loading flash',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    await db.upsertCategory(
      CategoryRuleModel(
        id: 'r1',
        name: '截图资料',
        description: '聊天记录与学习笔记',
        priority: 1,
        colorValue: 0xFF3B5BFF,
        enabled: true,
        sortOrder: 1,
        updatedAt: DateTime(2026, 12, 31),
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: RulesPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('截图资料'), findsOneWidget);
    await tester.tap(find.byType(Switch).first);
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('截图资料'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'SettingsPage model picker, custom naming template, and keyboard work cleanly',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    tester.view.devicePixelRatio = 2.75;
    tester.view.physicalSize = const Size(1080, 2340);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: const StarfolioApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('设置').last);
    await tester.pumpAndSettle();

    // 展开高级接口与模型下拉框
    await tester.tap(find.text('自定义接口与模型（高级）'));
    await tester.pumpAndSettle();
    expect(find.text('主力模型'), findsOneWidget);
    expect(find.text('复判模型'), findsOneWidget);
    expect(find.text('qwen3.5-flash'), findsOneWidget);

    await tester.tap(find.text('主力模型'));
    await tester.pumpAndSettle();
    expect(find.text('选择主力模型'), findsOneWidget);
    for (final available in [
      'qwen3.5-flash',
      'qwen3.8-flash',
      'qwen3-vl-plus',
      'qwen3.7-plus',
      'qwen4-max',
    ]) {
      expect(find.text(available), findsWidgets);
    }
    for (final retired in [
      'qwen3-vl-flash',
      'qwen-vl-max',
      'qwen-vl-plus',
    ]) {
      expect(find.text(retired), findsNothing);
    }
    await tester.tap(find.text('qwen3-vl-plus').last);
    await tester.pumpAndSettle();

    // 模拟软键盘弹出验证无 _dependents.isEmpty / 溢界异常
    tester.view.viewInsets = const FakeViewPadding(bottom: 720);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('manual add, uncategorized AI button, and single physical organize exist',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    final now = DateTime(2026, 12, 31).millisecondsSinceEpoch;
    await db.upsertScannedPhotoAsUncategorized(
      photoId: 'p_detail',
      photoCompanion: PhotosCompanion.insert(
        id: 'p_detail',
        mediaStoreId: 'ms_detail',
        displayName: 'TEST.jpg',
        dateModified: now,
        updatedAt: now,
      ),
    );

    // 自定义分类页含手动「添加」入口
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const CategoryPhotosPage(
            categoryId: 'custom_1',
            categoryName: '截图资料',
            categoryColor: Color(0xFF3B5BFF),
            isSystem: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('手动添加照片'), findsOneWidget);

    // 往自定义分类塞入 1 张图，核验右下角悬浮圆加号与详情页「所在文件夹」
    final nowMs = DateTime(2026, 12, 31).millisecondsSinceEpoch;
    await db.upsertScannedPhotoAsUncategorized(
      photoId: 'p_fab_test',
      photoCompanion: PhotosCompanion.insert(
        id: 'p_fab_test',
        mediaStoreId: 'ms_fab_test',
        displayName: 'fab.jpg',
        dateModified: nowMs,
        updatedAt: nowMs,
      ),
    );
    await db.manualOverrideCategory(
      photoIds: ['p_fab_test'],
      categoryId: 'custom_1',
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const CategoryPhotosPage(
            key: ValueKey('custom_with_photo'),
            categoryId: 'custom_1',
            categoryName: '截图资料',
            categoryColor: Color(0xFF3B5BFF),
            isSystem: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(FloatingActionButton), findsOneWidget);

    // 待归类页含「AI 分类」入口
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const CategoryPhotosPage(
            categoryId: SystemCategories.uncategorized,
            categoryName: SystemCategories.uncategorizedName,
            categoryColor: Color(SystemCategories.uncategorizedColor),
            isSystem: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('AI 分类'), findsOneWidget);

    // 单张照片详情页升级为全屏沉浸式浏览器（含分享、改分类、物理整理、详情与删除）
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const PhotoDetailPage(photoId: 'p_detail'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('分享'), findsOneWidget);
    expect(find.text('改分类'), findsOneWidget);
    expect(find.text('物理整理'), findsOneWidget);
    expect(find.text('详情'), findsOneWidget);
    expect(find.text('删除'), findsOneWidget);

    // 打开详情抽屉验证 AI 信息与重分类入口
    await tester.tap(find.text('详情'));
    await tester.pumpAndSettle();
    expect(find.text('照片详情与 AI 信息'), findsOneWidget);
    expect(find.text('重新 AI 分类'), findsOneWidget);
    expect(find.text('所在文件夹'), findsOneWidget);
    expect(find.text('记入角色词典'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('CategoryPhotosPage shows month timeline and quick filter chips',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    final now = DateTime(2026, 12, 31).millisecondsSinceEpoch;
    await db.upsertScannedPhotoAsUncategorized(
      photoId: 'p_tl1',
      photoCompanion: PhotosCompanion.insert(
        id: 'p_tl1',
        mediaStoreId: 'ms_tl1',
        displayName: 'SHOT.jpg',
        dateTaken: Value(now),
        dateModified: now,
        updatedAt: now,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const CategoryPhotosPage(
            categoryId: SystemCategories.allPhotos,
            categoryName: SystemCategories.allPhotosName,
            categoryColor: Color(SystemCategories.uncategorizedColor),
            isSystem: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('全部照片'), findsOneWidget);
    expect(find.text('2026年12月'), findsOneWidget);
    expect(find.text('含文字'), findsOneWidget);
    expect(find.text('截图'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders DuplicatesPage and MoveLedgerPage in dark liquid glass',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const DuplicatesPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('重复与相似'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const MoveLedgerPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('整理记录与撤销'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('RuleEditorPage stays usable on 4:3 landscape with soft keyboard',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    tester.view.devicePixelRatio = 2.0;
    tester.view.physicalSize = const Size(2048, 1536);
    tester.view.viewInsets = const FakeViewPadding(bottom: 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const RuleEditorPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('新建分类规则'), findsOneWidget);
    expect(find.text('保存分类规则'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('保存').first);
    await tester.pumpAndSettle();
    expect(find.text('请输入分类名称'), findsOneWidget);
    expect(find.text('请填写判定标准描述'), findsOneWidget);

    await tester.ensureVisible(find.text('进阶选项（参考样图、排除边界、目标目录）'));
    await tester.tap(find.text('进阶选项（参考样图、排除边界、目标目录）'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('0~${AppDefaults.maxReferenceImagesPerRule} 张'),
      findsOneWidget,
    );
  });

  testWidgets('UsageStatsPage renders charts cleanly in light and dark themes',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    tester.view.devicePixelRatio = 2.75;
    tester.view.physicalSize = const Size(1080, 2340);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final theme in [AppTheme.light(), AppTheme.dark()]) {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: theme,
            home: const UsageStatsPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('用量与模型对比'), findsOneWidget);
      expect(find.text('累计消耗总览'), findsOneWidget);
      expect(find.text('各模型实际消耗对比'), findsOneWidget);
      expect(find.text('预设模型千张成本对比'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
}
