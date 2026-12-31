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
  });

  final String batchId;
  final int succeeded;
  final int skippedCamera;
  final int skippedAppResource;
  final int failed;
  final List<String> errors;
}

class PhysicalOrganizerService {
  PhysicalOrganizerService(this._db, this._nativeOps);

  final AppDatabase _db;
  final NativeFileOpsService _nativeOps;
  static const _uuid = Uuid();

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

      if (MediaPathGuard.isAppOrCacheResourcePath(photo.relativePath, srcPath)) {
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
}
