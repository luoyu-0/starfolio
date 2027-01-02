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
import 'native_file_ops_service.dart';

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
    this.videoCount = 0,
    this.removedCount = 0,
  });

  final int scannedCount;
  final int newOrModifiedCount;
  final int excludedCount;
  final int duplicatePhotoCount;
  final int totalPendingCount;
  final int videoCount;
  final int removedCount;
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

  static const PermissionRequestOption _mediaPermissionOption =
      PermissionRequestOption(
    androidPermission: AndroidPermission(
      type: RequestType.common,
      mediaLocation: true,
    ),
  );

  Future<PermissionState> requestPermission() {
    return PhotoManager.requestPermissionExtend(
      requestOption: _mediaPermissionOption,
    );
  }

  /// 静默检查当前是否已获得相册读取权限（绝不弹出系统授权对话框）。
  Future<bool> hasPermissionSilently() async {
    try {
      final state = await PhotoManager.getPermissionState(
        requestOption: _mediaPermissionOption,
      );
      return state.hasAccess;
    } catch (_) {
      return false;
    }
  }

  /// 极速变更探测：对比 MediaStore 总数及前 5 条最新媒体的 ID/时间戳，避免切前台空扫全库。
  /// 若无法确定（例如权限异常或查询失败），返回 `true` 以安全回退至常规增量扫描。
  Future<bool> hasLikelyMediaChanges() async {
    try {
      final paths = await PhotoManager.getAssetPathList(
        type: RequestType.common,
        hasAll: true,
        filterOption: FilterOptionGroup(
          orders: const [
            OrderOption(type: OrderOptionType.updateDate, asc: false),
          ],
        ),
      );
      final fingerprint = await _db.getQuickMediaFingerprint();
      if (paths.isEmpty) {
        return fingerprint.activeCount > 0;
      }
      final allPath = paths.firstWhere((e) => e.isAll, orElse: () => paths.first);
      final total = await allPath.assetCountAsync;
      if (total != fingerprint.activeCount) {
        return true;
      }
      if (total == 0) {
        return false;
      }
      final topAssets = await allPath.getAssetListPaged(page: 0, size: 5);
      if (topAssets.isEmpty) {
        return fingerprint.activeCount > 0;
      }
      var maxMod = 0;
      final topIds = <String>{};
      for (final asset in topAssets) {
        topIds.add(asset.id);
        final mod = asset.modifiedDateTime.millisecondsSinceEpoch;
        if (mod > maxMod) maxMod = mod;
      }
      if (maxMod != fingerprint.maxDateModified) {
        return true;
      }
      final localIds = fingerprint.latestIds.toSet();
      if (localIds.isEmpty) return true;
      return !topIds.every(localIds.contains);
    } catch (_) {
      return true;
    }
  }

  /// 静默自动清理超过 [expireDays] 天的回收站到期项：
  /// - 已授全文件访问权限时，静默删除原文件及 MediaStore 记录并同步清除 DB；
  /// - 未授全文件权限时，仅清理原文件已被外部删除的 DB 记录，绝不弹窗或造成扫描复活。
  Future<int> purgeExpiredTrashSilently({
    NativeFileOpsService? nativeOps,
    int expireDays = 30,
    DateTime? now,
  }) async {
    final expired = await _db.getExpiredTrashPhotos(
      expireDays: expireDays,
      now: now,
    );
    if (expired.isEmpty) return 0;

    final ops = nativeOps ?? const NativeFileOpsService();
    final hasAccess = await ops.hasAllFilesAccess();
    final idsToRemoveFromDb = <String>[];

    if (hasAccess) {
      final deleted = await ops.deleteFilesSilently(
        items: [
          for (final item in expired)
            (
              photoId: item.id,
              mediaStoreId: item.mediaStoreId,
              contentUri: item.contentUri,
              mediaType: item.mediaType,
            ),
        ],
      );
      idsToRemoveFromDb.addAll(deleted);
    } else {
      for (final item in expired) {
        final uri = item.contentUri.trim();
        if (uri.startsWith('/')) {
          final exists = await File(uri).exists();
          if (!exists) {
            idsToRemoveFromDb.add(item.id);
            continue;
          }
        } else {
          final asset = await AssetEntity.fromId(item.mediaStoreId);
          if (asset == null) {
            idsToRemoveFromDb.add(item.id);
          }
        }
      }
    }

    if (idsToRemoveFromDb.isEmpty) return 0;
    return _db.permanentlyDeletePhotos(idsToRemoveFromDb);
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
    bool onlyUserPhotoDirs = false,
    bool computeDuplicateHashes = true,
    void Function()? onPageSynced,
  }) async {
    final paths = await PhotoManager.getAssetPathList(
      type: RequestType.common,
      hasAll: true,
    );
    if (paths.isEmpty) {
      final removedCount = await _db.markMissingPhotosNotIn(const {});
      return MediaScanSummary(
        scannedCount: 0,
        newOrModifiedCount: 0,
        excludedCount: 0,
        duplicatePhotoCount: 0,
        totalPendingCount: await _db.countPendingPhotos(),
        videoCount: await _db.countVideoPhotos(),
        removedCount: removedCount,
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
    var videoCount = 0;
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
        final isVideo = asset.type == AssetType.video;
        if (!isVideo && asset.type != AssetType.image) {
          continue;
        }
        scanned++;
        if (scanned % 30 == 0) {
          await Future<void>.delayed(Duration.zero);
        }
        activeIds.add(asset.id);
        final relativePath = asset.relativePath ?? '';
        final albumName = _extractAlbumName(relativePath);
        final existing = existingIndex[asset.id];

        // 回收站中的照片/视频在增量扫描时保持软删除状态，绝不自动复活或重新入队。
        if (existing != null && existing.isTrashed) {
          continue;
        }

        final exclusionReason = MediaPathGuard.explainExclusionReason(
          relativePath: relativePath,
          contentUri: existing?.contentUri ?? '',
          excludeAppResources: excludeAppResources,
          onlyUserPhotoDirs: onlyUserPhotoDirs,
          manualExcludedAlbums: normalizedExcluded,
          albumName: albumName,
        );
        final isExcluded = exclusionReason != null;
        final dateModifiedMs = asset.modifiedDateTime.millisecondsSinceEpoch;
        final dateTakenMs = asset.createDateTime.millisecondsSinceEpoch;

        // 视频独立归入虚拟「视频」相册：绝不进入待归类 AI 队列、不跑 OCR、不算去重哈希。
        if (isVideo) {
          if (isExcluded) {
            excluded++;
            continue;
          }
          videoCount++;
          final durationMs = asset.duration * 1000;
          final videoDisplayName = asset.title?.trim().isNotEmpty == true
              ? asset.title!.trim()
              : '${asset.id}.mp4';
          final videoMime = asset.mimeType?.trim().isNotEmpty == true
              ? asset.mimeType!.trim()
              : 'video/mp4';

          if (existing != null &&
              existing.isVideo &&
              existing.dateModified == dateModifiedMs &&
              existing.durationMs == durationMs &&
              existing.status == PhotoStatus.video &&
              existing.contentUri.isNotEmpty) {
            continue;
          }

          final file = await asset.file;
          final fileSize = (file != null && await file.exists())
              ? await file.length()
              : (existing?.fileSize ?? 0);

          if (existing != null &&
              existing.isVideo &&
              existing.dateModified == dateModifiedMs &&
              existing.durationMs == durationMs &&
              existing.fileSize == fileSize &&
              existing.status == PhotoStatus.video) {
            continue;
          }

          changed++;
          final videoId = existing?.id ?? _uuid.v4();
          await _db.upsertScannedVideo(
            photoId: videoId,
            photoCompanion: PhotosCompanion.insert(
              id: videoId,
              mediaStoreId: asset.id,
              contentUri: Value(file?.path ?? existing?.contentUri ?? ''),
              relativePath: Value(relativePath),
              displayName: videoDisplayName,
              fileHash: const Value(''),
              perceptualHash: const Value(''),
              fileSize: Value(fileSize),
              dateTaken: Value(dateTakenMs > 0 ? dateTakenMs : null),
              dateModified: dateModifiedMs,
              width: Value(asset.width),
              height: Value(asset.height),
              mimeType: Value(videoMime),
              mediaType: const Value(MediaTypes.video),
              durationMs: Value(durationMs),
              status: const Value(PhotoStatus.video),
              updatedAt: now,
            ),
          );
          continue;
        }

        final displayName = asset.title?.trim().isNotEmpty == true
            ? asset.title!.trim()
            : '${asset.id}.jpg';

        if (isExcluded) {
          excluded++;
          // 本地 OCR 隐私拦截优先级高于路径排除，避免覆盖已记录的敏感原因。
          if (existing?.status == PhotoStatus.sensitive) {
            continue;
          }
          var shouldUpsertExcluded =
              existing == null || existing.status != PhotoStatus.excluded;
          if (!shouldUpsertExcluded) {
            final currentDetail = await _db.getPhotoDetail(existing.id);
            if (currentDetail == null ||
                currentDetail.privacyHitReason != exclusionReason) {
              shouldUpsertExcluded = true;
            }
          }
          if (shouldUpsertExcluded) {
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
                mediaType: const Value(MediaTypes.image),
                durationMs: const Value(0),
                privacyFlag: const Value(false),
                privacyHitReason: Value(exclusionReason),
                status: const Value(PhotoStatus.excluded),
                updatedAt: now,
              ),
            );
          }
          continue;
        }

        // 此前被路径规则误排除（非本地隐私敏感且非人工手动排除）的图片，
        // 在规则放宽或移出排除相册后自动恢复回「待归类（pending）」。
        if (existing != null && existing.status == PhotoStatus.excluded) {
          final currentDetail = await _db.getPhotoDetail(existing.id);
          if (currentDetail != null &&
              currentDetail.isManualOverride &&
              currentDetail.categoryId == SystemCategories.excluded) {
            excluded++;
            continue;
          }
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
            mediaType: const Value(MediaTypes.image),
            durationMs: const Value(0),
            privacyFlag: const Value(false),
            privacyHitReason: const Value(''),
            status: const Value(PhotoStatus.pending),
            updatedAt: now,
          ),
        );
      }
      onPageSynced?.call();
    }

    final removedCount = await _db.markMissingPhotosNotIn(activeIds);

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
      videoCount: videoCount,
      removedCount: removedCount,
    );
  }

  /// 在后台 Isolate 重新聚类全库完全相同（fileHash）与极其接近（dHash 汉明距离 <= 5）的照片。
  /// 当 [includeIgnored] 为 true 时，会先清除所有非回收站图片的去重忽略标记（全局重算）。
  Future<int> rebuildDuplicateClusters({bool includeIgnored = false}) async {
    if (includeIgnored) {
      await _db.clearDuplicateIgnoring();
    }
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

  /// 增量补算缺失感知哈希（dHash）的新图，并在保留用户已忽略分组的前提下重新聚类。
  Future<({int computedCount, int duplicatePhotoCount})>
      incrementalScanMissingDuplicates() async {
    final missing = await _db.getPhotosMissingPerceptualHash();
    var computed = 0;
    for (var i = 0; i < missing.length; i++) {
      if (i > 0 && i % 20 == 0) {
        await Future<void>.delayed(Duration.zero);
      }
      final photo = missing[i];
      final asset = await AssetEntity.fromId(photo.mediaStoreId);
      if (asset == null) continue;
      var fileHash = photo.fileHash;
      if (fileHash.isEmpty) {
        final file = await asset.file;
        if (file != null && await file.exists()) {
          fileHash = await computeFastFileHash(file);
        }
      }
      final pHash = await computeAssetDHash(asset);
      if (pHash.isEmpty && fileHash == photo.fileHash) continue;
      await _db.updatePhotoHashes(
        photoId: photo.id,
        fileHash: fileHash,
        perceptualHash: pHash,
      );
      if (pHash.isNotEmpty) computed++;
    }
    final duplicatePhotoCount = await rebuildDuplicateClusters(
      includeIgnored: false,
    );
    return (
      computedCount: computed,
      duplicatePhotoCount: duplicatePhotoCount,
    );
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
