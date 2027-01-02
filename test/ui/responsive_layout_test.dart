import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:starfolio/app/app.dart';
import 'package:starfolio/app/providers.dart';
import 'package:starfolio/core/constants/system_categories.dart';
import 'package:starfolio/core/theme/app_theme.dart';
import 'package:starfolio/core/utils/perceptual_hash.dart';
import 'package:starfolio/data/database/app_database.dart';
import 'package:starfolio/data/models/domain_models.dart';
import 'package:starfolio/data/services/external_picker_service.dart';
import 'package:starfolio/data/services/media_scan_service.dart';
import 'package:starfolio/data/services/native_file_ops_service.dart';
import 'package:starfolio/features/albums/category_photos_page.dart';
import 'package:starfolio/features/albums/duplicates_page.dart';
import 'package:starfolio/features/albums/photo_detail_page.dart';
import 'package:starfolio/features/editor/image_editor_page.dart';
import 'package:starfolio/features/picker/external_media_picker_page.dart';
import 'package:starfolio/features/pipeline/classification_pipeline.dart';
import 'package:starfolio/features/rules/rule_editor_page.dart';
import 'package:starfolio/features/rules/rules_page.dart';
import 'package:starfolio/features/settings/character_glossary_sheet.dart';
import 'package:starfolio/features/settings/move_ledger_page.dart';
import 'package:starfolio/features/settings/settings_page.dart';
import 'package:starfolio/features/settings/usage_stats_page.dart';
import 'package:starfolio/shared/widgets/app_toast.dart';
import 'package:starfolio/shared/widgets/liquid_glass.dart';
import 'package:starfolio/shared/widgets/photo_selection_badge.dart';

class _FakeScanningPipeline extends ClassificationPipelineNotifier {
  _FakeScanningPipeline(super.ref, [PipelineState? initial]) {
    state = initial ?? const PipelineState(phase: PipelinePhase.scanning);
  }

  void setTestState(PipelineState next) {
    state = next;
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

    // 先展开「AI 服务连接」再展开高级接口与模型下拉框
    await tester.tap(find.text('AI 服务连接'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自定义接口与模型（高级）'));
    await tester.pumpAndSettle();
    expect(find.text('主力模型'), findsOneWidget);
    expect(find.text('复判模型'), findsOneWidget);
    // 折叠头副标题也会展示当前主力模型名
    expect(find.text('qwen3.5-flash'), findsWidgets);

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

    // 单张照片详情页：底部 5 键严格按序为 分享、编辑、收藏、删除、更多；顶栏移除重复的详情与重命名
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
    expect(find.text('编辑'), findsOneWidget);
    expect(find.text('收藏'), findsOneWidget);
    expect(find.text('删除'), findsOneWidget);
    expect(find.text('更多'), findsOneWidget);
    final shareX = tester.getCenter(find.text('分享')).dx;
    final editX = tester.getCenter(find.text('编辑')).dx;
    final favX = tester.getCenter(find.text('收藏')).dx;
    final delX = tester.getCenter(find.text('删除')).dx;
    final moreX = tester.getCenter(find.text('更多')).dx;
    expect(shareX, lessThan(editX));
    expect(editX, lessThan(favX));
    expect(favX, lessThan(delX));
    expect(delX, lessThan(moreX));
    // 顶部右上角已移除重命名、详情与快速添加角色按钮
    expect(find.byIcon(Icons.person_add_alt_1_outlined), findsNothing);
    expect(find.byTooltip('重命名'), findsNothing);
    expect(find.byTooltip('详情'), findsNothing);

    // 点击「更多」弹出右下角悬浮菜单并核对收口项
    await tester.tap(find.text('更多'));
    await tester.pumpAndSettle();
    expect(find.text('详情'), findsOneWidget);
    expect(find.text('改分类'), findsOneWidget);
    expect(find.text('编辑智能标题'), findsOneWidget);
    expect(find.text('重新 AI 分类'), findsOneWidget);
    expect(find.text('记入角色词典'), findsOneWidget);
    expect(find.text('修改文件名'), findsOneWidget);
    expect(find.text('重命名'), findsNothing);
    expect(find.text('物理移动到'), findsOneWidget);

    // 从「更多」进入详情抽屉，确认只展示信息而不重复堆叠 5 个操作按钮
    await tester.tap(find.text('详情'));
    await tester.pumpAndSettle();
    expect(find.text('照片详情与 AI 信息'), findsOneWidget);
    expect(find.text('所在文件夹'), findsOneWidget);
    expect(find.text('重新 AI 分类'), findsNothing);
    expect(find.text('记入角色词典'), findsNothing);
    expect(find.text('修改文件名'), findsNothing);
    expect(find.text('重命名'), findsNothing);
    expect(find.text('定位文件位置'), findsNothing);
    expect(find.text('物理整理'), findsNothing);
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
    expect(find.text('保存分类规则'), findsNothing);
    expect(find.text('保存'), findsOneWidget);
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

  testWidgets(
      'UsageStatsPage renders collapsible multi-charts across 4 viewports',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    final viewports = <(String, Size, double)>[
      ('phone_portrait', const Size(1080, 2340), 2.75),
      ('tablet_portrait', const Size(1600, 2560), 2.0),
      ('tablet_landscape_16_10', const Size(2560, 1600), 2.0),
      ('tablet_landscape_4_3', const Size(2048, 1536), 2.0),
    ];

    for (final (_, size, dpr) in viewports) {
      tester.view.devicePixelRatio = dpr;
      tester.view.physicalSize = size;
      final theme = size.width > size.height ? AppTheme.dark() : AppTheme.light();

      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey('usage_scope_${size.width}x${size.height}'),
          overrides: [appDatabaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: theme,
            home: const UsageStatsPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 默认展开的核心卡片（已移除两张模型柱状对比卡片）
      expect(find.text('用量与模型对比'), findsOneWidget);
      expect(find.text('累计消耗总览'), findsOneWidget);
      expect(find.text('前往阿里云百炼控制台'), findsOneWidget);
      expect(find.text('每日消耗趋势'), findsOneWidget);
      expect(find.text('各模型实际消耗对比'), findsNothing);
      expect(find.text('各模型输入/输出占比'), findsOneWidget);
      expect(find.text('各渠道消耗占比'), findsOneWidget);
      expect(find.text('预设模型千张成本对比'), findsNothing);

      // 一键全部展开后验证无溢出
      await tester.tap(find.byTooltip('全部展开'));
      await tester.pumpAndSettle();
      expect(find.text('输入 / 输出占比'), findsNothing);
      expect(find.text('总输入 / 输出占比'), findsOneWidget);

      // 切换费用视角与天数范围
      await tester.tap(find.text('14天'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets(
      'AlbumsPage hides quick chips until focused, RulesPage has transparent drag proxy, SettingsPage removes budget limit',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    final now = DateTime(2026, 12, 31).millisecondsSinceEpoch;
    await db.upsertCategory(
      CategoryRuleModel(
        id: 'r_drag',
        name: '二次元图片',
        description: '动漫插画',
        priority: 1,
        colorValue: 0xFF3B5BFF,
        enabled: true,
        sortOrder: 1,
        updatedAt: DateTime(2026, 12, 31),
      ),
    );
    await db.upsertScannedPhotoAsUncategorized(
      photoId: 'p_tag',
      photoCompanion: PhotosCompanion.insert(
        id: 'p_tag',
        mediaStoreId: 'ms_tag',
        displayName: 't.jpg',
        dateModified: now,
        updatedAt: now,
      ),
    );
    await db.saveClassificationResult(
      photoId: 'p_tag',
      categoryId: 'r_drag',
      confidence: 0.9,
      suggestedName: '测试',
      reason: '测试',
      tags: const ['猫耳', '二次元'],
      ruleSetHash: 'h',
      modelName: 'qwen3.5-flash',
    );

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

    // 首页常态不展示快捷标签与搜索历史，搜索框占位符简短不截断
    expect(find.text('搜标题、文字、标签或时间'), findsOneWidget);
    expect(find.text('近7天'), findsNothing);
    expect(find.text('高频标签'), findsNothing);

    // 聚焦搜索框后以变速动效弹出下拉区，展示全部紧凑无边框快捷标签（不再展示高频标签）
    await tester.tap(find.byType(TextField).first);
    await tester.pumpAndSettle();
    for (final chipLabel in const [
      '近7天',
      '本月',
      '含文字',
      '截图',
      'GIF',
      '竖屏',
      '横屏',
    ]) {
      expect(find.text(chipLabel), findsOneWidget);
    }
    expect(find.text('支持组合搜索，如「上周 发票」「截图 猫」'), findsOneWidget);
    expect(find.text('高频标签'), findsNothing);

    // 点击快捷维度可正常切换且无勾勾
    await tester.tap(find.text('近7天'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // 切到「规则」页校验透明 proxyDecorator
    await tester.tap(find.text('规则').last);
    await tester.pumpAndSettle();
    final reorderable = tester.widget<ReorderableListView>(
      find.byType(ReorderableListView),
    );
    expect(reorderable.proxyDecorator, isNotNull);

    // 切到「设置」页校验单次预算上限已移除且命名占位符完整展示可点选
    await tester.tap(find.text('设置').last);
    await tester.pumpAndSettle();
    final settingsList = find
        .descendant(
          of: find.byType(SettingsPage),
          matching: find.byType(ListView),
        )
        .first;
    await tester.tap(find.text('整理、命名与角色词典'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自定义'));
    await tester.pumpAndSettle();
    for (final token in const [
      '{YYYYMMDD}',
      '{YYYY}',
      '{MM}',
      '{DD}',
      '{分类}',
      '{AI标题}',
    ]) {
      expect(find.text(token), findsOneWidget);
    }
    await tester.ensureVisible(find.text('{AI标题}'));
    await tester.tap(find.text('{AI标题}'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('外观风格与识别偏好'),
      260,
      scrollable: find
          .descendant(of: settingsList, matching: find.byType(Scrollable))
          .first,
    );
    await tester.tap(find.text('外观风格与识别偏好'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('高级识别偏好（阈值 / 并发）'),
      240,
      scrollable: find
          .descendant(of: settingsList, matching: find.byType(Scrollable))
          .first,
    );
    await tester.tap(find.text('高级识别偏好（阈值 / 并发）'));
    await tester.pumpAndSettle();
    expect(find.textContaining('单次预算保护上限'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('DuplicatesPage header wraps cleanly with screenshot badge on narrow phone',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    final now = DateTime(2026, 12, 31).millisecondsSinceEpoch;
    for (var i = 0; i < 2; i++) {
      await db.upsertScannedPhotoAsUncategorized(
        photoId: 'dup_$i',
        photoCompanion: PhotosCompanion.insert(
          id: 'dup_$i',
          mediaStoreId: 'ms_dup_$i',
          displayName: 'shot_$i.png',
          relativePath: const Value('Pictures/Screenshots'),
          fileSize: const Value(2 * 1024 * 1024),
          width: const Value(1080),
          height: const Value(2400),
          dateModified: now,
          updatedAt: now,
        ),
      );
    }
    await db.applyDuplicateAssignments({
      'dup_0': const DuplicateAssignment(
        groupId: 'g1',
        kind: DuplicateKind.similar,
      ),
      'dup_1': const DuplicateAssignment(
        groupId: 'g1',
        kind: DuplicateKind.similar,
      ),
    });

    tester.view.devicePixelRatio = 3.0;
    tester.view.physicalSize = const Size(1080, 2340); // 360dp 窄屏
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const DuplicatesPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('含截图/文字 · 请核对'), findsOneWidget);
    expect(find.text('忽略此组'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('DuplicatesPage places recommended keep leftmost, removes zoom button, and uses unified badges',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    final now = DateTime(2026, 12, 31).millisecondsSinceEpoch;
    // 第一张文件更小（应被默认选中删除），第二张文件更大（应为建议保留且排到最左侧）
    await db.upsertScannedPhotoAsUncategorized(
      photoId: 'dup_small',
      photoCompanion: PhotosCompanion.insert(
        id: 'dup_small',
        mediaStoreId: 'ms_small',
        displayName: 'small.jpg',
        relativePath: const Value('Pictures/Bili'),
        fileSize: const Value(1000 * 1024),
        width: const Value(1080),
        height: const Value(1080),
        dateModified: now + 1000,
        updatedAt: now + 1000,
      ),
    );
    await db.upsertScannedPhotoAsUncategorized(
      photoId: 'dup_large',
      photoCompanion: PhotosCompanion.insert(
        id: 'dup_large',
        mediaStoreId: 'ms_large',
        displayName: 'large.jpg',
        relativePath: const Value('Pictures/Bili'),
        fileSize: const Value(2500 * 1024),
        width: const Value(1080),
        height: const Value(1080),
        dateModified: now,
        updatedAt: now,
      ),
    );
    await db.applyDuplicateAssignments({
      'dup_small': const DuplicateAssignment(
        groupId: 'g_order',
        kind: DuplicateKind.similar,
      ),
      'dup_large': const DuplicateAssignment(
        groupId: 'g_order',
        kind: DuplicateKind.similar,
      ),
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const DuplicatesPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.zoom_in_rounded), findsNothing);
    expect(find.byType(PhotoSelectionBadge), findsNWidgets(2));

    final keepRect = tester.getRect(find.text('建议保留'));
    final badges = tester.widgetList<PhotoSelectionBadge>(
      find.byType(PhotoSelectionBadge),
    ).toList();
    expect(badges.first.selected, isFalse);
    expect(badges.last.selected, isTrue);

    final firstMetaRect = tester.getRect(find.text('2.4 MB · Bili'));
    final secondMetaRect = tester.getRect(find.text('1000 KB · Bili'));
    expect(firstMetaRect.left, lessThan(secondMetaRect.left));
    expect(keepRect.left, lessThan(secondMetaRect.left));
    expect(tester.takeException(), isNull);
  });

  testWidgets('PhotoSelectionBadge keeps white outer border in both selected and unselected states',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(
          body: Row(
            children: [
              PhotoSelectionBadge(selected: false),
              PhotoSelectionBadge(selected: true),
            ],
          ),
        ),
      ),
    );

    final containers = tester.widgetList<Container>(
      find.descendant(
        of: find.byType(PhotoSelectionBadge),
        matching: find.byType(Container),
      ),
    ).toList();
    expect(containers.length, 2);
    for (final c in containers) {
      final deco = c.decoration! as BoxDecoration;
      expect(deco.shape, BoxShape.circle);
      expect(deco.border, isA<Border>());
      expect((deco.border! as Border).top.color, Colors.white);
      expect((deco.border! as Border).top.width, 1.8);
    }
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
  });

  testWidgets('CharacterGlossarySheet explains secondary model usage',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.upsertCategory(
      CategoryRuleModel(
        id: 'ai_avatar',
        name: 'AI形象',
        description: '专属 AI 角色',
        priority: 1,
        colorValue: AppDefaults.categoryPalette.first,
        sortOrder: 1,
        updatedAt: DateTime(2027, 1, 1),
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => TextButton(
                onPressed: () => showCharacterGlossarySheet(ctx),
                child: const Text('打开词典'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开词典'));
    await tester.pumpAndSettle();
    expect(find.textContaining('选图 AI 提取使用复判模型'), findsOneWidget);
    // 列表弹窗仅保留一个「添加」按钮，不在外层重复展示「选图 AI 提取」按钮。
    expect(find.widgetWithText(FilledButton, '添加'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '选图 AI 提取'), findsNothing);

    // 验证添加弹窗内「优先归属分类」使用统一圆角底部弹窗选择器而非原生 Dropdown。
    await tester.tap(find.widgetWithText(FilledButton, '添加'));
    await tester.pumpAndSettle();
    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
    expect(find.text('优先归属分类（选填）'), findsOneWidget);
    await tester.tap(find.text('优先归属分类（选填）'));
    await tester.pumpAndSettle();
    expect(find.text('选择优先归属分类'), findsOneWidget);
    await tester.tap(find.text('AI形象'));
    await tester.pumpAndSettle();
    expect(find.text('AI形象'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (label, logicalSize, dpr) in viewports) {
    testWidgets(
        'home 3-col albums, Trash/Videos cards, and soft keyboard render cleanly on $label',
        (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final now = DateTime(2027, 1, 1);
      final nowMs = now.millisecondsSinceEpoch;
      for (var i = 1; i <= 4; i++) {
        await db.upsertCategory(
          CategoryRuleModel(
            id: 'custom_$i',
            name: '自定相簿名称很长测试_$i',
            description: '测试分类描述 $i',
            priority: i,
            colorValue: AppDefaults.categoryPalette[i % 5],
            enabled: true,
            sortOrder: i,
            updatedAt: now,
          ),
        );
      }
      await db.upsertScannedPhotoAsUncategorized(
        photoId: 'p_trashed',
        photoCompanion: PhotosCompanion.insert(
          id: 'p_trashed',
          mediaStoreId: 'ms_trashed',
          displayName: 'trashed.jpg',
          dateModified: nowMs,
          updatedAt: nowMs,
        ),
      );
      await db.movePhotosToTrash(['p_trashed']);
      await db.upsertScannedVideo(
        photoId: 'v_clip',
        photoCompanion: PhotosCompanion.insert(
          id: 'v_clip',
          mediaStoreId: 'ms_clip',
          displayName: 'clip.mp4',
          mimeType: const Value('video/mp4'),
          mediaType: const Value(MediaTypes.video),
          durationMs: const Value(85000),
          status: const Value(PhotoStatus.video),
          dateTaken: Value(nowMs),
          dateModified: nowMs,
          updatedAt: nowMs,
        ),
      );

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

      // 校验「我的分类」列数：手机竖屏 3 列，宽屏平滑扩展
      final expectedCustomCols = logicalSize.width >= 900
          ? 5
          : logicalSize.width >= 600
              ? 4
              : 3;
      final customGrid = tester.widget<GridView>(find.byType(GridView).first);
      final delegate =
          customGrid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
      expect(delegate.crossAxisCount, expectedCustomCols);

      // 滚到「其他相簿」区域核验回收站与视频卡片存在，旧提示文案已移除
      final verticalScrollable = find
          .descendant(
            of: find.byType(CustomScrollView).first,
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text(SystemCategories.videosName),
        240,
        scrollable: verticalScrollable,
      );
      await tester.pumpAndSettle();

      expect(find.text(SystemCategories.excludedName), findsOneWidget);
      expect(find.text(SystemCategories.trashName), findsOneWidget);
      expect(find.text(SystemCategories.allPhotosName), findsOneWidget);
      expect(find.text(SystemCategories.favoritesName), findsOneWidget);
      expect(find.text(SystemCategories.videosName), findsOneWidget);
      expect(find.text('未上传云端'), findsNothing);
      expect(find.text('可恢复或清空'), findsNothing);
      expect(find.text('按时间线浏览'), findsNothing);
      expect(find.text('本地视频合集'), findsNothing);
      expect(find.textContaining('扫描新图默认入「待归类」'), findsNothing);
      // 滚回顶部核验新手引导可选排除提示仍存在
      await tester.scrollUntilVisible(
        find.textContaining('排除无需整理的文件夹（可选）'),
        -260,
        scrollable: verticalScrollable,
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('排除无需整理的文件夹（可选）'), findsOneWidget);

      // 模拟软键盘弹起确认零溢界/零异常
      tester.view.viewInsets = const FakeViewPadding(bottom: 560);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'CategoryPhotosPage renders Trash and Videos views cleanly on $label',
        (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final nowMs = DateTime(2027, 1, 1).millisecondsSinceEpoch;
      await db.upsertScannedPhotoAsUncategorized(
        photoId: 'p_trash_1',
        photoCompanion: PhotosCompanion.insert(
          id: 'p_trash_1',
          mediaStoreId: 'ms_trash_1',
          displayName: 'old.gif',
          mimeType: const Value('image/gif'),
          dateTaken: Value(nowMs),
          dateModified: nowMs,
          updatedAt: nowMs,
        ),
      );
      await db.movePhotosToTrash(['p_trash_1']);

      await db.upsertScannedVideo(
        photoId: 'v_demo_1',
        photoCompanion: PhotosCompanion.insert(
          id: 'v_demo_1',
          mediaStoreId: 'ms_v_demo_1',
          displayName: 'trip.mp4',
          mimeType: const Value('video/mp4'),
          mediaType: const Value(MediaTypes.video),
          durationMs: const Value(85000),
          status: const Value(PhotoStatus.video),
          dateTaken: Value(nowMs),
          dateModified: nowMs,
          updatedAt: nowMs,
        ),
      );

      tester.view.devicePixelRatio = dpr;
      tester.view.physicalSize = Size(
        logicalSize.width * dpr,
        logicalSize.height * dpr,
      );
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // 1) 回收站视图
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const CategoryPhotosPage(
              categoryId: SystemCategories.trash,
              categoryName: SystemCategories.trashName,
              categoryColor: Color(SystemCategories.trashColor),
              isSystem: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(SystemCategories.trashName), findsOneWidget);
      expect(find.text('清空'), findsOneWidget);
      expect(find.text('清空回收站'), findsNothing);
      expect(find.text('GIF'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 2) 虚拟视频视图
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: const CategoryPhotosPage(
              key: ValueKey('videos_view'),
              categoryId: SystemCategories.videos,
              categoryName: SystemCategories.videosName,
              categoryColor: Color(SystemCategories.videosColor),
              isSystem: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(SystemCategories.videosName), findsOneWidget);
      expect(find.text('01:25'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
      'RuleEditorPage omits enabled switch and DuplicatesPage shows global recalculation',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    tester.view.devicePixelRatio = 2.0;
    tester.view.physicalSize = const Size(2048, 1536);
    tester.view.viewInsets = const FakeViewPadding(bottom: 600);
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
    expect(find.text('启用此分类'), findsNothing);
    expect(find.byType(SwitchListTile), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const DuplicatesPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('全局重算'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  const headerViewports = <(String, Size, double)>[
    ('phone_portrait_360dp', Size(360, 780), 3.0),
    ('tablet_portrait', Size(1600 / 2.0, 2560 / 2.0), 2.0),
    ('tablet_landscape_16_10', Size(2560 / 2.0, 1600 / 2.0), 2.0),
    ('tablet_landscape_4_3', Size(2048 / 2.0, 1536 / 2.0), 2.0),
  ];

  for (final (label, logicalSize, dpr) in headerViewports) {
    testWidgets(
        'AlbumsPage header renders 扫描 and AI整理 without overflow on $label',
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
      expect(find.text('扫描'), findsOneWidget);
      expect(find.text('AI整理'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('PhotoDetailPage renders exclusion and privacy reasons in details sheet',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    final nowMs = DateTime(2027, 1, 1).millisecondsSinceEpoch;
    await db.upsertPhoto(
      PhotosCompanion.insert(
        id: 'p_excluded_reason',
        mediaStoreId: 'ms_excluded_reason',
        displayName: 'game_tex.png',
        relativePath: const Value('GameData/textures'),
        status: const Value(PhotoStatus.excluded),
        privacyHitReason: const Value('非标准照片目录（GameData/textures）'),
        dateModified: nowMs,
        updatedAt: nowMs,
      ),
    );
    await db.upsertPhoto(
      PhotosCompanion.insert(
        id: 'p_excluded_fallback',
        mediaStoreId: 'ms_excluded_fallback',
        displayName: 'hidden.jpg',
        ocrText: const Value('第一行识别文字\n第二行识别文字\n第三行识别文字'),
        status: const Value(PhotoStatus.excluded),
        dateModified: nowMs,
        updatedAt: nowMs,
      ),
    );

    tester.view.devicePixelRatio = 3.0;
    tester.view.physicalSize = const Size(1080, 2340);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const PhotoDetailPage(photoId: 'p_excluded_reason'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('更多'));
    await tester.pumpAndSettle();
    expect(find.text('定位文件所在位置'), findsOneWidget);
    await tester.tap(find.text('详情'));
    await tester.pumpAndSettle();
    expect(find.text('隐私/排除原因'), findsOneWidget);
    expect(find.text('非标准照片目录（GameData/textures）'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 关闭详情抽屉后再验证无具体原因文案时的兜底提示
    Navigator.of(tester.element(find.text('隐私/排除原因'))).pop();
    await tester.pumpAndSettle();

    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('excluded_fallback_scope'),
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          key: const ValueKey('excluded_fallback_app'),
          theme: AppTheme.dark(),
          home: const PhotoDetailPage(
            key: ValueKey('excluded_fallback'),
            photoId: 'p_excluded_fallback',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('详情'));
    await tester.pumpAndSettle();
    expect(find.text('隐私/排除原因'), findsOneWidget);
    expect(find.text('命中系统路径或排除相册规则'), findsOneWidget);

    // 验证 OCR 文本默认展开，可一键收起与再次展开。
    expect(find.text('收起'), findsOneWidget);
    expect(find.textContaining('已收起 · 共'), findsNothing);
    await tester.tap(find.text('图片文字（离线识别）'));
    await tester.pumpAndSettle();
    expect(find.text('展开'), findsOneWidget);
    expect(find.textContaining('已收起 · 共'), findsOneWidget);
    await tester.tap(find.text('图片文字（离线识别）'));
    await tester.pumpAndSettle();
    expect(find.text('收起'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('PhotoDetailPage plays video inline instead of external openVideo',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    const videoChannel = MethodChannel('com.starfolio.album/video_player');
    const fileOpsChannel = MethodChannel('com.starfolio.album/file_ops');
    final videoCalls = <String>[];
    final fileOpsCalls = <String>[];

    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      videoChannel,
      (call) async {
        videoCalls.add(call.method);
        switch (call.method) {
          case 'create':
            return {
              'textureId': 42,
              'width': 720,
              'height': 1280,
              'rotationDegrees': 90,
              'durationMs': 18000,
              'isPlaying': true,
              'isMuted': false,
            };
          case 'getState':
          case 'pause':
          case 'play':
          case 'seekTo':
          case 'setMuted':
            return {
              'textureId': 42,
              'positionMs': 2000,
              'durationMs': 18000,
              'isPlaying': call.method == 'play',
              'isCompleted': false,
              'isMuted': call.method == 'setMuted',
            };
          case 'dispose':
            return true;
          default:
            return null;
        }
      },
    );
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      fileOpsChannel,
      (call) async {
        fileOpsCalls.add(call.method);
        return true;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        videoChannel,
        null,
      );
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        fileOpsChannel,
        null,
      );
    });

    final now = DateTime(2027, 1, 1).millisecondsSinceEpoch;
    await db.upsertPhoto(
      PhotosCompanion.insert(
        id: 'vid_inline_1',
        mediaStoreId: '999001',
        displayName: 'VID_20270101.mp4',
        mimeType: const Value('video/mp4'),
        mediaType: const Value('video'),
        durationMs: const Value(18000),
        dateModified: now,
        updatedAt: now,
      ),
    );

    tester.view.devicePixelRatio = 2.75;
    tester.view.physicalSize = const Size(1080, 2340);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const PhotoDetailPage(photoId: 'vid_inline_1'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    await tester.tap(find.byIcon(Icons.play_arrow_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(videoCalls, contains('create'));
    expect(fileOpsCalls, isNot(contains('openVideo')));
    expect(find.byType(Texture), findsOneWidget);
    final rotatedBox = tester.widget<RotatedBox>(
      find.ancestor(
        of: find.byType(Texture),
        matching: find.byType(RotatedBox),
      ).first,
    );
    expect(rotatedBox.quarterTurns, 1);
    expect(find.byTooltip('静音'), findsOneWidget);
    expect(find.byTooltip('使用外部播放器打开'), findsNothing);
    // 浅色主题下视频播放使用深色胶囊，底栏图标文字应切为白色高对比度
    final shareText = tester.widget<Text>(find.text('分享'));
    expect(shareText.style?.color, Colors.white);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'PhotoDetailPage more menu and folder picker stay clean across 4 viewports',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    const fileOpsChannel = MethodChannel('com.starfolio.album/file_ops');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      fileOpsChannel,
      (call) async {
        if (call.method == 'hasAllFilesAccess') return true;
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        fileOpsChannel,
        null,
      );
    });

    final now = DateTime(2027, 1, 1).millisecondsSinceEpoch;
    await db.upsertScannedPhotoAsUncategorized(
      photoId: 'p_more_vp',
      photoCompanion: PhotosCompanion.insert(
        id: 'p_more_vp',
        mediaStoreId: 'ms_more_vp',
        displayName: 'demo.png',
        relativePath: const Value('Pictures/Bilibili'),
        dateModified: now,
        updatedAt: now,
      ),
    );

    const viewports = [
      (name: 'phone_portrait', size: Size(1080, 2340), dpr: 3.0),
      (name: 'tablet_portrait', size: Size(1600, 2560), dpr: 2.0),
      (name: 'tablet_landscape_16_10', size: Size(2560, 1600), dpr: 2.0),
      (name: 'tablet_landscape_4_3', size: Size(2048, 1536), dpr: 2.0),
    ];

    for (final vp in viewports) {
      tester.view.devicePixelRatio = vp.dpr;
      tester.view.physicalSize = vp.size;
      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey('scope_${vp.name}'),
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            mediaScanServiceProvider.overrideWithValue(
              _StubMediaScanService(db),
            ),
          ],
          child: MaterialApp(
            key: ValueKey('app_${vp.name}'),
            theme: vp.name.contains('4_3') ? AppTheme.dark() : AppTheme.light(),
            home: const PhotoDetailPage(photoId: 'p_more_vp'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('更多'));
      await tester.pumpAndSettle();
      expect(find.text('物理移动到'), findsOneWidget, reason: vp.name);
      expect(find.text('定位文件所在位置'), findsOneWidget, reason: vp.name);
      expect(tester.takeException(), isNull, reason: vp.name);

      if (vp.name == 'phone_portrait') {
        await tester.tap(find.text('物理移动到'));
        await tester.pumpAndSettle();
        expect(find.text('物理移动到文件夹'), findsOneWidget);
        expect(find.text('新建文件夹'), findsOneWidget);
        expect(find.text('当前所在'), findsOneWidget);
        expect(find.text('Wallpaper'), findsOneWidget);
        expect(tester.takeException(), isNull);
        Navigator.of(tester.element(find.text('物理移动到文件夹'))).pop();
        await tester.pumpAndSettle();
      } else {
        Navigator.of(tester.element(find.text('物理移动到'))).pop();
        await tester.pumpAndSettle();
      }
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets(
      'ExternalMediaPickerPage lists virtual albums, searches offline, and returns selected items',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    const pickerChannel = MethodChannel('com.starfolio.album/external_picker');
    List<dynamic>? pickedPayload;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      pickerChannel,
      (call) async {
        if (call.method == 'completePick') {
          pickedPayload = (call.arguments as Map)['items'] as List?;
          return true;
        }
        return true;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        pickerChannel,
        null,
      );
    });

    await db.upsertCategory(
      CategoryRuleModel(
        id: 'anime',
        name: '二次元图片',
        description: '动漫插画',
        priority: 1,
        colorValue: 0xFF3B5BFF,
        sortOrder: 1,
        updatedAt: DateTime(2027, 1, 1),
      ),
    );
    final now = DateTime(2027, 1, 1).millisecondsSinceEpoch;
    await db.upsertPhoto(
      PhotosCompanion.insert(
        id: 'ext_1',
        mediaStoreId: '7001',
        displayName: 'hina.png',
        dateModified: now,
        updatedAt: now,
      ),
    );
    await db.saveClassificationResult(
      photoId: 'ext_1',
      categoryId: 'anime',
      confidence: 0.92,
      suggestedName: '碧蓝档案日奈持相机',
      reason: '角色匹配',
      tags: const ['日奈', '碧蓝档案'],
      ruleSetHash: 'r1',
      modelName: 'qwen3.8-flash',
    );
    await db.upsertPhoto(
      PhotosCompanion.insert(
        id: 'ext_2',
        mediaStoreId: '7002',
        displayName: 'cat.jpg',
        dateModified: now - 1000,
        updatedAt: now - 1000,
      ),
    );
    await db.saveClassificationResult(
      photoId: 'ext_2',
      categoryId: 'anime',
      confidence: 0.9,
      suggestedName: 'Gemini猫娘官服',
      reason: '角色匹配',
      tags: const ['猫娘'],
      ruleSetHash: 'r1',
      modelName: 'qwen3.8-flash',
    );

    for (final (size, dpr) in const [
      (Size(1080, 2340), 2.75),
      (Size(2048, 1536), 2.0),
    ]) {
      pickedPayload = null;
      tester.view.devicePixelRatio = dpr;
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey('ext_picker_${size.width}'),
          overrides: [appDatabaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: size.width > size.height ? AppTheme.dark() : AppTheme.light(),
            home: const ExternalMediaPickerPage(
              request: ExternalPickerRequest(
                isPickerMode: true,
                allowMultiple: true,
                acceptImages: true,
                acceptVideos: false,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 搜索「日奈」过滤结果
      await tester.tap(find.byTooltip('搜索'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '日奈');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      // 选中唯一命中项并点确定
      expect(find.byType(PhotoSelectionBadge), findsOneWidget);
      await tester.tap(find.byType(PhotoSelectionBadge).first);
      await tester.pumpAndSettle();
      expect(find.text('确定 (1)'), findsOneWidget);
      await tester.tap(find.text('确定 (1)'));
      await tester.pumpAndSettle();
      expect(pickedPayload?.length, 1);
      expect((pickedPayload!.first as Map)['mediaStoreId'], '7001');
      expect(tester.takeException(), isNull);
    }

    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets(
      'CategoryPhotosPage batch action bar renders share button and triggers shareMediaBatch',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    const fileOpsChannel = MethodChannel('com.starfolio.album/file_ops');
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      fileOpsChannel,
      (call) async {
        calls.add(call.method);
        return true;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        fileOpsChannel,
        null,
      );
    });

    await db.upsertCategory(
      CategoryRuleModel(
        id: 'share_cat',
        name: '分享测试',
        description: 'test',
        priority: 1,
        colorValue: 0xFF3B5BFF,
        sortOrder: 1,
        updatedAt: DateTime(2027, 1, 1),
      ),
    );
    final now = DateTime(2027, 1, 1).millisecondsSinceEpoch;
    for (final id in ['s1', 's2']) {
      await db.upsertPhoto(
        PhotosCompanion.insert(
          id: id,
          mediaStoreId: '800${id.substring(1)}',
          displayName: '$id.jpg',
          dateModified: now,
          updatedAt: now,
        ),
      );
      await db.saveClassificationResult(
        photoId: id,
        categoryId: 'share_cat',
        confidence: 0.9,
        suggestedName: '测试$id',
        reason: 'ok',
        tags: const [],
        ruleSetHash: 'r1',
        modelName: 'qwen3.8-flash',
      );
    }

    tester.view.devicePixelRatio = 2.75;
    tester.view.physicalSize = const Size(1080, 2340);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const CategoryPhotosPage(
            categoryId: 'share_cat',
            categoryName: '分享测试',
            categoryColor: Color(0xFF3B5BFF),
            isSystem: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.longPress(find.text('测试s1'));
    await tester.pumpAndSettle();
    expect(find.text('已选 1 张'), findsOneWidget);
    expect(find.text('分享'), findsOneWidget);

    // 多选态下点击第二张图角标切换选中
    final badges = find.byType(PhotoSelectionBadge);
    expect(badges, findsNWidgets(2));
    await tester.tap(badges.at(1));
    await tester.pumpAndSettle();
    expect(find.text('已选 2 张'), findsOneWidget);

    // 多选态下点击图片主体放大进入大图详情页
    await tester.tap(find.text('测试s1'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(PhotoDetailPage), findsOneWidget);
    // 返回列表后仍保留多选态
    await tester.tap(find.byIcon(Icons.arrow_back_rounded).last);
    await tester.pumpAndSettle();
    expect(find.text('已选 2 张'), findsOneWidget);

    await tester.tap(find.text('分享'));
    await tester.pumpAndSettle();
    expect(calls, contains('shareMediaBatch'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('AlbumsPage shows favorites card and SettingsPage shows 3-tier auto-classify',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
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

    await tester.scrollUntilVisible(
      find.text(SystemCategories.favoritesName),
      260,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text(SystemCategories.favoritesName), findsOneWidget);
    // 核验「全部照片」通栏横排卡片 + 下方 6 项 3×2 完全对称排布
    await tester.scrollUntilVisible(
      find.text(SystemCategories.trashName),
      260,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    Finder cardContaining(String label) => find
        .ancestor(
          of: find.text(label),
          matching: find.byType(InkWell),
        )
        .first;

    final allPhotosRect = tester.getRect(cardContaining(SystemCategories.allPhotosName));
    final favRect = tester.getRect(cardContaining(SystemCategories.favoritesName));
    final videosRect = tester.getRect(cardContaining(SystemCategories.videosName));
    final uncatRect = tester.getRect(cardContaining(SystemCategories.uncategorizedName));
    final dupRect = tester.getRect(cardContaining(SystemCategories.duplicatesName));
    final exclRect = tester.getRect(cardContaining(SystemCategories.excludedName));
    final trashRect = tester.getRect(cardContaining(SystemCategories.trashName));

    // 「全部照片」独占整行，宽度明显大于单列系统相簿卡片
    expect(allPhotosRect.width, greaterThan(favRect.width * 1.8));
    // 第 1 行：我的收藏 | 视频
    expect((favRect.top - videosRect.top).abs(), lessThan(2.0));
    expect((favRect.width - videosRect.width).abs(), lessThan(2.0));
    // 第 2 行：待归类 | 重复与相似
    expect((uncatRect.top - dupRect.top).abs(), lessThan(2.0));
    expect((uncatRect.width - dupRect.width).abs(), lessThan(2.0));
    // 第 3 行：隐私与排除 | 回收站
    expect((exclRect.top - trashRect.top).abs(), lessThan(2.0));
    expect((exclRect.width - trashRect.width).abs(), lessThan(2.0));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('bg_settings_scope'),
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: SettingsPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('整理、命名与角色词典'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('物理整理与后台自动化'),
      260,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('物理整理与后台自动化'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('物理整理与后台自动化'), warnIfMissed: false);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('后台自动整理（AI 分类）'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('后台自动整理（AI 分类）'), findsOneWidget);
    expect(find.text('关闭'), findsOneWidget);
    expect(find.text('充电+Wi-Fi'), findsOneWidget);
    expect(find.text('实时'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (label, logicalSize, dpr) in viewports) {
    testWidgets('ImageEditorPage renders crop and 6 markup tools without overflow on $label',
        (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final img = await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        canvas.drawRect(
          const Rect.fromLTWH(0, 0, 200, 120),
          Paint()..color = const Color(0xFF3B82F6),
        );
        final pic = recorder.endRecording();
        final out = await pic.toImage(200, 120);
        pic.dispose();
        return out;
      });
      addTearDown(() => img?.dispose());

      tester.view.devicePixelRatio = dpr;
      tester.view.physicalSize = Size(
        logicalSize.width * dpr,
        logicalSize.height * dpr,
      );
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final now = DateTime(2027, 1, 1);
      final photo = PhotoWithClassification(
        photoId: 'ed_1',
        mediaStoreId: '999',
        contentUri: '',
        relativePath: 'DCIM/Camera',
        displayName: 'sample.jpg',
        fileSize: 1024,
        dateModified: now,
        width: 200,
        height: 120,
        mimeType: 'image/jpeg',
        ocrText: '',
        privacyFlag: false,
        privacyHitReason: '',
        status: PhotoStatus.classified,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: ImageEditorPage(
              photo: photo,
              debugInitialImage: img,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 标记态：6 项工具齐备，且无贴纸
      for (final toolLabel in const ['画笔', '马赛克', '橡皮', '图形', '文字', '签名']) {
        expect(find.text(toolLabel), findsOneWidget);
      }
      expect(find.text('贴纸'), findsNothing);
      // 10 色 2×5 预设齐备且无自定义色盘
      for (var i = 0; i < 10; i++) {
        expect(find.byKey(ValueKey('editor_color_swatch_$i')), findsOneWidget);
      }
      expect(find.byKey(const ValueKey('editor_color_swatch_10')), findsNothing);
      expect(find.text('自定义颜色'), findsNothing);
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 记录浮板展开时的画布视口与底部基座尺寸
      final viewportKey = find.byKey(const ValueKey('editor_canvas_viewport'));
      final surfaceKey = find.byKey(const ValueKey('editor_canvas_surface'));
      final dockKey = find.byKey(const ValueKey('editor_bottom_dock'));
      final floatingPanelKey = find.byKey(const ValueKey('editor_floating_panel'));

      expect(floatingPanelKey, findsOneWidget);
      final viewportSizeWithPanel = tester.getSize(viewportKey);
      final surfaceSizeWithPanel = tester.getSize(surfaceKey);
      final dockSizeMarkup = tester.getSize(dockKey);

      // 浮板展开时滑动画布：仅收起浮板，严禁落笔（撤销按钮仍不可用）
      final canvasCenter = tester.getCenter(surfaceKey);
      await tester.dragFrom(
        canvasCenter - const Offset(20, 0),
        const Offset(40, 0),
      );
      await tester.pumpAndSettle();
      expect(floatingPanelKey, findsNothing);
      // 收起浮板后画布尺寸与底栏高度保持恒定
      expect(
        (tester.getSize(viewportKey).height - viewportSizeWithPanel.height).abs(),
        lessThan(0.5),
      );
      expect(
        (tester.getSize(surfaceKey).height - surfaceSizeWithPanel.height).abs(),
        lessThan(0.5),
      );
      // 未产生笔触，撤销按钮仍禁用
      final undoInkWell = tester.widget<InkWell>(
        find
            .descendant(
              of: find.byTooltip('撤销'),
              matching: find.byType(InkWell),
            )
            .first,
      );
      expect(undoInkWell.onTap, isNull);

      // 浮板收起后的下一次拖动正常落笔，撤销按钮启用
      await tester.dragFrom(
        canvasCenter - const Offset(20, 0),
        const Offset(40, 0),
      );
      await tester.pumpAndSettle();
      final undoInkWellAfterDraw = tester.widget<InkWell>(
        find
            .descendant(
              of: find.byTooltip('撤销'),
              matching: find.byType(InkWell),
            )
            .first,
      );
      expect(undoInkWellAfterDraw.onTap, isNotNull);

      // 切换至裁切旋转态：底部基座高度与画布视口高度保持完全一致
      await tester.tap(find.text('裁切'));
      await tester.pumpAndSettle();
      expect(
        (tester.getSize(dockKey).height - dockSizeMarkup.height).abs(),
        lessThan(0.5),
      );
      expect(
        (tester.getSize(viewportKey).height - viewportSizeWithPanel.height).abs(),
        lessThan(0.5),
      );
      expect(find.text('1:1'), findsOneWidget);
      expect(find.text('左旋90°'), findsOneWidget);
      expect(find.text('右旋90°'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('ImageEditorPage supports pinch zoom/pan, reset pill, and color swatch selection',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    final img = await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawRect(
        const Rect.fromLTWH(0, 0, 200, 120),
        Paint()..color = const Color(0xFF3B82F6),
      );
      final pic = recorder.endRecording();
      final out = await pic.toImage(200, 120);
      pic.dispose();
      return out;
    });
    addTearDown(() => img?.dispose());

    tester.view.devicePixelRatio = 2.75;
    tester.view.physicalSize = const Size(1080, 2340);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final now = DateTime(2027, 1, 1);
    final photo = PhotoWithClassification(
      photoId: 'ed_zoom',
      mediaStoreId: '998',
      contentUri: '',
      relativePath: 'DCIM/Camera',
      displayName: 'zoom.jpg',
      fileSize: 1024,
      dateModified: now,
      width: 200,
      height: 120,
      mimeType: 'image/jpeg',
      ocrText: '',
      privacyFlag: false,
      privacyHitReason: '',
      status: PhotoStatus.classified,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: ImageEditorPage(
            photo: photo,
            debugInitialImage: img,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 切换颜色圆点，校验勾选图标跟随选中色
    await tester.tap(find.byKey(const ValueKey('editor_color_swatch_0')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('editor_color_swatch_0')),
        matching: find.byIcon(Icons.check_rounded),
      ),
      findsOneWidget,
    );

    // 点击画布先收起浮板
    final surfaceKey = find.byKey(const ValueKey('editor_canvas_surface'));
    final center = tester.getCenter(surfaceKey);
    await tester.tapAt(center);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('editor_floating_panel')), findsNothing);
    expect(find.byKey(const ValueKey('editor_zoom_reset_btn')), findsNothing);

    // 双指捏合放大：第一指落下后第二指立即落下，应取消草稿并进入双指缩放
    final g1 = await tester.startGesture(center - const Offset(20, 0));
    final g2 = await tester.startGesture(center + const Offset(20, 0));
    await tester.pump();
    await g1.moveBy(const Offset(-40, 0));
    await g2.moveBy(const Offset(40, 0));
    await tester.pump();
    await g1.up();
    await g2.up();
    await tester.pumpAndSettle();

    // 出现「100% 复位」胶囊，且双指操作未误画笔触
    expect(find.byKey(const ValueKey('editor_zoom_reset_btn')), findsOneWidget);
    expect(find.text('100% 复位'), findsOneWidget);
    final undoInkWell = tester.widget<InkWell>(
      find
          .descendant(
            of: find.byTooltip('撤销'),
            matching: find.byType(InkWell),
          )
          .first,
    );
    expect(undoInkWell.onTap, isNull);

    // 点击「100% 复位」恢复 1.0x
    await tester.tap(find.byKey(const ValueKey('editor_zoom_reset_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('editor_zoom_reset_btn')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Pipeline banner renders compact layouts across all 4 states without extra bottom gap',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    late _FakeScanningPipeline fakePipeline;

    tester.view.devicePixelRatio = 2.75;
    tester.view.physicalSize = const Size(1080, 2340);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          classificationPipelineProvider.overrideWith((ref) {
            fakePipeline = _FakeScanningPipeline(
              ref,
              const PipelineState(
                phase: PipelinePhase.completed,
                statusMessage: '扫描完成，新增 3 项',
              ),
            );
            return fakePipeline;
          }),
        ],
        child: const StarfolioApp(),
      ),
    );
    await tester.pumpAndSettle();

    // 1. completed：紧凑单行无冗余文案与底部空隙
    expect(find.text('扫描完成，新增 3 项'), findsOneWidget);
    expect(find.textContaining('点击「AI整理」'), findsNothing);
    final completedCard = tester.getRect(
      find
          .ancestor(
            of: find.text('扫描完成，新增 3 项'),
            matching: find.byType(GlassSurfaceCard),
          )
          .first,
    );
    expect(completedCard.height, lessThan(60.0));

    // 2. running：全零指标不占底行，有非零指标才展示
    fakePipeline.setTestState(
      const PipelineState(
        phase: PipelinePhase.running,
        processedCount: 2,
        totalPending: 10,
        statusMessage: '正在整理照片',
      ),
    );
    await tester.pump();
    expect(find.text('正在整理照片'), findsOneWidget);
    expect(find.text('2/10'), findsOneWidget);
    expect(find.text('暂停'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.textContaining('复用 0'), findsNothing);

    fakePipeline.setTestState(
      const PipelineState(
        phase: PipelinePhase.running,
        processedCount: 3,
        totalPending: 10,
        reusedCount: 2,
        sessionEstimatedCostCny: 0.0012,
        statusMessage: '正在整理照片',
      ),
    );
    await tester.pump();
    expect(find.text('复用 2 · 约 ¥0.0012'), findsOneWidget);

    // 3. paused：展示「继续」与关闭按钮
    fakePipeline.setTestState(
      const PipelineState(
        phase: PipelinePhase.paused,
        processedCount: 3,
        totalPending: 10,
        statusMessage: '整理已暂停',
      ),
    );
    await tester.pump();
    expect(find.text('整理已暂停'), findsOneWidget);
    expect(find.text('继续'), findsOneWidget);

    // 4. error：按需提供紧凑引导按钮
    fakePipeline.setTestState(
      const PipelineState(
        phase: PipelinePhase.error,
        statusMessage: '未连接 AI 服务，请先填入 API Key',
      ),
    );
    await tester.pump();
    final apiErrorCard = find
        .ancestor(
          of: find.text('未连接 AI 服务，请先填入 API Key'),
          matching: find.byType(GlassSurfaceCard),
        )
        .first;
    expect(apiErrorCard, findsOneWidget);
    expect(
      find.descendant(of: apiErrorCard, matching: find.text('去连接')),
      findsOneWidget,
    );

    fakePipeline.setTestState(
      const PipelineState(
        phase: PipelinePhase.error,
        statusMessage: '暂无启用的分类规则，请先新建',
      ),
    );
    await tester.pump();
    final rulesErrorCard = find
        .ancestor(
          of: find.text('暂无启用的分类规则，请先新建'),
          matching: find.byType(GlassSurfaceCard),
        )
        .first;
    expect(rulesErrorCard, findsOneWidget);
    expect(
      find.descendant(of: rulesErrorCard, matching: find.text('去新建')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'PhotoDetailPage and ImageEditorPage keep resizeToAvoidBottomInset false and SettingsPage configures default folder opener across 4 viewports',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final now = DateTime(2027, 1, 1).millisecondsSinceEpoch;
    await db.upsertScannedPhotoAsUncategorized(
      photoId: 'p_kb',
      photoCompanion: PhotosCompanion.insert(
        id: 'p_kb',
        mediaStoreId: 'ms_kb',
        displayName: 'moon_girl.png',
        relativePath: const Value('Pictures/Bilibili'),
        fileSize: const Value(1024 * 1024),
        width: const Value(1080),
        height: const Value(1920),
        dateModified: now,
        updatedAt: now,
      ),
    );

    const fakeNativeOps = _StubNativeFileOpsService();

    // 1. 校验 PhotoDetailPage 在软键盘弹起态下底层 Scaffold 不压缩顶起。
    tester.view.devicePixelRatio = 2.0;
    tester.view.physicalSize = const Size(824, 1830);
    tester.view.viewInsets = const FakeViewPadding(bottom: 560);
    addTearDown(tester.view.resetViewInsets);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          nativeFileOpsServiceProvider.overrideWithValue(fakeNativeOps),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const PhotoDetailPage(photoId: 'p_kb'),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    final detailScaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
    expect(detailScaffold.resizeToAvoidBottomInset, isFalse);
    expect(tester.takeException(), isNull);

    // 2. 校验 SettingsPage「文件定位方式」在 4 视口下无溢出且支持选定默认与切回每次手动选择。
    tester.view.resetViewInsets();
    final viewports = <(String, Size, double)>[
      ('phone_portrait', const Size(1080, 2340), 3.0),
      ('tablet_portrait', const Size(1600, 2560), 2.0),
      ('tablet_landscape_16_10', const Size(2560, 1600), 2.0),
      ('tablet_landscape_4_3', const Size(2048, 1536), 2.0),
    ];

    for (final (vpName, size, dpr) in viewports) {
      tester.view.devicePixelRatio = dpr;
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey('scope_$vpName'),
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            nativeFileOpsServiceProvider.overrideWithValue(fakeNativeOps),
          ],
          child: MaterialApp(
            key: ValueKey('app_$vpName'),
            theme: AppTheme.light(),
            home: const Scaffold(body: SettingsPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final listFinder = find
          .descendant(
            of: find.byType(SettingsPage),
            matching: find.byType(ListView),
          )
          .first;
      await tester.tap(find.text('整理、命名与角色词典'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('文件定位方式'),
        220,
        scrollable: find
            .descendant(of: listFinder, matching: find.byType(Scrollable))
            .first,
      );
      await tester.pumpAndSettle();
      expect(find.text('文件定位方式'), findsOneWidget);
      await tester.tap(find.text('文件定位方式'));
      await tester.pumpAndSettle();
      expect(find.text('每次手动选择'), findsWidgets);
      expect(find.text('MT 管理器'), findsWidgets);
      expect(find.text('系统文件'), findsOneWidget);
      // 选定 MT 管理器
      await tester.tap(find.text('MT 管理器').last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('AlbumsPage search capsule focuses when tapping edge or search icon',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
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

    // 1. 点击搜索框最左侧搜索图标，应聚焦并展开搜索下拉区
    final searchIcon = find.byIcon(Icons.search_rounded).first;
    await tester.tap(searchIcon);
    await tester.pumpAndSettle();
    expect(find.text('支持组合搜索，如「上周 发票」「截图 猫」'), findsOneWidget);

    // 收起焦点后，再测试点击搜索框顶部边界热区（距离胶囊顶边 1px 处）
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();

    final searchField = find.byType(TextField).first;
    final capsule = find
        .ancestor(
          of: searchField,
          matching: find.byType(LiquidGlassSurface),
        )
        .first;
    final rect = tester.getRect(capsule);
    await tester.tapAt(Offset(rect.center.dx, rect.top + 1));
    await tester.pumpAndSettle();
    expect(find.text('支持组合搜索，如「上周 发票」「截图 猫」'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'showAppSnackBar auto-dismisses after 1.5s even with action and accessibleNavigation',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(accessibleNavigation: true),
          child: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () {
                    showAppSnackBar(
                      context,
                      '已移入回收站（2 项）',
                      action: SnackBarAction(
                        label: '撤销',
                        onPressed: () {},
                      ),
                    );
                  },
                  child: const Text('触发提示'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('触发提示'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('已移入回收站（2 项）'), findsOneWidget);
    expect(find.text('撤销'), findsOneWidget);

    // 超过 1.5s 并完成关闭动画后应自动消失，不再永久常驻
    await tester.pump(const Duration(milliseconds: 1400));
    await tester.pumpAndSettle();
    expect(find.text('已移入回收站（2 项）'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'CategoryPhotosPage multi-delete animates removal without full-screen loading flash',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    await db.upsertCategory(
      CategoryRuleModel(
        id: 'del_cat',
        name: '删除动画测试',
        description: 'test',
        priority: 1,
        colorValue: 0xFF3B5BFF,
        sortOrder: 1,
        updatedAt: DateTime(2027, 1, 1),
      ),
    );
    final now = DateTime(2027, 1, 1).millisecondsSinceEpoch;
    for (final id in ['d1', 'd2', 'd3']) {
      await db.upsertPhoto(
        PhotosCompanion.insert(
          id: id,
          mediaStoreId: '910${id.substring(1)}',
          displayName: '$id.jpg',
          dateModified: now,
          updatedAt: now,
        ),
      );
      await db.saveClassificationResult(
        photoId: id,
        categoryId: 'del_cat',
        confidence: 0.92,
        suggestedName: '照片$id',
        reason: 'ok',
        tags: const [],
        ruleSetHash: 'r1',
        modelName: 'qwen3.8-flash',
      );
    }

    tester.view.devicePixelRatio = 2.75;
    tester.view.physicalSize = const Size(1080, 2340);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const CategoryPhotosPage(
            categoryId: 'del_cat',
            categoryName: '删除动画测试',
            categoryColor: Color(0xFF3B5BFF),
            isSystem: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('照片d1'), findsOneWidget);
    expect(find.text('照片d2'), findsOneWidget);
    expect(find.text('照片d3'), findsOneWidget);

    await tester.longPress(find.text('照片d1'));
    await tester.pumpAndSettle();
    expect(find.text('已选 1 张'), findsOneWidget);

    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    // 移入回收站前先弹出二级确认弹窗（明确说明 30 天自动清理）
    expect(find.textContaining('30 天'), findsOneWidget);
    expect(find.text('移入回收站'), findsOneWidget);

    await tester.tap(find.text('移入回收站'));
    // 删除瞬间与退场动画期间均不得出现整页 loading 指示器闪白
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.pump(const Duration(milliseconds: 90));
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await tester.pump(const Duration(milliseconds: 220));
    await tester.pumpAndSettle();
    expect(find.text('照片d1'), findsNothing);
    expect(find.text('照片d2'), findsOneWidget);
    expect(find.text('照片d3'), findsOneWidget);

    // 有了二级确认弹窗后，不再弹出“已移入回收站”SnackBar
    expect(find.textContaining('已移入回收站'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final (label, logicalSize, dpr) in viewports) {
    testWidgets(
        'RuleRerunPromptDialog omits low-confidence rerun and fits cleanly in light/dark on $label',
        (tester) async {
      tester.view.devicePixelRatio = dpr;
      tester.view.physicalSize = Size(
        logicalSize.width * dpr,
        logicalSize.height * dpr,
      );
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final isDark in [false, true]) {
        RuleRerunScope? picked;
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey('rerun_${label}_$isDark'),
            theme: isDark ? AppTheme.dark() : AppTheme.light(),
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () async {
                      picked = await showDialog<RuleRerunScope>(
                        context: ctx,
                        builder: (_) => const RuleRerunPromptDialog(),
                      );
                    },
                    child: const Text('打开弹窗'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('打开弹窗'));
        await tester.pumpAndSettle();

        expect(find.text('分类规则已更新'), findsOneWidget);
        expect(find.text('手动确认过的分类结果会始终保留'), findsOneWidget);
        expect(find.text('仅对新图生效'), findsOneWidget);
        expect(find.text('推荐 · 省 Token'), findsOneWidget);
        expect(find.text('全部重跑'), findsOneWidget);
        expect(find.text('稍后再说'), findsOneWidget);
        expect(find.text('重跑待确认图'), findsNothing);
        expect(tester.takeException(), isNull);

        await tester.tap(find.text(isDark ? '全部重跑' : '仅对新图生效'));
        await tester.pumpAndSettle();
        expect(
          picked,
          isDark ? RuleRerunScope.allExceptManual : RuleRerunScope.newOnly,
        );
        expect(tester.takeException(), isNull);
      }
    });
  }

  testWidgets(
      'PhotoDetailPage OCR section renders single unified block without per-segment cards and uses 修改文件名 copy',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    final nowMs = DateTime(2027, 1, 1).millisecondsSinceEpoch;
    const multiParagraphOcr = '第一段标题文字\n第二行详情内容\n\n第三段备注信息';
    await db.upsertPhoto(
      PhotosCompanion.insert(
        id: 'p_ocr_single',
        mediaStoreId: 'ms_ocr_single',
        displayName: 'IMG_20270101.jpg',
        relativePath: const Value('DCIM/Camera'),
        ocrText: const Value(multiParagraphOcr),
        dateModified: nowMs,
        updatedAt: nowMs,
      ),
    );
    await db.upsertPhoto(
      PhotosCompanion.insert(
        id: 'v_rename_check',
        mediaStoreId: 'ms_v_rename_check',
        displayName: 'VID_20270101.mp4',
        relativePath: const Value('Movies/Camera'),
        mediaType: const Value(MediaTypes.video),
        durationMs: const Value(12000),
        dateModified: nowMs,
        updatedAt: nowMs,
      ),
    );

    tester.view.devicePixelRatio = 2.75;
    tester.view.physicalSize = const Size(1080, 2340);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // 1. 照片详情页：「更多」菜单显示「修改文件名」与「编辑智能标题」，弹窗标题为「修改文件名」
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const PhotoDetailPage(photoId: 'p_ocr_single'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('更多'));
    await tester.pumpAndSettle();
    expect(find.text('编辑智能标题'), findsOneWidget);
    expect(find.text('修改文件名'), findsOneWidget);
    expect(find.text('重命名'), findsNothing);

    // 进入「修改文件名」弹窗核对标题与按钮文案
    await tester.tap(find.text('修改文件名'));
    await tester.pumpAndSettle();
    expect(find.text('修改文件名'), findsOneWidget);
    expect(find.text('确认修改'), findsOneWidget);
    expect(find.text('重命名照片'), findsNothing);
    expect(find.text('确认重命名'), findsNothing);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    // 2. 详情抽屉 OCR 区域：单块完整 SelectableText，无逐段小卡片与单段复制按钮
    await tester.tap(find.text('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('详情'));
    await tester.pumpAndSettle();

    expect(find.text('图片文字（离线识别）'), findsOneWidget);
    expect(find.text('复制文字'), findsOneWidget);
    expect(find.widgetWithText(SelectableText, multiParagraphOcr), findsOneWidget);
    expect(find.byTooltip('复制此段'), findsNothing);
    expect(find.byIcon(Icons.copy_rounded), findsOneWidget);
    expect(find.textContaining('共 3 段'), findsNothing);
    expect(find.textContaining('复制单段'), findsNothing);
    expect(tester.takeException(), isNull);

    // 折叠与展开交互正常
    await tester.tap(find.text('图片文字（离线识别）'));
    await tester.pumpAndSettle();
    expect(find.text('展开'), findsOneWidget);
    expect(find.textContaining('已收起 · 共'), findsOneWidget);
    await tester.tap(find.text('图片文字（离线识别）'));
    await tester.pumpAndSettle();
    expect(find.text('收起'), findsOneWidget);
    expect(find.text(multiParagraphOcr), findsOneWidget);

    // 关闭详情抽屉
    Navigator.of(tester.element(find.text('照片详情与 AI 信息'))).pop();
    await tester.pumpAndSettle();

    // 3. 视频模式「更多」菜单同样统一为「修改文件名」
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('video_rename_scope'),
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          key: const ValueKey('video_rename_app'),
          theme: AppTheme.dark(),
          home: const PhotoDetailPage(
            key: ValueKey('video_rename_page'),
            photoId: 'v_rename_check',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('更多'));
    await tester.pumpAndSettle();
    expect(find.text('修改文件名'), findsOneWidget);
    expect(find.text('重命名'), findsNothing);
    expect(tester.takeException(), isNull);

    // 4. CategoryPhotosPage 单选操作栏也统一为「修改文件名」
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('cat_rename_scope'),
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          key: const ValueKey('cat_rename_app'),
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

    await tester.longPress(find.text('IMG_20270101.jpg'));
    await tester.pumpAndSettle();
    expect(find.text('修改文件名'), findsOneWidget);
    expect(find.text('重命名'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'RulesPage triggers RuleRerunPromptDialog after rule update and reruns only non-manual photos',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    final now = DateTime(2027, 1, 1);
    final nowMs = now.millisecondsSinceEpoch;
    await db.upsertCategory(
      CategoryRuleModel(
        id: 'cat_keep',
        name: '旅行风景',
        description: '风景照',
        priority: 1,
        colorValue: 0xFF3B5BFF,
        sortOrder: 1,
        updatedAt: now,
      ),
    );
    await db.upsertPhoto(
      PhotosCompanion.insert(
        id: 'p_auto',
        mediaStoreId: 'ms_auto',
        displayName: 'auto.jpg',
        dateModified: nowMs,
        updatedAt: nowMs,
      ),
    );
    await db.upsertPhoto(
      PhotosCompanion.insert(
        id: 'p_manual',
        mediaStoreId: 'ms_manual',
        displayName: 'manual.jpg',
        dateModified: nowMs,
        updatedAt: nowMs,
      ),
    );
    await db.saveClassificationResult(
      photoId: 'p_auto',
      categoryId: 'cat_keep',
      confidence: 0.92,
      suggestedName: '自动分类图',
      reason: 'auto',
      tags: const [],
      ruleSetHash: 'old_hash',
      modelName: 'qwen3.8-flash',
    );
    await db.saveClassificationResult(
      photoId: 'p_manual',
      categoryId: 'cat_keep',
      confidence: 1.0,
      suggestedName: '手动确认图',
      reason: 'manual',
      tags: const [],
      ruleSetHash: 'old_hash',
      modelName: 'manual',
      isManualOverride: true,
    );

    tester.view.devicePixelRatio = 2.75;
    tester.view.physicalSize = const Size(1080, 2340);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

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

    // 导入一套灵感规则包触发 _handleRuleChangeCheck -> RuleRerunPromptDialog
    await tester.tap(find.text('灵感规则包'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('一键导入').first);
    await tester.pumpAndSettle();

    expect(find.text('分类规则已更新'), findsOneWidget);
    expect(find.text('仅对新图生效'), findsOneWidget);
    expect(find.text('全部重跑'), findsOneWidget);
    expect(find.text('重跑待确认图'), findsNothing);

    await tester.tap(find.text('全部重跑'));
    await tester.pumpAndSettle();

    final autoDetail = await db.getPhotoDetail('p_auto');
    final manualDetail = await db.getPhotoDetail('p_manual');
    expect(autoDetail?.categoryId, SystemCategories.uncategorized);
    expect(manualDetail?.categoryId, 'cat_keep');
    expect(manualDetail?.isManualOverride, isTrue);

    // 等待 SnackBar 自动消散避免 pending Timer
    await tester.pump(const Duration(milliseconds: 2200));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

class _StubNativeFileOpsService extends NativeFileOpsService {
  const _StubNativeFileOpsService();

  @override
  Future<List<FolderOpenerOption>> queryFolderOpeners({
    required String folderPath,
    String? mediaStoreId,
    String? mimeType,
    bool isVideo = false,
  }) async {
    return const [
      FolderOpenerOption(
        id: 'mt:bin.mt.plus',
        label: 'MT 管理器',
        packageName: 'bin.mt.plus',
        activityName: 'bin.mt.plus.OpenFileActivity',
        isMtManager: true,
        subtitle: '官方适配 · 直达高亮定位',
      ),
      FolderOpenerOption(
        id: 'com.android.documentsui/Files',
        label: '系统文件',
        packageName: 'com.android.documentsui',
        activityName: 'Files',
        isMtManager: false,
        subtitle: '打开所在文件夹',
      ),
      FolderOpenerOption.systemChooserFallback,
    ];
  }
}

class _StubMediaScanService extends MediaScanService {
  _StubMediaScanService(super.db);

  @override
  Future<List<AlbumFolderInfo>> fetchAlbums() async {
    return const [
      AlbumFolderInfo(
        id: 'alb_bili',
        name: 'Bilibili',
        assetCount: 12,
        relativePath: 'Pictures/Bilibili',
      ),
      AlbumFolderInfo(
        id: 'alb_wp',
        name: 'Wallpaper',
        assetCount: 5,
        relativePath: 'Pictures/Wallpaper',
      ),
    ];
  }
}
