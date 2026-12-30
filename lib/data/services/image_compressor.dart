import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../core/constants/system_categories.dart';

/// 内存缩略图压缩工具：普通图 512px Q75，高密度文字图 768px Q75。
class ImageCompressor {
  const ImageCompressor();

  static int targetMaxSideForOcr(String ocrText) {
    final compactLen = ocrText.replaceAll(RegExp(r'\s+'), '').runes.length;
    return compactLen >= AppDefaults.denseTextOcrCharThreshold
        ? AppDefaults.denseTextMaxSidePx
        : AppDefaults.normalMaxSidePx;
  }

  Future<Uint8List> compressAsset({
    required AssetEntity asset,
    required String ocrText,
  }) async {
    final maxSide = targetMaxSideForOcr(ocrText);
    // 优先使用原生缩略图解码（动图/GIF 自动取首帧），避免将原图整张读入 Dart 堆。
    final thumb = await asset.thumbnailDataWithSize(
      ThumbnailSize(maxSide, maxSide),
      format: ThumbnailFormat.jpeg,
      quality: AppDefaults.jpegQuality,
    );
    if (thumb != null && thumb.isNotEmpty) {
      // 若平台返回较大字节数，再走一次压缩保障体积落在 20~60KB 区间。
      if (thumb.length <= 75 * 1024) return thumb;
      final recompressed = await FlutterImageCompress.compressWithList(
        thumb,
        minWidth: maxSide,
        minHeight: maxSide,
        quality: AppDefaults.jpegQuality,
        format: CompressFormat.jpeg,
      );
      if (recompressed.isNotEmpty) return recompressed;
      return thumb;
    }

    final file = await asset.file;
    if (file == null || !await file.exists()) {
      throw const FileSystemException('无法读取图片文件');
    }
    return compressFile(file, maxSide: maxSide);
  }

  Future<Uint8List> compressFile(
    File file, {
    int maxSide = AppDefaults.normalMaxSidePx,
  }) async {
    final result = await FlutterImageCompress.compressWithFile(
      file.absolute.path,
      minWidth: maxSide,
      minHeight: maxSide,
      quality: AppDefaults.jpegQuality,
      format: CompressFormat.jpeg,
    );
    if (result == null || result.isEmpty) {
      throw const FileSystemException('图片压缩解码失败');
    }
    return result;
  }
}
