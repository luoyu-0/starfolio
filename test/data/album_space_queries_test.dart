import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:starfolio/app/providers.dart';
import 'package:starfolio/core/constants/system_categories.dart';
import 'package:starfolio/core/theme/app_theme.dart';
import 'package:starfolio/core/utils/perceptual_hash.dart';
import 'package:starfolio/data/database/app_database.dart';
import 'package:starfolio/data/models/domain_models.dart';
import 'package:starfolio/data/repositories/settings_repository.dart';
import 'package:starfolio/features/albums/albums_page.dart';
import 'package:starfolio/features/albums/category_photos_page.dart';
import 'package:starfolio/features/albums/duplicates_page.dart';
import 'package:starfolio/features/albums/source_albums_page.dart';
import 'package:starfolio/features/pipeline/classification_pipeline.dart';

class _RecordingPipelineNotifier extends ClassificationPipelineNotifier {
  _RecordingPipelineNotifier(super.ref);

  final List<int?> recordedMaxPhotos = [];

  @override
  Future<void> startOrResumeClassification({int? maxPhotos}) async {
    recordedMaxPhotos.add(maxPhotos);
  }
}

void main() {
  late AppDatabase db;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  group('Source album summaries & queries (#3)', () {
    test(
        'getSourceAlbumSummaries aggregates normalized relative_path, latest cover, bytes, and excludes trash/missing/empty',
        () async {
      final t1 = DateTime(2026, 10, 1, 10, 0).millisecondsSinceEpoch;
      final t2 = DateTime(2026, 10, 5, 12, 0).millisecondsSinceEpoch;
      final t3 = DateTime(2026, 10, 3, 9, 0).millisecondsSinceEpoch;
      final tWeiXin = DateTime(2026, 10, 6, 8, 0).millisecondsSinceEpoch;

      // DCIM/Camera 混合斜杠写法（故意乱序插入以验证封面取最新时间）
      await db.upsertScannedPhotoAsUncategorized(
        photoId: 'cam_old',
        photoCompanion: PhotosCompanion.insert(
          id: 'cam_old',
          mediaStoreId: 'ms_cam_old',
          relativePath: const Value('DCIM/Camera/'),
          displayName: 'IMG_001.jpg',
          fileSize: const Value(1000),
          dateTaken: Value(t1),
          dateModified: t1,
          updatedAt: t1,
        ),
      );
      await db.upsertScannedPhotoAsUncategorized(
        photoId: 'cam_newest',
        photoCompanion: PhotosCompanion.insert(
          id: 'cam_newest',
          mediaStoreId: 'ms_cam_newest',
          relativePath: const Value('DCIM/Camera'),
          displayName: 'IMG_003.jpg',
          fileSize: const Value(3500),
          dateTaken: Value(t2),
          dateModified: t2,
          updatedAt: t2,
        ),
      );
      await db.upsertScannedPhotoAsUncategorized(
        photoId: 'cam_mid',
        photoCompanion: PhotosCompanion.insert(
          id: 'cam_mid',
          mediaStoreId: 'ms_cam_mid',
          relativePath: const Value(r'DCIM\Camera\'),
          displayName: 'IMG_002.jpg',
          fileSize: const Value(2000),
          dateTaken: Value(t3),
          dateModified: t3,
          updatedAt: t3,
        ),
      );

      // Pictures/WeiXin 2 张
      await db.upsertScannedPhotoAsUncategorized(
        photoId: 'wx_1',
        photoCompanion: PhotosCompanion.insert(
          id: 'wx_1',
          mediaStoreId: 'ms_wx_1',
          relativePath: const Value('Pictures/WeiXin/'),
          displayName: 'wx1.jpg',
          fileSize: const Value(500),
          dateTaken: Value(tWeiXin),
          dateModified: tWeiXin,
          updatedAt: tWeiXin,
        ),
      );
      await db.upsertScannedPhotoAsUncategorized(
        photoId: 'wx_2',
        photoCompanion: PhotosCompanion.insert(
          id: 'wx_2',
          mediaStoreId: 'ms_wx_2',
          relativePath: const Value('Pictures/WeiXin/'),
          displayName: 'wx2.jpg',
          fileSize: const Value(700),
          dateTaken: Value(t1),
          dateModified: t1,
          updatedAt: t1,
        ),
      );

      // 应被排除的记录：空路径、回收站、missing
      await db.upsertScannedPhotoAsUncategorized(
        photoId: 'empty_path',
        photoCompanion: PhotosCompanion.insert(
          id: 'empty_path',
          mediaStoreId: 'ms_empty_path',
          relativePath: const Value('   '),
          displayName: 'empty.jpg',
          fileSize: const Value(999),
          dateModified: t2,
          updatedAt: t2,
        ),
      );
      await db.upsertPhoto(
        PhotosCompanion.insert(
          id: 'trashed_cam',
          mediaStoreId: 'ms_trashed_cam',
          relativePath: const Value('DCIM/Camera/'),
          displayName: 'trashed.jpg',
          fileSize: const Value(9999),
          dateModified: t2 + 1000,
          deletedAt: Value(t2 + 1000),
          updatedAt: t2 + 1000,
        ),
      );
      await db.upsertPhoto(
        PhotosCompanion.insert(
          id: 'missing_cam',
          mediaStoreId: 'ms_missing_cam',
          relativePath: const Value('DCIM/Camera/'),
          displayName: 'missing.jpg',
          fileSize: const Value(8888),
          dateModified: t2 + 2000,
          status: const Value(PhotoStatus.missing),
          updatedAt: t2 + 2000,
        ),
      );

      final summaries = await db.getSourceAlbumSummaries();
      expect(summaries.length, 2);

      // 按张数降序：Camera(3) 排在 WeiXin(2) 之前
      expect(summaries[0].relativePath, 'DCIM/Camera');
      expect(summaries[0].displayName, 'Camera');
      expect(summaries[0].photoCount, 3);
      expect(summaries[0].totalBytes, 1000 + 3500 + 2000);
      expect(summaries[0].coverMediaStoreId, 'ms_cam_newest');

      expect(summaries[1].relativePath, 'Pictures/WeiXin');
      expect(summaries[1].displayName, 'WeiXin');
      expect(summaries[1].photoCount, 2);
      expect(summaries[1].totalBytes, 1200);
      expect(summaries[1].coverMediaStoreId, 'ms_wx_1');

      // getPhotosBySourceAlbum 支持末尾斜杠/反斜杠标准化并按时间降序返回
      final camPhotos = await db.getPhotosBySourceAlbum('DCIM/Camera/');
      expect(
        camPhotos.map((e) => e.photoId).toList(),
        ['cam_newest', 'cam_mid', 'cam_old'],
      );
      final camLargest = await db.getPhotosBySourceAlbum(
        'DCIM/Camera',
        sortOrder: PhotoSortOrder.largestFirst,
      );
      expect(camLargest.first.photoId, 'cam_newest');
    });
  });

  group('Trash storage summary & 30-day expiry (#4)', () {
    test('getTrashStorageSummary calculates bytes and exact 30-day expiry',
        () async {
      final now = DateTime(2026, 12, 31, 12, 0);
      final emptySummary = await db.getTrashStorageSummary(now: now);
      expect(emptySummary.isEmpty, isTrue);
      expect(emptySummary.totalCount, 0);
      expect(emptySummary.totalBytes, 0);
      expect(emptySummary.expiredCount, 0);

      final deleted40d =
          now.subtract(const Duration(days: 40)).millisecondsSinceEpoch;
      final deletedExact30d =
          now.subtract(const Duration(days: 30)).millisecondsSinceEpoch;
      final deleted29d =
          now.subtract(const Duration(days: 29)).millisecondsSinceEpoch;
      final deleted1d =
          now.subtract(const Duration(days: 1)).millisecondsSinceEpoch;

      // 4 张有效回收站项（2 张已到期，2 张未到期）
      for (final (id, size, delMs) in [
        ('tr_40d', 2 * 1024 * 1024, deleted40d),
        ('tr_30d', 3 * 1024 * 1024, deletedExact30d),
        ('tr_29d', 1 * 1024 * 1024, deleted29d),
        ('tr_1d', 512 * 1024, deleted1d),
      ]) {
        await db.upsertPhoto(
          PhotosCompanion.insert(
            id: id,
            mediaStoreId: 'ms_$id',
            displayName: '$id.jpg',
            fileSize: Value(size),
            dateModified: delMs,
            deletedAt: Value(delMs),
            updatedAt: delMs,
          ),
        );
      }

      // 1 张 missing 的回收站项（不计入）与 1 张未删项（不计入）
      await db.upsertPhoto(
        PhotosCompanion.insert(
          id: 'tr_missing',
          mediaStoreId: 'ms_tr_missing',
          displayName: 'missing.jpg',
          fileSize: const Value(99 * 1024 * 1024),
          dateModified: deleted40d,
          deletedAt: Value(deleted40d),
          status: const Value(PhotoStatus.missing),
          updatedAt: deleted40d,
        ),
      );
      await db.upsertPhoto(
        PhotosCompanion.insert(
          id: 'active_img',
          mediaStoreId: 'ms_active_img',
          displayName: 'active.jpg',
          fileSize: const Value(50 * 1024 * 1024),
          dateModified: deleted1d,
          updatedAt: deleted1d,
        ),
      );

      final summary = await db.getTrashStorageSummary(now: now);
      expect(summary.totalCount, 4);
      expect(
        summary.totalBytes,
        (2 + 3 + 1) * 1024 * 1024 + 512 * 1024,
      );
      expect(summary.expiredCount, 2);
      expect(summary.hasExpired, isTrue);
      expect(summary.expiredPhotoIds.toSet(), {'tr_40d', 'tr_30d'});
    });
  });

  group('Missing perceptual hash count & incremental re-cluster (#9)', () {
    test(
        'countPhotosMissingPerceptualHash only counts active non-video non-excluded images without dHash',
        () async {
      final now = DateTime(2026, 12, 31).millisecondsSinceEpoch;

      // 应计入：缺失 dHash 的正常图片（含空白字符串）
      await db.upsertScannedPhotoAsUncategorized(
        photoId: 'no_hash_1',
        photoCompanion: PhotosCompanion.insert(
          id: 'no_hash_1',
          mediaStoreId: 'ms_no_hash_1',
          displayName: 'a.jpg',
          perceptualHash: const Value(''),
          dateModified: now,
          updatedAt: now,
        ),
      );
      await db.upsertScannedPhotoAsUncategorized(
        photoId: 'no_hash_2',
        photoCompanion: PhotosCompanion.insert(
          id: 'no_hash_2',
          mediaStoreId: 'ms_no_hash_2',
          displayName: 'b.jpg',
          perceptualHash: const Value('   '),
          dateModified: now - 1000,
          updatedAt: now - 1000,
        ),
      );

      // 不计入：已有 dHash 的图片
      await db.upsertScannedPhotoAsUncategorized(
        photoId: 'has_hash',
        photoCompanion: PhotosCompanion.insert(
          id: 'has_hash',
          mediaStoreId: 'ms_has_hash',
          displayName: 'c.jpg',
          perceptualHash: const Value('1122334455667788'),
          dateModified: now,
          updatedAt: now,
        ),
      );

      // 不计入：视频
      await db.upsertScannedVideo(
        photoId: 'vid_1',
        photoCompanion: PhotosCompanion.insert(
          id: 'vid_1',
          mediaStoreId: 'ms_vid_1',
          displayName: 'v.mp4',
          mediaType: const Value(MediaTypes.video),
          status: const Value(PhotoStatus.video),
          dateModified: now,
          updatedAt: now,
        ),
      );

      // 不计入：回收站、missing、excluded、duplicate_ignored
      await db.upsertPhoto(
        PhotosCompanion.insert(
          id: 'trashed_img',
          mediaStoreId: 'ms_trashed_img',
          displayName: 't.jpg',
          deletedAt: Value(now),
          dateModified: now,
          updatedAt: now,
        ),
      );
      await db.upsertPhoto(
        PhotosCompanion.insert(
          id: 'missing_img',
          mediaStoreId: 'ms_missing_img',
          displayName: 'm.jpg',
          status: const Value(PhotoStatus.missing),
          dateModified: now,
          updatedAt: now,
        ),
      );
      await db.upsertPhoto(
        PhotosCompanion.insert(
          id: 'excluded_img',
          mediaStoreId: 'ms_excluded_img',
          displayName: 'e.jpg',
          status: const Value(PhotoStatus.excluded),
          dateModified: now,
          updatedAt: now,
        ),
      );
      await db.upsertPhoto(
        PhotosCompanion.insert(
          id: 'ignored_img',
          mediaStoreId: 'ms_ignored_img',
          displayName: 'ig.jpg',
          duplicateIgnored: const Value(true),
          dateModified: now,
          updatedAt: now,
        ),
      );

      expect(await db.countPhotosMissingPerceptualHash(), 2);
      final missingList = await db.getPhotosMissingPerceptualHash();
      expect(missingList.map((e) => e.id).toList(), ['no_hash_1', 'no_hash_2']);

      // 补算哈希后，重新聚类（保留已忽略分组）可立即检出新相似组且计数归零
      await db.updatePhotoHashes(
        photoId: 'no_hash_1',
        fileHash: 'fh_1',
        perceptualHash: '1122334455667789',
      );
      await db.updatePhotoHashes(
        photoId: 'no_hash_2',
        fileHash: 'fh_2',
        perceptualHash: 'ff00ff00ff00ff00',
      );
      expect(await db.countPhotosMissingPerceptualHash(), 0);

      final candidates = await db.getDuplicateCandidates();
      final assignments = PerceptualHash.clusterDuplicates(candidates);
      await db.applyDuplicateAssignments(assignments);
      final groups = await db.getDuplicateGroups();
      expect(groups.length, 1);
      expect(
        groups.first.photos.map((e) => e.photoId).toSet(),
        {'has_hash', 'no_hash_1'},
      );
    });
  });

  group('Batch AI cost estimate & 50-photo truncation (#8)', () {
    test('AppSettings.estimateBatchCostCny & range scale accurately by model',
        () {
      final flash50 = AppSettings.estimateBatchCostCny(
        50,
        model: 'qwen3.5-flash',
      );
      final flash100 = AppSettings.estimateBatchCostCny(
        100,
        model: 'qwen3.5-flash',
      );
      final plus100 = AppSettings.estimateBatchCostCny(
        100,
        model: 'qwen3-vl-plus',
      );

      expect(flash50, greaterThan(0));
      expect(flash100, closeTo(flash50 * 2, 1e-9));
      expect(plus100, greaterThan(flash100));

      final range = AlbumsPage.estimateBatchCostRangeCny(
        100,
        model: 'qwen3.5-flash',
      );
      expect(range.minCny, lessThan(flash100));
      expect(range.maxCny, greaterThan(flash100));
      expect(
        AlbumsPage.estimateBatchCostRangeCny(0, model: 'qwen3.5-flash'),
        (minCny: 0.0, maxCny: 0.0),
      );
    });

    test('getUncategorizedPendingPhotos truncates to latest 50 when limited',
        () async {
      final baseMs = DateTime(2026, 11, 1).millisecondsSinceEpoch;
      for (var i = 0; i < 65; i++) {
        final ts = baseMs + i * 1000;
        await db.upsertScannedPhotoAsUncategorized(
          photoId: 'p_$i',
          photoCompanion: PhotosCompanion.insert(
            id: 'p_$i',
            mediaStoreId: 'ms_p_$i',
            displayName: 'IMG_$i.jpg',
            dateModified: ts,
            updatedAt: ts,
          ),
        );
      }

      final allPending = await db.getUncategorizedPendingPhotos();
      expect(allPending.length, 65);

      final capped50 = await db.getUncategorizedPendingPhotos(limit: 50);
      expect(capped50.length, 50);
      // 应保留最新修改的 50 张：p_64 .. p_15
      expect(capped50.first.id, 'p_64');
      expect(capped50.last.id, 'p_15');
    });

    testWidgets(
        'AlbumsPage prompts batch cost confirm card when pending > 30 and dispatches maxPhotos: 50',
        (tester) async {
      final baseMs = DateTime(2026, 11, 1).millisecondsSinceEpoch;
      await db.upsertCategory(
        CategoryRuleModel(
          id: 'cat_1',
          name: '风景',
          description: '自然风光',
          priority: 1,
          colorValue: 0xFF3B5BFF,
          enabled: true,
          sortOrder: 1,
          updatedAt: DateTime(2026, 11, 1),
        ),
      );
      for (var i = 0; i < 42; i++) {
        await db.upsertScannedPhotoAsUncategorized(
          photoId: 'pend_$i',
          photoCompanion: PhotosCompanion.insert(
            id: 'pend_$i',
            mediaStoreId: 'ms_pend_$i',
            displayName: 'P_$i.jpg',
            dateModified: baseMs + i * 1000,
            updatedAt: baseMs + i * 1000,
          ),
        );
      }

      late _RecordingPipelineNotifier recorder;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            settingsProvider.overrideWith((ref) {
              final notifier = SettingsNotifier(ref.watch(settingsRepositoryProvider));
              notifier.state = const AppSettings(
                apiKey: 'sk-test-key',
                primaryModel: 'qwen3.5-flash',
              );
              return notifier;
            }),
            classificationPipelineProvider.overrideWith((ref) {
              recorder = _RecordingPipelineNotifier(ref);
              return recorder;
            }),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: AlbumsPage(onNavigateTab: (_) {}),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('AI整理'));
      await tester.pumpAndSettle();

      expect(find.text('大批量 AI 整理确认'), findsOneWidget);
      expect(find.text('42 张'), findsOneWidget);
      expect(find.text('qwen3.5-flash'), findsOneWidget);
      expect(find.text('先整理最新 50 张'), findsOneWidget);
      expect(find.text('全部整理（42 张）'), findsOneWidget);

      await tester.tap(find.text('先整理最新 50 张'));
      await tester.pumpAndSettle();

      expect(recorder.recordedMaxPhotos, [50]);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'AlbumsPage runs classification directly without dialog when pending <= 30',
        (tester) async {
      final baseMs = DateTime(2026, 11, 1).millisecondsSinceEpoch;
      await db.upsertCategory(
        CategoryRuleModel(
          id: 'cat_small',
          name: '生活',
          description: '日常随拍',
          priority: 1,
          colorValue: 0xFF3B5BFF,
          enabled: true,
          sortOrder: 1,
          updatedAt: DateTime(2026, 11, 1),
        ),
      );
      for (var i = 0; i < 12; i++) {
        await db.upsertScannedPhotoAsUncategorized(
          photoId: 'small_$i',
          photoCompanion: PhotosCompanion.insert(
            id: 'small_$i',
            mediaStoreId: 'ms_small_$i',
            displayName: 'S_$i.jpg',
            dateModified: baseMs + i * 1000,
            updatedAt: baseMs + i * 1000,
          ),
        );
      }

      late _RecordingPipelineNotifier recorder;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            settingsProvider.overrideWith((ref) {
              final notifier =
                  SettingsNotifier(ref.watch(settingsRepositoryProvider));
              notifier.state = const AppSettings(
                apiKey: 'sk-test-key',
                primaryModel: 'qwen3.5-flash',
              );
              return notifier;
            }),
            classificationPipelineProvider.overrideWith((ref) {
              recorder = _RecordingPipelineNotifier(ref);
              return recorder;
            }),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: AlbumsPage(onNavigateTab: (_) {}),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('AI整理'));
      await tester.pumpAndSettle();

      expect(find.text('大批量 AI 整理确认'), findsNothing);
      expect(recorder.recordedMaxPhotos, [null]);
      expect(tester.takeException(), isNull);
    });
  });

  group('New UI components render cleanly across 4 viewports', () {
    const viewports = <(String, Size, double)>[
      ('phone_portrait', Size(1080 / 2.75, 2340 / 2.75), 2.75),
      ('tablet_portrait', Size(1600 / 2.0, 2560 / 2.0), 2.0),
      ('tablet_landscape_16_10', Size(2560 / 2.0, 1600 / 2.0), 2.0),
      ('tablet_landscape_4_3', Size(2048 / 2.0, 1536 / 2.0), 2.0),
    ];

    for (final (label, logicalSize, dpr) in viewports) {
      testWidgets(
          'SourceAlbumsPage, Trash reminder banner, and Duplicates missing-hash strip render without overflow on $label',
          (tester) async {
        tester.view.devicePixelRatio = dpr;
        tester.view.physicalSize = Size(
          logicalSize.width * dpr,
          logicalSize.height * dpr,
        );
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final now = DateTime.now();
        final oldDeletedMs =
            now.subtract(const Duration(days: 35)).millisecondsSinceEpoch;
        final recentMs = now.millisecondsSinceEpoch;

        await db.upsertScannedPhotoAsUncategorized(
          photoId: 'src_1',
          photoCompanion: PhotosCompanion.insert(
            id: 'src_1',
            mediaStoreId: 'ms_src_1',
            relativePath: const Value('DCIM/Camera/'),
            displayName: 'IMG_1.jpg',
            fileSize: const Value(2 * 1024 * 1024),
            dateModified: recentMs,
            updatedAt: recentMs,
          ),
        );
        await db.upsertPhoto(
          PhotosCompanion.insert(
            id: 'tr_old_ui',
            mediaStoreId: 'ms_tr_old_ui',
            relativePath: const Value('Pictures/Screenshots/'),
            displayName: 'old_shot.png',
            fileSize: const Value(4 * 1024 * 1024),
            dateModified: oldDeletedMs,
            deletedAt: Value(oldDeletedMs),
            updatedAt: oldDeletedMs,
          ),
        );

        // 1. SourceAlbumsPage
        await tester.pumpWidget(
          ProviderScope(
            overrides: [appDatabaseProvider.overrideWithValue(db)],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const SourceAlbumsPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('本机相册'), findsOneWidget);
        expect(find.text('Camera'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 2. CategoryPhotosPage (Trash with compact AppBar storage info & countdown badge)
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
        expect(find.textContaining('回收站照片仍占本地存储'), findsNothing);
        expect(find.text('清理 30 天前'), findsNothing);
        expect(find.text('一键清空'), findsNothing);
        expect(find.textContaining('4.0 MB · 1 项'), findsOneWidget);
        expect(find.text('清空'), findsOneWidget);
        expect(find.text('即将清理'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 3. DuplicatesPage (Missing perceptual hash strip)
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
        expect(find.text('有 1 张新图尚未参与相似度检测'), findsOneWidget);
        expect(find.text('快速检测'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
