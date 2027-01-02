import 'package:flutter/services.dart';

class SaveEditedImageResult {
  const SaveEditedImageResult({
    required this.ok,
    this.mediaStoreId,
    this.savedPath,
    this.relativePath,
    this.displayName,
    this.overwritten = false,
    this.error,
  });

  final bool ok;
  final String? mediaStoreId;
  final String? savedPath;
  final String? relativePath;
  final String? displayName;
  final bool overwritten;
  final String? error;
}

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

  factory FileOpOutcome.fromMap(Map<dynamic, dynamic> map) {
    return FileOpOutcome(
      photoId: map['photoId']?.toString() ?? '',
      ok: map['ok'] == true,
      srcPath: map['srcPath']?.toString() ?? '',
      dstPath: map['dstPath']?.toString(),
      originalMtime: (map['originalMtime'] as num?)?.toInt(),
      newMediaStoreId: map['newMediaStoreId']?.toString(),
      error: map['error']?.toString(),
    );
  }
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

/// 可用于定位文件或打开所在文件夹的候选应用描述。
class FolderOpenerOption {
  const FolderOpenerOption({
    required this.id,
    required this.label,
    required this.packageName,
    required this.activityName,
    required this.isMtManager,
    required this.subtitle,
    this.iconBytes,
  });

  /// 系统默认文件选择器兜底项 ID。
  static const String systemChooserId = '__system_chooser__';

  final String id;
  final String label;
  final String packageName;
  final String activityName;
  final bool isMtManager;
  final String subtitle;
  final Uint8List? iconBytes;

  bool get isSystemChooser => id == systemChooserId;

  factory FolderOpenerOption.fromMap(Map<dynamic, dynamic> map) {
    final rawIcon = map['iconBytes'];
    Uint8List? iconBytes;
    if (rawIcon is Uint8List && rawIcon.isNotEmpty) {
      iconBytes = rawIcon;
    } else if (rawIcon is List && rawIcon.isNotEmpty) {
      try {
        iconBytes = Uint8List.fromList(
          rawIcon.map((e) => (e as num).toInt()).toList(growable: false),
        );
      } catch (_) {
        iconBytes = null;
      }
    }
    return FolderOpenerOption(
      id: map['id']?.toString() ?? '',
      label: map['label']?.toString() ?? '',
      packageName: map['packageName']?.toString() ?? '',
      activityName: map['activityName']?.toString() ?? '',
      isMtManager: map['isMtManager'] == true,
      subtitle: map['subtitle']?.toString() ?? '',
      iconBytes: iconBytes,
    );
  }

  static const FolderOpenerOption systemChooserFallback = FolderOpenerOption(
    id: systemChooserId,
    label: '系统默认文件选择器',
    packageName: '',
    activityName: '',
    isMtManager: false,
    subtitle: '由系统弹出可用文件管理器',
  );
}

/// Kotlin 原生文件四步原子事务与系统媒体交互 MethodChannel 封装。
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
    return raw.whereType<Map>().map(FileOpOutcome.fromMap).toList(
          growable: false,
        );
  }

  /// 在原目录（或指定目录）就地重命名单个图片或视频，保留原时间戳并刷新 MediaStore。
  Future<FileOpOutcome> renameSingleFile({
    required String photoId,
    required String srcPath,
    required String dstFileName,
    String? dstDir,
    int? originalMtime,
  }) async {
    try {
      final raw = await _channel.invokeMapMethod<dynamic, dynamic>(
        'renameSingleFile',
        {
          'photoId': photoId,
          'srcPath': srcPath,
          'dstFileName': dstFileName,
          if (dstDir != null && dstDir.trim().isNotEmpty)
            'dstDir': dstDir.trim(),
          if (originalMtime != null && originalMtime > 0)
            'originalMtime': originalMtime,
        },
      );
      if (raw == null) {
        return FileOpOutcome(
          photoId: photoId,
          ok: false,
          srcPath: srcPath,
          error: '原生重命名未返回结果',
        );
      }
      return FileOpOutcome.fromMap(raw);
    } catch (e) {
      return FileOpOutcome(
        photoId: photoId,
        ok: false,
        srcPath: srcPath,
        error: e.toString(),
      );
    }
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

  /// 调用系统原生分享面板分享 MediaStore 图片或视频（自动按 mimeType / isVideo 区分 Images 与 Video URI）。
  Future<bool> sharePhoto({
    required String mediaStoreId,
    String? mimeType,
    String? title,
    bool isVideo = false,
  }) async {
    return shareMedia(
      mediaStoreId: mediaStoreId,
      mimeType: mimeType,
      title: title,
      isVideo: isVideo,
    );
  }

  /// 调用系统原生分享面板分享图片或视频（零新增第三方插件）。
  Future<bool> shareMedia({
    required String mediaStoreId,
    String? mimeType,
    String? title,
    bool isVideo = false,
  }) async {
    final trimmedId = mediaStoreId.trim();
    if (trimmedId.isEmpty) return false;
    final resolvedVideo =
        isVideo || (mimeType?.trim().toLowerCase().startsWith('video/') ?? false);
    try {
      return await _channel.invokeMethod<bool>(
            'shareMedia',
            {
              'mediaStoreId': trimmedId,
              'mimeType': mimeType?.trim().isNotEmpty == true
                  ? mimeType!.trim()
                  : (resolvedVideo ? 'video/*' : 'image/*'),
              'title': title?.trim().isNotEmpty == true
                  ? title!.trim()
                  : (resolvedVideo ? '分享视频' : '分享图片'),
              'isVideo': resolvedVideo,
            },
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// 调用系统原生分享面板批量分享多张图片或视频（`ACTION_SEND_MULTIPLE`）。
  Future<bool> shareMediaBatch({
    required List<({String mediaStoreId, String mimeType, bool isVideo})> items,
    String? title,
  }) async {
    final payload = <Map<String, dynamic>>[];
    for (final item in items) {
      final id = item.mediaStoreId.trim();
      if (id.isEmpty) continue;
      final resolvedVideo =
          item.isVideo || item.mimeType.trim().toLowerCase().startsWith('video/');
      payload.add({
        'mediaStoreId': id,
        'mimeType': item.mimeType.trim().isNotEmpty
            ? item.mimeType.trim()
            : (resolvedVideo ? 'video/*' : 'image/*'),
        'isVideo': resolvedVideo,
      });
    }
    if (payload.isEmpty) return false;
    try {
      return await _channel.invokeMethod<bool>(
            'shareMediaBatch',
            {
              'items': payload,
              'title': title?.trim().isNotEmpty == true
                  ? title!.trim()
                  : '分享 ${payload.length} 项内容',
            },
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// 调用 Android 原生视频播放器播放指定视频（优先使用 mediaStoreId，缺失时按 filePath 查询 Video MediaStore）。
  Future<bool> openVideo({
    String? mediaStoreId,
    String? filePath,
    String? mimeType,
  }) async {
    final id = mediaStoreId?.trim() ?? '';
    final path = filePath?.trim() ?? '';
    if (id.isEmpty && path.isEmpty) return false;
    try {
      return await _channel.invokeMethod<bool>(
            'openVideo',
            {
              if (id.isNotEmpty) 'mediaStoreId': id,
              if (path.isNotEmpty) 'filePath': path,
              'mimeType': mimeType?.trim().isNotEmpty == true
                  ? mimeType!.trim()
                  : 'video/*',
            },
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// 查询可用于定位文件或打开所在文件夹的候选应用列表。
  /// 若已安装 MT 管理器（正式版/Canary），会在顶部追加官方适配定位项；末尾始终保留系统默认选择器。
  Future<List<FolderOpenerOption>> queryFolderOpeners({
    required String folderPath,
    String? mediaStoreId,
    String? mimeType,
    bool isVideo = false,
  }) async {
    try {
      final raw = await _channel.invokeListMethod<dynamic>(
        'queryFolderOpeners',
        {
          'folderPath': folderPath.trim(),
          if (mediaStoreId != null && mediaStoreId.trim().isNotEmpty)
            'mediaStoreId': mediaStoreId.trim(),
          if (mimeType != null && mimeType.trim().isNotEmpty)
            'mimeType': mimeType.trim(),
          'isVideo': isVideo,
        },
      );
      if (raw == null || raw.isEmpty) {
        return const [FolderOpenerOption.systemChooserFallback];
      }
      final parsed = raw
          .whereType<Map>()
          .map(FolderOpenerOption.fromMap)
          .where((item) => item.id.isNotEmpty && item.label.isNotEmpty)
          .toList(growable: false);
      return parsed.isEmpty
          ? const [FolderOpenerOption.systemChooserFallback]
          : parsed;
    } catch (_) {
      return const [FolderOpenerOption.systemChooserFallback];
    }
  }

  /// 按用户选定的候选目标启动对应文件管理器或 MT 管理器定位文件。
  Future<bool> openFolderWithTarget({
    required String folderPath,
    String? mediaStoreId,
    String? mimeType,
    bool isVideo = false,
    String? packageName,
    String? activityName,
    bool isMtManager = false,
    String? targetId,
  }) async {
    try {
      return await _channel.invokeMethod<bool>(
            'openFolderWithTarget',
            {
              'folderPath': folderPath.trim(),
              if (mediaStoreId != null && mediaStoreId.trim().isNotEmpty)
                'mediaStoreId': mediaStoreId.trim(),
              if (mimeType != null && mimeType.trim().isNotEmpty)
                'mimeType': mimeType.trim(),
              'isVideo': isVideo,
              if (packageName != null && packageName.trim().isNotEmpty)
                'packageName': packageName.trim(),
              if (activityName != null && activityName.trim().isNotEmpty)
                'activityName': activityName.trim(),
              'isMtManager': isMtManager,
              if (targetId != null && targetId.trim().isNotEmpty)
                'id': targetId.trim(),
            },
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// 便捷入口：直接使用 [queryFolderOpeners] 返回的 [FolderOpenerOption] 启动目标应用。
  Future<bool> openFolderWithOption({
    required FolderOpenerOption option,
    required String folderPath,
    String? mediaStoreId,
    String? mimeType,
    bool isVideo = false,
  }) {
    return openFolderWithTarget(
      folderPath: folderPath,
      mediaStoreId: mediaStoreId,
      mimeType: mimeType,
      isVideo: isVideo,
      packageName: option.packageName,
      activityName: option.activityName,
      isMtManager: option.isMtManager,
      targetId: option.id,
    );
  }

  /// 保存编辑后的 JPEG 字节（默认通过 MediaStore 另存新图，免除全盘文件管理权限）。
  Future<SaveEditedImageResult> saveEditedImage({
    required Uint8List bytes,
    required String originalPath,
    required String fileName,
    bool overwrite = false,
  }) async {
    try {
      final raw = await _channel.invokeMapMethod<dynamic, dynamic>(
        'saveEditedImage',
        {
          'bytes': bytes,
          'originalPath': originalPath.trim(),
          'fileName': fileName.trim(),
          'overwrite': overwrite,
        },
      );
      if (raw == null) {
        return const SaveEditedImageResult(
          ok: false,
          error: '未收到保存结果',
        );
      }
      return SaveEditedImageResult(
        ok: raw['ok'] == true,
        mediaStoreId: raw['mediaStoreId']?.toString(),
        savedPath: raw['savedPath']?.toString(),
        relativePath: raw['relativePath']?.toString(),
        displayName: raw['displayName']?.toString(),
        overwritten: raw['overwritten'] == true,
        error: raw['error']?.toString(),
      );
    } catch (e) {
      return SaveEditedImageResult(ok: false, error: '$e');
    }
  }

  /// 仅在已授全文件访问权限时静默删除到期回收站原文件，返回成功删除或原文件已消失的 photoId 列表。
  Future<List<String>> deleteFilesSilently({
    required List<
            ({
              String photoId,
              String mediaStoreId,
              String contentUri,
              String mediaType,
            })>
        items,
  }) async {
    if (items.isEmpty) return const [];
    try {
      final result = await _channel.invokeListMethod<String>(
        'deleteFilesSilently',
        {
          'items': [
            for (final item in items)
              {
                'photoId': item.photoId,
                'mediaStoreId': item.mediaStoreId,
                'contentUri': item.contentUri,
                'mediaType': item.mediaType,
              },
          ],
        },
      );
      return result ?? const [];
    } catch (_) {
      return const [];
    }
  }

  /// 调用系统浏览器打开外部 http/https 链接（零第三方依赖）。
  Future<bool> openExternalUrl(String url) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return false;
    }
    try {
      return await _channel.invokeMethod<bool>(
            'openExternalUrl',
            {'url': uri.toString()},
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// 兼容旧入口：弹出系统文件选择器或标准目录 Intent 打开指定文件夹（不再静默强跳 MT 管理器）。
  Future<bool> openFolder(
    String folderPath, {
    String? mediaStoreId,
    String? mimeType,
    bool isVideo = false,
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
              'isVideo': isVideo,
            },
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }
}
