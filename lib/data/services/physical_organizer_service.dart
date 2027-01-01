import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:photo_manager/photo_manager.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants/system_categories.dart';
import '../../core/utils/media_path_guard.dart';
import '../../core/utils/naming_formatter.dart';
import '../database/app_database.dart';
import '../models/domain_models.dart';
import 'native_file_ops_service.dart';

class PhysicalOrganizeSummary {
  const PhysicalOrganizeSummary({
    required this.batchId,
    required this.succeeded,
    required this.skippedCamera,
    this.skippedAppResource = 0,
    required this.failed,
    this.errors = const [],
    this.needsAllFilesPermission = false,
    this.updatedPath,
    this.updatedDisplayName,
  });

  final String batchId;
  final int succeeded;
  final int skippedCamera;
  final int skippedAppResource;
  final int failed;
  final List<String> errors;
  final bool needsAllFilesPermission;
  final String? updatedPath;
  final String? updatedDisplayName;
}

class PhysicalOrganizerService {
  PhysicalOrganizerService(this._db, this._nativeOps);

  final AppDatabase _db;
  final NativeFileOpsService _nativeOps;
  static const _uuid = Uuid();

  /// 清洗目标相对文件夹路径（统一 `/`、剔除空段及 `.`/`..`）。
  static String sanitizeTargetRelativeFolder(String raw) {
    final normalized = raw.trim().replaceAll('\\', '/');
    if (normalized.isEmpty) return '';
    final segments = normalized
        .split('/')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty && s != '.' && s != '..')
        .toList(growable: false);
    return segments.join('/');
  }

  /// 物理移动单张照片至用户指定的相对相册文件夹（保持原文件名并记录 `move_ledger`）。
  Future<PhysicalOrganizeSummary> movePhotoToFolder({
    required PhotoWithClassification photo,
    required String targetRelativeFolder,
  }) async {
    final batchId = _uuid.v4();
    if (photo.isVideo) {
      return PhysicalOrganizeSummary(
        batchId: batchId,
        succeeded: 0,
        skippedCamera: 0,
        failed: 1,
        errors: ['${photo.displayName}：视频请使用专属视频移动入口'],
      );
    }

    final hasAccess = await _nativeOps.hasAllFilesAccess();
    if (!hasAccess) {
      return PhysicalOrganizeSummary(
        batchId: batchId,
        succeeded: 0,
        skippedCamera: 0,
        failed: 1,
        needsAllFilesPermission: true,
        errors: const ['未授予「所有文件访问权限」，请先授权后再移动'],
      );
    }

    final cleanedTarget = sanitizeTargetRelativeFolder(targetRelativeFolder);
    if (cleanedTarget.isEmpty ||
        MediaPathGuard.isAppOrCacheResourcePath(cleanedTarget, cleanedTarget)) {
      return PhysicalOrganizeSummary(
        batchId: batchId,
        succeeded: 0,
        skippedCamera: 0,
        failed: 1,
        errors: const ['目标文件夹无效或不允许移入应用缓存目录'],
      );
    }

    var srcPath = photo.contentUri;
    if (srcPath.isEmpty || !File(srcPath).existsSync()) {
      final asset = await AssetEntity.fromId(photo.mediaStoreId);
      final file = await asset?.file;
      srcPath = file?.path ?? '';
    }
    if (srcPath.isEmpty || !File(srcPath).existsSync()) {
      return PhysicalOrganizeSummary(
        batchId: batchId,
        succeeded: 0,
        skippedCamera: 0,
        failed: 1,
        errors: ['${photo.displayName}：原文件不存在'],
      );
    }

    final storageRoot = await _nativeOps.getExternalStorageRoot();
    final relSrcForGuard = _toRelativePathWithFile(srcPath, storageRoot);
    if (MediaPathGuard.isAppOrCacheResourcePath(
      photo.relativePath,
      relSrcForGuard,
    )) {
      return PhysicalOrganizeSummary(
        batchId: batchId,
        succeeded: 0,
        skippedCamera: 0,
        skippedAppResource: 1,
        failed: 1,
        errors: const ['应用缓存或资源目录文件不允许移动'],
      );
    }

    final dstDir = p.join(storageRoot, cleanedTarget);
    final normalizedSrcDir = p
        .dirname(srcPath)
        .replaceAll('\\', '/')
        .replaceAll(RegExp(r'/+$'), '')
        .toLowerCase();
    final normalizedDstDir = dstDir
        .replaceAll('\\', '/')
        .replaceAll(RegExp(r'/+$'), '')
        .toLowerCase();
    if (normalizedSrcDir == normalizedDstDir) {
      return PhysicalOrganizeSummary(
        batchId: batchId,
        succeeded: 1,
        skippedCamera: 0,
        failed: 0,
        updatedPath: srcPath,
        updatedDisplayName: p.basename(srcPath),
      );
    }

    final mtime = File(srcPath).lastModifiedSync().millisecondsSinceEpoch;
    final outcomes = await _nativeOps.executeBatchOperations([
      FileOpRequest(
        photoId: photo.photoId,
        srcPath: srcPath,
        dstDir: dstDir,
        dstFileName: p.basename(srcPath),
        originalMtime: mtime,
      ),
    ]);
    if (outcomes.isEmpty) {
      return PhysicalOrganizeSummary(
        batchId: batchId,
        succeeded: 0,
        skippedCamera: 0,
        failed: 1,
        errors: const ['原生文件服务未返回执行结果'],
      );
    }

    final outcome = outcomes.first;
    if (!outcome.ok || outcome.dstPath == null) {
      return PhysicalOrganizeSummary(
        batchId: batchId,
        succeeded: 0,
        skippedCamera: 0,
        failed: 1,
        errors: [outcome.error ?? '移动失败'],
      );
    }

    final newDisplayName = p.basename(outcome.dstPath!);
    final newRelativePath = _toRelativePath(outcome.dstPath!, storageRoot);
    if (outcome.dstPath != outcome.srcPath) {
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.insertMoveLedgerEntries([
        MoveLedgerCompanion.insert(
          id: _uuid.v4(),
          batchId: batchId,
          photoId: photo.photoId,
          actionType: PhysicalActionType.move,
          srcPath: outcome.srcPath,
          dstPath: outcome.dstPath!,
          originalMtime: outcome.originalMtime ?? mtime,
          movedAt: now,
        ),
      ]);
      await _db.updatePhotoLocationAfterPhysicalOp(
        photoId: photo.photoId,
        newPath: outcome.dstPath!,
        newRelativePath: newRelativePath,
        newDisplayName: newDisplayName,
        newMediaStoreId: outcome.newMediaStoreId,
      );
    }

    return PhysicalOrganizeSummary(
      batchId: batchId,
      succeeded: 1,
      skippedCamera: 0,
      failed: 0,
      updatedPath: outcome.dstPath,
      updatedDisplayName: newDisplayName,
    );
  }

  /// 批量执行物理移动/重命名事务，并记录 `move_ledger` 供一键撤销。
  Future<PhysicalOrganizeSummary> organizePhotos({
    required List<PhotoWithClassification> photos,
    required Map<String, CategoryRuleModel> categoryMap,
    required String actionType,
    required String namingTemplate,
    required bool cameraVirtualOnly,
  }) async {
    final batchId = _uuid.v4();
    if (photos.isEmpty) {
      return PhysicalOrganizeSummary(
        batchId: batchId,
        succeeded: 0,
        skippedCamera: 0,
        failed: 0,
      );
    }

    final storageRoot = await _nativeOps.getExternalStorageRoot();
    final requests = <FileOpRequest>[];
    var skippedCamera = 0;
    var skippedAppResource = 0;
    final errors = <String>[];

    for (final photo in photos) {
      if (photo.isVideo) {
        errors.add('${photo.displayName}：视频请使用专属视频移动入口');
        continue;
      }
      var srcPath = photo.contentUri;
      if (srcPath.isEmpty || !File(srcPath).existsSync()) {
        final asset = await AssetEntity.fromId(photo.mediaStoreId);
        final file = await asset?.file;
        srcPath = file?.path ?? '';
      }
      if (srcPath.isEmpty || !File(srcPath).existsSync()) {
        errors.add('${photo.displayName}：原文件不存在');
        continue;
      }

      final relSrcForGuard = _toRelativePathWithFile(srcPath, storageRoot);
      if (MediaPathGuard.isAppOrCacheResourcePath(
        photo.relativePath,
        relSrcForGuard,
      )) {
        skippedAppResource++;
        continue;
      }

      if (cameraVirtualOnly &&
          (NativeFileOpsService.isCameraPath(photo.relativePath) ||
              NativeFileOpsService.isCameraPath(srcPath))) {
        skippedCamera++;
        continue;
      }

      final cat = categoryMap[photo.categoryId ?? ''];
      final catName = cat?.name ?? SystemCategories.uncategorizedName;
      final srcDir = p.dirname(srcPath);
      final rawTargetRel = (cat?.targetFolder.trim().isNotEmpty == true)
          ? cat!.targetFolder.trim()
          : '${AppDefaults.defaultTargetFolderRoot}/$catName';
      final safeSegments = rawTargetRel
          .replaceAll('\\', '/')
          .split('/')
          .where((s) => s.isNotEmpty && s != '.' && s != '..')
          .toList(growable: false);
      final targetRelFolder = safeSegments.isEmpty
          ? '${AppDefaults.defaultTargetFolderRoot}/$catName'
          : safeSegments.join('/');
      final dstDir = actionType == PhysicalActionType.rename
          ? srcDir
          : p.join(storageRoot, targetRelFolder);

      final dstFileName = actionType == PhysicalActionType.move
          ? p.basename(srcPath)
          : NamingFormatter.formatFileName(
              template: namingTemplate,
              categoryName: catName,
              suggestedTitle: photo.suggestedName ?? photo.displayName,
              originalFileName: p.basename(srcPath),
              dateTaken: photo.dateTaken,
              dateModified: photo.dateModified,
            );

      final mtime = File(srcPath).lastModifiedSync().millisecondsSinceEpoch;
      requests.add(
        FileOpRequest(
          photoId: photo.photoId,
          srcPath: srcPath,
          dstDir: dstDir,
          dstFileName: dstFileName,
          originalMtime: mtime,
        ),
      );
    }

    if (requests.isEmpty) {
      return PhysicalOrganizeSummary(
        batchId: batchId,
        succeeded: 0,
        skippedCamera: skippedCamera,
        skippedAppResource: skippedAppResource,
        failed: errors.length,
        errors: errors,
      );
    }

    final outcomes = await _nativeOps.executeBatchOperations(requests);
    final ledgerEntries = <MoveLedgerCompanion>[];
    var succeeded = 0;
    final now = DateTime.now().millisecondsSinceEpoch;

    for (final outcome in outcomes) {
      if (!outcome.ok || outcome.dstPath == null) {
        errors.add(outcome.error ?? '整理失败');
        continue;
      }
      if (outcome.dstPath == outcome.srcPath) {
        succeeded++;
        continue;
      }
      succeeded++;
      ledgerEntries.add(
        MoveLedgerCompanion.insert(
          id: _uuid.v4(),
          batchId: batchId,
          photoId: outcome.photoId,
          actionType: actionType,
          srcPath: outcome.srcPath,
          dstPath: outcome.dstPath!,
          originalMtime: outcome.originalMtime ?? now,
          movedAt: now,
        ),
      );

      final newRelative = _toRelativePath(outcome.dstPath!, storageRoot);
      await _db.updatePhotoLocationAfterPhysicalOp(
        photoId: outcome.photoId,
        newPath: outcome.dstPath!,
        newRelativePath: newRelative,
        newDisplayName: p.basename(outcome.dstPath!),
        newMediaStoreId: outcome.newMediaStoreId,
      );
    }

    await _db.insertMoveLedgerEntries(ledgerEntries);
    return PhysicalOrganizeSummary(
      batchId: batchId,
      succeeded: succeeded,
      skippedCamera: skippedCamera,
      skippedAppResource: skippedAppResource,
      failed: errors.length,
      errors: errors,
    );
  }

  /// 物理重命名单张照片或单个视频（同目录原地改名，强制保留原扩展名并记录 move_ledger）。
  Future<PhysicalOrganizeSummary> renamePhotoOrVideo({
    required PhotoWithClassification item,
    required String newStemName,
  }) async {
    final batchId = _uuid.v4();
    final hasAccess = await _nativeOps.hasAllFilesAccess();
    if (!hasAccess) {
      return PhysicalOrganizeSummary(
        batchId: batchId,
        succeeded: 0,
        skippedCamera: 0,
        failed: 1,
        needsAllFilesPermission: true,
        errors: const ['未授予「所有文件访问权限」，请先授权后再重命名'],
      );
    }

    var srcPath = item.contentUri;
    if (srcPath.isEmpty || !File(srcPath).existsSync()) {
      final asset = await AssetEntity.fromId(item.mediaStoreId);
      final file = await asset?.file;
      srcPath = file?.path ?? '';
    }
    if (srcPath.isEmpty || !File(srcPath).existsSync()) {
      return PhysicalOrganizeSummary(
        batchId: batchId,
        succeeded: 0,
        skippedCamera: 0,
        failed: 1,
        errors: ['${item.displayName}：原文件不存在'],
      );
    }

    final storageRoot = await _nativeOps.getExternalStorageRoot();
    final relSrcForGuard = _toRelativePathWithFile(srcPath, storageRoot);
    if (MediaPathGuard.isAppOrCacheResourcePath(
      item.relativePath,
      relSrcForGuard,
    )) {
      return PhysicalOrganizeSummary(
        batchId: batchId,
        succeeded: 0,
        skippedCamera: 0,
        skippedAppResource: 1,
        failed: 1,
        errors: const ['应用缓存或资源目录文件不允许重命名'],
      );
    }

    final originalBaseName = p.basename(srcPath);
    final originalExt = _extractPreservedExtension(
      originalBaseName.isNotEmpty ? originalBaseName : item.displayName,
    );

    var rawStem = newStemName.trim();
    if (originalExt.isNotEmpty &&
        rawStem.toLowerCase().endsWith(originalExt.toLowerCase())) {
      rawStem = rawStem.substring(0, rawStem.length - originalExt.length).trim();
    }
    final sanitizedStem = NamingFormatter.sanitizeSegment(rawStem, fallback: '');
    if (sanitizedStem.isEmpty) {
      return PhysicalOrganizeSummary(
        batchId: batchId,
        succeeded: 0,
        skippedCamera: 0,
        failed: 1,
        errors: const ['文件名无效，请输入包含有效字符的名称'],
      );
    }

    final maxStemBytes =
        (120 - utf8.encode(originalExt).length).clamp(12, 240);
    final truncatedStem =
        NamingFormatter.truncateByUtf8Bytes(sanitizedStem, maxStemBytes);
    final finalStem = truncatedStem.isEmpty ? sanitizedStem : truncatedStem;
    final dstFileName = '$finalStem$originalExt';

    if (originalBaseName == dstFileName) {
      return PhysicalOrganizeSummary(
        batchId: batchId,
        succeeded: 1,
        skippedCamera: 0,
        failed: 0,
        updatedPath: srcPath,
        updatedDisplayName: dstFileName,
      );
    }

    final srcDir = p.dirname(srcPath);
    final mtime = File(srcPath).lastModifiedSync().millisecondsSinceEpoch;
    final outcomes = await _nativeOps.executeBatchOperations([
      FileOpRequest(
        photoId: item.photoId,
        srcPath: srcPath,
        dstDir: srcDir,
        dstFileName: dstFileName,
        originalMtime: mtime,
      ),
    ]);

    if (outcomes.isEmpty) {
      return PhysicalOrganizeSummary(
        batchId: batchId,
        succeeded: 0,
        skippedCamera: 0,
        failed: 1,
        errors: const ['原生文件服务未返回执行结果'],
      );
    }

    final outcome = outcomes.first;
    if (!outcome.ok || outcome.dstPath == null) {
      return PhysicalOrganizeSummary(
        batchId: batchId,
        succeeded: 0,
        skippedCamera: 0,
        failed: 1,
        errors: [outcome.error ?? '重命名失败'],
      );
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    final newDisplayName = p.basename(outcome.dstPath!);
    final newRelativePath = _toRelativePath(outcome.dstPath!, storageRoot);
    if (outcome.dstPath != outcome.srcPath) {
      await _db.insertMoveLedgerEntries([
        MoveLedgerCompanion.insert(
          id: _uuid.v4(),
          batchId: batchId,
          photoId: item.photoId,
          actionType: PhysicalActionType.rename,
          srcPath: outcome.srcPath,
          dstPath: outcome.dstPath!,
          originalMtime: outcome.originalMtime ?? mtime,
          movedAt: now,
        ),
      ]);
      await _db.updatePhotoLocationAfterPhysicalOp(
        photoId: item.photoId,
        newPath: outcome.dstPath!,
        newRelativePath: newRelativePath,
        newDisplayName: newDisplayName,
        newMediaStoreId: outcome.newMediaStoreId,
      );
    }

    return PhysicalOrganizeSummary(
      batchId: batchId,
      succeeded: 1,
      skippedCamera: 0,
      failed: 0,
      updatedPath: outcome.dstPath,
      updatedDisplayName: newDisplayName,
    );
  }

  /// 物理移动视频至星匣唯一允许的视频目录 `<storage>/Movies/Starfolio`，并写入 `move_ledger`。
  Future<PhysicalOrganizeSummary> moveVideosToAppFolder({
    required List<PhotoWithClassification> videos,
  }) async {
    final batchId = _uuid.v4();
    if (videos.isEmpty) {
      return PhysicalOrganizeSummary(
        batchId: batchId,
        succeeded: 0,
        skippedCamera: 0,
        failed: 0,
      );
    }

    final hasAccess = await _nativeOps.hasAllFilesAccess();
    if (!hasAccess) {
      return PhysicalOrganizeSummary(
        batchId: batchId,
        succeeded: 0,
        skippedCamera: 0,
        failed: videos.length,
        needsAllFilesPermission: true,
        errors: const ['未授予「所有文件访问权限」，请先授权后再移动视频'],
      );
    }

    final storageRoot = await _nativeOps.getExternalStorageRoot();
    final dstDir = p.join(storageRoot, AppDefaults.defaultVideoFolder);
    final normalizedDstDir =
        dstDir.replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '').toLowerCase();

    final requests = <FileOpRequest>[];
    final errors = <String>[];
    var skippedAppResource = 0;
    var alreadyInTarget = 0;

    for (final item in videos) {
      if (!item.isVideo) {
        errors.add('${item.displayName}：不是视频文件，已拒绝移动');
        continue;
      }

      var srcPath = item.contentUri;
      if (srcPath.isEmpty || !File(srcPath).existsSync()) {
        final asset = await AssetEntity.fromId(item.mediaStoreId);
        final file = await asset?.file;
        srcPath = file?.path ?? '';
      }
      if (srcPath.isEmpty || !File(srcPath).existsSync()) {
        errors.add('${item.displayName}：原视频文件不存在');
        continue;
      }

      final relSrcForGuard = _toRelativePathWithFile(srcPath, storageRoot);
      if (MediaPathGuard.isAppOrCacheResourcePath(
        item.relativePath,
        relSrcForGuard,
      )) {
        skippedAppResource++;
        continue;
      }

      final normalizedSrcDir = p
          .dirname(srcPath)
          .replaceAll('\\', '/')
          .replaceAll(RegExp(r'/+$'), '')
          .toLowerCase();
      if (normalizedSrcDir == normalizedDstDir) {
        alreadyInTarget++;
        continue;
      }

      final mtime = File(srcPath).lastModifiedSync().millisecondsSinceEpoch;
      requests.add(
        FileOpRequest(
          photoId: item.photoId,
          srcPath: srcPath,
          dstDir: dstDir,
          dstFileName: p.basename(srcPath),
          originalMtime: mtime,
        ),
      );
    }

    if (requests.isEmpty) {
      return PhysicalOrganizeSummary(
        batchId: batchId,
        succeeded: alreadyInTarget,
        skippedCamera: 0,
        skippedAppResource: skippedAppResource,
        failed: errors.length,
        errors: errors,
      );
    }

    final outcomes = await _nativeOps.executeBatchOperations(requests);
    final ledgerEntries = <MoveLedgerCompanion>[];
    var succeeded = alreadyInTarget;
    final now = DateTime.now().millisecondsSinceEpoch;

    for (final outcome in outcomes) {
      if (!outcome.ok || outcome.dstPath == null) {
        errors.add(outcome.error ?? '视频移动失败');
        continue;
      }
      if (outcome.dstPath == outcome.srcPath) {
        succeeded++;
        continue;
      }
      succeeded++;
      ledgerEntries.add(
        MoveLedgerCompanion.insert(
          id: _uuid.v4(),
          batchId: batchId,
          photoId: outcome.photoId,
          actionType: PhysicalActionType.move,
          srcPath: outcome.srcPath,
          dstPath: outcome.dstPath!,
          originalMtime: outcome.originalMtime ?? now,
          movedAt: now,
        ),
      );
      await _db.updatePhotoLocationAfterPhysicalOp(
        photoId: outcome.photoId,
        newPath: outcome.dstPath!,
        newRelativePath: _toRelativePath(outcome.dstPath!, storageRoot),
        newDisplayName: p.basename(outcome.dstPath!),
        newMediaStoreId: outcome.newMediaStoreId,
      );
    }

    await _db.insertMoveLedgerEntries(ledgerEntries);
    return PhysicalOrganizeSummary(
      batchId: batchId,
      succeeded: succeeded,
      skippedCamera: 0,
      skippedAppResource: skippedAppResource,
      failed: errors.length,
      errors: errors,
    );
  }

  /// 一键撤销单条或同批次物理操作，恢复原目录、原文件名与原时间戳。
  Future<({int reverted, int failed, List<String> errors})> revertItems(
    List<MoveLedgerItem> items,
  ) async {
    final activeItems = items.where((e) => !e.isReverted).toList();
    if (activeItems.isEmpty) {
      return (reverted: 0, failed: 0, errors: const <String>[]);
    }

    final storageRoot = await _nativeOps.getExternalStorageRoot();
    final outcomes = await _nativeOps.revertBatchOperations(
      activeItems
          .map(
            (e) => {
              'ledgerId': e.id,
              'srcPath': e.srcPath,
              'dstPath': e.dstPath,
              'originalMtime': e.originalMtime,
            },
          )
          .toList(growable: false),
    );

    final okLedgerIds = <String>[];
    final errors = <String>[];
    final byId = {for (final i in activeItems) i.id: i};

    for (final outcome in outcomes) {
      if (!outcome.ok) {
        errors.add(outcome.error ?? '撤销失败');
        continue;
      }
      okLedgerIds.add(outcome.ledgerId);
      final entry = byId[outcome.ledgerId];
      final restoredPath = outcome.restoredPath ?? entry?.srcPath;
      if (entry != null && restoredPath != null) {
        await _db.updatePhotoLocationAfterPhysicalOp(
          photoId: entry.photoId,
          newPath: restoredPath,
          newRelativePath: _toRelativePath(restoredPath, storageRoot),
          newDisplayName: p.basename(restoredPath),
          newMediaStoreId: outcome.newMediaStoreId,
        );
      }
    }

    await _db.markLedgerReverted(okLedgerIds);
    return (
      reverted: okLedgerIds.length,
      failed: errors.length,
      errors: errors,
    );
  }

  String _toRelativePath(String fullPath, String storageRoot) {
    final normalizedFull = fullPath.replaceAll('\\', '/');
    final normalizedRoot = storageRoot.replaceAll('\\', '/');
    final dir = p.posix.dirname(normalizedFull);
    if (dir.startsWith(normalizedRoot)) {
      return dir.substring(normalizedRoot.length).replaceFirst(RegExp(r'^/'), '');
    }
    return dir;
  }

  String _toRelativePathWithFile(String fullPath, String storageRoot) {
    final normalizedFull = fullPath.replaceAll('\\', '/');
    final normalizedRoot =
        storageRoot.replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '');
    if (normalizedRoot.isNotEmpty &&
        normalizedFull.startsWith('$normalizedRoot/')) {
      return normalizedFull.substring(normalizedRoot.length + 1);
    }
    return normalizedFull;
  }

  static String _extractPreservedExtension(String fileName) {
    final rawExt = p.extension(fileName).trim();
    if (rawExt.isEmpty || rawExt.length > 10) return '';
    final cleaned = rawExt.replaceAll(RegExp(r'[^.A-Za-z0-9]'), '');
    if (!cleaned.startsWith('.') || cleaned.length < 2) return '';
    return cleaned;
  }
}
