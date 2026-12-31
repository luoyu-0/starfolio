import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:starfolio/core/constants/system_categories.dart';
import 'package:starfolio/core/utils/perceptual_hash.dart';
import 'package:starfolio/data/database/app_database.dart';
import 'package:starfolio/data/models/domain_models.dart';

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
}
