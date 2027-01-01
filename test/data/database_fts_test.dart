import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:starfolio/core/constants/system_categories.dart';
import 'package:starfolio/core/utils/perceptual_hash.dart';
import 'package:starfolio/data/database/app_database.dart';
import 'package:starfolio/data/models/domain_models.dart';
import 'package:starfolio/data/repositories/settings_repository.dart';
import 'package:starfolio/data/services/native_file_ops_service.dart';
import 'package:starfolio/data/services/physical_organizer_service.dart';

class _FakeNativeFileOpsService extends NativeFileOpsService {
  _FakeNativeFileOpsService({
    required this.storageRoot,
    this.allFilesAccess = true,
  });

  final String storageRoot;
  bool allFilesAccess;
  final List<FileOpRequest> recordedRequests = [];

  @override
  Future<bool> hasAllFilesAccess() async => allFilesAccess;

  @override
  Future<String> getExternalStorageRoot() async => storageRoot;

  @override
  Future<List<FileOpOutcome>> executeBatchOperations(
    List<FileOpRequest> ops,
  ) async {
    recordedRequests.addAll(ops);
    final outcomes = <FileOpOutcome>[];
    for (var i = 0; i < ops.length; i++) {
      final op = ops[i];
      final dstDir = Directory(op.dstDir);
      if (!dstDir.existsSync()) {
        dstDir.createSync(recursive: true);
      }
      final dstPath = p.join(op.dstDir, op.dstFileName);
      File(op.srcPath).renameSync(dstPath);
      outcomes.add(
        FileOpOutcome(
          photoId: op.photoId,
          ok: true,
          srcPath: op.srcPath,
          dstPath: dstPath,
          originalMtime: op.originalMtime,
          newMediaStoreId: 'new_ms_${op.photoId}_$i',
        ),
      );
    }
    return outcomes;
  }
}

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  test('seeds only built-in system categories including duplicates', () async {
    final custom = await db.getAllCategories(includeSystem: false);
    final all = await db.getAllCategories(includeSystem: true);
    expect(custom, isEmpty);
    expect(all.map((e) => e.id).toSet(), {
      SystemCategories.uncategorized,
      SystemCategories.duplicates,
      SystemCategories.excluded,
    });
  });

  test('scan places new photos directly into uncategorized pending queue', () async {
    final now = DateTime(2026, 12, 31).millisecondsSinceEpoch;
    await db.upsertScannedPhotoAsUncategorized(
      photoId: 'scan1',
      photoCompanion: PhotosCompanion.insert(
        id: 'scan1',
        mediaStoreId: 'ms_scan1',
        displayName: 'NEW_SHOT.jpg',
        dateModified: now,
        updatedAt: now,
      ),
    );

    final uncategorized =
        await db.getPhotosByCategory(SystemCategories.uncategorized);
    expect(uncategorized.length, 1);
    expect(uncategorized.first.photoId, 'scan1');

    final queue = await db.getUncategorizedPendingPhotos();
    expect(queue.map((e) => e.id), ['scan1']);
  });

  test('duplicate groups cluster exact/similar and support ignore', () async {
    final now = DateTime(2026, 12, 31).millisecondsSinceEpoch;
    for (final (id, fh, ph, size) in [
      ('d1', 'h_same', 'aaaaaaaaaaaaaaaa', 2000),
      ('d2', 'h_same', 'aaaaaaaaaaaaaaaa', 2000),
      ('s1', 'h_s1', 'ffffffff00000000', 4000),
      ('s2', 'h_s2', 'ffffffff00000001', 1500),
    ]) {
      await db.upsertScannedPhotoAsUncategorized(
        photoId: id,
        photoCompanion: PhotosCompanion.insert(
          id: id,
          mediaStoreId: 'm_$id',
          displayName: '$id.jpg',
          fileHash: Value(fh),
          perceptualHash: Value(ph),
          fileSize: Value(size),
          dateModified: now,
          updatedAt: now,
        ),
      );
    }

    final candidates = await db.getDuplicateCandidates();
    final assignments = PerceptualHash.clusterDuplicates(candidates);
    await db.applyDuplicateAssignments(assignments);

    final groups = await db.getDuplicateGroups();
    expect(groups.length, 2);
    expect(groups.first.isExact, isTrue);

    await db.ignoreDuplicateGroup(groups.first.groupId);
    final afterIgnore = await db.getDuplicateGroups();
    expect(afterIgnore.length, 1);
  });

  test('duplicate groups prioritize screenshot/text then newest time desc',
      () async {
    final tOld = DateTime(2026, 12, 10).millisecondsSinceEpoch;
    final tMid = DateTime(2026, 12, 20).millisecondsSinceEpoch;
    final tNew = DateTime(2026, 12, 30).millisecondsSinceEpoch;

    // 较新的普通照片重复组
    for (final (id, mediaId) in [('n1', 'mn1'), ('n2', 'mn2')]) {
      await db.upsertScannedPhotoAsUncategorized(
        photoId: id,
        photoCompanion: PhotosCompanion.insert(
          id: id,
          mediaStoreId: mediaId,
          displayName: '$id.jpg',
          relativePath: const Value('Pictures/Anime/'),
          fileHash: const Value('hash_normal_new'),
          dateModified: tNew,
          updatedAt: tNew,
        ),
      );
    }

    // 较旧的普通照片重复组
    for (final (id, mediaId) in [('o1', 'mo1'), ('o2', 'mo2')]) {
      await db.upsertScannedPhotoAsUncategorized(
        photoId: id,
        photoCompanion: PhotosCompanion.insert(
          id: id,
          mediaStoreId: mediaId,
          displayName: '$id.jpg',
          relativePath: const Value('Pictures/Anime/'),
          fileHash: const Value('hash_normal_old'),
          dateModified: tOld,
          updatedAt: tOld,
        ),
      );
    }

    // 含截图的重复组（时间居中，但应排在最前面）
    for (final (id, mediaId) in [('s1', 'ms1'), ('s2', 'ms2')]) {
      await db.upsertScannedPhotoAsUncategorized(
        photoId: id,
        photoCompanion: PhotosCompanion.insert(
          id: id,
          mediaStoreId: mediaId,
          displayName: 'Screenshot_$id.png',
          relativePath: const Value('DCIM/Screenshots/'),
          fileHash: const Value('hash_shot_mid'),
          dateModified: tMid,
          updatedAt: tMid,
        ),
      );
    }

    final candidates = await db.getDuplicateCandidates();
    final assignments = PerceptualHash.clusterDuplicates(candidates);
    await db.applyDuplicateAssignments(assignments);

    final groups = await db.getDuplicateGroups();
    expect(groups.length, 3);
    expect(groups[0].hasScreenshotOrText, isTrue);
    expect(groups[1].photos.first.dateModified.millisecondsSinceEpoch, tNew);
    expect(groups[2].photos.first.dateModified.millisecondsSinceEpoch, tOld);
  });

  test('requeuePhotoForAi resets status to pending and updates mediaStoreId',
      () async {
    final now = DateTime(2026, 12, 31).millisecondsSinceEpoch;
    await db.upsertScannedPhotoAsUncategorized(
      photoId: 'rq1',
      photoCompanion: PhotosCompanion.insert(
        id: 'rq1',
        mediaStoreId: 'old_media_id',
        displayName: 'cat.jpg',
        dateModified: now,
        updatedAt: now,
      ),
    );
    await db.saveClassificationResult(
      photoId: 'rq1',
      categoryId: SystemCategories.uncategorized,
      confidence: 0.9,
      suggestedName: '猫猫',
      reason: '测试',
      tags: ['猫'],
      ruleSetHash: 'h1',
      modelName: 'qwen3.8-flash',
    );
    expect(await db.getUncategorizedPendingPhotos(), isEmpty);

    await db.requeuePhotoForAi('rq1');
    final pending = await db.getUncategorizedPendingPhotos();
    expect(pending.map((p) => p.id), contains('rq1'));

    await db.updatePhotoLocationAfterPhysicalOp(
      photoId: 'rq1',
      newPath: '/storage/emulated/0/Pictures/Sorted/猫猫/new_cat.jpg',
      newRelativePath: 'Pictures/Sorted/猫猫',
      newDisplayName: 'new_cat.jpg',
      newMediaStoreId: 'new_media_id_999',
    );
    final updated = await db.getPhotoDetail('rq1');
    expect(updated?.mediaStoreId, 'new_media_id_999');
    expect(updated?.displayName, 'new_cat.jpg');
  });

  test('move ledger inserts and marks reverted', () async {
    final now = DateTime(2026, 12, 31).millisecondsSinceEpoch;
    await db.upsertScannedPhotoAsUncategorized(
      photoId: 'mv1',
      photoCompanion: PhotosCompanion.insert(
        id: 'mv1',
        mediaStoreId: 'm_mv1',
        displayName: 'IMG.jpg',
        dateModified: now,
        updatedAt: now,
      ),
    );
    await db.insertMoveLedgerEntries([
      MoveLedgerCompanion.insert(
        id: 'l1',
        batchId: 'b1',
        photoId: 'mv1',
        actionType: PhysicalActionType.moveAndRename,
        srcPath: '/storage/DCIM/IMG.jpg',
        dstPath: '/storage/Pictures/Sorted/猫猫/20261231_猫猫_打盹.jpg',
        originalMtime: now,
        movedAt: now,
      ),
    ]);
    final items = await db.getMoveLedgerItems();
    expect(items.length, 1);
    expect(items.first.isReverted, isFalse);

    await db.markLedgerReverted(['l1']);
    final after = await db.getMoveLedgerItems();
    expect(after.first.isReverted, isTrue);
  });

  test('FTS5 trigram handles 3+ char Chinese and LIKE fallback handles 1-2 char queries', () async {
    await db.upsertCategory(
      CategoryRuleModel(
        id: 'cat-receipt',
        name: '票据账单',
        description: '火车票、外卖小票',
        priority: 1,
        colorValue: 0xFF3B5BFF,
        sortOrder: 1,
        updatedAt: DateTime(2026, 12, 31),
      ),
    );

    await db.upsertPhoto(
      PhotosCompanion.insert(
        id: 'p1',
        mediaStoreId: 'm1',
        displayName: 'IMG_1001.jpg',
        dateModified: DateTime(2026, 12, 31).millisecondsSinceEpoch,
        updatedAt: DateTime(2026, 12, 31).millisecondsSinceEpoch,
      ),
    );
    await db.savePhotoOcrAndSensitive(
      photoId: 'p1',
      fileHash: 'h1',
      ocrText: '北京南站 二等座 复兴号高铁票 553元',
      isSensitive: false,
      hitReason: '',
    );
    await db.saveClassificationResult(
      photoId: 'p1',
      categoryId: 'cat-receipt',
      confidence: 0.94,
      suggestedName: '年底出差高铁票',
      reason: '包含车站与车次信息',
      tags: ['交通', '出差', '报销'],
      ruleSetHash: 'hash1',
      modelName: 'qwen3.5-flash',
    );

    expect((await db.searchPhotos('复兴号高铁')).length, 1);
    expect((await db.searchPhotos('报销')).length, 1);
    expect((await db.searchPhotos('南站 高铁票')).length, 1);
    expect(await db.searchPhotos('海边日落'), isEmpty);
  });

  test('rule rerun skips manual overrides and sensitive photos', () async {
    await db.upsertCategory(
      CategoryRuleModel(
        id: 'cat-1',
        name: '分类A',
        description: '测试规则',
        priority: 1,
        colorValue: 0xFF3B5BFF,
        sortOrder: 1,
        updatedAt: DateTime(2026, 12, 31),
      ),
    );

    final now = DateTime(2026, 12, 31).millisecondsSinceEpoch;
    for (final id in ['auto_high', 'auto_low', 'manual', 'sensitive']) {
      await db.upsertPhoto(
        PhotosCompanion.insert(
          id: id,
          mediaStoreId: 'm_$id',
          displayName: '$id.jpg',
          dateModified: now,
          updatedAt: now,
        ),
      );
    }

    await db.saveClassificationResult(
      photoId: 'auto_high',
      categoryId: 'cat-1',
      confidence: 0.95,
      suggestedName: '自动高置信',
      reason: 'ok',
      tags: const [],
      ruleSetHash: 'r1',
      modelName: 'qwen3.5-flash',
    );
    await db.saveClassificationResult(
      photoId: 'auto_low',
      categoryId: 'cat-1',
      confidence: 0.55,
      suggestedName: '自动低置信',
      reason: 'low',
      tags: const [],
      ruleSetHash: 'r1',
      modelName: 'qwen3.5-flash',
    );
    await db.manualOverrideCategory(photoIds: ['manual'], categoryId: 'cat-1');
    await db.savePhotoOcrAndSensitive(
      photoId: 'sensitive',
      fileHash: 'hs',
      ocrText: '敏感',
      isSensitive: true,
      hitReason: '自定义敏感词',
    );

    expect(
      await db.applyRuleRerunScope(
        scope: RuleRerunScope.uncategorizedAndLowConfidence,
        confidenceThreshold: 0.65,
      ),
      1,
    );
    expect(
      await db.applyRuleRerunScope(
        scope: RuleRerunScope.allExceptManual,
        confidenceThreshold: 0.65,
      ),
      1,
    );
    final pending = await db.getUncategorizedPendingPhotos();
    expect(pending.map((e) => e.id).toSet(), {'auto_high', 'auto_low'});
  });

  test('Drift v3 supports pinned ordering, custom cover, and top tags',
      () async {
    await db.upsertCategory(
      CategoryRuleModel(
        id: 'cat-a',
        name: 'A类',
        description: 'a',
        priority: 1,
        colorValue: 0xFF3B5BFF,
        sortOrder: 1,
        updatedAt: DateTime(2026, 12, 31),
      ),
    );
    await db.upsertCategory(
      CategoryRuleModel(
        id: 'cat-b',
        name: 'B类',
        description: 'b',
        priority: 2,
        colorValue: 0xFF7C3AED,
        sortOrder: 2,
        updatedAt: DateTime(2026, 12, 31),
      ),
    );

    await db.setCategoryPinned('cat-b', true);
    await db.setCategoryCover('cat-b', 'cover_custom_99');

    final cats = await db.getAllCategories(includeSystem: false);
    expect(cats.map((e) => e.id).toList(), ['cat-b', 'cat-a']);
    final summaries = await db.getCategorySummaries(includeSystem: false);
    expect(summaries.first.coverMediaStoreId, 'cover_custom_99');

    final tOld = DateTime(2026, 12, 1).millisecondsSinceEpoch;
    final tNew = DateTime(2026, 12, 30).millisecondsSinceEpoch;
    await db.upsertPhoto(
      PhotosCompanion.insert(
        id: 'p_old',
        mediaStoreId: 'ms_old',
        displayName: 'old.jpg',
        relativePath: const Value('Pictures/Screenshots/'),
        width: const Value(1080),
        height: const Value(2340),
        dateTaken: Value(tOld),
        dateModified: tOld,
        updatedAt: tOld,
      ),
    );
    await db.upsertPhoto(
      PhotosCompanion.insert(
        id: 'p_new',
        mediaStoreId: 'ms_new',
        displayName: 'new.gif',
        mimeType: const Value('image/gif'),
        width: const Value(1920),
        height: const Value(1080),
        dateTaken: Value(tNew),
        dateModified: tNew,
        updatedAt: tNew,
      ),
    );
    await db.savePhotoOcrAndSensitive(
      photoId: 'p_old',
      fileHash: 'ho',
      ocrText: '发票 123',
      isSensitive: false,
      hitReason: '',
    );
    await db.saveClassificationResult(
      photoId: 'p_old',
      categoryId: 'cat-b',
      confidence: 0.9,
      suggestedName: '截图发票',
      reason: 'ok',
      tags: ['票据', '猫猫'],
      ruleSetHash: 'r',
      modelName: 'qwen3.5-flash',
    );
    await db.saveClassificationResult(
      photoId: 'p_new',
      categoryId: 'cat-b',
      confidence: 0.9,
      suggestedName: '横屏动图',
      reason: 'ok',
      tags: ['猫猫'],
      ruleSetHash: 'r',
      modelName: 'qwen3.5-flash',
    );

    final all = await db.getAllIndexedPhotos();
    expect(all.map((e) => e.photoId).toList(), ['p_new', 'p_old']);

    final topTags = await db.getTopTags(limit: 5);
    expect(topTags.first, '猫猫');

    final ocrHits = await db.searchPhotosAdvanced(
      const PhotoSearchFilter(hasOcrOnly: true, mediaKind: 'screenshot'),
    );
    expect(ocrHits.map((e) => e.photoId).toList(), ['p_old']);

    final gifHits = await db.searchPhotosAdvanced(
      const PhotoSearchFilter(mediaKind: 'gif', orientation: 'landscape'),
    );
    expect(gifHits.map((e) => e.photoId).toList(), ['p_new']);
  });

  test(
      'heals orphan photos idempotently on beforeOpen and falls back via LEFT JOIN',
      () async {
    final now = DateTime(2027, 1, 1).millisecondsSinceEpoch;
    final tempDir = await Directory.systemTemp.createTemp('starfolio_orphan_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });
    final dbFile = File('${tempDir.path}/orphan_test.sqlite');
    final fileDb = AppDatabase(NativeDatabase(dbFile));

    // 模拟历史版本遗留的 5 条无 classifications 记录的孤儿照片
    for (final entry in const [
      ('o_pending', 'pending'),
      ('o_classified', 'classified'),
      ('o_missing', 'missing'),
      ('o_excluded', 'excluded'),
      ('o_sensitive', 'sensitive'),
    ]) {
      await fileDb.upsertPhoto(
        PhotosCompanion.insert(
          id: entry.$1,
          mediaStoreId: 'ms_${entry.$1}',
          displayName: '${entry.$1}.jpg',
          status: Value(entry.$2),
          dateModified: now,
          updatedAt: now,
        ),
      );
    }

    // 自愈前：LEFT JOIN 兜底查询与汇总仅包含 pending 与 classified 共 2 张
    final beforeSummaries = await fileDb.getCategorySummaries();
    final beforeUncatSummary = beforeSummaries
        .firstWhere((e) => e.category.id == SystemCategories.uncategorized);
    expect(beforeUncatSummary.photoCount, 2);
    expect(beforeUncatSummary.coverMediaStoreId, isNotNull);

    final beforeUncatPhotos =
        await fileDb.getPhotosByCategory(SystemCategories.uncategorized);
    expect(
      beforeUncatPhotos.map((e) => e.photoId).toSet(),
      {'o_pending', 'o_classified'},
    );
    expect(
      beforeUncatPhotos.every(
        (e) =>
            e.categoryId == SystemCategories.uncategorized &&
            e.categoryName == SystemCategories.uncategorizedName,
      ),
      isTrue,
    );

    // 关闭后重开触发 beforeOpen 幂等自愈
    await fileDb.close();
    final reopened = AppDatabase(NativeDatabase(dbFile));
    addTearDown(reopened.close);

    final healedRows = await reopened.customSelect(
      'SELECT photo_id, category_id FROM classifications ORDER BY photo_id',
    ).get();
    expect(healedRows.length, 2);
    expect(
      healedRows.map((r) => r.read<String>('photo_id')).toSet(),
      {'o_pending', 'o_classified'},
    );
    expect(
      healedRows.every(
        (r) =>
            r.read<String>('category_id') == SystemCategories.uncategorized,
      ),
      isTrue,
    );

    // 重复执行幂等自愈仍保持恰好 2 条记录
    await reopened.healOrphanClassifications();
    final afterRepeat = await reopened.customSelect(
      'SELECT COUNT(*) AS cnt FROM classifications',
    ).getSingle();
    expect(afterRepeat.read<int>('cnt'), 2);
  });

  test('Drift v4 migrates idempotently from v3 and keeps only 3 built-in system categories',
      () async {
    final tempDir = await Directory.systemTemp.createTemp('starfolio_v3_mig_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });
    final dbPath = p.join(tempDir.path, 'legacy_v3.sqlite');
    final migrated = AppDatabase(
      NativeDatabase(
        File(dbPath),
        setup: (raw) {
          raw.execute('''
            CREATE TABLE photos (
              id TEXT NOT NULL PRIMARY KEY,
              media_store_id TEXT NOT NULL UNIQUE,
              content_uri TEXT NOT NULL DEFAULT '',
              relative_path TEXT NOT NULL DEFAULT '',
              display_name TEXT NOT NULL,
              file_hash TEXT NOT NULL DEFAULT '',
              perceptual_hash TEXT NOT NULL DEFAULT '',
              duplicate_group_id TEXT NULL,
              duplicate_kind TEXT NOT NULL DEFAULT '',
              duplicate_ignored INTEGER NOT NULL DEFAULT 0,
              file_size INTEGER NOT NULL DEFAULT 0,
              date_taken INTEGER NULL,
              date_modified INTEGER NOT NULL,
              width INTEGER NOT NULL DEFAULT 0,
              height INTEGER NOT NULL DEFAULT 0,
              mime_type TEXT NOT NULL DEFAULT 'image/jpeg',
              ocr_text TEXT NOT NULL DEFAULT '',
              privacy_flag INTEGER NOT NULL DEFAULT 0,
              privacy_hit_reason TEXT NOT NULL DEFAULT '',
              status TEXT NOT NULL DEFAULT 'pending',
              error_message TEXT NULL,
              updated_at INTEGER NOT NULL
            );
            CREATE TABLE categories (
              id TEXT NOT NULL PRIMARY KEY,
              name TEXT NOT NULL,
              description TEXT NOT NULL DEFAULT '',
              negative_hint TEXT NOT NULL DEFAULT '',
              priority INTEGER NOT NULL DEFAULT 100,
              reference_images_json TEXT NOT NULL DEFAULT '[]',
              visual_anchor_summary TEXT NOT NULL DEFAULT '',
              target_folder TEXT NOT NULL DEFAULT '',
              color_value INTEGER NOT NULL,
              enabled INTEGER NOT NULL DEFAULT 1,
              is_system INTEGER NOT NULL DEFAULT 0,
              pinned INTEGER NOT NULL DEFAULT 0,
              cover_media_store_id TEXT NOT NULL DEFAULT '',
              sort_order INTEGER NOT NULL DEFAULT 0,
              updated_at INTEGER NOT NULL
            );
            CREATE TABLE classifications (
              photo_id TEXT NOT NULL PRIMARY KEY REFERENCES photos(id) ON DELETE CASCADE,
              category_id TEXT NOT NULL REFERENCES categories(id),
              confidence REAL NOT NULL DEFAULT 0.0,
              secondary_category_id TEXT NULL,
              suggested_name TEXT NOT NULL DEFAULT '',
              reason TEXT NOT NULL DEFAULT '',
              tags_json TEXT NOT NULL DEFAULT '[]',
              is_manual_override INTEGER NOT NULL DEFAULT 0,
              rule_set_hash TEXT NOT NULL DEFAULT '',
              model_name TEXT NOT NULL DEFAULT '',
              prompt_tokens INTEGER NOT NULL DEFAULT 0,
              completion_tokens INTEGER NOT NULL DEFAULT 0,
              updated_at INTEGER NOT NULL
            );
            CREATE TABLE move_ledger (
              id TEXT NOT NULL PRIMARY KEY,
              batch_id TEXT NOT NULL,
              photo_id TEXT NOT NULL REFERENCES photos(id) ON DELETE CASCADE,
              action_type TEXT NOT NULL,
              src_path TEXT NOT NULL,
              dst_path TEXT NOT NULL,
              original_mtime INTEGER NOT NULL,
              moved_at INTEGER NOT NULL,
              reverted_at INTEGER NULL
            );
            CREATE VIRTUAL TABLE photos_fts USING fts5(
              photo_id UNINDEXED,
              suggested_name,
              tags,
              ocr_text,
              reason,
              display_name,
              tokenize='trigram'
            );
            INSERT INTO photos (id, media_store_id, display_name, date_modified, updated_at)
            VALUES ('legacy_1', 'ms_legacy_1', 'legacy.jpg', 1700000000000, 1700000000000);
            PRAGMA user_version = 3;
          ''');
        },
      ),
    );
    addTearDown(migrated.close);

    final cats = await migrated.getAllCategories(includeSystem: true);
    expect(cats.map((e) => e.id).toSet(), {
      SystemCategories.uncategorized,
      SystemCategories.duplicates,
      SystemCategories.excluded,
    });
    expect(SystemCategories.trash, '__trash__');
    expect(SystemCategories.videos, '__videos__');
    expect(AppDefaults.defaultVideoFolder, 'Movies/Starfolio');

    final legacy = await migrated.getPhotoDetail('legacy_1');
    expect(legacy, isNotNull);
    expect(legacy!.mediaType, MediaTypes.image);
    expect(legacy.durationMs, 0);
    expect(legacy.deletedAt, isNull);
    expect(legacy.isVideo, isFalse);
    expect(legacy.isTrashed, isFalse);
  });

  test('trash lifecycle filters out normal views/search/AI queue and supports restore & permanent delete',
      () async {
    final now = DateTime(2027, 1, 2).millisecondsSinceEpoch;
    await db.upsertCategory(
      CategoryRuleModel(
        id: 'cat-travel',
        name: '旅行',
        description: '风景照',
        priority: 1,
        colorValue: 0xFF3B5BFF,
        sortOrder: 1,
        updatedAt: DateTime(2027, 1, 2),
      ),
    );

    await db.upsertScannedPhotoAsUncategorized(
      photoId: 'img_active',
      photoCompanion: PhotosCompanion.insert(
        id: 'img_active',
        mediaStoreId: 'ms_img_active',
        displayName: 'kyoto_keep.jpg',
        dateModified: now,
        updatedAt: now,
      ),
    );
    await db.upsertScannedPhotoAsUncategorized(
      photoId: 'img_trash',
      photoCompanion: PhotosCompanion.insert(
        id: 'img_trash',
        mediaStoreId: 'ms_img_trash',
        displayName: 'kyoto_trash.jpg',
        fileHash: const Value('dup_hash_t'),
        dateModified: now + 1000,
        updatedAt: now + 1000,
      ),
    );
    await db.saveClassificationResult(
      photoId: 'img_trash',
      categoryId: 'cat-travel',
      confidence: 0.92,
      suggestedName: '京都红叶',
      reason: '风景',
      tags: ['京都', '红叶'],
      ruleSetHash: 'r1',
      modelName: 'qwen3.5-flash',
    );
    await db.upsertScannedVideo(
      photoId: 'vid_trash',
      photoCompanion: PhotosCompanion.insert(
        id: 'vid_trash',
        mediaStoreId: 'ms_vid_trash',
        displayName: 'clip_trash.mp4',
        mimeType: const Value('video/mp4'),
        mediaType: const Value(MediaTypes.video),
        durationMs: const Value(12000),
        status: const Value(PhotoStatus.video),
        dateModified: now + 2000,
        updatedAt: now + 2000,
      ),
    );

    // 移入回收站
    final trashedCount = await db.movePhotosToTrash(['img_trash', 'vid_trash']);
    expect(trashedCount, 2);

    // 回收站包含图片和视频
    final trashList = await db.getTrashPhotos();
    expect(trashList.map((e) => e.photoId).toSet(), {'img_trash', 'vid_trash'});
    expect(trashList.every((e) => e.isTrashed), isTrue);
    expect(
      (await db.getPhotosByCategory(SystemCategories.trash))
          .map((e) => e.photoId)
          .toSet(),
      {'img_trash', 'vid_trash'},
    );

    // 常规相册、全部照片、搜索、视频相册、待归类队列均排除已回收项
    expect(
      (await db.getAllIndexedPhotos()).map((e) => e.photoId).toList(),
      ['img_active'],
    );
    expect(await db.getPhotosByCategory('cat-travel'), isEmpty);
    expect(await db.searchPhotos('京都红叶'), isEmpty);
    expect(await db.getVideoPhotos(), isEmpty);

    // 扫描快照保留 deletedAt，防止增量扫描复活已回收项
    final scanIndex = await db.getPhotoScanIndex();
    expect(scanIndex['ms_img_trash']?.isTrashed, isTrue);
    expect(scanIndex['ms_vid_trash']?.isTrashed, isTrue);

    final statsTrashed = await db.getLibraryStats();
    expect(statsTrashed.totalPhotos, 1);
    expect(statsTrashed.videoCount, 0);
    expect(statsTrashed.trashCount, 2);

    // 恢复回收站
    final restored = await db.restorePhotosFromTrash(['img_trash', 'vid_trash']);
    expect(restored, 2);
    expect(await db.getTrashPhotos(), isEmpty);
    expect((await db.getPhotosByCategory('cat-travel')).length, 1);
    expect((await db.getVideoPhotos()).length, 1);
    expect((await db.getLibraryStats()).trashCount, 0);
    expect((await db.getLibraryStats()).videoCount, 1);

    // 彻底删除
    await db.movePhotosToTrash(['img_trash']);
    final deleted = await db.permanentlyDeletePhotos(['img_trash']);
    expect(deleted, 1);
    expect(await db.getPhotoDetail('img_trash'), isNull);
    expect(await db.searchPhotos('京都红叶'), isEmpty);
  });

  test('videos stay completely isolated from AI queue, duplicate candidates, and orphan healing',
      () async {
    final now = DateTime(2027, 1, 2).millisecondsSinceEpoch;
    await db.upsertScannedVideo(
      photoId: 'v1',
      photoCompanion: PhotosCompanion.insert(
        id: 'v1',
        mediaStoreId: 'ms_v1',
        displayName: 'vlog_tokyo.mp4',
        relativePath: const Value('DCIM/Camera'),
        fileSize: const Value(5000000),
        width: const Value(1920),
        height: const Value(1080),
        mimeType: const Value('video/mp4'),
        mediaType: const Value(MediaTypes.video),
        durationMs: const Value(45000),
        status: const Value(PhotoStatus.video),
        dateModified: now,
        updatedAt: now,
      ),
    );
    await db.upsertScannedVideo(
      photoId: 'v2',
      photoCompanion: PhotosCompanion.insert(
        id: 'v2',
        mediaStoreId: 'ms_v2',
        displayName: 'vertical_clip.mp4',
        relativePath: const Value('Movies/Starfolio'),
        fileSize: const Value(12000000),
        width: const Value(1080),
        height: const Value(1920),
        mimeType: const Value('video/mp4'),
        mediaType: const Value(MediaTypes.video),
        durationMs: const Value(9000),
        status: const Value(PhotoStatus.video),
        dateModified: now + 5000,
        updatedAt: now + 5000,
      ),
    );

    // 幂等自愈不会给视频补写 classifications 行
    await db.healOrphanClassifications();
    final clsRows = await db.customSelect('SELECT * FROM classifications').get();
    expect(clsRows, isEmpty);

    // 视频不会进入待归类 AI 队列、全部照片、搜索或去重候选
    expect(await db.getUncategorizedPendingPhotos(), isEmpty);
    expect(await db.countPendingPhotos(), 0);
    expect(await db.getAllIndexedPhotos(), isEmpty);
    expect(await db.getPhotosByCategory(SystemCategories.uncategorized), isEmpty);
    expect(await db.getDuplicateCandidates(), isEmpty);
    expect(await db.searchPhotos('tokyo'), isEmpty);

    // 虚拟视频相册查询、排序与筛选正常
    final videosNewest = await db.getVideoPhotos();
    expect(videosNewest.map((e) => e.photoId).toList(), ['v2', 'v1']);
    expect(videosNewest.first.isVideo, isTrue);
    expect(videosNewest.first.durationMs, 9000);

    final videosLargest = await db.getVideoPhotos(
      sortOrder: PhotoSortOrder.largestFirst,
    );
    expect(videosLargest.map((e) => e.photoId).toList(), ['v2', 'v1']);

    final videosFiltered = await db.getVideoPhotos(
      filter: const PhotoSearchFilter(query: 'tokyo', orientation: 'landscape'),
    );
    expect(videosFiltered.map((e) => e.photoId).toList(), ['v1']);

    final stats = await db.getLibraryStats();
    expect(stats.totalPhotos, 0);
    expect(stats.videoCount, 2);
  });

  test('clearDuplicateIgnoring restores ignored duplicate groups for global recalculate',
      () async {
    final now = DateTime(2027, 1, 2).millisecondsSinceEpoch;
    for (final id in ['g1', 'g2', 't1', 't2']) {
      await db.upsertScannedPhotoAsUncategorized(
        photoId: id,
        photoCompanion: PhotosCompanion.insert(
          id: id,
          mediaStoreId: 'ms_$id',
          displayName: '$id.jpg',
          fileHash: Value(id.startsWith('g') ? 'same_hash_g' : 'same_hash_t'),
          perceptualHash: Value(
            id.startsWith('g') ? '1111111111111111' : '2222222222222222',
          ),
          dateModified: now,
          updatedAt: now,
        ),
      );
    }

    // 把 t1 移入回收站，验证全局重算不会把回收站图重新拉回重复组
    await db.movePhotosToTrash(['t1']);

    var assignments =
        PerceptualHash.clusterDuplicates(await db.getDuplicateCandidates());
    await db.applyDuplicateAssignments(assignments);
    final initialGroups = await db.getDuplicateGroups();
    expect(initialGroups.length, 1);
    expect(initialGroups.first.photos.map((e) => e.photoId).toSet(), {'g1', 'g2'});

    // 忽略该重复组
    await db.ignoreDuplicateGroup(initialGroups.first.groupId);
    expect(await db.getDuplicateGroups(), isEmpty);
    expect(
      (await db.getDuplicateCandidates()).map((e) => e.photoId).toSet(),
      {'t2'},
    );

    // 全局重算：清除忽略标记并重新聚类
    final resetCount = await db.clearDuplicateIgnoring();
    expect(resetCount, 2);

    assignments =
        PerceptualHash.clusterDuplicates(await db.getDuplicateCandidates());
    await db.applyDuplicateAssignments(assignments);
    final restoredGroups = await db.getDuplicateGroups();
    expect(restoredGroups.length, 1);
    expect(restoredGroups.first.photos.map((e) => e.photoId).toSet(), {'g1', 'g2'});
  });

  test('PhysicalOrganizerService renames photo/video preserving extension and moves videos only to Movies/Starfolio',
      () async {
    final tempRoot = await Directory.systemTemp.createTemp('starfolio_phys_');
    addTearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    final cameraDir = Directory(p.join(tempRoot.path, 'DCIM', 'Camera'))
      ..createSync(recursive: true);
    final imgFile = File(p.join(cameraDir.path, 'IMG_001.jpg'))
      ..writeAsBytesSync([1, 2, 3, 4]);
    final vidFile = File(p.join(cameraDir.path, 'VID_001.MP4'))
      ..writeAsBytesSync([5, 6, 7, 8]);

    final now = DateTime(2027, 1, 2).millisecondsSinceEpoch;
    await db.upsertScannedPhotoAsUncategorized(
      photoId: 'phys_img',
      photoCompanion: PhotosCompanion.insert(
        id: 'phys_img',
        mediaStoreId: 'ms_phys_img',
        contentUri: Value(imgFile.path),
        relativePath: const Value('DCIM/Camera'),
        displayName: 'IMG_001.jpg',
        dateModified: now,
        updatedAt: now,
      ),
    );
    await db.upsertScannedVideo(
      photoId: 'phys_vid',
      photoCompanion: PhotosCompanion.insert(
        id: 'phys_vid',
        mediaStoreId: 'ms_phys_vid',
        contentUri: Value(vidFile.path),
        relativePath: const Value('DCIM/Camera'),
        displayName: 'VID_001.MP4',
        mimeType: const Value('video/mp4'),
        mediaType: const Value(MediaTypes.video),
        durationMs: const Value(15000),
        status: const Value(PhotoStatus.video),
        dateModified: now,
        updatedAt: now,
      ),
    );

    final fakeNative = _FakeNativeFileOpsService(
      storageRoot: tempRoot.path,
      allFilesAccess: false,
    );
    final organizer = PhysicalOrganizerService(db, fakeNative);

    // 1. 无权限时拒绝执行并提示权限
    final imgItem = (await db.getPhotoDetail('phys_img'))!;
    final noPermRes = await organizer.renamePhotoOrVideo(
      item: imgItem,
      newStemName: '海边夕阳',
    );
    expect(noPermRes.succeeded, 0);
    expect(noPermRes.needsAllFilesPermission, isTrue);

    // 2. 授权后重命名图片（清洗非法字符并保留 .jpg）
    fakeNative.allFilesAccess = true;
    final renameImgRes = await organizer.renamePhotoOrVideo(
      item: imgItem,
      newStemName: '海边:夕阳/2027',
    );
    expect(renameImgRes.succeeded, 1);
    expect(renameImgRes.updatedDisplayName, '海边_夕阳_2027.jpg');
    final renamedImg = (await db.getPhotoDetail('phys_img'))!;
    expect(renamedImg.displayName, '海边_夕阳_2027.jpg');
    expect(renamedImg.mediaStoreId, startsWith('new_ms_phys_img'));

    // 3. 重命名视频（保留原扩展名 .MP4，且不重复叠加）
    final vidItem = (await db.getPhotoDetail('phys_vid'))!;
    final renameVidRes = await organizer.renamePhotoOrVideo(
      item: vidItem,
      newStemName: '京都 Vlog.mp4',
    );
    expect(renameVidRes.succeeded, 1);
    expect(renameVidRes.updatedDisplayName, '京都 Vlog.MP4');

    // 4. 移动视频仅允许进入 <storage>/Movies/Starfolio，且拒绝非视频
    final updatedVid = (await db.getPhotoDetail('phys_vid'))!;
    final moveRes = await organizer.moveVideosToAppFolder(
      videos: [updatedVid, renamedImg],
    );
    expect(moveRes.succeeded, 1);
    expect(moveRes.failed, 1);

    final movedVid = (await db.getPhotoDetail('phys_vid'))!;
    expect(movedVid.relativePath, AppDefaults.defaultVideoFolder);
    expect(
      movedVid.contentUri.replaceAll('\\', '/'),
      endsWith('/${AppDefaults.defaultVideoFolder}/京都 Vlog.MP4'),
    );

    final ledger = await db.getMoveLedgerItems();
    expect(ledger.length, 3);
    expect(
      ledger.where((e) => e.actionType == PhysicalActionType.rename).length,
      2,
    );
    expect(
      ledger.where((e) => e.actionType == PhysicalActionType.move).length,
      1,
    );
  });

  test('getDailyUsageBreakdown aggregates AI classification tokens by local day',
      () async {
    await db.upsertCategory(
      CategoryRuleModel(
        id: 'cat-daily',
        name: '日常',
        description: 'daily',
        priority: 1,
        colorValue: 0xFF3B5BFF,
        sortOrder: 1,
        updatedAt: DateTime.now(),
      ),
    );
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    for (final id in ['d1', 'd2']) {
      await db.upsertPhoto(
        PhotosCompanion.insert(
          id: id,
          mediaStoreId: 'ms_$id',
          displayName: '$id.jpg',
          dateModified: nowMs,
          updatedAt: nowMs,
        ),
      );
      await db.saveClassificationResult(
        photoId: id,
        categoryId: 'cat-daily',
        confidence: 0.9,
        suggestedName: '测试$id',
        reason: 'ok',
        tags: const [],
        ruleSetHash: 'h1',
        modelName: 'qwen3.8-flash',
        promptTokens: 600,
        completionTokens: 100,
      );
    }

    final daily = await db.getDailyUsageBreakdown(maxDays: 7);
    expect(daily.length, 1);
    expect(daily.first.dateKey, AppSettings.formatDateKey(DateTime.now()));
    expect(daily.first.calls, 2);
    expect(daily.first.totalTokens, 1400);
    expect(daily.first.estimatedCostCny, greaterThan(0));
  });

  test('Drift v5 supports favorite toggling, batch updates, and virtual album',
      () async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await db.upsertPhoto(
      PhotosCompanion.insert(
        id: 'fav_img',
        mediaStoreId: 'ms_fav_img',
        displayName: 'fav_img.jpg',
        dateModified: nowMs,
        updatedAt: nowMs,
      ),
    );
    await db.upsertPhoto(
      PhotosCompanion.insert(
        id: 'fav_vid',
        mediaStoreId: 'ms_fav_vid',
        displayName: 'fav_vid.mp4',
        mediaType: const Value(MediaTypes.video),
        durationMs: const Value(5000),
        dateModified: nowMs,
        updatedAt: nowMs,
      ),
    );
    await db.upsertPhoto(
      PhotosCompanion.insert(
        id: 'fav_trashed',
        mediaStoreId: 'ms_fav_trashed',
        displayName: 'fav_trashed.jpg',
        dateModified: nowMs,
        updatedAt: nowMs,
      ),
    );

    // 批量收藏图片、视频与稍后进回收站的图
    await db.setPhotosFavoriteBatch(['fav_img', 'fav_vid', 'fav_trashed'], true);
    await db.movePhotosToTrash(['fav_trashed']);

    final favs = await db.getFavoritePhotos();
    expect(favs.map((e) => e.photoId).toSet(), {'fav_img', 'fav_vid'});
    final stats = await db.getLibraryStats();
    expect(stats.favoriteCount, 2);

    // 单张取消收藏
    await db.setPhotoFavorite('fav_img', false);
    final afterUnfav = await db.getFavoritePhotos();
    expect(afterUnfav.map((e) => e.photoId).toList(), ['fav_vid']);
    final afterStats = await db.getLibraryStats();
    expect(afterStats.favoriteCount, 1);
  });
}
