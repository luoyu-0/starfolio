import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../core/constants/system_categories.dart';
import '../../core/utils/perceptual_hash.dart';
import '../models/domain_models.dart';
import '../repositories/settings_repository.dart';
import 'tables.dart';

export '../models/domain_models.dart'
    show SourceAlbumSummary, TrashStorageSummary;

part 'app_database.g.dart';

@DriftDatabase(tables: [Photos, Categories, Classifications, MoveLedger])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
      : super(executor ?? driftDatabase(name: 'starfolio_db'));

  @override
  int get schemaVersion => 5;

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
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            await m.addColumn(photos, photos.perceptualHash);
            await m.addColumn(photos, photos.duplicateGroupId);
            await m.addColumn(photos, photos.duplicateKind);
            await m.addColumn(photos, photos.duplicateIgnored);
            await _seedSystemCategories();
          }
          if (from < 3) {
            await m.addColumn(categories, categories.pinned);
            await m.addColumn(categories, categories.coverMediaStoreId);
          }
          if (from < 4) {
            await _ensurePhotosV4Columns();
          }
          if (from < 5) {
            await _ensurePhotosV5Columns();
          }
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON');
          // 启用 WAL 与 NORMAL 同步模式，提升读写并发与冷启打开速度（内存库会安全返回 memory）。
          try {
            await customSelect('PRAGMA journal_mode = WAL').get();
            await customStatement('PRAGMA synchronous = NORMAL');
          } catch (_) {}
          if (details.wasCreated || details.hadUpgrade) {
            await _ensurePhotosV4AndV5Columns();
          }
          await _ensurePerformanceIndexes();
          await _seedSystemCategoriesIfNeeded();
          await healOrphanClassifications();
        },
      );

  /// 幂等创建高频查询二级索引，避免 3000+ 大相册全表扫描。
  Future<void> _ensurePerformanceIndexes() async {
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_photos_active_filter '
      'ON photos(deleted_at, media_type, status, date_modified DESC)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_photos_duplicate '
      'ON photos(duplicate_group_id, duplicate_ignored)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_photos_favorite '
      'ON photos(is_favorite, deleted_at)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_classifications_category '
      'ON classifications(category_id, photo_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_move_ledger_moved_at '
      'ON move_ledger(moved_at DESC)',
    );
  }

  /// 合并 v4/v5 列检查为单次 PRAGMA table_info，避免冷启重复元数据扫描。
  Future<void> _ensurePhotosV4AndV5Columns() async {
    final info = await customSelect('PRAGMA table_info(photos)').get();
    final existing = info.map((r) => r.read<String>('name')).toSet();
    if (!existing.contains('media_type')) {
      await customStatement(
        "ALTER TABLE photos ADD COLUMN media_type TEXT NOT NULL DEFAULT 'image'",
      );
    }
    if (!existing.contains('duration_ms')) {
      await customStatement(
        'ALTER TABLE photos ADD COLUMN duration_ms INTEGER NOT NULL DEFAULT 0',
      );
    }
    if (!existing.contains('deleted_at')) {
      await customStatement(
        'ALTER TABLE photos ADD COLUMN deleted_at INTEGER NULL',
      );
    }
    if (!existing.contains('is_favorite')) {
      await customStatement(
        'ALTER TABLE photos ADD COLUMN is_favorite INTEGER NOT NULL DEFAULT 0',
      );
    }
  }

  /// 幂等补齐 v5 新增列（收藏标记）。
  Future<void> _ensurePhotosV5Columns() async {
    await _ensurePhotosV4AndV5Columns();
  }

  /// 幂等补齐 v4 新增列（支持 v1/v2/v3 升级与异常库自愈）。
  Future<void> _ensurePhotosV4Columns() async {
    await _ensurePhotosV4AndV5Columns();
  }

  /// 幂等自愈 SQL：将历史遗留缺失 classifications 记录的非排除/非缺失/非敏感/未进回收站的图片补写至「待归类」。
  /// 视频（media_type != 'image'）严禁写入待归类队列。
  @visibleForTesting
  Future<void> healOrphanClassifications() async {
    // 先做极速只读探测，日常无孤儿记录时零写盘开销。
    final probe = await customSelect(
      '''
      SELECT 1
      FROM photos p
      LEFT JOIN classifications c ON c.photo_id = p.id
      WHERE c.photo_id IS NULL
        AND p.media_type = 'image'
        AND p.deleted_at IS NULL
        AND p.status NOT IN ('missing', 'excluded', 'sensitive', 'video')
      LIMIT 1
      ''',
    ).get();
    if (probe.isEmpty) return;

    await customStatement(
      '''
      INSERT OR IGNORE INTO classifications (
        photo_id,
        category_id,
        confidence,
        suggested_name,
        reason,
        tags_json,
        is_manual_override,
        rule_set_hash,
        model_name,
        prompt_tokens,
        completion_tokens,
        updated_at
      )
      SELECT
        p.id,
        ?,
        0.0,
        '',
        '',
        '[]',
        0,
        '',
        '',
        0,
        0,
        p.updated_at
      FROM photos p
      LEFT JOIN classifications c ON c.photo_id = p.id
      WHERE c.photo_id IS NULL
        AND p.media_type = 'image'
        AND p.deleted_at IS NULL
        AND p.status NOT IN ('missing', 'excluded', 'sensitive', 'video')
      ''',
      [SystemCategories.uncategorized],
    );
  }

  /// 快速只读校验系统内置 3 类是否已齐备且文案一致，避免每次冷启执行 6 条无意义写事务。
  Future<void> _seedSystemCategoriesIfNeeded() async {
    final rows = await customSelect(
      'SELECT id, name, color_value FROM categories WHERE is_system = 1',
    ).get();
    if (rows.length == 3) {
      final map = {
        for (final r in rows)
          r.read<String>('id'): (
            r.read<String>('name'),
            r.read<int>('color_value'),
          ),
      };
      if (map[SystemCategories.uncategorized] ==
              (
                SystemCategories.uncategorizedName,
                SystemCategories.uncategorizedColor,
              ) &&
          map[SystemCategories.duplicates] ==
              (
                SystemCategories.duplicatesName,
                SystemCategories.duplicatesColor,
              ) &&
          map[SystemCategories.excluded] ==
              (
                SystemCategories.excludedName,
                SystemCategories.excludedColor,
              )) {
        return;
      }
    }
    await _seedSystemCategories();
  }

  Future<void> _seedSystemCategories() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await into(categories).insert(
      CategoriesCompanion.insert(
        id: SystemCategories.uncategorized,
        name: SystemCategories.uncategorizedName,
        description: const Value('新扫描图片、低置信度或未匹配规则时默认归入此处'),
        priority: const Value(9997),
        colorValue: SystemCategories.uncategorizedColor,
        enabled: const Value(true),
        isSystem: const Value(true),
        sortOrder: const Value(9997),
        updatedAt: now,
      ),
      mode: InsertMode.insertOrIgnore,
    );
    await into(categories).insert(
      CategoriesCompanion.insert(
        id: SystemCategories.duplicates,
        name: SystemCategories.duplicatesName,
        description: const Value('完全相同或极其接近的照片自动聚组，供你自主决定是否删除'),
        priority: const Value(9998),
        colorValue: SystemCategories.duplicatesColor,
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
        description: const Value('排除目录、人工排除或本地隐私拦截照片，严禁上传云端'),
        priority: const Value(9999),
        colorValue: SystemCategories.excludedColor,
        enabled: const Value(true),
        isSystem: const Value(true),
        sortOrder: const Value(9999),
        updatedAt: now,
      ),
      mode: InsertMode.insertOrIgnore,
    );
    // 同步历史 v1 升级用户的系统兜底相册名称，保持与全应用文案一致。
    await (update(categories)
          ..where((t) => t.id.equals(SystemCategories.uncategorized)))
        .write(
      CategoriesCompanion(
        name: const Value(SystemCategories.uncategorizedName),
        colorValue: const Value(SystemCategories.uncategorizedColor),
        updatedAt: Value(now),
      ),
    );
    await (update(categories)
          ..where((t) => t.id.equals(SystemCategories.duplicates)))
        .write(
      CategoriesCompanion(
        name: const Value(SystemCategories.duplicatesName),
        colorValue: const Value(SystemCategories.duplicatesColor),
        updatedAt: Value(now),
      ),
    );
    await (update(categories)
          ..where((t) => t.id.equals(SystemCategories.excluded)))
        .write(
      CategoriesCompanion(
        name: const Value(SystemCategories.excludedName),
        colorValue: const Value(SystemCategories.excludedColor),
        updatedAt: Value(now),
      ),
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
      pinned: row.pinned,
      coverMediaStoreId: row.coverMediaStoreId,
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
      (tbl) => OrderingTerm.desc(tbl.pinned),
      (tbl) => OrderingTerm.asc(tbl.priority),
      (tbl) => OrderingTerm.asc(tbl.sortOrder),
    ]);
    final rows = await query.get();
    return rows.map(_mapCategory).toList(growable: false);
  }

  Future<List<CategoryRuleModel>> getEnabledCustomCategories() async {
    final query = select(categories)
      ..where((tbl) => tbl.isSystem.equals(false) & tbl.enabled.equals(true))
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
        pinned: Value(model.pinned),
        coverMediaStoreId: Value(model.coverMediaStoreId.trim()),
        sortOrder: Value(model.sortOrder),
        updatedAt: model.updatedAt.millisecondsSinceEpoch,
      ),
    );
  }

  Future<void> setCategoryPinned(String id, bool pinned) async {
    if (SystemCategories.isSystemId(id)) return;
    await (update(categories)..where((t) => t.id.equals(id))).write(
      CategoriesCompanion(
        pinned: Value(pinned),
        updatedAt: Value(DateTime.now().millisecondsSinceEpoch),
      ),
    );
  }

  Future<void> setCategoryCover(String id, String coverMediaStoreId) async {
    if (SystemCategories.isSystemId(id)) return;
    await (update(categories)..where((t) => t.id.equals(id))).write(
      CategoriesCompanion(
        coverMediaStoreId: Value(coverMediaStoreId.trim()),
        updatedAt: Value(DateTime.now().millisecondsSinceEpoch),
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
    if (allCats.isEmpty) return const [];

    // 1. 单次聚合查出所有已分类相册（含 uncategorized 显式记录与全部自定义相册）的数量与最新封面。
    final groupedRows = await customSelect(
      '''
      SELECT
        COALESCE(c.category_id, ?) AS cat_id,
        COUNT(*) AS cnt,
        (SELECT p2.media_store_id
           FROM photos p2
           LEFT JOIN classifications c2 ON c2.photo_id = p2.id
          WHERE COALESCE(c2.category_id, ?) = COALESCE(c.category_id, ?)
            AND p2.status NOT IN ('missing', 'excluded', 'sensitive', 'video')
            AND p2.deleted_at IS NULL
            AND p2.media_type = 'image'
          ORDER BY p2.date_modified DESC
          LIMIT 1) AS cover_id
      FROM photos p
      LEFT JOIN classifications c ON c.photo_id = p.id
      WHERE p.status NOT IN ('missing', 'excluded', 'sensitive', 'video')
        AND p.deleted_at IS NULL
        AND p.media_type = 'image'
      GROUP BY COALESCE(c.category_id, ?)
      ''',
      variables: [
        Variable.withString(SystemCategories.uncategorized),
        Variable.withString(SystemCategories.uncategorized),
        Variable.withString(SystemCategories.uncategorized),
        Variable.withString(SystemCategories.uncategorized),
      ],
    ).get();

    final countMap = <String, int>{};
    final coverMap = <String, String?>{};
    for (final r in groupedRows) {
      final catId = r.read<String>('cat_id');
      countMap[catId] = r.read<int>('cnt');
      coverMap[catId] = r.readNullable<String>('cover_id');
    }

    // 2. 仅当需要系统相册时，单次查询补齐「隐私与排除」与「重复与相似」的计数与最新封面。
    int excludedCnt = 0;
    String? excludedCover;
    int duplicatesCnt = 0;
    String? duplicatesCover;
    if (includeSystem) {
      final sysRow = await customSelect(
        '''
        SELECT
          SUM(CASE WHEN p.status IN ('excluded', 'sensitive') THEN 1 ELSE 0 END) AS excl_cnt,
          SUM(CASE WHEN p.duplicate_group_id IS NOT NULL AND p.duplicate_ignored = 0 AND p.status != 'missing' THEN 1 ELSE 0 END) AS dup_cnt,
          (SELECT p2.media_store_id
             FROM photos p2
            WHERE p2.status IN ('excluded', 'sensitive')
              AND p2.deleted_at IS NULL
              AND p2.media_type = 'image'
            ORDER BY p2.date_modified DESC
            LIMIT 1) AS excl_cover,
          (SELECT p3.media_store_id
             FROM photos p3
            WHERE p3.duplicate_group_id IS NOT NULL
              AND p3.duplicate_ignored = 0
              AND p3.status != 'missing'
              AND p3.deleted_at IS NULL
              AND p3.media_type = 'image'
            ORDER BY p3.date_modified DESC
            LIMIT 1) AS dup_cover
        FROM photos p
        WHERE p.deleted_at IS NULL
          AND p.media_type = 'image'
        ''',
      ).getSingle();
      excludedCnt = sysRow.readNullable<int>('excl_cnt') ?? 0;
      excludedCover = sysRow.readNullable<String>('excl_cover');
      duplicatesCnt = sysRow.readNullable<int>('dup_cnt') ?? 0;
      duplicatesCover = sysRow.readNullable<String>('dup_cover');
    }

    final result = <CategorySummary>[];
    for (final cat in allCats) {
      if (cat.id == SystemCategories.excluded) {
        result.add(
          CategorySummary(
            category: cat,
            photoCount: excludedCnt,
            coverMediaStoreId: excludedCover,
          ),
        );
      } else if (cat.id == SystemCategories.duplicates) {
        result.add(
          CategorySummary(
            category: cat,
            photoCount: duplicatesCnt,
            coverMediaStoreId: duplicatesCover,
          ),
        );
      } else {
        final customCover = cat.coverMediaStoreId.trim();
        result.add(
          CategorySummary(
            category: cat,
            photoCount: countMap[cat.id] ?? 0,
            coverMediaStoreId:
                customCover.isNotEmpty ? customCover : coverMap[cat.id],
          ),
        );
      }
    }
    return result;
  }

  // ---------------------------------------------------------------------------
  // Photos Incremental Sync & Scan-to-Uncategorized
  // ---------------------------------------------------------------------------

  /// 轻量预加载扫描索引表（单条 SQL 避免扫描 3000+ 图时逐张查询数据库）。
  Future<Map<String, PhotoScanSnapshot>> getPhotoScanIndex() async {
    final rows = await customSelect(
      '''
      SELECT id,
             media_store_id,
             date_modified,
             file_size,
             file_hash,
             perceptual_hash,
             status,
             content_uri,
             media_type,
             duration_ms,
             deleted_at
        FROM photos
      ''',
    ).get();
    final map = <String, PhotoScanSnapshot>{};
    for (final r in rows) {
      final snap = PhotoScanSnapshot(
        id: r.read<String>('id'),
        mediaStoreId: r.read<String>('media_store_id'),
        dateModified: r.read<int>('date_modified'),
        fileSize: r.read<int>('file_size'),
        fileHash: r.read<String>('file_hash'),
        perceptualHash: r.read<String>('perceptual_hash'),
        status: r.read<String>('status'),
        contentUri: r.read<String>('content_uri'),
        mediaType: r.read<String>('media_type'),
        durationMs: r.read<int>('duration_ms'),
        deletedAt: r.readNullable<int>('deleted_at'),
      );
      map[snap.mediaStoreId] = snap;
    }
    return map;
  }

  Future<Photo?> getPhotoByMediaStoreId(String mediaStoreId) {
    return (select(photos)..where((t) => t.mediaStoreId.equals(mediaStoreId)))
        .getSingleOrNull();
  }

  Future<void> upsertPhoto(PhotosCompanion companion) async {
    await into(photos).insertOnConflictUpdate(companion);
  }

  /// 扫描新图/变动图直接归入「待归类（uncategorized）」兜底类，自动分类统一从此读取。
  Future<void> upsertScannedPhotoAsUncategorized({
    required PhotosCompanion photoCompanion,
    required String photoId,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await transaction(() async {
      await into(photos).insertOnConflictUpdate(photoCompanion);
      final existing = await (select(classifications)
            ..where((t) => t.photoId.equals(photoId)))
          .getSingleOrNull();
      if (existing == null || !existing.isManualOverride) {
        await into(classifications).insertOnConflictUpdate(
          ClassificationsCompanion.insert(
            photoId: photoId,
            categoryId: SystemCategories.uncategorized,
            confidence: const Value(0.0),
            suggestedName: Value(existing?.suggestedName ?? ''),
            reason: const Value('新扫描入库，等待 AI 自动分类'),
            tagsJson: Value(existing?.tagsJson ?? '[]'),
            isManualOverride: const Value(false),
            updatedAt: now,
          ),
        );
      }
      await _syncFtsForPhoto(photoId);
    });
  }

  /// 扫描视频入库至虚拟视频相册（绝不写入 classifications，不进入 AI 队列）。
  Future<void> upsertScannedVideo({
    required PhotosCompanion photoCompanion,
    required String photoId,
  }) async {
    await transaction(() async {
      await into(photos).insertOnConflictUpdate(photoCompanion);
      await (delete(classifications)..where((t) => t.photoId.equals(photoId)))
          .go();
      await _syncFtsForPhoto(photoId);
    });
  }

  Future<int> markMissingPhotosNotIn(Set<String> activeMediaStoreIds) async {
    final rows = await customSelect(
      "SELECT id, media_store_id FROM photos WHERE status != 'missing'",
    ).get();
    final missingIds = <String>[];
    for (final r in rows) {
      final msId = r.read<String>('media_store_id');
      if (!activeMediaStoreIds.contains(msId)) {
        missingIds.add(r.read<String>('id'));
      }
    }
    if (missingIds.isEmpty) return 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    await batch((b) {
      for (final id in missingIds) {
        b.update(
          photos,
          PhotosCompanion(
            status: const Value(PhotoStatus.missing),
            duplicateGroupId: const Value(null),
            updatedAt: Value(now),
          ),
          where: (t) => t.id.equals(id),
        );
      }
    });
    return missingIds.length;
  }

  /// 读取「待归类（uncategorized）」中待自动分类上传的照片（排除回收站与视频）。
  Future<List<Photo>> getUncategorizedPendingPhotos({int? limit}) async {
    final hasLimit = limit != null && limit > 0;
    final sql = '''
      SELECT p.*
        FROM photos p
        LEFT JOIN classifications c ON c.photo_id = p.id
       WHERE p.status = 'pending'
         AND p.privacy_flag = 0
         AND p.media_type = 'image'
         AND p.deleted_at IS NULL
         AND (
           c.photo_id IS NULL
           OR (c.category_id = ? AND c.is_manual_override = 0)
         )
       ORDER BY p.date_modified DESC
       ${hasLimit ? 'LIMIT ?' : ''}
    ''';
    final vars = <Variable<Object>>[
      Variable.withString(SystemCategories.uncategorized),
      if (hasLimit) Variable.withInt(limit),
    ];
    final rows = await customSelect(
      sql,
      variables: vars,
    ).get();
    return rows.map((r) => photos.map(r.data)).toList(growable: false);
  }

  Future<List<Photo>> getPendingPhotos({int? limit}) =>
      getUncategorizedPendingPhotos(limit: limit);

  Future<int> countPendingPhotos() async {
    final row = await customSelect(
      '''
      SELECT COUNT(*) AS cnt
        FROM photos p
        LEFT JOIN classifications c ON c.photo_id = p.id
       WHERE p.status = 'pending'
         AND p.privacy_flag = 0
         AND p.media_type = 'image'
         AND p.deleted_at IS NULL
         AND (
           c.photo_id IS NULL
           OR (c.category_id = ? AND c.is_manual_override = 0)
         )
      ''',
      variables: [Variable.withString(SystemCategories.uncategorized)],
    ).getSingle();
    return row.read<int>('cnt');
  }

  // ---------------------------------------------------------------------------
  // Deduplication (Exact fileHash + Perceptual dHash)
  // ---------------------------------------------------------------------------

  /// 统计缺失感知哈希（dHash）的非视频、未删除、未缺失、未排除图片数量。
  Future<int> countPhotosMissingPerceptualHash() async {
    final row = await customSelect(
      '''
      SELECT COUNT(*) AS cnt
        FROM photos
       WHERE media_type = 'image'
         AND deleted_at IS NULL
         AND status NOT IN ('missing', 'video', 'excluded')
         AND duplicate_ignored = 0
         AND TRIM(perceptual_hash) = ''
      ''',
    ).getSingle();
    return row.read<int>('cnt');
  }

  /// 读取缺失感知哈希（dHash）的图片，供增量补算后重新聚类。
  Future<List<Photo>> getPhotosMissingPerceptualHash() async {
    final rows = await customSelect(
      '''
      SELECT *
        FROM photos
       WHERE media_type = 'image'
         AND deleted_at IS NULL
         AND status NOT IN ('missing', 'video', 'excluded')
         AND duplicate_ignored = 0
         AND TRIM(perceptual_hash) = ''
       ORDER BY date_modified DESC
      ''',
    ).get();
    return rows.map((r) => photos.map(r.data)).toList(growable: false);
  }

  Future<List<DuplicateCandidate>> getDuplicateCandidates() async {
    final rows = await customSelect(
      '''
      SELECT id, file_hash, perceptual_hash
        FROM photos
       WHERE status NOT IN ('missing', 'video')
         AND media_type = 'image'
         AND deleted_at IS NULL
         AND duplicate_ignored = 0
         AND (file_hash != '' OR perceptual_hash != '')
      ''',
    ).get();
    return rows
        .map(
          (r) => DuplicateCandidate(
            photoId: r.read<String>('id'),
            fileHash: r.read<String>('file_hash'),
            perceptualHash: r.read<String>('perceptual_hash'),
          ),
        )
        .toList(growable: false);
  }

  Future<void> applyDuplicateAssignments(
    Map<String, DuplicateAssignment> assignments,
  ) async {
    await transaction(() async {
      await customStatement('''
        UPDATE photos
           SET duplicate_group_id = NULL,
               duplicate_kind = ''
         WHERE duplicate_ignored = 0
      ''');
      if (assignments.isEmpty) return;
      await batch((b) {
        for (final entry in assignments.entries) {
          b.update(
            photos,
            PhotosCompanion(
              duplicateGroupId: Value(entry.value.groupId),
              duplicateKind: Value(entry.value.kind),
            ),
            where: (t) => t.id.equals(entry.key),
          );
        }
      });
    });
  }

  Future<List<DuplicateGroup>> getDuplicateGroups() async {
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
       WHERE p.duplicate_group_id IS NOT NULL
         AND p.duplicate_ignored = 0
         AND p.status != 'missing'
         AND p.deleted_at IS NULL
         AND p.media_type = 'image'
       ORDER BY p.duplicate_kind ASC, p.date_modified DESC
      ''',
    ).get();

    final grouped = <String, List<PhotoWithClassification>>{};
    final kinds = <String, String>{};
    for (final row in rows) {
      final photo = _mapJoinedPhoto(row);
      final gid = photo.duplicateGroupId;
      if (gid == null || gid.isEmpty) continue;
      grouped.putIfAbsent(gid, () => []).add(photo);
      kinds[gid] = photo.duplicateKind;
    }

    final result = <DuplicateGroup>[];
    for (final entry in grouped.entries) {
      if (entry.value.length < 2) continue;
      final kind = kinds[entry.key] ?? DuplicateKind.similar;
      int? similarity;
      if (kind == DuplicateKind.exact) {
        similarity = 100;
      } else {
        final baseHash = entry.value.first.perceptualHash;
        if (baseHash.length == 16) {
          var worstDist = 0;
          for (final item in entry.value.skip(1)) {
            if (item.perceptualHash.length == 16) {
              final d = PerceptualHash.hammingDistance(
                baseHash,
                item.perceptualHash,
              );
              if (d > worstDist) worstDist = d;
            }
          }
          similarity = PerceptualHash.similarityPercent(worstDist);
        }
      }
      result.add(
        DuplicateGroup(
          groupId: entry.key,
          kind: kind,
          photos: entry.value,
          similarityPercent: similarity,
        ),
      );
    }

    result.sort((a, b) {
      // 1. 含截图/文字的重复组优先置顶，便于核对重要信息
      if (a.hasScreenshotOrText != b.hasScreenshotOrText) {
        return a.hasScreenshotOrText ? -1 : 1;
      }
      // 2. 按组内最新时间降序排列
      final timeCmp = b.latestPhotoTime.compareTo(a.latestPhotoTime);
      if (timeCmp != 0) return timeCmp;
      // 3. 完全相同优先、组内张数降序
      if (a.isExact != b.isExact) return a.isExact ? -1 : 1;
      return b.photos.length.compareTo(a.photos.length);
    });
    return result;
  }

  Future<void> ignoreDuplicateGroup(String groupId) async {
    await (update(photos)..where((t) => t.duplicateGroupId.equals(groupId)))
        .write(
      const PhotosCompanion(
        duplicateIgnored: Value(true),
        duplicateGroupId: Value(null),
        duplicateKind: Value(''),
      ),
    );
  }

  /// 清除所有未进回收站图片的去重忽略标记，供「全局重算」恢复此前忽略的重复组。
  Future<int> clearDuplicateIgnoring() async {
    return customUpdate(
      '''
      UPDATE photos
         SET duplicate_ignored = 0
       WHERE duplicate_ignored = 1
         AND media_type = 'image'
         AND deleted_at IS NULL
         AND status != 'missing'
      ''',
      updates: {photos},
    );
  }

  Future<void> deletePhotoRecords(List<String> photoIds) async {
    if (photoIds.isEmpty) return;
    await transaction(() async {
      for (final id in photoIds) {
        await customStatement('DELETE FROM photos_fts WHERE photo_id = ?', [id]);
        await (delete(photos)..where((t) => t.id.equals(id))).go();
      }
    });
  }

  // ---------------------------------------------------------------------------
  // Trash (回收站) & Virtual Video Album
  // ---------------------------------------------------------------------------

  Future<int> movePhotosToTrash(List<String> photoIds) async {
    if (photoIds.isEmpty) return 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    return (update(photos)
          ..where((t) => t.id.isIn(photoIds) & t.deletedAt.isNull()))
        .write(
      PhotosCompanion(
        deletedAt: Value(now),
        updatedAt: Value(now),
      ),
    );
  }

  Future<int> restorePhotosFromTrash(List<String> photoIds) async {
    if (photoIds.isEmpty) return 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    return (update(photos)
          ..where((t) => t.id.isIn(photoIds) & t.deletedAt.isNotNull()))
        .write(
      PhotosCompanion(
        deletedAt: const Value(null),
        updatedAt: Value(now),
      ),
    );
  }

  Future<List<PhotoWithClassification>> getTrashPhotos({
    PhotoSortOrder? sortOrder,
  }) async {
    final String orderClause;
    switch (sortOrder) {
      case PhotoSortOrder.oldestFirst:
        orderClause =
            'p.deleted_at ASC, COALESCE(p.date_taken, p.date_modified) ASC';
      case PhotoSortOrder.largestFirst:
        orderClause = 'p.file_size DESC, p.deleted_at DESC';
      case PhotoSortOrder.confidenceDesc:
        orderClause = 'COALESCE(c.confidence, -1.0) DESC, p.deleted_at DESC';
      case PhotoSortOrder.newestFirst:
      case null:
        orderClause = 'p.deleted_at DESC, p.date_modified DESC';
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
       WHERE p.deleted_at IS NOT NULL
         AND p.status != 'missing'
       ORDER BY $orderClause
      ''',
    ).get();
    return rows.map(_mapJoinedPhoto).toList(growable: false);
  }

  /// 从本地数据库彻底删除指定记录（调用方在系统文件由 PhotoManager 删除后调用）。
  Future<int> permanentlyDeletePhotos(List<String> photoIds) async {
    if (photoIds.isEmpty) return 0;
    var deleted = 0;
    await transaction(() async {
      for (final id in photoIds) {
        await customStatement('DELETE FROM photos_fts WHERE photo_id = ?', [id]);
        deleted += await (delete(photos)..where((t) => t.id.equals(id))).go();
      }
    });
    return deleted;
  }

  Future<List<PhotoWithClassification>> getVideoPhotos({
    PhotoSortOrder sortOrder = PhotoSortOrder.newestFirst,
    PhotoSearchFilter? filter,
  }) async {
    final conditions = <String>[
      "p.status != 'missing'",
      'p.deleted_at IS NULL',
      "p.media_type = 'video'",
    ];
    final variables = <Variable<Object>>[];

    if (filter != null) {
      final trimmed = filter.query.trim();
      if (trimmed.isNotEmpty) {
        final tokens = trimmed
            .split(RegExp(r'\s+'))
            .where((e) => e.isNotEmpty)
            .toList(growable: false);
        for (final token in tokens) {
          final escaped = token
              .replaceAll(r'\', r'\\')
              .replaceAll('%', r'\%')
              .replaceAll('_', r'\_');
          final pattern = '%$escaped%';
          conditions.add(
            "(p.display_name LIKE ? ESCAPE '\\' OR p.relative_path LIKE ? ESCAPE '\\')",
          );
          variables.add(Variable.withString(pattern));
          variables.add(Variable.withString(pattern));
        }
      }
      if (filter.startTimeMs != null) {
        conditions.add('COALESCE(p.date_taken, p.date_modified) >= ?');
        variables.add(Variable.withInt(filter.startTimeMs!));
      }
      if (filter.endTimeMs != null) {
        conditions.add('COALESCE(p.date_taken, p.date_modified) <= ?');
        variables.add(Variable.withInt(filter.endTimeMs!));
      }
      if (filter.orientation == 'portrait') {
        conditions.add('p.height > p.width AND p.width > 0');
      } else if (filter.orientation == 'landscape') {
        conditions.add('p.width > p.height AND p.height > 0');
      } else if (filter.orientation == 'square') {
        conditions.add('p.width = p.height AND p.width > 0');
      }
      if (filter.sourceAlbum != null && filter.sourceAlbum!.trim().isNotEmpty) {
        final escaped = filter.sourceAlbum!
            .trim()
            .replaceAll(r'\', r'\\')
            .replaceAll('%', r'\%')
            .replaceAll('_', r'\_');
        conditions.add("p.relative_path LIKE ? ESCAPE '\\'");
        variables.add(Variable.withString('%$escaped%'));
      }
    }

    final String orderClause;
    switch (sortOrder) {
      case PhotoSortOrder.oldestFirst:
        orderClause =
            'COALESCE(p.date_taken, p.date_modified) ASC, p.date_modified ASC';
      case PhotoSortOrder.largestFirst:
        orderClause =
            'p.file_size DESC, COALESCE(p.date_taken, p.date_modified) DESC';
      case PhotoSortOrder.confidenceDesc:
        orderClause =
            'p.duration_ms DESC, COALESCE(p.date_taken, p.date_modified) DESC';
      case PhotoSortOrder.newestFirst:
        orderClause =
            'COALESCE(p.date_taken, p.date_modified) DESC, p.date_modified DESC';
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
       ORDER BY $orderClause
      ''',
      variables: variables,
    ).get();
    return rows.map(_mapJoinedPhoto).toList(growable: false);
  }

  Future<void> setPhotoFavorite(String photoId, bool isFavorite) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await (update(photos)..where((t) => t.id.equals(photoId))).write(
      PhotosCompanion(
        isFavorite: Value(isFavorite),
        updatedAt: Value(nowMs),
      ),
    );
  }

  Future<void> setPhotosFavoriteBatch(
    List<String> photoIds,
    bool isFavorite,
  ) async {
    if (photoIds.isEmpty) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await (update(photos)..where((t) => t.id.isIn(photoIds))).write(
      PhotosCompanion(
        isFavorite: Value(isFavorite),
        updatedAt: Value(nowMs),
      ),
    );
  }

  Future<List<PhotoWithClassification>> getFavoritePhotos({
    PhotoSortOrder sortOrder = PhotoSortOrder.newestFirst,
    PhotoSearchFilter? filter,
  }) async {
    final conditions = <String>[
      "p.status != 'missing'",
      'p.deleted_at IS NULL',
      'p.is_favorite = 1',
    ];
    final variables = <Variable<Object>>[];

    if (filter != null) {
      final trimmed = filter.query.trim();
      if (trimmed.isNotEmpty) {
        final tokens = trimmed
            .split(RegExp(r'\s+'))
            .where((e) => e.isNotEmpty)
            .toList(growable: false);
        for (final token in tokens) {
          final escaped = token
              .replaceAll(r'\', r'\\')
              .replaceAll('%', r'\%')
              .replaceAll('_', r'\_');
          final pattern = '%$escaped%';
          conditions.add(
            "(p.display_name LIKE ? ESCAPE '\\' OR COALESCE(c.suggested_name, '') LIKE ? ESCAPE '\\' OR p.ocr_text LIKE ? ESCAPE '\\' OR p.relative_path LIKE ? ESCAPE '\\')",
          );
          variables.add(Variable.withString(pattern));
          variables.add(Variable.withString(pattern));
          variables.add(Variable.withString(pattern));
          variables.add(Variable.withString(pattern));
        }
      }
      if (filter.startTimeMs != null) {
        conditions.add('COALESCE(p.date_taken, p.date_modified) >= ?');
        variables.add(Variable.withInt(filter.startTimeMs!));
      }
      if (filter.endTimeMs != null) {
        conditions.add('COALESCE(p.date_taken, p.date_modified) <= ?');
        variables.add(Variable.withInt(filter.endTimeMs!));
      }
    }

    final String orderClause;
    switch (sortOrder) {
      case PhotoSortOrder.oldestFirst:
        orderClause =
            'COALESCE(p.date_taken, p.date_modified) ASC, p.date_modified ASC';
      case PhotoSortOrder.largestFirst:
        orderClause =
            'p.file_size DESC, COALESCE(p.date_taken, p.date_modified) DESC';
      case PhotoSortOrder.confidenceDesc:
        orderClause =
            'COALESCE(c.confidence, -1.0) DESC, COALESCE(p.date_taken, p.date_modified) DESC';
      case PhotoSortOrder.newestFirst:
        orderClause =
            'COALESCE(p.date_taken, p.date_modified) DESC, p.date_modified DESC';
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
       ORDER BY $orderClause
      ''',
      variables: variables,
    ).get();
    return rows.map(_mapJoinedPhoto).toList(growable: false);
  }

  Future<int> countTrashPhotos() async {
    final row = await customSelect(
      '''
      SELECT COUNT(*) AS cnt
        FROM photos
       WHERE deleted_at IS NOT NULL
         AND status != 'missing'
      ''',
    ).getSingle();
    return row.read<int>('cnt');
  }

  /// 统计回收站空间占用及超过 [expireDays] 天未清理的照片列表。
  Future<TrashStorageSummary> getTrashStorageSummary({
    int expireDays = 30,
    DateTime? now,
  }) async {
    final referenceNow = now ?? DateTime.now();
    final cutoffMs =
        referenceNow.subtract(Duration(days: expireDays)).millisecondsSinceEpoch;
    final rows = await customSelect(
      '''
      SELECT id, file_size, deleted_at
        FROM photos
       WHERE deleted_at IS NOT NULL
         AND status != 'missing'
      ''',
    ).get();
    if (rows.isEmpty) return TrashStorageSummary.empty;
    var totalBytes = 0;
    final expiredIds = <String>[];
    for (final r in rows) {
      totalBytes += r.read<int>('file_size');
      final deletedAt = r.read<int>('deleted_at');
      if (deletedAt <= cutoffMs) {
        expiredIds.add(r.read<String>('id'));
      }
    }
    return TrashStorageSummary(
      totalCount: rows.length,
      totalBytes: totalBytes,
      expiredCount: expiredIds.length,
      expiredPhotoIds: List.unmodifiable(expiredIds),
    );
  }

  /// 查询回收站中已超过 [expireDays] 天等待静默清理的条目元数据。
  Future<
      List<
          ({
            String id,
            String mediaStoreId,
            String contentUri,
            String mediaType,
          })>> getExpiredTrashPhotos({
    int expireDays = 30,
    DateTime? now,
  }) async {
    final referenceNow = now ?? DateTime.now();
    final cutoffMs =
        referenceNow.subtract(Duration(days: expireDays)).millisecondsSinceEpoch;
    final rows = await customSelect(
      '''
      SELECT id, media_store_id, content_uri, media_type
        FROM photos
       WHERE deleted_at IS NOT NULL
         AND status != 'missing'
         AND deleted_at <= ?
      ''',
      variables: [Variable.withInt(cutoffMs)],
    ).get();
    return rows
        .map(
          (r) => (
            id: r.read<String>('id'),
            mediaStoreId: r.read<String>('media_store_id'),
            contentUri: r.read<String>('content_uri'),
            mediaType: r.read<String>('media_type'),
          ),
        )
        .toList(growable: false);
  }

  /// 极速查询本地媒体指纹（用于切前台零扫描变更探测）。
  /// 计数包含回收站中仍未从系统删除的媒体，以与 MediaStore 总数口径对齐。
  Future<({int activeCount, int maxDateModified, List<String> latestIds})>
      getQuickMediaFingerprint() async {
    final summaryRow = await customSelect(
      '''
      SELECT COUNT(*) AS cnt,
             COALESCE(MAX(date_modified), 0) AS max_mod
        FROM photos
       WHERE status != 'missing'
      ''',
    ).getSingle();
    final latestRows = await customSelect(
      '''
      SELECT media_store_id
        FROM photos
       WHERE status != 'missing'
       ORDER BY date_modified DESC, COALESCE(date_taken, date_modified) DESC
       LIMIT 5
      ''',
    ).get();
    return (
      activeCount: summaryRow.read<int>('cnt'),
      maxDateModified: summaryRow.read<int>('max_mod'),
      latestIds: latestRows
          .map((r) => r.read<String>('media_store_id'))
          .toList(growable: false),
    );
  }

  /// 单遍聚合查询手机本机来源相册（按非空 `relative_path` 归类，排除回收站与 missing）。
  Future<List<SourceAlbumSummary>> getSourceAlbumSummaries() async {
    const normExpr =
        "TRIM(REPLACE(p.relative_path, '\\', '/'), '/ ' || char(9) || char(10) || char(13))";
    final rows = await customSelect(
      '''
      SELECT
        $normExpr AS norm_path,
        COUNT(*) AS photo_count,
        COALESCE(SUM(p.file_size), 0) AS total_bytes,
        MAX(COALESCE(p.date_taken, p.date_modified)) AS latest_time_ms,
        p.media_store_id AS cover_media_store_id
      FROM photos p
      WHERE p.deleted_at IS NULL
        AND p.status != 'missing'
        AND $normExpr != ''
      GROUP BY norm_path
      ORDER BY photo_count DESC, latest_time_ms DESC, norm_path ASC
      ''',
    ).get();

    return rows.map((r) {
      final normPath = r.read<String>('norm_path');
      final latestMs = r.readNullable<int>('latest_time_ms');
      return SourceAlbumSummary(
        relativePath: normPath,
        displayName: SourceAlbumSummary.extractDisplayName(normPath),
        photoCount: r.read<int>('photo_count'),
        totalBytes: r.read<int>('total_bytes'),
        coverMediaStoreId: r.readNullable<String>('cover_media_store_id'),
        latestModifiedAt: latestMs != null && latestMs > 0
            ? DateTime.fromMillisecondsSinceEpoch(latestMs)
            : null,
      );
    }).toList(growable: false);
  }

  /// 按本机来源目录（标准化 `relative_path`）查询未删除且未丢失的媒体列表。
  Future<List<PhotoWithClassification>> getPhotosBySourceAlbum(
    String relativePath, {
    PhotoSortOrder sortOrder = PhotoSortOrder.newestFirst,
  }) async {
    final normalized = SourceAlbumSummary.normalizeRelativePath(relativePath);
    if (normalized.isEmpty) return const [];

    final String orderClause;
    switch (sortOrder) {
      case PhotoSortOrder.oldestFirst:
        orderClause =
            'COALESCE(p.date_taken, p.date_modified) ASC, p.date_modified ASC';
      case PhotoSortOrder.largestFirst:
        orderClause =
            'p.file_size DESC, COALESCE(p.date_taken, p.date_modified) DESC';
      case PhotoSortOrder.confidenceDesc:
        orderClause =
            'COALESCE(c.confidence, -1.0) DESC, COALESCE(p.date_taken, p.date_modified) DESC';
      case PhotoSortOrder.newestFirst:
        orderClause =
            'COALESCE(p.date_taken, p.date_modified) DESC, p.date_modified DESC';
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
       WHERE TRIM(REPLACE(p.relative_path, '\\', '/'), '/ ' || char(9) || char(10) || char(13)) = ?
         AND p.status != 'missing'
         AND p.deleted_at IS NULL
       ORDER BY $orderClause
      ''',
      variables: [Variable.withString(normalized)],
    ).get();
    return rows.map(_mapJoinedPhoto).toList(growable: false);
  }

  Future<int> countVideoPhotos() async {
    final row = await customSelect(
      '''
      SELECT COUNT(*) AS cnt
        FROM photos
       WHERE media_type = 'video'
         AND deleted_at IS NULL
         AND status != 'missing'
      ''',
    ).getSingle();
    return row.read<int>('cnt');
  }

  Future<void> updatePhotoHashes({
    required String photoId,
    required String fileHash,
    String? perceptualHash,
  }) async {
    await (update(photos)..where((t) => t.id.equals(photoId))).write(
      PhotosCompanion(
        fileHash: Value(fileHash),
        perceptualHash:
            perceptualHash != null ? Value(perceptualHash) : const Value.absent(),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Classification Persistence & Reuse
  // ---------------------------------------------------------------------------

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
         AND p.media_type = 'image'
         AND p.deleted_at IS NULL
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
          status: Value(
            isSensitive ? PhotoStatus.sensitive : PhotoStatus.pending,
          ),
          errorMessage: const Value(null),
          updatedAt: Value(now),
        ),
      );
      if (isSensitive) {
        await into(classifications).insertOnConflictUpdate(
          ClassificationsCompanion.insert(
            photoId: photoId,
            categoryId: SystemCategories.excluded,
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
    final now = DateTime.now().millisecondsSinceEpoch;
    await (update(photos)..where((t) => t.id.equals(photoId))).write(
      PhotosCompanion(
        status: const Value(PhotoStatus.classified),
        errorMessage: Value(message),
        updatedAt: Value(now),
      ),
    );
    await into(classifications).insertOnConflictUpdate(
      ClassificationsCompanion.insert(
        photoId: photoId,
        categoryId: SystemCategories.uncategorized,
        confidence: const Value(0.0),
        suggestedName: const Value('读取失败待处理'),
        reason: Value('预处理跳过：$message'),
        updatedAt: now,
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
            privacyFlag: const Value(false),
            updatedAt: Value(now),
          ),
        );
        await _syncFtsForPhoto(photoId);
      }
    });
  }

  /// 规则变更时按范围重置为 pending 并退回「待归类」（始终保留人工覆盖与排除/敏感照片）。
  Future<int> applyRuleRerunScope({
    required RuleRerunScope scope,
    required double confidenceThreshold,
  }) async {
    if (scope == RuleRerunScope.newOnly) return 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    return transaction(() async {
      if (scope == RuleRerunScope.uncategorizedAndLowConfidence) {
        final affected = await customUpdate(
          '''
          UPDATE photos
             SET status = 'pending', updated_at = ?
           WHERE status = 'classified'
             AND privacy_flag = 0
             AND media_type = 'image'
             AND deleted_at IS NULL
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
        await customUpdate(
          '''
          UPDATE classifications
             SET category_id = ?, updated_at = ?
           WHERE is_manual_override = 0
             AND photo_id IN (
               SELECT id FROM photos WHERE status = 'pending' AND privacy_flag = 0
             )
          ''',
          variables: [
            Variable.withString(SystemCategories.uncategorized),
            Variable.withInt(now),
          ],
          updates: {classifications},
        );
        return affected;
      }

      final affected = await customUpdate(
        '''
        UPDATE photos
           SET status = 'pending', updated_at = ?
         WHERE status = 'classified'
           AND privacy_flag = 0
           AND media_type = 'image'
           AND deleted_at IS NULL
           AND id NOT IN (
             SELECT photo_id FROM classifications WHERE is_manual_override = 1
           )
        ''',
        variables: [Variable.withInt(now)],
        updates: {photos},
      );
      await customUpdate(
        '''
        UPDATE classifications
           SET category_id = ?, updated_at = ?
         WHERE is_manual_override = 0
           AND photo_id IN (
             SELECT id FROM photos WHERE status = 'pending' AND privacy_flag = 0
           )
        ''',
        variables: [
          Variable.withString(SystemCategories.uncategorized),
          Variable.withInt(now),
        ],
        updates: {classifications},
      );
      return affected;
    });
  }

  // ---------------------------------------------------------------------------
  // Physical Move Ledger DAO (Milestone 2)
  // ---------------------------------------------------------------------------

  Future<void> insertMoveLedgerEntries(
    List<MoveLedgerCompanion> entries,
  ) async {
    if (entries.isEmpty) return;
    await batch((b) {
      b.insertAll(moveLedger, entries);
    });
  }

  Future<List<MoveLedgerItem>> getMoveLedgerItems() async {
    final rows = await customSelect(
      '''
      SELECT l.*, COALESCE(p.display_name, '') AS photo_display_name
        FROM move_ledger l
        LEFT JOIN photos p ON p.id = l.photo_id
       ORDER BY l.moved_at DESC
      ''',
    ).get();
    return rows
        .map(
          (r) => MoveLedgerItem(
            id: r.read<String>('id'),
            batchId: r.read<String>('batch_id'),
            photoId: r.read<String>('photo_id'),
            photoDisplayName: r.read<String>('photo_display_name'),
            actionType: r.read<String>('action_type'),
            srcPath: r.read<String>('src_path'),
            dstPath: r.read<String>('dst_path'),
            originalMtime: r.read<int>('original_mtime'),
            movedAt: DateTime.fromMillisecondsSinceEpoch(r.read<int>('moved_at')),
            revertedAt: r.readNullable<int>('reverted_at') != null
                ? DateTime.fromMillisecondsSinceEpoch(
                    r.read<int>('reverted_at'),
                  )
                : null,
          ),
        )
        .toList(growable: false);
  }

  Future<void> markLedgerReverted(List<String> ledgerIds) async {
    if (ledgerIds.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    await (update(moveLedger)..where((t) => t.id.isIn(ledgerIds))).write(
      MoveLedgerCompanion(revertedAt: Value(now)),
    );
  }

  /// 将单张照片安全退回「待归类」并置为 pending，供 AI 重新分类拾取（修复 P0-3）。
  Future<void> requeuePhotoForAi(String photoId) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await transaction(() async {
      await (update(photos)..where((t) => t.id.equals(photoId))).write(
        PhotosCompanion(
          status: const Value(PhotoStatus.pending),
          errorMessage: const Value(null),
          updatedAt: Value(now),
        ),
      );
      await into(classifications).insertOnConflictUpdate(
        ClassificationsCompanion.insert(
          photoId: photoId,
          categoryId: SystemCategories.uncategorized,
          confidence: const Value(0.0),
          secondaryCategoryId: const Value(null),
          suggestedName: const Value(''),
          reason: const Value('等待重新 AI 分类'),
          tagsJson: const Value('[]'),
          isManualOverride: const Value(false),
          ruleSetHash: const Value(''),
          modelName: const Value(''),
          promptTokens: const Value(0),
          completionTokens: const Value(0),
          updatedAt: now,
        ),
      );
      await _syncFtsForPhoto(photoId);
    });
  }

  Future<void> updatePhotoLocationAfterPhysicalOp({
    required String photoId,
    required String newPath,
    required String newRelativePath,
    required String newDisplayName,
    String? newMediaStoreId,
  }) async {
    final trimmedMediaId = newMediaStoreId?.trim() ?? '';
    await transaction(() async {
      await (update(photos)..where((t) => t.id.equals(photoId))).write(
        PhotosCompanion(
          contentUri: Value(newPath),
          relativePath: Value(newRelativePath),
          displayName: Value(newDisplayName),
          mediaStoreId: trimmedMediaId.isNotEmpty
              ? Value(trimmedMediaId)
              : const Value.absent(),
          updatedAt: Value(DateTime.now().millisecondsSinceEpoch),
        ),
      );
      await _syncFtsForPhoto(photoId);
    });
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
  // Queries: Category Listing, Full-Text Search & Stats
  // ---------------------------------------------------------------------------

  Future<List<PhotoWithClassification>> getAllIndexedPhotos() async {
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
       WHERE p.status != 'missing'
         AND p.deleted_at IS NULL
         AND p.media_type = 'image'
       ORDER BY COALESCE(p.date_taken, p.date_modified) DESC, p.date_modified DESC
      ''',
    ).get();
    return rows.map(_mapJoinedPhoto).toList(growable: false);
  }

  Future<List<PhotoWithClassification>> getPhotosByCategory(
    String categoryId,
  ) async {
    if (categoryId == SystemCategories.allPhotos) {
      return getAllIndexedPhotos();
    }
    if (categoryId == SystemCategories.trash) {
      return getTrashPhotos();
    }
    if (categoryId == SystemCategories.videos) {
      return getVideoPhotos();
    }
    final String sql;
    final List<Variable<Object>> vars;
    if (categoryId == SystemCategories.excluded) {
      sql = '''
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
             AND p.deleted_at IS NULL
             AND p.media_type = 'image'
           ORDER BY COALESCE(p.date_taken, p.date_modified) DESC, p.date_modified DESC
          ''';
      vars = const [];
    } else if (categoryId == SystemCategories.uncategorized) {
      sql = '''
          SELECT p.*,
                 COALESCE(c.category_id, ?) AS category_id,
                 COALESCE(cat.name, ?) AS category_name,
                 COALESCE(cat.color_value, ?) AS category_color_value,
                 c.confidence,
                 c.secondary_category_id,
                 c.suggested_name,
                 c.reason,
                 c.tags_json,
                 c.is_manual_override,
                 c.model_name
            FROM photos p
            LEFT JOIN classifications c ON c.photo_id = p.id
            LEFT JOIN categories cat ON cat.id = COALESCE(c.category_id, ?)
           WHERE (c.photo_id IS NULL OR c.category_id = ?)
             AND p.status NOT IN ('missing', 'excluded', 'sensitive', 'video')
             AND p.deleted_at IS NULL
             AND p.media_type = 'image'
           ORDER BY COALESCE(p.date_taken, p.date_modified) DESC, p.date_modified DESC
          ''';
      vars = [
        Variable.withString(SystemCategories.uncategorized),
        Variable.withString(SystemCategories.uncategorizedName),
        Variable.withInt(SystemCategories.uncategorizedColor),
        Variable.withString(SystemCategories.uncategorized),
        Variable.withString(SystemCategories.uncategorized),
      ];
    } else {
      sql = '''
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
             AND p.status NOT IN ('missing', 'excluded', 'sensitive', 'video')
             AND p.deleted_at IS NULL
             AND p.media_type = 'image'
           ORDER BY COALESCE(p.date_taken, p.date_modified) DESC, p.date_modified DESC
          ''';
      vars = [Variable.withString(categoryId)];
    }

    final rows = await customSelect(sql, variables: vars).get();
    return rows.map(_mapJoinedPhoto).toList(growable: false);
  }

  Future<List<String>> getTopTags({int limit = 12}) async {
    final rows = await customSelect(
      '''
      SELECT c.tags_json
        FROM classifications c
        JOIN photos p ON p.id = c.photo_id
       WHERE p.status != 'missing'
         AND p.deleted_at IS NULL
         AND p.media_type = 'image'
         AND c.tags_json IS NOT NULL
         AND c.tags_json != ''
         AND c.tags_json != '[]'
      ''',
    ).get();
    final counts = <String, int>{};
    for (final row in rows) {
      final raw = row.readNullable<String>('tags_json');
      if (raw == null || raw.isEmpty) continue;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            final tag = item.toString().trim();
            if (tag.isNotEmpty) {
              counts[tag] = (counts[tag] ?? 0) + 1;
            }
          }
        }
      } catch (_) {
        // 忽略损坏的标签 JSON
      }
    }
    final sorted = counts.entries.toList()
      ..sort((a, b) {
        final cmp = b.value.compareTo(a.value);
        return cmp != 0 ? cmp : a.key.compareTo(b.key);
      });
    return sorted.take(limit).map((e) => e.key).toList(growable: false);
  }

  Future<List<PhotoWithClassification>> searchPhotos(String rawQuery) {
    return searchPhotosAdvanced(PhotoSearchFilter(query: rawQuery));
  }

  Future<List<PhotoWithClassification>> searchPhotosAdvanced(
    PhotoSearchFilter filter,
  ) async {
    if (!filter.hasAnyCriteria) return const [];

    final conditions = <String>[
      "p.status != 'missing'",
      'p.deleted_at IS NULL',
      "p.media_type = 'image'",
    ];
    final variables = <Variable<Object>>[];

    final trimmed = filter.query.trim();
    if (trimmed.isNotEmpty) {
      final tokens = trimmed
          .split(RegExp(r'\s+'))
          .where((e) => e.isNotEmpty)
          .toList(growable: false);

      final ftsTokens = <String>[];
      final shortTokens = <String>[];
      for (final token in tokens) {
        if (token.runes.length >= 3) {
          ftsTokens.add(token);
        } else {
          shortTokens.add(token);
        }
      }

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
    }

    if (filter.startTimeMs != null) {
      conditions.add('COALESCE(p.date_taken, p.date_modified) >= ?');
      variables.add(Variable.withInt(filter.startTimeMs!));
    }
    if (filter.endTimeMs != null) {
      conditions.add('COALESCE(p.date_taken, p.date_modified) <= ?');
      variables.add(Variable.withInt(filter.endTimeMs!));
    }
    if (filter.hasOcrOnly) {
      conditions.add("TRIM(p.ocr_text) != ''");
    }
    if (filter.orientation == 'portrait') {
      conditions.add('p.height > p.width AND p.width > 0');
    } else if (filter.orientation == 'landscape') {
      conditions.add('p.width > p.height AND p.height > 0');
    } else if (filter.orientation == 'square') {
      conditions.add('p.width = p.height AND p.width > 0');
    }
    if (filter.mediaKind == 'gif') {
      conditions.add(
        "(LOWER(p.mime_type) LIKE '%gif%' OR LOWER(p.display_name) LIKE '%.gif')",
      );
    } else if (filter.mediaKind == 'screenshot') {
      conditions.add(
        "(LOWER(p.relative_path) LIKE '%screenshot%' OR LOWER(p.display_name) LIKE '%screenshot%' OR LOWER(p.relative_path) LIKE '%截图%' OR LOWER(p.relative_path) LIKE '%截屏%')",
      );
    }
    if (filter.sourceAlbum != null && filter.sourceAlbum!.trim().isNotEmpty) {
      final escaped = filter.sourceAlbum!
          .trim()
          .replaceAll(r'\', r'\\')
          .replaceAll('%', r'\%')
          .replaceAll('_', r'\_');
      conditions.add("p.relative_path LIKE ? ESCAPE '\\'");
      variables.add(Variable.withString('%$escaped%'));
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
       ORDER BY COALESCE(p.date_taken, p.date_modified) DESC, p.date_modified DESC
       LIMIT 200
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

  Future<LibraryStats> getLibraryStats() async {
    final row = await customSelect(
      '''
      SELECT
        SUM(CASE WHEN p.status != 'missing' AND p.deleted_at IS NULL AND p.media_type = 'image' THEN 1 ELSE 0 END) AS total_photos,
        SUM(CASE WHEN p.status = 'classified' AND p.deleted_at IS NULL AND p.media_type = 'image' THEN 1 ELSE 0 END) AS classified_count,
        SUM(CASE WHEN p.status = 'pending' AND p.privacy_flag = 0 AND p.deleted_at IS NULL AND p.media_type = 'image' THEN 1 ELSE 0 END) AS pending_count,
        SUM(CASE WHEN (p.status = 'sensitive' OR p.privacy_flag = 1) AND p.deleted_at IS NULL AND p.media_type = 'image' THEN 1 ELSE 0 END) AS sensitive_count,
        SUM(CASE WHEN p.status = 'excluded' AND p.deleted_at IS NULL AND p.media_type = 'image' THEN 1 ELSE 0 END) AS excluded_count,
        SUM(CASE WHEN p.duplicate_group_id IS NOT NULL AND p.duplicate_ignored = 0 AND p.status != 'missing' AND p.deleted_at IS NULL AND p.media_type = 'image' THEN 1 ELSE 0 END) AS duplicate_count,
        SUM(CASE WHEN p.deleted_at IS NOT NULL AND p.status != 'missing' THEN 1 ELSE 0 END) AS trash_count,
        SUM(CASE WHEN p.media_type = 'video' AND p.deleted_at IS NULL AND p.status != 'missing' THEN 1 ELSE 0 END) AS video_count,
        SUM(CASE WHEN p.is_favorite = 1 AND p.deleted_at IS NULL AND p.status != 'missing' THEN 1 ELSE 0 END) AS favorite_count,
        COALESCE(SUM(c.prompt_tokens), 0) AS total_prompt_tokens,
        COALESCE(SUM(c.completion_tokens), 0) AS total_completion_tokens
      FROM photos p
      LEFT JOIN classifications c ON c.photo_id = p.id
      ''',
    ).getSingle();

    return LibraryStats(
      totalPhotos: row.readNullable<int>('total_photos') ?? 0,
      classifiedCount: row.readNullable<int>('classified_count') ?? 0,
      pendingCount: row.readNullable<int>('pending_count') ?? 0,
      sensitiveCount: row.readNullable<int>('sensitive_count') ?? 0,
      excludedCount: row.readNullable<int>('excluded_count') ?? 0,
      duplicateCount: row.readNullable<int>('duplicate_count') ?? 0,
      trashCount: row.readNullable<int>('trash_count') ?? 0,
      videoCount: row.readNullable<int>('video_count') ?? 0,
      favoriteCount: row.readNullable<int>('favorite_count') ?? 0,
      totalPromptTokens: row.readNullable<int>('total_prompt_tokens') ?? 0,
      totalCompletionTokens:
          row.readNullable<int>('total_completion_tokens') ?? 0,
    );
  }

  /// 按模型聚合数据库中已落库的分类 Token 消耗（只读查询，兼容升级前历史记录）。
  Future<List<ModelUsageStat>> getModelUsageBreakdown() async {
    final rows = await customSelect(
      '''
      SELECT
        model_name,
        COUNT(*) AS calls,
        COALESCE(SUM(prompt_tokens), 0) AS total_prompt,
        COALESCE(SUM(completion_tokens), 0) AS total_completion
      FROM classifications
      WHERE model_name != ''
        AND model_name != 'manual'
        AND model_name != 'local-privacy-guard'
        AND (prompt_tokens > 0 OR completion_tokens > 0)
      GROUP BY model_name
      ORDER BY (total_prompt + total_completion) DESC
      ''',
    ).get();

    return rows.map((r) {
      final model = r.read<String>('model_name');
      final prompt = r.read<int>('total_prompt');
      final completion = r.read<int>('total_completion');
      return ModelUsageStat(
        model: model,
        calls: r.read<int>('calls'),
        promptTokens: prompt,
        completionTokens: completion,
        estimatedCostCny: AppSettings.estimateCostCny(
          promptTokens: prompt,
          completionTokens: completion,
          model: model,
        ),
      );
    }).toList(growable: false);
  }

  /// 按本地自然日聚合数据库中已落库的分类 Token 与估算费用（只读查询，兼容历史数据）。
  Future<List<DailyUsageStat>> getDailyUsageBreakdown({
    int maxDays = 90,
  }) async {
    final cutoffMs = DateTime.now()
        .subtract(Duration(days: maxDays))
        .millisecondsSinceEpoch;
    final rows = await customSelect(
      '''
      SELECT
        updated_at,
        model_name,
        prompt_tokens,
        completion_tokens
      FROM classifications
      WHERE updated_at >= ?
        AND model_name != ''
        AND model_name != 'manual'
        AND model_name != 'local-privacy-guard'
        AND (prompt_tokens > 0 OR completion_tokens > 0)
      ''',
      variables: [Variable.withInt(cutoffMs)],
    ).get();

    final byDay = <String, DailyUsageStat>{};
    for (final r in rows) {
      final updatedMs = r.read<int>('updated_at');
      if (updatedMs <= 0) continue;
      final dateKey = AppSettings.formatDateKey(
        DateTime.fromMillisecondsSinceEpoch(updatedMs),
      );
      final model = r.read<String>('model_name');
      final prompt = r.read<int>('prompt_tokens');
      final completion = r.read<int>('completion_tokens');
      final cost = AppSettings.estimateCostCny(
        promptTokens: prompt,
        completionTokens: completion,
        model: model,
      );
      final prev = byDay[dateKey];
      byDay[dateKey] = DailyUsageStat(
        dateKey: dateKey,
        calls: (prev?.calls ?? 0) + 1,
        promptTokens: (prev?.promptTokens ?? 0) + prompt,
        completionTokens: (prev?.completionTokens ?? 0) + completion,
        estimatedCostCny: (prev?.estimatedCostCny ?? 0.0) + cost,
      );
    }

    final sorted = byDay.values.toList(growable: false)
      ..sort((a, b) => a.dateKey.compareTo(b.dateKey));
    return sorted;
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
    final deletedAtMs = r.readNullable<int>('deleted_at');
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
      mediaType: r.read<String>('media_type'),
      durationMs: r.read<int>('duration_ms'),
      deletedAt: deletedAtMs != null
          ? DateTime.fromMillisecondsSinceEpoch(deletedAtMs)
          : null,
      isFavorite: (r.readNullable<int>('is_favorite') ?? 0) != 0,
      ocrText: r.read<String>('ocr_text'),
      privacyFlag: r.read<int>('privacy_flag') != 0,
      privacyHitReason: r.read<String>('privacy_hit_reason'),
      status: r.read<String>('status'),
      errorMessage: r.readNullable<String>('error_message'),
      perceptualHash: r.read<String>('perceptual_hash'),
      duplicateGroupId: r.readNullable<String>('duplicate_group_id'),
      duplicateKind: r.read<String>('duplicate_kind'),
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
