import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show Value;
import 'package:photo_manager/photo_manager.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants/system_categories.dart';
import '../../core/utils/media_path_guard.dart';
import '../../core/utils/perceptual_hash.dart';
import '../database/app_database.dart';

class AlbumFolderInfo {
  const AlbumFolderInfo({
    required this.id,
    required this.name,
    required this.assetCount,
    this.relativePath = '',
    this.sampleMediaStoreId = '',
  });

  final String id;
  final String name;
  final int assetCount;
  final String relativePath;
  final String sampleMediaStoreId;
}

class MediaScanSummary {
  const MediaScanSummary({
    required this.scannedCount,
    required this.newOrModifiedCount,
    required this.excludedCount,
    required this.duplicatePhotoCount,
    required this.totalPendingCount,
  });

  final int scannedCount;
  final int newOrModifiedCount;
  final int excludedCount;
  final int duplicatePhotoCount;
  final int totalPendingCount;
}

/// 基于 photo_manager 的增量 MediaStore 扫描器：
/// - 新图/变动图直接入库「待归类（uncategorized）」兜底类；
/// - 同步计算快速 fileHash 与零依赖 64-bit dHash 并聚类「重复与相似」虚拟相册。
class MediaScanService {
  MediaScanService(this._db);

  final AppDatabase _db;
  static const _uuid = Uuid();
  static const int _pageSize = 120;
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
      String relativePath = '';
      String sampleMediaStoreId = '';
      try {
        final first = await path.getAssetListPaged(page: 0, size: 1);
        if (first.isNotEmpty) {
          sampleMediaStoreId = first.first.id;
          relativePath = (first.first.relativePath ?? '')
              .replaceAll('\\', '/')
              .replaceAll(RegExp(r'/+$'), '');
        }
      } catch (_) {
        relativePath = '';
        sampleMediaStoreId = '';
      }
      result.add(
        AlbumFolderInfo(
          id: path.id,
          name: path.name,
          assetCount: count,
          relativePath: relativePath,
          sampleMediaStoreId: sampleMediaStoreId,
        ),
      );
    }
    result.sort((a, b) => b.assetCount.compareTo(a.assetCount));
    return result;
  }

  Future<MediaScanSummary> incrementalScan({
    required Set<String> excludedAlbumNames,
    bool excludeAppResources = true,
    bool onlyUserPhotoDirs = true,
    bool computeDuplicateHashes = true,
    void Function()? onPageSynced,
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
        duplicatePhotoCount: 0,
        totalPendingCount: await _db.countPendingPhotos(),
      );
    }

    final allPath = paths.firstWhere((e) => e.isAll, orElse: () => paths.first);
    final total = await allPath.assetCountAsync;
    // 一次性预加载轻量扫描索引，避免大相册逐张查询 SQLite。
    final existingIndex = await _db.getPhotoScanIndex();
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
        if (scanned % 30 == 0) {
          await Future<void>.delayed(Duration.zero);
        }
        activeIds.add(asset.id);
        final relativePath = asset.relativePath ?? '';
        final albumName = _extractAlbumName(relativePath);
        final existing = existingIndex[asset.id];
        final isExcluded = MediaPathGuard.shouldExcludeFromScan(
          relativePath: relativePath,
          contentUri: existing?.contentUri ?? '',
          excludeAppResources: excludeAppResources,
          onlyUserPhotoDirs: onlyUserPhotoDirs,
          manualExcludedAlbums: normalizedExcluded,
          albumName: albumName,
        );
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
                perceptualHash: Value(existing?.perceptualHash ?? ''),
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

        // 未变动的旧图：仅当缺少去重哈希时按需补算，其余直接跳过。
        if (existing != null &&
            existing.dateModified == dateModifiedMs &&
            existing.status != PhotoStatus.missing &&
            existing.status != PhotoStatus.excluded) {
          if (computeDuplicateHashes &&
              (existing.fileHash.isEmpty || existing.perceptualHash.isEmpty)) {
            final file = await asset.file;
            final fHash = (file != null && await file.exists())
                ? await computeFastFileHash(file)
                : existing.fileHash;
            final pHash = existing.perceptualHash.isNotEmpty
                ? existing.perceptualHash
                : await computeAssetDHash(asset);
            await _db.updatePhotoHashes(
              photoId: existing.id,
              fileHash: fHash,
              perceptualHash: pHash,
            );
          }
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
        final photoId = existing?.id ?? _uuid.v4();
        final fileHash = (computeDuplicateHashes &&
                file != null &&
                await file.exists())
            ? await computeFastFileHash(file)
            : '';
        final pHash =
            computeDuplicateHashes ? await computeAssetDHash(asset) : '';

        // 扫描新图/变动图直接入库「待归类（uncategorized）」兜底类。
        await _db.upsertScannedPhotoAsUncategorized(
          photoId: photoId,
          photoCompanion: PhotosCompanion.insert(
            id: photoId,
            mediaStoreId: asset.id,
            contentUri: Value(file?.path ?? ''),
            relativePath: Value(relativePath),
            displayName: displayName,
            fileHash: Value(fileHash),
            perceptualHash: Value(pHash),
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
      onPageSynced?.call();
    }

    await _db.markMissingPhotosNotIn(activeIds);

    var duplicatePhotoCount = 0;
    if (computeDuplicateHashes) {
      duplicatePhotoCount = await rebuildDuplicateClusters();
    }

    return MediaScanSummary(
      scannedCount: scanned,
      newOrModifiedCount: changed,
      excludedCount: excluded,
      duplicatePhotoCount: duplicatePhotoCount,
      totalPendingCount: await _db.countPendingPhotos(),
    );
  }

  /// 在后台 Isolate 重新聚类全库完全相同（fileHash）与极其接近（dHash 汉明距离 <= 5）的照片。
  Future<int> rebuildDuplicateClusters() async {
    final candidates = await _db.getDuplicateCandidates();
    const maxHamming = AppDefaults.nearDuplicateMaxHamming;
    final assignments = await Isolate.run(
      () => PerceptualHash.clusterDuplicates(
        candidates,
        maxHamming: maxHamming,
      ),
    );
    await _db.applyDuplicateAssignments(assignments);
    return assignments.length;
  }

  /// 使用 Flutter 内置 `dart:ui` 解码 64px 缩略图计算 64-bit dHash（零新增依赖）。
  Future<String> computeAssetDHash(AssetEntity asset) async {
    try {
      final bytes = await asset.thumbnailDataWithSize(
        const ThumbnailSize.square(64),
        format: ThumbnailFormat.png,
        quality: 70,
      );
      if (bytes == null || bytes.isEmpty) return '';
      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: 32,
        targetHeight: 32,
      );
      final frame = await codec.getNextFrame();
      final image = frame.image;
      try {
        final byteData = await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        if (byteData == null) return '';
        return PerceptualHash.computeDHashFromRgba(
          byteData.buffer.asUint8List(),
          image.width,
          image.height,
        );
      } finally {
        image.dispose();
        codec.dispose();
      }
    } catch (_) {
      return '';
    }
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
        bytesBuilder.add(
          await raf.read(length - (tailOffset < headLen ? headLen : tailOffset)),
        );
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
    final cleaned =
        relativePath.replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '');
    if (cleaned.isEmpty) return '未知相册';
    final segments = cleaned.split('/').where((s) => s.isNotEmpty).toList();
    return segments.isEmpty ? '未知相册' : segments.last;
  }
}
