import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show Value;
import 'package:photo_manager/photo_manager.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants/system_categories.dart';
import '../database/app_database.dart';

class AlbumFolderInfo {
  const AlbumFolderInfo({
    required this.id,
    required this.name,
    required this.assetCount,
  });

  final String id;
  final String name;
  final int assetCount;
}

class MediaScanSummary {
  const MediaScanSummary({
    required this.scannedCount,
    required this.newOrModifiedCount,
    required this.excludedCount,
    required this.totalPendingCount,
  });

  final int scannedCount;
  final int newOrModifiedCount;
  final int excludedCount;
  final int totalPendingCount;
}

/// 基于 photo_manager 的增量 MediaStore 扫描器与快速文件指纹计算。
class MediaScanService {
  MediaScanService(this._db);

  final AppDatabase _db;
  static const _uuid = Uuid();
  static const int _pageSize = 150;
  static const int _hashChunkBytes = 64 * 1024;

  Future<PermissionState> requestPermission() {
    return PhotoManager.requestPermissionExtend(
      requestOption: const PermissionRequestOption(
        androidPermission: AndroidPermission(
          type: RequestType.image,
          mediaLocation: true,
        ),
      ),
    );
  }

  Future<List<AlbumFolderInfo>> fetchAlbums() async {
    final permission = await requestPermission();
    if (!permission.hasAccess) return const [];
    final paths = await PhotoManager.getAssetPathList(
      type: RequestType.image,
      hasAll: false,
    );
    final result = <AlbumFolderInfo>[];
    for (final path in paths) {
      final count = await path.assetCountAsync;
      if (count <= 0) continue;
      result.add(AlbumFolderInfo(id: path.id, name: path.name, assetCount: count));
    }
    result.sort((a, b) => b.assetCount.compareTo(a.assetCount));
    return result;
  }

  /// 增量扫描所有设备图片，对比 `(media_store_id, date_modified, file_size)`。
  Future<MediaScanSummary> incrementalScan({
    required Set<String> excludedAlbumNames,
  }) async {
    final paths = await PhotoManager.getAssetPathList(
      type: RequestType.image,
      hasAll: true,
    );
    if (paths.isEmpty) {
      await _db.markMissingPhotosNotIn(const {});
      return MediaScanSummary(
        scannedCount: 0,
        newOrModifiedCount: 0,
        excludedCount: 0,
        totalPendingCount: await _db.countPendingPhotos(),
      );
    }

    final allPath = paths.firstWhere(
      (e) => e.isAll,
      orElse: () => paths.first,
    );
    final total = await allPath.assetCountAsync;
    final activeIds = <String>{};
    var scanned = 0;
    var changed = 0;
    var excluded = 0;
    final normalizedExcluded = excludedAlbumNames
        .map((e) => e.trim().toLowerCase())
        .where((e) => e.isNotEmpty)
        .toSet();
    final now = DateTime.now().millisecondsSinceEpoch;

    for (var page = 0; page * _pageSize < total; page++) {
      final assets = await allPath.getAssetListPaged(
        page: page,
        size: _pageSize,
      );
      if (assets.isEmpty) break;
      for (final asset in assets) {
        scanned++;
        activeIds.add(asset.id);
        final relativePath = asset.relativePath ?? '';
        final albumName = _extractAlbumName(relativePath);
        final isExcluded = normalizedExcluded.contains(albumName.toLowerCase()) ||
            normalizedExcluded.contains(relativePath.trim().toLowerCase());

        final existing = await _db.getPhotoByMediaStoreId(asset.id);
        final dateModifiedMs = asset.modifiedDateTime.millisecondsSinceEpoch;
        final dateTakenMs = asset.createDateTime.millisecondsSinceEpoch;
        final displayName = asset.title?.trim().isNotEmpty == true
            ? asset.title!.trim()
            : '${asset.id}.jpg';

        if (isExcluded) {
          excluded++;
          if (existing == null || existing.status != PhotoStatus.excluded) {
            await _db.upsertPhoto(
              PhotosCompanion.insert(
                id: existing?.id ?? _uuid.v4(),
                mediaStoreId: asset.id,
                contentUri: Value(existing?.contentUri ?? ''),
                relativePath: Value(relativePath),
                displayName: displayName,
                fileHash: Value(existing?.fileHash ?? ''),
                fileSize: Value(existing?.fileSize ?? 0),
                dateTaken: Value(dateTakenMs > 0 ? dateTakenMs : null),
                dateModified: dateModifiedMs,
                width: Value(asset.width),
                height: Value(asset.height),
                mimeType: Value(asset.mimeType ?? 'image/jpeg'),
                status: const Value(PhotoStatus.excluded),
                updatedAt: now,
              ),
            );
          }
          continue;
        }

        // 未变动且已存在的照片跳过重复入队（若之前是 excluded 现在移除了排除规则则重置为 pending）。
        if (existing != null &&
            existing.dateModified == dateModifiedMs &&
            existing.status != PhotoStatus.missing &&
            existing.status != PhotoStatus.excluded) {
          continue;
        }

        final file = await asset.file;
        final fileSize = (file != null && await file.exists())
            ? await file.length()
            : (existing?.fileSize ?? 0);

        if (existing != null &&
            existing.dateModified == dateModifiedMs &&
            existing.fileSize == fileSize &&
            existing.status != PhotoStatus.missing &&
            existing.status != PhotoStatus.excluded) {
          continue;
        }

        changed++;
        await _db.upsertPhoto(
          PhotosCompanion.insert(
            id: existing?.id ?? _uuid.v4(),
            mediaStoreId: asset.id,
            contentUri: Value(file?.path ?? ''),
            relativePath: Value(relativePath),
            displayName: displayName,
            fileHash: const Value(''),
            fileSize: Value(fileSize),
            dateTaken: Value(dateTakenMs > 0 ? dateTakenMs : null),
            dateModified: dateModifiedMs,
            width: Value(asset.width),
            height: Value(asset.height),
            mimeType: Value(asset.mimeType ?? 'image/jpeg'),
            status: const Value(PhotoStatus.pending),
            updatedAt: now,
          ),
        );
      }
    }

    await _db.markMissingPhotosNotIn(activeIds);
    return MediaScanSummary(
      scannedCount: scanned,
      newOrModifiedCount: changed,
      excludedCount: excluded,
      totalPendingCount: await _db.countPendingPhotos(),
    );
  }

  /// 快速文件指纹：头 64KB + 尾 64KB + 文件字节数计算 SHA-256（取前 24 位）。
  Future<String> computeFastFileHash(File file) async {
    final length = await file.length();
    final raf = await file.open();
    try {
      final bytesBuilder = BytesBuilder(copy: false);
      final headLen = length < _hashChunkBytes ? length : _hashChunkBytes;
      bytesBuilder.add(await raf.read(headLen));
      if (length > _hashChunkBytes) {
        final tailOffset = length - _hashChunkBytes;
        await raf.setPosition(tailOffset < headLen ? headLen : tailOffset);
        bytesBuilder.add(await raf.read(length - (tailOffset < headLen ? headLen : tailOffset)));
      }
      final sizeBytes = ByteData(8)..setInt64(0, length);
      bytesBuilder.add(sizeBytes.buffer.asUint8List());
      final digest = sha256.convert(bytesBuilder.takeBytes());
      return digest.toString().substring(0, 24);
    } finally {
      await raf.close();
    }
  }

  static String _extractAlbumName(String relativePath) {
    final cleaned = relativePath.replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '');
    if (cleaned.isEmpty) return '未知相册';
    final segments = cleaned.split('/').where((s) => s.isNotEmpty).toList();
    return segments.isEmpty ? '未知相册' : segments.last;
  }
}
