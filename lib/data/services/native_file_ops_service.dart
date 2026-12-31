import 'package:flutter/services.dart';

class FileOpRequest {
  const FileOpRequest({
    required this.photoId,
    required this.srcPath,
    required this.dstDir,
    required this.dstFileName,
    required this.originalMtime,
  });

  final String photoId;
  final String srcPath;
  final String dstDir;
  final String dstFileName;
  final int originalMtime;

  Map<String, dynamic> toMap() => {
        'photoId': photoId,
        'srcPath': srcPath,
        'dstDir': dstDir,
        'dstFileName': dstFileName,
        'originalMtime': originalMtime,
      };
}

class FileOpOutcome {
  const FileOpOutcome({
    required this.photoId,
    required this.ok,
    required this.srcPath,
    this.dstPath,
    this.originalMtime,
    this.newMediaStoreId,
    this.error,
  });

  final String photoId;
  final bool ok;
  final String srcPath;
  final String? dstPath;
  final int? originalMtime;
  final String? newMediaStoreId;
  final String? error;
}

class RevertOpOutcome {
  const RevertOpOutcome({
    required this.ledgerId,
    required this.ok,
    this.restoredPath,
    this.newMediaStoreId,
    this.error,
  });

  final String ledgerId;
  final bool ok;
  final String? restoredPath;
  final String? newMediaStoreId;
  final String? error;
}

/// Kotlin 原生文件四步原子事务 MethodChannel 封装。
class NativeFileOpsService {
  const NativeFileOpsService();

  static const MethodChannel _channel =
      MethodChannel('com.starfolio.album/file_ops');

  static bool isCameraPath(String pathValue) {
    final normalized = pathValue.replaceAll('\\', '/').toLowerCase();
    return normalized.contains('dcim/camera');
  }

  Future<bool> hasAllFilesAccess() async {
    try {
      return await _channel.invokeMethod<bool>('hasAllFilesAccess') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> requestAllFilesAccess() async {
    await _channel.invokeMethod<bool>('requestAllFilesAccess');
  }

  Future<String> getExternalStorageRoot() async {
    final root =
        await _channel.invokeMethod<String>('getExternalStorageRoot');
    return root?.trim().isNotEmpty == true
        ? root!.trim()
        : '/storage/emulated/0';
  }

  Future<List<FileOpOutcome>> executeBatchOperations(
    List<FileOpRequest> ops,
  ) async {
    if (ops.isEmpty) return const [];
    final raw = await _channel.invokeListMethod<dynamic>(
      'executeBatchOperations',
      {'ops': ops.map((e) => e.toMap()).toList(growable: false)},
    );
    if (raw == null) return const [];
    return raw.whereType<Map>().map((map) {
      return FileOpOutcome(
        photoId: map['photoId']?.toString() ?? '',
        ok: map['ok'] == true,
        srcPath: map['srcPath']?.toString() ?? '',
        dstPath: map['dstPath']?.toString(),
        originalMtime: (map['originalMtime'] as num?)?.toInt(),
        newMediaStoreId: map['newMediaStoreId']?.toString(),
        error: map['error']?.toString(),
      );
    }).toList(growable: false);
  }

  Future<List<RevertOpOutcome>> revertBatchOperations(
    List<Map<String, dynamic>> ops,
  ) async {
    if (ops.isEmpty) return const [];
    final raw = await _channel.invokeListMethod<dynamic>(
      'revertBatchOperations',
      {'ops': ops},
    );
    if (raw == null) return const [];
    return raw.whereType<Map>().map((map) {
      return RevertOpOutcome(
        ledgerId: map['ledgerId']?.toString() ?? '',
        ok: map['ok'] == true,
        restoredPath: map['restoredPath']?.toString(),
        newMediaStoreId: map['newMediaStoreId']?.toString(),
        error: map['error']?.toString(),
      );
    }).toList(growable: false);
  }

  /// 调用系统原生分享面板分享 MediaStore 图片（零新增第三方插件）。
  Future<bool> sharePhoto({
    required String mediaStoreId,
    String? mimeType,
    String? title,
  }) async {
    if (mediaStoreId.trim().isEmpty) return false;
    try {
      return await _channel.invokeMethod<bool>(
            'sharePhoto',
            {
              'mediaStoreId': mediaStoreId.trim(),
              'mimeType': mimeType ?? 'image/*',
              'title': title ?? '分享图片',
            },
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// 调用系统文件管理器跳转到指定文件夹路径；若传入 mediaStoreId，优先尝试 MT 管理器定位文件所在位置。
  Future<bool> openFolder(
    String folderPath, {
    String? mediaStoreId,
    String? mimeType,
  }) async {
    try {
      return await _channel.invokeMethod<bool>(
            'openFolder',
            {
              'folderPath': folderPath.trim(),
              if (mediaStoreId != null && mediaStoreId.trim().isNotEmpty)
                'mediaStoreId': mediaStoreId.trim(),
              if (mimeType != null && mimeType.trim().isNotEmpty)
                'mimeType': mimeType.trim(),
            },
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }
}
