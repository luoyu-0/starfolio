import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:starfolio/core/constants/system_categories.dart';
import 'package:starfolio/data/database/app_database.dart';
import 'package:starfolio/data/services/native_file_ops_service.dart';
import 'package:starfolio/data/services/physical_organizer_service.dart';

class _FakeNativeFileOps extends NativeFileOpsService {
  _FakeNativeFileOps({
    required this.storageRoot,
    this.hasAccess = true,
  });

  final String storageRoot;
  final bool hasAccess;
  final List<FileOpRequest> recordedRequests = [];

  @override
  Future<bool> hasAllFilesAccess() async => hasAccess;

  @override
  Future<String> getExternalStorageRoot() async => storageRoot;

  @override
  Future<List<FileOpOutcome>> executeBatchOperations(
    List<FileOpRequest> operations,
  ) async {
    recordedRequests.addAll(operations);
    final outcomes = <FileOpOutcome>[];
    for (final op in operations) {
      final dstFile = File(p.join(op.dstDir, op.dstFileName));
      await dstFile.parent.create(recursive: true);
      await File(op.srcPath).copy(dstFile.path);
      await File(op.srcPath).delete();
      outcomes.add(
        FileOpOutcome(
          photoId: op.photoId,
          srcPath: op.srcPath,
          ok: true,
          dstPath: dstFile.path,
          originalMtime: op.originalMtime,
          newMediaStoreId: 'ms_new_1',
        ),
      );
    }
    return outcomes;
  }
}

void main() {
  late Directory tempRoot;
  late AppDatabase db;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('starfolio_move_test_');
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  test('sanitizeTargetRelativeFolder strips dots, backslashes, and slashes', () {
    expect(
      PhysicalOrganizerService.sanitizeTargetRelativeFolder(
        r' \Pictures\..\ 壁纸 / 精选 /./ ',
      ),
      'Pictures/壁纸/精选',
    );
    expect(PhysicalOrganizerService.sanitizeTargetRelativeFolder(' /../. '), '');
  });

  test('movePhotoToFolder checks permission, cache guard, same dir, and moves',
      () async {
    final srcDir = Directory(p.join(tempRoot.path, 'Pictures', 'Bilibili'));
    await srcDir.create(recursive: true);
    final srcFile = File(p.join(srcDir.path, 'bili_01.png'));
    await srcFile.writeAsBytes(const [1, 2, 3, 4]);

    final now = DateTime(2027, 1, 1);
    await db.upsertScannedPhotoAsUncategorized(
      photoId: 'p_move_1',
      photoCompanion: PhotosCompanion.insert(
        id: 'p_move_1',
        mediaStoreId: 'ms_old_1',
        contentUri: Value(srcFile.path),
        relativePath: const Value('Pictures/Bilibili'),
        displayName: 'bili_01.png',
        dateModified: now.millisecondsSinceEpoch,
        updatedAt: now.millisecondsSinceEpoch,
      ),
    );
    final detail = (await db.getPhotoDetail('p_move_1'))!;

    // 1. 无权限返回 needsAllFilesPermission
    final noPermSvc = PhysicalOrganizerService(
      db,
      _FakeNativeFileOps(storageRoot: tempRoot.path, hasAccess: false),
    );
    final noPermRes = await noPermSvc.movePhotoToFolder(
      photo: detail,
      targetRelativeFolder: 'Pictures/Wallpaper',
    );
    expect(noPermRes.needsAllFilesPermission, isTrue);
    expect(noPermRes.succeeded, 0);

    // 2. 拒绝移入应用缓存目录
    final fakeOps = _FakeNativeFileOps(storageRoot: tempRoot.path);
    final svc = PhysicalOrganizerService(db, fakeOps);
    final blockedRes = await svc.movePhotoToFolder(
      photo: detail,
      targetRelativeFolder: 'Android/data/com.example/cache',
    );
    expect(blockedRes.succeeded, 0);
    expect(blockedRes.failed, 1);
    expect(fakeOps.recordedRequests, isEmpty);

    // 3. 同目录跳过不发起原生文件操作
    final sameRes = await svc.movePhotoToFolder(
      photo: detail,
      targetRelativeFolder: 'Pictures/Bilibili',
    );
    expect(sameRes.succeeded, 1);
    expect(fakeOps.recordedRequests, isEmpty);

    // 4. 正常移动到新文件夹并记录 move_ledger + 更新 DB
    final movedRes = await svc.movePhotoToFolder(
      photo: detail,
      targetRelativeFolder: 'Pictures/Wallpaper',
    );
    expect(movedRes.succeeded, 1);
    expect(movedRes.updatedDisplayName, 'bili_01.png');
    expect(fakeOps.recordedRequests.length, 1);
    expect(
      fakeOps.recordedRequests.first.dstDir,
      p.join(tempRoot.path, 'Pictures/Wallpaper'),
    );

    final updated = await db.getPhotoDetail('p_move_1');
    expect(updated?.relativePath, 'Pictures/Wallpaper');
    expect(updated?.mediaStoreId, 'ms_new_1');
    final ledger = await db.getMoveLedgerItems();
    expect(ledger.length, 1);
    expect(ledger.first.actionType, PhysicalActionType.move);
    expect(ledger.first.photoId, 'p_move_1');
  });
}
