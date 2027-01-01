import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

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

  /// 将 1~4 张参考样图合成为 **1 张** 单图拼贴（Contact Sheet）：
  /// - 0 张返回 `null`；1 张直接返回原图字节；
  /// - 2 张排 2×1，3~4 张排 2×2，仅花 1 张图的视觉 Token 覆盖多种形态。
  Future<Uint8List?> composeSingleContactSheet(
    List<Uint8List> rawImages, {
    int cellSize = 384,
  }) async {
    if (rawImages.isEmpty) return null;
    if (rawImages.length == 1) return rawImages.first;
    final clipped = rawImages.take(4).toList(growable: false);
    try {
      final sheet = await _renderGridSheet(clipped, cellSize: cellSize);
      if (sheet != null && sheet.isNotEmpty) {
        return sheet;
      }
    } catch (_) {
      // 平台解码不可用时回退首图，保障主流程不中断。
    }
    return clipped.first;
  }

  /// 将 5~9 张参考样图合成为 1~2 张清晰多宫格拼图（最多 4 张/拼图，单格 384px），
  /// 使复判模型单次即可完整对比同一分类下的多位角色/多角度样图，同时节省 Token。
  /// 当输入 ≤ 4 张或平台解码不可用时，直接返回原始样图列表。
  Future<List<Uint8List>> composeReferenceContactSheets(
    List<Uint8List> rawImages, {
    int cellSize = 384,
    int maxImagesPerSheet = 4,
  }) async {
    if (rawImages.length <= maxImagesPerSheet) {
      return rawImages;
    }
    final sheets = <Uint8List>[];
    for (var start = 0; start < rawImages.length; start += maxImagesPerSheet) {
      final chunk = rawImages.sublist(
        start,
        math.min(start + maxImagesPerSheet, rawImages.length),
      );
      if (chunk.length == 1) {
        sheets.add(chunk.first);
        continue;
      }
      try {
        final sheet = await _renderGridSheet(chunk, cellSize: cellSize);
        if (sheet != null && sheet.isNotEmpty) {
          sheets.add(sheet);
        } else {
          sheets.addAll(chunk);
        }
      } catch (_) {
        sheets.addAll(chunk);
      }
    }
    return sheets;
  }

  Future<Uint8List?> _renderGridSheet(
    List<Uint8List> images, {
    required int cellSize,
  }) async {
    final decoded = <ui.Image>[];
    try {
      for (final bytes in images) {
        final codec = await ui.instantiateImageCodec(
          bytes,
          targetWidth: cellSize,
        );
        final frame = await codec.getNextFrame();
        decoded.add(frame.image);
        codec.dispose();
      }
      if (decoded.isEmpty) return null;

      final cols = decoded.length <= 2 ? decoded.length : 2;
      final rows = (decoded.length / cols).ceil();
      const gap = 8;
      final width = cols * cellSize + (cols + 1) * gap;
      final height = rows * cellSize + (rows + 1) * gap;

      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      final bgPaint = ui.Paint()..color = const ui.Color(0xFF141622);
      canvas.drawRect(
        ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
        bgPaint,
      );

      final paint = ui.Paint()..filterQuality = ui.FilterQuality.medium;
      for (var i = 0; i < decoded.length; i++) {
        final img = decoded[i];
        final col = i % cols;
        final row = i ~/ cols;
        final dx = gap + col * (cellSize + gap);
        final dy = gap + row * (cellSize + gap);
        final dst = ui.Rect.fromLTWH(
          dx.toDouble(),
          dy.toDouble(),
          cellSize.toDouble(),
          cellSize.toDouble(),
        );
        final imgW = img.width.toDouble();
        final imgH = img.height.toDouble();
        final scale = math.max(cellSize / imgW, cellSize / imgH);
        final srcW = cellSize / scale;
        final srcH = cellSize / scale;
        final src = ui.Rect.fromLTWH(
          (imgW - srcW) / 2,
          (imgH - srcH) / 2,
          srcW,
          srcH,
        );
        canvas.drawImageRect(img, src, dst, paint);
      }

      final picture = recorder.endRecording();
      final outImg = await picture.toImage(width, height);
      final byteData =
          await outImg.toByteData(format: ui.ImageByteFormat.png);
      outImg.dispose();
      picture.dispose();
      if (byteData == null) return null;

      final pngBytes = byteData.buffer.asUint8List();
      final jpegBytes = await FlutterImageCompress.compressWithList(
        pngBytes,
        minWidth: width,
        minHeight: height,
        quality: 82,
        format: CompressFormat.jpeg,
      );
      return jpegBytes.isNotEmpty ? jpegBytes : pngBytes;
    } finally {
      for (final img in decoded) {
        img.dispose();
      }
    }
  }
}
