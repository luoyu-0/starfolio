import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:starfolio/core/theme/app_theme.dart';
import 'package:starfolio/core/utils/formatters.dart';
import 'package:starfolio/data/database/app_database.dart';
import 'package:starfolio/data/services/ocr_service.dart';
import 'package:starfolio/shared/widgets/drag_select_auto_scroller.dart';
import 'package:starfolio/shared/widgets/starfolio_confirm_dialog.dart';

void main() {
  group('AppFormatters.formatTrashCountdown', () {
    final now = DateTime(2027, 1, 2, 12, 0);

    test('covers 30d, normal days, urgent days, hours, and expired states', () {
      expect(
        AppFormatters.formatTrashCountdown(now, now: now),
        (label: '30天', urgent: false),
      );
      expect(
        AppFormatters.formatTrashCountdown(
          now.subtract(const Duration(days: 15)),
          now: now,
        ),
        (label: '15天', urgent: false),
      );
      expect(
        AppFormatters.formatTrashCountdown(
          now.subtract(const Duration(days: 26)),
          now: now,
        ),
        (label: '4天', urgent: false),
      );
      expect(
        AppFormatters.formatTrashCountdown(
          now.subtract(const Duration(days: 27)),
          now: now,
        ),
        (label: '3天', urgent: true),
      );
      expect(
        AppFormatters.formatTrashCountdown(
          now.subtract(const Duration(days: 29)),
          now: now,
        ),
        (label: '1天', urgent: true),
      );
      expect(
        AppFormatters.formatTrashCountdown(
          now.subtract(const Duration(days: 29, hours: 1)),
          now: now,
        ),
        (label: '23小时', urgent: true),
      );
      expect(
        AppFormatters.formatTrashCountdown(
          now.subtract(const Duration(days: 29, hours: 23, minutes: 40)),
          now: now,
        ),
        (label: '1小时', urgent: true),
      );
      expect(
        AppFormatters.formatTrashCountdown(
          now.subtract(const Duration(days: 30)),
          now: now,
        ),
        (label: '即将清理', urgent: true),
      );
    });
  });

  group('DragSelectAutoScroller.computeAutoScrollVelocity', () {
    test('returns 0 inside safe zone and ramps quadratically near edges', () {
      const top = 100.0;
      const bottom = 900.0;
      expect(
        DragSelectAutoScroller.computeAutoScrollVelocity(
          pointerDy: 500,
          viewportTop: top,
          viewportBottom: bottom,
        ),
        0.0,
      );
      final slowUp = DragSelectAutoScroller.computeAutoScrollVelocity(
        pointerDy: 168,
        viewportTop: top,
        viewportBottom: bottom,
      );
      final fastUp = DragSelectAutoScroller.computeAutoScrollVelocity(
        pointerDy: 100,
        viewportTop: top,
        viewportBottom: bottom,
      );
      expect(slowUp, lessThan(0));
      expect(fastUp, lessThan(slowUp));
      expect(fastUp, closeTo(-1280.0, 0.01));

      final slowDown = DragSelectAutoScroller.computeAutoScrollVelocity(
        pointerDy: 832,
        viewportTop: top,
        viewportBottom: bottom,
      );
      final fastDown = DragSelectAutoScroller.computeAutoScrollVelocity(
        pointerDy: 900,
        viewportTop: top,
        viewportBottom: bottom,
      );
      expect(slowDown, greaterThan(0));
      expect(fastDown, greaterThan(slowDown));
      expect(fastDown, closeTo(1280.0, 0.01));
    });
  });

  group('DB quick fingerprint & expired trash query', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    test('getQuickMediaFingerprint and getExpiredTrashPhotos work accurately',
        () async {
      final now = DateTime(2027, 1, 2, 12, 0);
      final oldMs =
          now.subtract(const Duration(days: 32)).millisecondsSinceEpoch;
      final freshMs =
          now.subtract(const Duration(days: 5)).millisecondsSinceEpoch;
      final activeMs = now.millisecondsSinceEpoch;

      await db.upsertPhoto(
        PhotosCompanion.insert(
          id: 'p_active',
          mediaStoreId: 'ms_active',
          displayName: 'a.jpg',
          dateModified: activeMs,
          updatedAt: activeMs,
        ),
      );
      await db.upsertPhoto(
        PhotosCompanion.insert(
          id: 'p_expired',
          mediaStoreId: 'ms_expired',
          displayName: 'old.jpg',
          dateModified: oldMs,
          deletedAt: Value(oldMs),
          updatedAt: oldMs,
        ),
      );
      await db.upsertPhoto(
        PhotosCompanion.insert(
          id: 'p_fresh_trash',
          mediaStoreId: 'ms_fresh_trash',
          displayName: 'fresh.jpg',
          dateModified: freshMs,
          deletedAt: Value(freshMs),
          updatedAt: freshMs,
        ),
      );
      await db.upsertPhoto(
        PhotosCompanion.insert(
          id: 'p_missing',
          mediaStoreId: 'ms_missing',
          displayName: 'gone.jpg',
          dateModified: activeMs + 1000,
          status: const Value('missing'),
          updatedAt: activeMs,
        ),
      );

      final fp = await db.getQuickMediaFingerprint();
      expect(fp.activeCount, 3);
      expect(fp.maxDateModified, activeMs);
      expect(fp.latestIds.first, 'ms_active');

      final expired = await db.getExpiredTrashPhotos(now: now);
      expect(expired.map((e) => e.id).toList(), ['p_expired']);
    });
  });

  test('OcrService.releaseIfIdle is safe when uninitialized', () async {
    final ocr = OcrService();
    expect(ocr.isRecognizerLoaded, isFalse);
    await ocr.releaseIfIdle();
    expect(ocr.isRecognizerLoaded, isFalse);
  });

  group('StarfolioConfirmDialog renders cleanly across 4 viewports & themes', () {
    const viewports = <(String, Size, double)>[
      ('phone_portrait', Size(1080 / 2.75, 2340 / 2.75), 2.75),
      ('tablet_portrait', Size(1600 / 2.0, 2560 / 2.0), 2.0),
      ('tablet_landscape_16_10', Size(2560 / 2.0, 1600 / 2.0), 2.0),
      ('tablet_landscape_4_3', Size(2048 / 2.0, 1536 / 2.0), 2.0),
    ];

    for (final (label, logicalSize, dpr) in viewports) {
      testWidgets('dialogs fit without overflow on $label', (tester) async {
        tester.view.devicePixelRatio = dpr;
        tester.view.physicalSize = Size(
          logicalSize.width * dpr,
          logicalSize.height * dpr,
        );
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        String? dupResult;
        bool? trashResult;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Builder(
                builder: (ctx) => Column(
                  children: [
                    ElevatedButton(
                      onPressed: () async {
                        trashResult = await showMoveToTrashConfirmDialog(
                          ctx,
                          count: 3,
                        );
                      },
                      child: const Text('open_trash'),
                    ),
                    ElevatedButton(
                      onPressed: () async {
                        dupResult = await showDuplicateDeleteConfirmDialog(
                          ctx,
                          count: 3,
                          reclaimSizeLabel: '3.8 MB',
                        );
                      },
                      child: const Text('open_dup'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('open_trash'));
        await tester.pumpAndSettle();
        expect(find.text('移入回收站（3 项）？'), findsOneWidget);
        expect(find.textContaining('30 天'), findsOneWidget);
        await tester.tap(find.text('移入回收站'));
        await tester.pumpAndSettle();
        expect(trashResult, isTrue);

        await tester.tap(find.text('open_dup'));
        await tester.pumpAndSettle();
        expect(find.text('处理选中的 3 张重复照片'), findsOneWidget);
        expect(find.text('预计释放 3.8 MB'), findsOneWidget);
        expect(find.text('移入回收站'), findsOneWidget);
        expect(find.text('彻底删除'), findsOneWidget);
        await tester.tap(find.text('彻底删除'));
        await tester.pumpAndSettle();
        expect(dupResult, 'permanent');
        expect(tester.takeException(), isNull);
      });
    }
  });
}
