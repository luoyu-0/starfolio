import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:starfolio/app/app.dart';
import 'package:starfolio/app/providers.dart';
import 'package:starfolio/core/theme/app_theme.dart';
import 'package:starfolio/data/database/app_database.dart';
import 'package:starfolio/features/albums/duplicates_page.dart';
import 'package:starfolio/features/rules/rule_editor_page.dart';
import 'package:starfolio/features/settings/move_ledger_page.dart';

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
    testWidgets('renders all 4 liquid glass tabs without overflow on $label',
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
      expect(find.text('重复与相似'), findsOneWidget);
      expect(tester.takeException(), isNull);

      for (final tabLabel in ['待审', '规则', '设置', '相册']) {
        await tester.tap(find.text(tabLabel).last);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    });
  }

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
        child: MaterialApp(theme: AppTheme.light(), home: const RuleEditorPage()),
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
  });
}
