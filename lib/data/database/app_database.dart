import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../../core/constants/system_categories.dart';
import '../models/domain_models.dart';
import 'tables.dart';

part 'app_database.g.dart';

@DriftDatabase(tables: [Photos, Categories, Classifications, MoveLedger])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
      : super(executor ?? driftDatabase(name: 'starfolio_db'));

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          await customStatement('''
            CREATE VIRTUAL TABLE IF NOT EXISTS photos_fts USING fts5(
              photo_id UNINDEXED,
              suggested_name,
              tags,
              ocr_text,
              reason,
              display_name,
              tokenize='trigram'
            );
          ''');
          await _seedSystemCategories();
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON');
          await _seedSystemCategories();
        },
      );

  Future<void> _seedSystemCategories() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await into(categories).insert(
      CategoriesCompanion.insert(
        id: SystemCategories.uncategorized,
        name: SystemCategories.uncategorizedName,
        description: const Value('不满足任何自定义规则或置信度低于阈值时自动归入'),
        priority: const Value(9998),
        colorValue: SystemCategories.uncategorizedColor,
        enabled: const Value(true),
        isSystem: const Value(true),
        sortOrder: const Value(9998),
        updatedAt: now,
      ),
      mode: InsertMode.insertOrIgnore,
    );
    await into(categories).insert(
      CategoriesCompanion.insert(
        id: SystemCategories.excluded,
        name: SystemCategories.excludedName,
        description: const Value('用户排除目录或人工排除的照片，严禁上传云端'),
        priority: const Value(9999),
        colorValue: SystemCategories.excludedColor,
        enabled: const Value(true),
        isSystem: const Value(true),
        sortOrder: const Value(9999),
        updatedAt: now,
      ),
      mode: InsertMode.insertOrIgnore,
    );
  }

  // ---------------------------------------------------------------------------
  // Category CRUD & Ordering
  // ---------------------------------------------------------------------------

  CategoryRuleModel _mapCategory(Category row) {
    List<String> refs = const [];
    try {
      final decoded = jsonDecode(row.referenceImagesJson);
      if (decoded is List) {
        refs = decoded.map((e) => e.toString()).toList(growable: false);
      }
    } catch (_) {
      refs = const [];
    }
    return CategoryRuleModel(
      id: row.id,
      name: row.name,
      description: row.description,
      negativeHint: row.negativeHint,
      priority: row.priority,
      referenceImages: refs,
      visualAnchorSummary: row.visualAnchorSummary,
      targetFolder: row.targetFolder,
      colorValue: row.colorValue,
      enabled: row.enabled,
      isSystem: row.isSystem,
      sortOrder: row.sortOrder,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(row.updatedAt),
    );
  }

  Future<List<CategoryRuleModel>> getAllCategories({
    bool includeSystem = false,
  }) async {
    final query = select(categories);
    if (!includeSystem) {
      query.where((tbl) => tbl.isSystem.equals(false));
    }
    query.orderBy([
      (tbl) => OrderingTerm.asc(tbl.isSystem),
      (tbl) => OrderingTerm.asc(tbl.priority),
      (tbl) => OrderingTerm.asc(tbl.sortOrder),
    ]);
    final rows = await query.get();
    return rows.map(_mapCategory).toList(growable: false);
  }

  Stream<List<CategoryRuleModel>> watchCustomCategories() {
    final query = select(categories)
      ..where((tbl) => tbl.isSystem.equals(false))
      ..orderBy([
        (tbl) => OrderingTerm.asc(tbl.priority),
        (tbl) => OrderingTerm.asc(tbl.sortOrder),
      ]);
    return query.watch().map(
          (rows) => rows.map(_mapCategory).toList(growable: false),
        );
  }

  Future<List<CategoryRuleModel>> getEnabledCustomCategories() async {
    final query = select(categories)
      ..where(
        (tbl) => tbl.isSystem.equals(false) & tbl.enabled.equals(true),
      )
      ..orderBy([
        (tbl) => OrderingTerm.asc(tbl.priority),
        (tbl) => OrderingTerm.asc(tbl.sortOrder),
      ]);
    final rows = await query.get();
    return rows.map(_mapCategory).toList(growable: false);
  }

  Future<void> upsertCategory(CategoryRuleModel model) async {
    if (model.isSystem || SystemCategories.isSystemId(model.id)) {
      throw ArgumentError('系统内置兜底分类不允许修改');
    }
    await into(categories).insertOnConflictUpdate(
      CategoriesCompanion.insert(
        id: model.id,
        name: model.name.trim(),
        description: Value(model.description.trim()),
        negativeHint: Value(model.negativeHint.trim()),
        priority: Value(model.priority),
        referenceImagesJson: Value(model.referenceImagesJson),
        visualAnchorSummary: Value(model.visualAnchorSummary.trim()),
        targetFolder: Value(model.targetFolder.trim()),
        colorValue: model.colorValue,
        enabled: Value(model.enabled),
        isSystem: const Value(false),
        sortOrder: Value(model.sortOrder),
        updatedAt: model.updatedAt.millisecondsSinceEpoch,
      ),
    );
  }

  Future<void> reorderCustomCategories(List<String> orderedIds) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await transaction(() async {
      for (var i = 0; i < orderedIds.length; i++) {
        final id = orderedIds[i];
        if (SystemCategories.isSystemId(id)) continue;
        await (update(categories)..where((t) => t.id.equals(id))).write(
          CategoriesCompanion(
            priority: Value(i + 1),
            sortOrder: Value(i + 1),
            updatedAt: Value(now),
          ),
        );
      }
    });
  }

  Future<void> setCategoryEnabled(String id, bool enabled) async {
    if (SystemCategories.isSystemId(id)) return;
    await (update(categories)..where((t) => t.id.equals(id))).write(
      CategoriesCompanion(
        enabled: Value(enabled),
        updatedAt: Value(DateTime.now().millisecondsSinceEpoch),
      ),
    );
  }

  Future<void> deleteCustomCategory(String id) async {
    if (SystemCategories.isSystemId(id)) {
      throw ArgumentError('系统内置兜底分类不可删除');
    }
    await transaction(() async {
      // 删除前将原本属于该分类的照片转移至未分类兜底类。
      await (update(classifications)..where((t) => t.categoryId.equals(id)))
          .write(
        ClassificationsCompanion(
          categoryId: const Value(SystemCategories.uncategorized),
          isManualOverride: const Value(false),
          updatedAt: Value(DateTime.now().millisecondsSinceEpoch),
        ),
      );
      await (update(classifications)
            ..where((t) => t.secondaryCategoryId.equals(id)))
          .write(
        const ClassificationsCompanion(secondaryCategoryId: Value(null)),
      );
      await (delete(categories)..where((t) => t.id.equals(id))).go();
    });
  }

  Future<List<CategorySummary>> getCategorySummaries({
    bool includeSystem = true,
  }) async {
    final allCats = await getAllCategories(includeSystem: includeSystem);
    final result = <CategorySummary>[];
    for (final cat in allCats) {
      if (cat.id == SystemCategories.excluded) {
        final row = await customSelect(
          '''
          SELECT COUNT(*) AS cnt,
                 (SELECT p2.media_store_id
                    FROM photos p2
                   WHERE p2.status IN ('excluded', 'sensitive')
                   ORDER BY p2.date_modified DESC
                   LIMIT 1) AS cover_id
            FROM photos p
           WHERE p.status IN ('excluded', 'sensitive')
          ''',
        ).getSingle();
        result.add(
          CategorySummary(
            category: cat,
            photoCount: row.read<int>('cnt'),
            coverMediaStoreId: row.readNullable<String>('cover_id'),
          ),
        );
      } else {
        final row = await customSelect(
          '''
          SELECT COUNT(*) AS cnt,
                 (SELECT p2.media_store_id
                    FROM classifications c2
                    JOIN photos p2 ON p2.id = c2.photo_id
                   WHERE c2.category_id = ?
                     AND p2.status NOT IN ('missing', 'excluded')
                   ORDER BY p2.date_modified DESC
                   LIMIT 1) AS cover_id
            FROM classifications c
            JOIN photos p ON p.id = c.photo_id
           WHERE c.category_id = ?
             AND p.status NOT IN ('missing', 'excluded')
          ''',
          variables: [Variable.withString(cat.id), Variable.withString(cat.id)],
        ).getSingle();
        result.add(
          CategorySummary(
            category: cat,
            photoCount: row.read<int>('cnt'),
            coverMediaStoreId: row.readNullable<String>('cover_id'),
          ),
        );
      }
    }
    return result;
  }

  // ---------------------------------------------------------------------------
  // Photos Incremental Sync & Classification Persistence
  // ---------------------------------------------------------------------------

  Future<Photo?> getPhotoByMediaStoreId(String mediaStoreId) {
    return (select(photos)..where((t) => t.mediaStoreId.equals(mediaStoreId)))
        .getSingleOrNull();
  }

  Future<void> upsertPhoto(PhotosCompanion companion) async {
    await into(photos).insertOnConflictUpdate(companion);
  }

  Future<void> markMissingPhotosNotIn(Set<String> activeMediaStoreIds) async {
    final existing = await (select(photos)
          ..where((t) => t.status.equals(PhotoStatus.missing).not()))
        .get();
    final now = DateTime.now().millisecondsSinceEpoch;
    await transaction(() async {
      for (final row in existing) {
        if (!activeMediaStoreIds.contains(row.mediaStoreId)) {
          await (update(photos)..where((t) => t.id.equals(row.id))).write(
            PhotosCompanion(
              status: const Value(PhotoStatus.missing),
              updatedAt: Value(now),
            ),
          );
        }
      }
    });
  }

  Future<List<Photo>> getPendingPhotos({int? limit}) async {
    final query = select(photos)
      ..where((t) => t.status.equals(PhotoStatus.pending))
      ..orderBy([(t) => OrderingTerm.desc(t.dateModified)]);
    if (limit != null) {
      query.limit(limit);
    }
    return query.get();
  }

  Future<int> countPendingPhotos() async {
    final row = await customSelect(
      "SELECT COUNT(*) AS cnt FROM photos WHERE status = 'pending'",
    ).getSingle();
    return row.read<int>('cnt');
  }

  /// 按 file_hash 与 rule_set_hash 查找已有分类结果，命中可直接复用避免重复计费。
  Future<Classification?> findReusableClassification({
    required String fileHash,
    required String ruleSetHash,
    required String excludePhotoId,
  }) async {
    if (fileHash.isEmpty) return null;
    final rows = await customSelect(
      '''
      SELECT c.*
        FROM classifications c
        JOIN photos p ON p.id = c.photo_id
       WHERE p.file_hash = ?
         AND c.rule_set_hash = ?
         AND c.photo_id != ?
         AND c.is_manual_override = 0
         AND p.status = 'classified'
       LIMIT 1
      ''',
      variables: [
        Variable.withString(fileHash),
        Variable.withString(ruleSetHash),
        Variable.withString(excludePhotoId),
      ],
    ).get();
    if (rows.isEmpty) return null;
    final r = rows.first;
    return Classification(
      photoId: r.read<String>('photo_id'),
      categoryId: r.read<String>('category_id'),
      confidence: r.read<double>('confidence'),
      secondaryCategoryId: r.readNullable<String>('secondary_category_id'),
      suggestedName: r.read<String>('suggested_name'),
      reason: r.read<String>('reason'),
      tagsJson: r.read<String>('tags_json'),
      isManualOverride: r.read<int>('is_manual_override') != 0,
      ruleSetHash: r.read<String>('rule_set_hash'),
      modelName: r.read<String>('model_name'),
      promptTokens: r.read<int>('prompt_tokens'),
      completionTokens: r.read<int>('completion_tokens'),
      updatedAt: r.read<int>('updated_at'),
    );
  }

  Future<void> savePhotoOcrAndSensitive({
    required String photoId,
    required String fileHash,
    required String ocrText,
    required bool isSensitive,
    required String hitReason,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await transaction(() async {
      await (update(photos)..where((t) => t.id.equals(photoId))).write(
        PhotosCompanion(
          fileHash: Value(fileHash),
          ocrText: Value(ocrText),
          privacyFlag: Value(isSensitive),
          privacyHitReason: Value(hitReason),
          status: Value(isSensitive ? PhotoStatus.sensitive : PhotoStatus.pending),
          errorMessage: const Value(null),
          updatedAt: Value(now),
        ),
      );
      if (isSensitive) {
        await into(classifications).insertOnConflictUpdate(
          ClassificationsCompanion.insert(
            photoId: photoId,
            categoryId: SystemCategories.uncategorized,
            confidence: const Value(0.0),
            suggestedName: const Value('本地敏感·待人工确认'),
            reason: Value('隐私规则拦截：$hitReason（未上传云端）'),
            tagsJson: Value(jsonEncode(['隐私拦截', hitReason])),
            isManualOverride: const Value(false),
            modelName: const Value('local-privacy-guard'),
            updatedAt: now,
          ),
        );
      }
      await _syncFtsForPhoto(photoId);
    });
  }

  Future<void> markPhotoSkippedError({
    required String photoId,
    required String message,
  }) async {
    await (update(photos)..where((t) => t.id.equals(photoId))).write(
      PhotosCompanion(
        status: const Value(PhotoStatus.classified),
        errorMessage: Value(message),
        updatedAt: Value(DateTime.now().millisecondsSinceEpoch),
      ),
    );
    await into(classifications).insertOnConflictUpdate(
      ClassificationsCompanion.insert(
        photoId: photoId,
        categoryId: SystemCategories.uncategorized,
        confidence: const Value(0.0),
        suggestedName: const Value('读取失败待处理'),
        reason: Value('预处理跳过：$message'),
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    await _syncFtsForPhoto(photoId);
  }

  Future<void> saveClassificationResult({
    required String photoId,
    required String categoryId,
    required double confidence,
    String? secondaryCategoryId,
    required String suggestedName,
    required String reason,
    required List<String> tags,
    required String ruleSetHash,
    required String modelName,
    int promptTokens = 0,
    int completionTokens = 0,
    bool isManualOverride = false,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await transaction(() async {
      await into(classifications).insertOnConflictUpdate(
        ClassificationsCompanion.insert(
          photoId: photoId,
          categoryId: categoryId,
          confidence: Value(confidence),
          secondaryCategoryId: Value(secondaryCategoryId),
          suggestedName: Value(suggestedName),
          reason: Value(reason),
          tagsJson: Value(jsonEncode(tags)),
          isManualOverride: Value(isManualOverride),
          ruleSetHash: Value(ruleSetHash),
          modelName: Value(modelName),
          promptTokens: Value(promptTokens),
          completionTokens: Value(completionTokens),
          updatedAt: now,
        ),
      );
      await (update(photos)..where((t) => t.id.equals(photoId))).write(
        PhotosCompanion(
          status: Value(
            categoryId == SystemCategories.excluded
                ? PhotoStatus.excluded
                : PhotoStatus.classified,
          ),
          errorMessage: const Value(null),
          updatedAt: Value(now),
        ),
      );
      await _syncFtsForPhoto(photoId);
    });
  }

  Future<void> manualOverrideCategory({
    required List<String> photoIds,
    required String categoryId,
    String? suggestedName,
  }) async {
    if (photoIds.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    await transaction(() async {
      for (final photoId in photoIds) {
        final existing = await (select(classifications)
              ..where((t) => t.photoId.equals(photoId)))
            .getSingleOrNull();
        await into(classifications).insertOnConflictUpdate(
          ClassificationsCompanion.insert(
            photoId: photoId,
            categoryId: categoryId,
            confidence: const Value(1.0),
            secondaryCategoryId: Value(existing?.secondaryCategoryId),
            suggestedName: Value(
              suggestedName?.trim().isNotEmpty == true
                  ? suggestedName!.trim()
                  : (existing?.suggestedName ?? ''),
            ),
            reason: Value(
              categoryId == SystemCategories.excluded
                  ? '人工标记为排除'
                  : (existing?.reason.isNotEmpty == true
                      ? existing!.reason
                      : '人工确认归类'),
            ),
            tagsJson: Value(existing?.tagsJson ?? '[]'),
            isManualOverride: const Value(true),
            ruleSetHash: Value(existing?.ruleSetHash ?? ''),
            modelName: Value(existing?.modelName ?? 'manual'),
            promptTokens: Value(existing?.promptTokens ?? 0),
            completionTokens: Value(existing?.completionTokens ?? 0),
            updatedAt: now,
          ),
        );
        await (update(photos)..where((t) => t.id.equals(photoId))).write(
          PhotosCompanion(
            status: Value(
              categoryId == SystemCategories.excluded
                  ? PhotoStatus.excluded
                  : PhotoStatus.classified,
            ),
            privacyFlag: Value(
              categoryId == SystemCategories.excluded ? false : false,
            ),
            updatedAt: Value(now),
          ),
        );
        await _syncFtsForPhoto(photoId);
      }
    });
  }

  /// 规则变更时按用户选择的范围重置待重跑照片（始终保留人工覆盖结果与排除/敏感照片）。
  Future<int> applyRuleRerunScope({
    required RuleRerunScope scope,
    required double confidenceThreshold,
  }) async {
    if (scope == RuleRerunScope.newOnly) return 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (scope == RuleRerunScope.uncategorizedAndLowConfidence) {
      return customUpdate(
        '''
        UPDATE photos
           SET status = 'pending', updated_at = ?
         WHERE status = 'classified'
           AND privacy_flag = 0
           AND id IN (
             SELECT photo_id
               FROM classifications
              WHERE is_manual_override = 0
                AND (category_id = ? OR confidence < ?)
           )
        ''',
        variables: [
          Variable.withInt(now),
          Variable.withString(SystemCategories.uncategorized),
          Variable.withReal(confidenceThreshold),
        ],
        updates: {photos},
      );
    }

    // allExceptManual
    return customUpdate(
      '''
      UPDATE photos
         SET status = 'pending', updated_at = ?
       WHERE status = 'classified'
         AND privacy_flag = 0
         AND id NOT IN (
           SELECT photo_id FROM classifications WHERE is_manual_override = 1
         )
      ''',
      variables: [Variable.withInt(now)],
      updates: {photos},
    );
  }

  Future<void> _syncFtsForPhoto(String photoId) async {
    await customStatement(
      'DELETE FROM photos_fts WHERE photo_id = ?',
      [photoId],
    );
    final rows = await customSelect(
      '''
      SELECT p.id,
             p.display_name,
             p.ocr_text,
             COALESCE(c.suggested_name, '') AS suggested_name,
             COALESCE(c.tags_json, '[]') AS tags_json,
             COALESCE(c.reason, '') AS reason
        FROM photos p
        LEFT JOIN classifications c ON c.photo_id = p.id
       WHERE p.id = ?
      ''',
      variables: [Variable.withString(photoId)],
    ).get();
    if (rows.isEmpty) return;
    final r = rows.first;
    var tagsText = '';
    try {
      final decoded = jsonDecode(r.read<String>('tags_json'));
      if (decoded is List) {
        tagsText = decoded.map((e) => e.toString()).join(' ');
      }
    } catch (_) {
      tagsText = '';
    }
    await customStatement(
      '''
      INSERT INTO photos_fts (
        photo_id, suggested_name, tags, ocr_text, reason, display_name
      ) VALUES (?, ?, ?, ?, ?, ?)
      ''',
      [
        r.read<String>('id'),
        r.read<String>('suggested_name'),
        tagsText,
        r.read<String>('ocr_text'),
        r.read<String>('reason'),
        r.read<String>('display_name'),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Queries: Category Listing, Inbox, Full-Text Search & Stats
  // ---------------------------------------------------------------------------

  Future<List<PhotoWithClassification>> getPhotosByCategory(
    String categoryId,
  ) async {
    final sql = categoryId == SystemCategories.excluded
        ? '''
          SELECT p.*,
                 c.category_id,
                 cat.name AS category_name,
                 cat.color_value AS category_color_value,
                 c.confidence,
                 c.secondary_category_id,
                 c.suggested_name,
                 c.reason,
                 c.tags_json,
                 c.is_manual_override,
                 c.model_name
            FROM photos p
            LEFT JOIN classifications c ON c.photo_id = p.id
            LEFT JOIN categories cat ON cat.id = c.category_id
           WHERE p.status IN ('excluded', 'sensitive')
           ORDER BY p.date_modified DESC
          '''
        : '''
          SELECT p.*,
                 c.category_id,
                 cat.name AS category_name,
                 cat.color_value AS category_color_value,
                 c.confidence,
                 c.secondary_category_id,
                 c.suggested_name,
                 c.reason,
                 c.tags_json,
                 c.is_manual_override,
                 c.model_name
            FROM classifications c
            JOIN photos p ON p.id = c.photo_id
            LEFT JOIN categories cat ON cat.id = c.category_id
           WHERE c.category_id = ?
             AND p.status NOT IN ('missing', 'excluded')
           ORDER BY p.date_modified DESC
          ''';

    final rows = await customSelect(
      sql,
      variables: categoryId == SystemCategories.excluded
          ? const []
          : [Variable.withString(categoryId)],
    ).get();
    return rows.map(_mapJoinedPhoto).toList(growable: false);
  }

  Future<List<PhotoWithClassification>> getInboxPhotos({
    required double confidenceThreshold,
    bool? sensitiveOnly,
  }) async {
    final whereExtra = sensitiveOnly == true
        ? "AND (p.status = 'sensitive' OR p.privacy_flag = 1)"
        : sensitiveOnly == false
            ? "AND p.status != 'sensitive' AND p.privacy_flag = 0"
            : '';

    final rows = await customSelect(
      '''
      SELECT p.*,
             c.category_id,
             cat.name AS category_name,
             cat.color_value AS category_color_value,
             c.confidence,
             c.secondary_category_id,
             c.suggested_name,
             c.reason,
             c.tags_json,
             c.is_manual_override,
             c.model_name
        FROM photos p
        LEFT JOIN classifications c ON c.photo_id = p.id
        LEFT JOIN categories cat ON cat.id = c.category_id
       WHERE p.status NOT IN ('missing', 'excluded')
         AND (
           p.status = 'sensitive'
           OR p.privacy_flag = 1
           OR (
             COALESCE(c.is_manual_override, 0) = 0
             AND (
               c.category_id = ?
               OR (c.category_id IS NOT NULL AND c.confidence < ?)
             )
           )
         )
         $whereExtra
       ORDER BY p.privacy_flag DESC, p.date_modified DESC
      ''',
      variables: [
        Variable.withString(SystemCategories.uncategorized),
        Variable.withReal(confidenceThreshold),
      ],
    ).get();
    return rows.map(_mapJoinedPhoto).toList(growable: false);
  }

  /// 全文中文秒搜：>=3 字走 FTS5 trigram MATCH，1~2 字自动走 LIKE 兜底消除 trigram 盲区。
  Future<List<PhotoWithClassification>> searchPhotos(String rawQuery) async {
    final trimmed = rawQuery.trim();
    if (trimmed.isEmpty) return const [];

    final tokens = trimmed
        .split(RegExp(r'\s+'))
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
    if (tokens.isEmpty) return const [];

    final ftsTokens = <String>[];
    final shortTokens = <String>[];
    for (final token in tokens) {
      if (token.runes.length >= 3) {
        ftsTokens.add(token);
      } else {
        shortTokens.add(token);
      }
    }

    final conditions = <String>["p.status != 'missing'"];
    final variables = <Variable<Object>>[];

    if (ftsTokens.isNotEmpty) {
      final ftsExpr = ftsTokens
          .map((t) => '"${t.replaceAll('"', '""')}"')
          .join(' AND ');
      conditions.add(
        'p.id IN (SELECT photo_id FROM photos_fts WHERE photos_fts MATCH ?)',
      );
      variables.add(Variable.withString(ftsExpr));
    }

    for (final token in shortTokens) {
      final escaped = token
          .replaceAll(r'\', r'\\')
          .replaceAll('%', r'\%')
          .replaceAll('_', r'\_');
      final pattern = '%$escaped%';
      conditions.add('''
        (
          COALESCE(c.suggested_name, '') LIKE ? ESCAPE '\\'
          OR COALESCE(c.tags_json, '') LIKE ? ESCAPE '\\'
          OR p.ocr_text LIKE ? ESCAPE '\\'
          OR COALESCE(c.reason, '') LIKE ? ESCAPE '\\'
          OR p.display_name LIKE ? ESCAPE '\\'
        )
      ''');
      for (var i = 0; i < 5; i++) {
        variables.add(Variable.withString(pattern));
      }
    }

    final rows = await customSelect(
      '''
      SELECT p.*,
             c.category_id,
             cat.name AS category_name,
             cat.color_value AS category_color_value,
             c.confidence,
             c.secondary_category_id,
             c.suggested_name,
             c.reason,
             c.tags_json,
             c.is_manual_override,
             c.model_name
        FROM photos p
        LEFT JOIN classifications c ON c.photo_id = p.id
        LEFT JOIN categories cat ON cat.id = c.category_id
       WHERE ${conditions.join(' AND ')}
       ORDER BY p.date_modified DESC
       LIMIT 120
      ''',
      variables: variables,
    ).get();
    return rows.map(_mapJoinedPhoto).toList(growable: false);
  }

  Future<PhotoWithClassification?> getPhotoDetail(String photoId) async {
    final rows = await customSelect(
      '''
      SELECT p.*,
             c.category_id,
             cat.name AS category_name,
             cat.color_value AS category_color_value,
             c.confidence,
             c.secondary_category_id,
             c.suggested_name,
             c.reason,
             c.tags_json,
             c.is_manual_override,
             c.model_name
        FROM photos p
        LEFT JOIN classifications c ON c.photo_id = p.id
        LEFT JOIN categories cat ON cat.id = c.category_id
       WHERE p.id = ?
       LIMIT 1
      ''',
      variables: [Variable.withString(photoId)],
    ).get();
    if (rows.isEmpty) return null;
    return _mapJoinedPhoto(rows.first);
  }

  Future<LibraryStats> getLibraryStats({
    required double confidenceThreshold,
  }) async {
    final row = await customSelect(
      '''
      SELECT
        SUM(CASE WHEN p.status != 'missing' THEN 1 ELSE 0 END) AS total_photos,
        SUM(CASE WHEN p.status = 'classified' THEN 1 ELSE 0 END) AS classified_count,
        SUM(CASE WHEN p.status = 'pending' THEN 1 ELSE 0 END) AS pending_count,
        SUM(CASE WHEN p.status = 'sensitive' OR p.privacy_flag = 1 THEN 1 ELSE 0 END) AS sensitive_count,
        SUM(CASE WHEN p.status = 'excluded' THEN 1 ELSE 0 END) AS excluded_count,
        SUM(
          CASE WHEN p.status NOT IN ('missing', 'excluded')
            AND (
              p.status = 'sensitive'
              OR p.privacy_flag = 1
              OR (
                COALESCE(c.is_manual_override, 0) = 0
                AND (
                  c.category_id = ?
                  OR (c.category_id IS NOT NULL AND c.confidence < ?)
                )
              )
            )
          THEN 1 ELSE 0 END
        ) AS inbox_count,
        COALESCE(SUM(c.prompt_tokens), 0) AS total_prompt_tokens,
        COALESCE(SUM(c.completion_tokens), 0) AS total_completion_tokens
      FROM photos p
      LEFT JOIN classifications c ON c.photo_id = p.id
      ''',
      variables: [
        Variable.withString(SystemCategories.uncategorized),
        Variable.withReal(confidenceThreshold),
      ],
    ).getSingle();

    return LibraryStats(
      totalPhotos: row.readNullable<int>('total_photos') ?? 0,
      classifiedCount: row.readNullable<int>('classified_count') ?? 0,
      pendingCount: row.readNullable<int>('pending_count') ?? 0,
      inboxCount: row.readNullable<int>('inbox_count') ?? 0,
      sensitiveCount: row.readNullable<int>('sensitive_count') ?? 0,
      excludedCount: row.readNullable<int>('excluded_count') ?? 0,
      totalPromptTokens: row.readNullable<int>('total_prompt_tokens') ?? 0,
      totalCompletionTokens:
          row.readNullable<int>('total_completion_tokens') ?? 0,
    );
  }

  Future<bool> hasAnyClassifiedPhotos() async {
    final row = await customSelect(
      "SELECT COUNT(*) AS cnt FROM classifications WHERE is_manual_override = 0",
    ).getSingle();
    return row.read<int>('cnt') > 0;
  }

  PhotoWithClassification _mapJoinedPhoto(QueryRow r) {
    List<String> tags = const [];
    final rawTags = r.readNullable<String>('tags_json');
    if (rawTags != null && rawTags.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawTags);
        if (decoded is List) {
          tags = decoded.map((e) => e.toString()).toList(growable: false);
        }
      } catch (_) {
        tags = const [];
      }
    }
    final dateTakenMs = r.readNullable<int>('date_taken');
    return PhotoWithClassification(
      photoId: r.read<String>('id'),
      mediaStoreId: r.read<String>('media_store_id'),
      contentUri: r.read<String>('content_uri'),
      relativePath: r.read<String>('relative_path'),
      displayName: r.read<String>('display_name'),
      fileSize: r.read<int>('file_size'),
      dateTaken: dateTakenMs != null
          ? DateTime.fromMillisecondsSinceEpoch(dateTakenMs)
          : null,
      dateModified:
          DateTime.fromMillisecondsSinceEpoch(r.read<int>('date_modified')),
      width: r.read<int>('width'),
      height: r.read<int>('height'),
      mimeType: r.read<String>('mime_type'),
      ocrText: r.read<String>('ocr_text'),
      privacyFlag: r.read<int>('privacy_flag') != 0,
      privacyHitReason: r.read<String>('privacy_hit_reason'),
      status: r.read<String>('status'),
      errorMessage: r.readNullable<String>('error_message'),
      categoryId: r.readNullable<String>('category_id'),
      categoryName: r.readNullable<String>('category_name'),
      categoryColorValue: r.readNullable<int>('category_color_value'),
      confidence: r.readNullable<double>('confidence'),
      secondaryCategoryId: r.readNullable<String>('secondary_category_id'),
      suggestedName: r.readNullable<String>('suggested_name'),
      reason: r.readNullable<String>('reason'),
      tags: tags,
      isManualOverride: (r.readNullable<int>('is_manual_override') ?? 0) != 0,
      modelName: r.readNullable<String>('model_name'),
    );
  }
}
