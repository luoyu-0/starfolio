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
      modelName: 'qwen3-vl-flash',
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
      modelName: 'qwen3-vl-flash',
    );
    await db.saveClassificationResult(
      photoId: 'auto_low',
      categoryId: 'cat-1',
      confidence: 0.55,
      suggestedName: '自动低置信',
      reason: 'low',
      tags: const [],
      ruleSetHash: 'r1',
      modelName: 'qwen3-vl-flash',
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
}
