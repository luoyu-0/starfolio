import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';

import 'image_editor_models.dart';

/// 预渲染低分辨率马赛克像素块纹理（供实时预览与导出共用）。
Future<ui.Image> buildMosaicImage(
  ui.Image source, {
  int targetShortSide = 44,
}) async {
  final sw = source.width.toDouble();
  final sh = source.height.toDouble();
  final short = math.min(sw, sh);
  final scale = (targetShortSide / short).clamp(0.01, 0.25);
  final tw = math.max(8, (sw * scale).round());
  final th = math.max(8, (sh * scale).round());

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawImageRect(
    source,
    Rect.fromLTWH(0, 0, sw, sh),
    Rect.fromLTWH(0, 0, tw.toDouble(), th.toDouble()),
    Paint()..filterQuality = FilterQuality.low,
  );
  final picture = recorder.endRecording();
  final mosaic = await picture.toImage(tw, th);
  picture.dispose();
  return mosaic;
}

/// 绘制旋转 + 水平翻转 + 裁切后的底图到目标矩形 [dst]。
void paintTransformedBaseImage({
  required Canvas canvas,
  required ui.Image image,
  required EditorTransform transform,
  required Rect dst,
  FilterQuality filterQuality = FilterQuality.medium,
}) {
  final rawW = image.width.toDouble();
  final rawH = image.height.toDouble();
  final odd = (transform.quarterTurns.abs() % 2) == 1;
  final orientedW = odd ? rawH : rawW;
  final orientedH = odd ? rawW : rawH;

  final crop = transform.cropRect;
  final cropX = crop.left * orientedW;
  final cropY = crop.top * orientedH;
  final cropW = (crop.width * orientedW).clamp(1.0, orientedW);
  final cropH = (crop.height * orientedH).clamp(1.0, orientedH);

  canvas.save();
  canvas.clipRect(dst);
  canvas.translate(dst.left, dst.top);
  canvas.scale(dst.width / cropW, dst.height / cropH);
  canvas.translate(-cropX, -cropY);

  canvas.translate(orientedW / 2.0, orientedH / 2.0);
  if (transform.flipHorizontal) {
    canvas.scale(-1.0, 1.0);
  }
  canvas.rotate(transform.quarterTurns * math.pi / 2.0);
  canvas.translate(-rawW / 2.0, -rawH / 2.0);

  canvas.drawImage(
    image,
    Offset.zero,
    Paint()..filterQuality = filterQuality,
  );
  canvas.restore();
}

/// 计算指定文字标记在给定画布尺寸下的估算包围盒（用于命中检测与选中框）。
Rect computeTextBounds(TextAnnotation ann, Size canvasSize) {
  final short = math.min(canvasSize.width, canvasSize.height);
  final fontSize = (ann.fontSizeRatio * short * ann.scale).clamp(12.0, 180.0);
  final painter = TextPainter(
    text: TextSpan(
      text: ann.text,
      style: TextStyle(
        fontSize: fontSize,
        fontWeight: FontWeight.w700,
        height: 1.2,
      ),
    ),
    textDirection: TextDirection.ltr,
    textAlign: TextAlign.center,
  )..layout(maxWidth: canvasSize.width * 0.9);
  final padX = ann.badgeStyle == TextBadgeStyle.none ? 6.0 : fontSize * 0.42;
  final padY = ann.badgeStyle == TextBadgeStyle.none ? 4.0 : fontSize * 0.24;
  final center = Offset(
    ann.position.dx * canvasSize.width,
    ann.position.dy * canvasSize.height,
  );
  return Rect.fromCenter(
    center: center,
    width: painter.width + padX * 2,
    height: painter.height + padY * 2,
  );
}

/// 计算指定签名标记在给定画布尺寸下的包围盒。
Rect computeSignatureBounds(SignatureAnnotation ann, Size canvasSize) {
  final width = (ann.widthRatio * canvasSize.width * ann.scale)
      .clamp(40.0, canvasSize.width * 1.4);
  final height = (width / ann.aspectRatio.clamp(0.5, 6.0))
      .clamp(24.0, canvasSize.height * 0.9);
  final center = Offset(
    ann.center.dx * canvasSize.width,
    ann.center.dy * canvasSize.height,
  );
  return Rect.fromCenter(center: center, width: width, height: height);
}

/// 绘制全部标记层（含可擦除的画笔/马赛克/图形层，以及可拖拽缩放的文字/签名层）。
void paintAnnotations({
  required Canvas canvas,
  required Size size,
  required List<EditorAnnotation> annotations,
  ui.Image? baseImageForMosaic,
  ui.Image? mosaicImage,
  EditorTransform? transformForMosaic,
  String? selectedItemId,
  bool drawSelectionChrome = true,
}) {
  if (annotations.isEmpty) return;
  final bounds = Offset.zero & size;
  final short = math.min(size.width, size.height);

  final rasterAnns = <EditorAnnotation>[];
  final overlayAnns = <EditorAnnotation>[];
  for (final ann in annotations) {
    if (ann is TextAnnotation || ann is SignatureAnnotation) {
      overlayAnns.add(ann);
    } else {
      rasterAnns.add(ann);
    }
  }

  // 1. 可擦除栅格标记层：橡皮只擦除标记层，绝不伤害底图。
  if (rasterAnns.isNotEmpty) {
    canvas.saveLayer(bounds, Paint());
    for (final ann in rasterAnns) {
      switch (ann) {
        case BrushStrokeAnnotation():
          final paint = Paint()
            ..color = ann.color
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = (ann.strokeWidthRatio * short).clamp(1.5, 120.0);
          _drawSmoothStroke(canvas, ann.points, size, paint);
        case MosaicStrokeAnnotation():
          final strokeW = (ann.strokeWidthRatio * short * 1.9).clamp(10.0, 180.0);
          if (mosaicImage != null && transformForMosaic != null) {
            canvas.saveLayer(bounds, Paint());
            final maskPaint = Paint()
              ..color = Colors.white
              ..style = PaintingStyle.stroke
              ..strokeCap = StrokeCap.round
              ..strokeJoin = StrokeJoin.round
              ..strokeWidth = strokeW;
            _drawSmoothStroke(canvas, ann.points, size, maskPaint);
            canvas.saveLayer(bounds, Paint()..blendMode = BlendMode.srcIn);
            paintTransformedBaseImage(
              canvas: canvas,
              image: mosaicImage,
              transform: transformForMosaic,
              dst: bounds,
              filterQuality: FilterQuality.none,
            );
            canvas.restore();
            canvas.restore();
          } else {
            final fallbackPaint = Paint()
              ..color = const Color(0x99808899)
              ..style = PaintingStyle.stroke
              ..strokeCap = StrokeCap.round
              ..strokeJoin = StrokeJoin.round
              ..strokeWidth = strokeW;
            _drawSmoothStroke(canvas, ann.points, size, fallbackPaint);
          }
        case EraserStrokeAnnotation():
          final eraserPaint = Paint()
            ..blendMode = BlendMode.clear
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = (ann.strokeWidthRatio * short * 1.8).clamp(8.0, 180.0);
          _drawSmoothStroke(canvas, ann.points, size, eraserPaint);
        case ShapeAnnotation():
          _drawShape(canvas, ann, size, short);
        case TextAnnotation():
        case SignatureAnnotation():
          break;
      }
    }
    canvas.restore();
  }

  // 2. 矢量对象层（文字与签名）
  for (final ann in overlayAnns) {
    if (ann is TextAnnotation) {
      final box = computeTextBounds(ann, size);
      final fontSize = (ann.fontSizeRatio * short * ann.scale).clamp(12.0, 180.0);
      if (ann.badgeStyle != TextBadgeStyle.none) {
        final isLightInk = ann.color.computeLuminance() > 0.55;
        final bg = ann.badgeStyle == TextBadgeStyle.solid
            ? (isLightInk ? Colors.black.withValues(alpha: 0.88) : Colors.white.withValues(alpha: 0.94))
            : (isLightInk ? Colors.black.withValues(alpha: 0.52) : Colors.white.withValues(alpha: 0.72));
        canvas.drawRRect(
          RRect.fromRectAndRadius(box, Radius.circular(fontSize * 0.34)),
          Paint()..color = bg,
        );
      }
      final painter = TextPainter(
        text: TextSpan(
          text: ann.text,
          style: TextStyle(
            color: ann.color,
            fontSize: fontSize,
            fontWeight: FontWeight.w700,
            height: 1.2,
            shadows: ann.badgeStyle == TextBadgeStyle.none
                ? const [
                    Shadow(
                      color: Color(0x99000000),
                      blurRadius: 4,
                      offset: Offset(0, 1),
                    ),
                  ]
                : null,
          ),
        ),
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
      )..layout(maxWidth: size.width * 0.9);
      painter.paint(
        canvas,
        Offset(
          box.center.dx - painter.width / 2,
          box.center.dy - painter.height / 2,
        ),
      );
      if (drawSelectionChrome && ann.id == selectedItemId) {
        _drawSelectionBox(canvas, box);
      }
    } else if (ann is SignatureAnnotation) {
      final box = computeSignatureBounds(ann, size);
      final paint = Paint()
        ..color = ann.color
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = (ann.strokeWidthRatio * short * ann.scale).clamp(1.6, 28.0);
      canvas.save();
      canvas.translate(box.left, box.top);
      for (final stroke in ann.strokes) {
        _drawSmoothStroke(canvas, stroke, box.size, paint);
      }
      canvas.restore();
      if (drawSelectionChrome && ann.id == selectedItemId) {
        _drawSelectionBox(canvas, box);
      }
    }
  }
}

void _drawSmoothStroke(
  Canvas canvas,
  List<Offset> normalizedPoints,
  Size size,
  Paint paint,
) {
  if (normalizedPoints.isEmpty) return;
  if (normalizedPoints.length == 1) {
    final p = Offset(
      normalizedPoints.first.dx * size.width,
      normalizedPoints.first.dy * size.height,
    );
    canvas.drawPoints(ui.PointMode.points, [p], paint);
    return;
  }
  final path = Path();
  final p0 = Offset(
    normalizedPoints[0].dx * size.width,
    normalizedPoints[0].dy * size.height,
  );
  path.moveTo(p0.dx, p0.dy);
  for (var i = 1; i < normalizedPoints.length; i++) {
    final prev = Offset(
      normalizedPoints[i - 1].dx * size.width,
      normalizedPoints[i - 1].dy * size.height,
    );
    final curr = Offset(
      normalizedPoints[i].dx * size.width,
      normalizedPoints[i].dy * size.height,
    );
    final mid = Offset((prev.dx + curr.dx) / 2, (prev.dy + curr.dy) / 2);
    path.quadraticBezierTo(prev.dx, prev.dy, mid.dx, mid.dy);
  }
  final last = Offset(
    normalizedPoints.last.dx * size.width,
    normalizedPoints.last.dy * size.height,
  );
  path.lineTo(last.dx, last.dy);
  canvas.drawPath(path, paint);
}

void _drawShape(
  Canvas canvas,
  ShapeAnnotation ann,
  Size size,
  double short,
) {
  final start = Offset(ann.start.dx * size.width, ann.start.dy * size.height);
  final end = Offset(ann.end.dx * size.width, ann.end.dy * size.height);
  final strokeW = (ann.strokeWidthRatio * short).clamp(2.0, 64.0);
  final paint = Paint()
    ..color = ann.color
    ..strokeWidth = strokeW
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..style = (ann.filled &&
            (ann.kind == EditorShapeKind.rect ||
                ann.kind == EditorShapeKind.oval))
        ? PaintingStyle.fill
        : PaintingStyle.stroke;

  switch (ann.kind) {
    case EditorShapeKind.rect:
      canvas.drawRect(Rect.fromPoints(start, end), paint);
    case EditorShapeKind.oval:
      canvas.drawOval(Rect.fromPoints(start, end), paint);
    case EditorShapeKind.line:
      canvas.drawLine(start, end, paint);
    case EditorShapeKind.arrow:
      canvas.drawLine(start, end, paint);
      final delta = end - start;
      final len = delta.distance;
      if (len < 6) return;
      final angle = math.atan2(delta.dy, delta.dx);
      final headLen = (strokeW * 4.2).clamp(14.0, len * 0.45);
      final spread = math.pi / 6;
      final wing1 = Offset(
        end.dx - headLen * math.cos(angle - spread),
        end.dy - headLen * math.sin(angle - spread),
      );
      final wing2 = Offset(
        end.dx - headLen * math.cos(angle + spread),
        end.dy - headLen * math.sin(angle + spread),
      );
      final head = Path()
        ..moveTo(wing1.dx, wing1.dy)
        ..lineTo(end.dx, end.dy)
        ..lineTo(wing2.dx, wing2.dy);
      canvas.drawPath(head, paint);
  }
}

void _drawSelectionBox(Canvas canvas, Rect box) {
  final pad = box.inflate(5);
  final borderPaint = Paint()
    ..color = Colors.white
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.6;
  canvas.drawRRect(
    RRect.fromRectAndRadius(pad, const Radius.circular(8)),
    borderPaint,
  );
  // 底部右侧缩放圆点提示
  canvas.drawCircle(
    pad.bottomRight,
    5.5,
    Paint()..color = const Color(0xFF3B5BFF),
  );
  canvas.drawCircle(
    pad.bottomRight,
    5.5,
    Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5,
  );
}

/// 将编辑结果离屏合成导出为高质量 JPEG 字节（最长边上限 [maxSide]）。
Future<Uint8List> exportEditedImageJpeg({
  required ui.Image sourceImage,
  required ui.Image? mosaicImage,
  required EditorDocumentSnapshot snapshot,
  int maxSide = 4096,
  int jpegQuality = 92,
}) async {
  final rawW = sourceImage.width.toDouble();
  final rawH = sourceImage.height.toDouble();
  final transform = snapshot.transform;
  final odd = (transform.quarterTurns.abs() % 2) == 1;
  final orientedW = odd ? rawH : rawW;
  final orientedH = odd ? rawW : rawH;
  var outW = (transform.cropRect.width * orientedW).clamp(16.0, orientedW);
  var outH = (transform.cropRect.height * orientedH).clamp(16.0, orientedH);

  final largest = math.max(outW, outH);
  if (largest > maxSide) {
    final factor = maxSide / largest;
    outW *= factor;
    outH *= factor;
  }
  final targetW = math.max(16, outW.round());
  final targetH = math.max(16, outH.round());
  final targetSize = Size(targetW.toDouble(), targetH.toDouble());

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  paintTransformedBaseImage(
    canvas: canvas,
    image: sourceImage,
    transform: transform,
    dst: Offset.zero & targetSize,
    filterQuality: FilterQuality.high,
  );
  paintAnnotations(
    canvas: canvas,
    size: targetSize,
    annotations: snapshot.annotations,
    mosaicImage: mosaicImage,
    transformForMosaic: transform,
    drawSelectionChrome: false,
  );
  final picture = recorder.endRecording();
  final rendered = await picture.toImage(targetW, targetH);
  picture.dispose();

  final pngBytes = await rendered.toByteData(format: ui.ImageByteFormat.png);
  rendered.dispose();
  if (pngBytes == null) {
    throw StateError('无法编码编辑后的图片');
  }
  final rawPng = pngBytes.buffer.asUint8List();
  try {
    final jpeg = await FlutterImageCompress.compressWithList(
      rawPng,
      minWidth: targetW,
      minHeight: targetH,
      quality: jpegQuality,
      format: CompressFormat.jpeg,
    );
    if (jpeg.isNotEmpty) return jpeg;
  } catch (_) {
    // 平台编码不可用时回退 PNG 字节（极少发生）
  }
  return rawPng;
}
