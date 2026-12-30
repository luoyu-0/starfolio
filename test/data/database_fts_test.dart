import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:starfolio/core/constants/system_categories.dart';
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

  test('seeds only built-in system categories with zero hardcoded business categories', () async {
    final custom = await db.getAllCategories(includeSystem: false);
    final all = await db.getAllCategories(includeSystem: true);
    expect(custom, isEmpty);
    expect(all.map((e) => e.id).toSet(), {
      SystemCategories.uncategorized,
      SystemCategories.excluded,
    });
  });

  test('FTS5 trigram handles 3+ char Chinese and LIKE fallback handles 1-2 char queries', () async {
    await db.upsertCategory(
      CategoryRuleModel(
        id: 'cat-receipt',
        name: '票据账单',
        description: '火车票、外卖小票',
        priority: 1,
        colorValue: 0xFF4F46E5,
        sortOrder: 1,
        updatedAt: DateTime(2026, 12, 30),
      ),
    );

    await db.upsertPhoto(
      PhotosCompanion.insert(
        id: 'p1',
        mediaStoreId: 'm1',
        displayName: 'IMG_1001.jpg',
        dateModified: DateTime(2026, 12, 30).millisecondsSinceEpoch,
        updatedAt: DateTime(2026, 12, 30).millisecondsSinceEpoch,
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

    // >= 3 字走 FTS5 trigram
    final hitLong = await db.searchPhotos('复兴号高铁');
    expect(hitLong.length, 1);
    expect(hitLong.first.photoId, 'p1');

    // 1~2 字走 LIKE 兜底
    final hitShort = await db.searchPhotos('报销');
    expect(hitShort.length, 1);
    expect(hitShort.first.photoId, 'p1');

    // 混合短词 + 长词
    final hitMixed = await db.searchPhotos('南站 高铁票');
    expect(hitMixed.length, 1);

    // 不命中
    final miss = await db.searchPhotos('海边日落');
    expect(miss, isEmpty);
  });

  test('rule rerun skips manual overrides and sensitive photos', () async {
    await db.upsertCategory(
      CategoryRuleModel(
        id: 'cat-1',
        name: '分类A',
        description: '测试规则',
        priority: 1,
        colorValue: 0xFF4F46E5,
        sortOrder: 1,
        updatedAt: DateTime(2026, 12, 30),
      ),
    );

    final now = DateTime(2026, 12, 30).millisecondsSinceEpoch;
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

    // 档 2：仅低置信度/未分类
    final affectedLow = await db.applyRuleRerunScope(
      scope: RuleRerunScope.uncategorizedAndLowConfidence,
      confidenceThreshold: 0.65,
    );
    expect(affectedLow, 1);

    // 档 3：全量重跑（仍跳过人工覆盖与敏感图）
    final affectedAll = await db.applyRuleRerunScope(
      scope: RuleRerunScope.allExceptManual,
      confidenceThreshold: 0.65,
    );
    expect(affectedAll, 1); // auto_low 已是 pending，仅剩 auto_high 被重置
    final pending = await db.getPendingPhotos();
    expect(pending.map((e) => e.id).toSet(), {'auto_high', 'auto_low'});
  });
}
