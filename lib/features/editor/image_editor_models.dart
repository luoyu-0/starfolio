import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

enum EditorPrimaryMode { crop, markup }

enum MarkupTool { brush, mosaic, eraser, shape, text, signature }

enum EditorShapeKind { rect, oval, arrow, line }

enum CropAspectPreset { free, square, ratio4x3, ratio3x4, ratio16x9, ratio9x16 }

enum TextBadgeStyle { none, translucent, solid }

extension CropAspectPresetX on CropAspectPreset {
  String get label {
    switch (this) {
      case CropAspectPreset.free:
        return '自由';
      case CropAspectPreset.square:
        return '1:1';
      case CropAspectPreset.ratio4x3:
        return '4:3';
      case CropAspectPreset.ratio3x4:
        return '3:4';
      case CropAspectPreset.ratio16x9:
        return '16:9';
      case CropAspectPreset.ratio9x16:
        return '9:16';
    }
  }

  /// 目标宽高比（width / height），null 表示自由比例。
  double? get aspectRatio {
    switch (this) {
      case CropAspectPreset.free:
        return null;
      case CropAspectPreset.square:
        return 1.0;
      case CropAspectPreset.ratio4x3:
        return 4 / 3;
      case CropAspectPreset.ratio3x4:
        return 3 / 4;
      case CropAspectPreset.ratio16x9:
        return 16 / 9;
      case CropAspectPreset.ratio9x16:
        return 9 / 16;
    }
  }
}

/// 裁切、旋转与镜像状态（cropRect 为旋转镜像后画布的归一化 0..1 矩形）。
@immutable
class EditorTransform {
  const EditorTransform({
    this.quarterTurns = 0,
    this.flipHorizontal = false,
    this.cropRect = const Rect.fromLTWH(0, 0, 1, 1),
    this.aspectPreset = CropAspectPreset.free,
  });

  final int quarterTurns;
  final bool flipHorizontal;
  final Rect cropRect;
  final CropAspectPreset aspectPreset;

  static const Rect fullRect = Rect.fromLTWH(0, 0, 1, 1);

  bool get isIdentity =>
      quarterTurns % 4 == 0 &&
      !flipHorizontal &&
      (cropRect.left.abs() < 0.001 &&
          cropRect.top.abs() < 0.001 &&
          (cropRect.right - 1.0).abs() < 0.001 &&
          (cropRect.bottom - 1.0).abs() < 0.001);

  /// 旋转后原图展示宽高比。
  double orientedAspectRatio(double rawWidth, double rawHeight) {
    final safeW = rawWidth > 0 ? rawWidth : 1.0;
    final safeH = rawHeight > 0 ? rawHeight : 1.0;
    final isOdd = (quarterTurns.abs() % 2) == 1;
    return isOdd ? safeH / safeW : safeW / safeH;
  }

  /// 最终裁切输出宽高比。
  double croppedAspectRatio(double rawWidth, double rawHeight) {
    final oriented = orientedAspectRatio(rawWidth, rawHeight);
    final w = cropRect.width.clamp(0.01, 1.0);
    final h = cropRect.height.clamp(0.01, 1.0);
    return oriented * (w / h);
  }

  EditorTransform copyWith({
    int? quarterTurns,
    bool? flipHorizontal,
    Rect? cropRect,
    CropAspectPreset? aspectPreset,
  }) {
    return EditorTransform(
      quarterTurns: ((quarterTurns ?? this.quarterTurns) % 4 + 4) % 4,
      flipHorizontal: flipHorizontal ?? this.flipHorizontal,
      cropRect: clampCropRect(cropRect ?? this.cropRect),
      aspectPreset: aspectPreset ?? this.aspectPreset,
    );
  }

  EditorTransform rotateBy(int deltaQuarterTurns) {
    final nextTurns = ((quarterTurns + deltaQuarterTurns) % 4 + 4) % 4;
    return EditorTransform(
      quarterTurns: nextTurns,
      flipHorizontal: flipHorizontal,
      cropRect: fullRect,
      aspectPreset: aspectPreset,
    );
  }

  /// 在当前旋转后的画布比例下，生成居中的比例锁定裁切矩形。
  EditorTransform applyAspectPreset(
    CropAspectPreset preset, {
    required double rawWidth,
    required double rawHeight,
  }) {
    final ratio = preset.aspectRatio;
    if (ratio == null) {
      return copyWith(aspectPreset: preset);
    }
    final orientedRatio = orientedAspectRatio(rawWidth, rawHeight);
    // 归一化坐标系内： (cw * orientedW) / (ch * orientedH) = ratio => cw/ch = ratio / orientedRatio
    final normRatio = ratio / orientedRatio;
    double cw;
    double ch;
    if (normRatio >= 1.0) {
      cw = 1.0;
      ch = (1.0 / normRatio).clamp(0.08, 1.0);
    } else {
      ch = 1.0;
      cw = normRatio.clamp(0.08, 1.0);
    }
    final left = (1.0 - cw) / 2.0;
    final top = (1.0 - ch) / 2.0;
    return copyWith(
      aspectPreset: preset,
      cropRect: Rect.fromLTWH(left, top, cw, ch),
    );
  }

  static Rect clampCropRect(Rect rect, {double minSize = 0.08}) {
    var l = rect.left.clamp(0.0, 1.0 - minSize);
    var t = rect.top.clamp(0.0, 1.0 - minSize);
    var r = rect.right.clamp(l + minSize, 1.0);
    var b = rect.bottom.clamp(t + minSize, 1.0);
    if (r - l < minSize) {
      l = math.max(0.0, r - minSize);
    }
    if (b - t < minSize) {
      t = math.max(0.0, b - minSize);
    }
    return Rect.fromLTRB(l, t, r, b);
  }

  /// 按归一化比例限制移动裁切框，保持宽高不变。
  static Rect shiftCropRect(Rect rect, Offset delta) {
    final w = rect.width.clamp(0.08, 1.0);
    final h = rect.height.clamp(0.08, 1.0);
    final nl = (rect.left + delta.dx).clamp(0.0, 1.0 - w);
    final nt = (rect.top + delta.dy).clamp(0.0, 1.0 - h);
    return Rect.fromLTWH(nl, nt, w, h);
  }

  /// 按目标比例（若有）调整裁切矩形的一个角点。
  static Rect resizeCropCorner({
    required Rect current,
    required Offset anchor,
    required Offset moving,
    required double? targetRatio,
    required double orientedRatio,
    double minSize = 0.08,
  }) {
    if (targetRatio == null) {
      final l = math.min(anchor.dx, moving.dx).clamp(0.0, 1.0);
      final r = math.max(anchor.dx, moving.dx).clamp(0.0, 1.0);
      final t = math.min(anchor.dy, moving.dy).clamp(0.0, 1.0);
      final b = math.max(anchor.dy, moving.dy).clamp(0.0, 1.0);
      if (r - l < minSize || b - t < minSize) return current;
      return Rect.fromLTRB(l, t, r, b);
    }

    final normRatio = targetRatio / orientedRatio;
    final dirX = moving.dx >= anchor.dx ? 1.0 : -1.0;
    final dirY = moving.dy >= anchor.dy ? 1.0 : -1.0;
    final maxW = dirX > 0 ? 1.0 - anchor.dx : anchor.dx;
    final maxH = dirY > 0 ? 1.0 - anchor.dy : anchor.dy;

    final rawW = (moving.dx - anchor.dx).abs();
    final rawH = (moving.dy - anchor.dy).abs();

    double w = math.max(rawW, rawH * normRatio);
    double h = w / normRatio;

    if (w > maxW) {
      w = maxW;
      h = w / normRatio;
    }
    if (h > maxH) {
      h = maxH;
      w = h * normRatio;
    }
    if (w < minSize || h < minSize) return current;

    final x2 = anchor.dx + dirX * w;
    final y2 = anchor.dy + dirY * h;
    return Rect.fromLTRB(
      math.min(anchor.dx, x2).clamp(0.0, 1.0),
      math.min(anchor.dy, y2).clamp(0.0, 1.0),
      math.max(anchor.dx, x2).clamp(0.0, 1.0),
      math.max(anchor.dy, y2).clamp(0.0, 1.0),
    );
  }
}

/// 标记元素基类（所有坐标均为当前裁切输出画布的归一化 0..1 坐标）。
sealed class EditorAnnotation {
  const EditorAnnotation();
}

@immutable
class BrushStrokeAnnotation extends EditorAnnotation {
  const BrushStrokeAnnotation({
    required this.points,
    required this.color,
    required this.strokeWidthRatio,
  });

  final List<Offset> points;
  final Color color;
  final double strokeWidthRatio;
}

@immutable
class MosaicStrokeAnnotation extends EditorAnnotation {
  const MosaicStrokeAnnotation({
    required this.points,
    required this.strokeWidthRatio,
  });

  final List<Offset> points;
  final double strokeWidthRatio;
}

@immutable
class EraserStrokeAnnotation extends EditorAnnotation {
  const EraserStrokeAnnotation({
    required this.points,
    required this.strokeWidthRatio,
  });

  final List<Offset> points;
  final double strokeWidthRatio;
}

@immutable
class ShapeAnnotation extends EditorAnnotation {
  const ShapeAnnotation({
    required this.kind,
    required this.start,
    required this.end,
    required this.color,
    required this.strokeWidthRatio,
    this.filled = false,
  });

  final EditorShapeKind kind;
  final Offset start;
  final Offset end;
  final Color color;
  final double strokeWidthRatio;
  final bool filled;
}

@immutable
class TextAnnotation extends EditorAnnotation {
  const TextAnnotation({
    required this.id,
    required this.text,
    required this.position,
    required this.color,
    this.fontSizeRatio = 0.068,
    this.badgeStyle = TextBadgeStyle.translucent,
    this.scale = 1.0,
  });

  final String id;
  final String text;
  final Offset position;
  final Color color;
  final double fontSizeRatio;
  final TextBadgeStyle badgeStyle;
  final double scale;

  TextAnnotation copyWith({
    String? text,
    Offset? position,
    Color? color,
    double? fontSizeRatio,
    TextBadgeStyle? badgeStyle,
    double? scale,
  }) {
    return TextAnnotation(
      id: id,
      text: text ?? this.text,
      position: position ?? this.position,
      color: color ?? this.color,
      fontSizeRatio: fontSizeRatio ?? this.fontSizeRatio,
      badgeStyle: badgeStyle ?? this.badgeStyle,
      scale: (scale ?? this.scale).clamp(0.45, 3.2),
    );
  }
}

@immutable
class SignatureAnnotation extends EditorAnnotation {
  const SignatureAnnotation({
    required this.id,
    required this.strokes,
    required this.center,
    required this.aspectRatio,
    required this.color,
    this.widthRatio = 0.36,
    this.strokeWidthRatio = 0.008,
    this.scale = 1.0,
  });

  final String id;

  /// 每条笔画内的点为签名自身边框 0..1 归一化坐标。
  final List<List<Offset>> strokes;
  final Offset center;
  final double aspectRatio;
  final Color color;
  final double widthRatio;
  final double strokeWidthRatio;
  final double scale;

  SignatureAnnotation copyWith({
    Offset? center,
    Color? color,
    double? strokeWidthRatio,
    double? scale,
  }) {
    return SignatureAnnotation(
      id: id,
      strokes: strokes,
      center: center ?? this.center,
      aspectRatio: aspectRatio,
      color: color ?? this.color,
      widthRatio: widthRatio,
      strokeWidthRatio: strokeWidthRatio ?? this.strokeWidthRatio,
      scale: (scale ?? this.scale).clamp(0.4, 3.5),
    );
  }
}

/// 可持久化复用的手写签名模板。
@immutable
class SavedSignatureTemplate {
  const SavedSignatureTemplate({
    required this.id,
    required this.strokes,
    required this.aspectRatio,
  });

  final String id;
  final List<List<Offset>> strokes;
  final double aspectRatio;

  String toJsonString() {
    return jsonEncode({
      'id': id,
      'aspectRatio': aspectRatio,
      'strokes': [
        for (final stroke in strokes)
          [
            for (final pt in stroke)
              [
                double.parse(pt.dx.toStringAsFixed(4)),
                double.parse(pt.dy.toStringAsFixed(4)),
              ],
          ],
      ],
    });
  }

  static SavedSignatureTemplate? fromJsonString(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final id = decoded['id']?.toString().trim() ?? '';
      final rawRatio = (decoded['aspectRatio'] as num?)?.toDouble() ?? 2.4;
      final rawStrokes = decoded['strokes'];
      if (id.isEmpty || rawStrokes is! List) return null;
      final strokes = <List<Offset>>[];
      for (final s in rawStrokes) {
        if (s is! List) continue;
        final pts = <Offset>[];
        for (final p in s) {
          if (p is List && p.length >= 2) {
            final dx = (p[0] as num?)?.toDouble();
            final dy = (p[1] as num?)?.toDouble();
            if (dx != null && dy != null && dx.isFinite && dy.isFinite) {
              pts.add(Offset(dx.clamp(0.0, 1.0), dy.clamp(0.0, 1.0)));
            }
          }
        }
        if (pts.isNotEmpty) strokes.add(pts);
      }
      if (strokes.isEmpty) return null;
      return SavedSignatureTemplate(
        id: id,
        strokes: strokes,
        aspectRatio: rawRatio.clamp(0.5, 6.0),
      );
    } catch (_) {
      return null;
    }
  }
}

@immutable
class EditorDocumentSnapshot {
  const EditorDocumentSnapshot({
    this.transform = const EditorTransform(),
    this.annotations = const [],
  });

  final EditorTransform transform;
  final List<EditorAnnotation> annotations;

  bool get isDirty => !transform.isIdentity || annotations.isNotEmpty;

  EditorDocumentSnapshot copyWith({
    EditorTransform? transform,
    List<EditorAnnotation>? annotations,
  }) {
    return EditorDocumentSnapshot(
      transform: transform ?? this.transform,
      annotations: List<EditorAnnotation>.unmodifiable(
        annotations ?? this.annotations,
      ),
    );
  }
}

/// 标记画布视口缩放与平移变换（基于视口中心缩放 + 视口像素偏移）。
@immutable
class EditorViewportTransform {
  const EditorViewportTransform({
    this.scale = 1.0,
    this.offset = Offset.zero,
  });

  static const double minScale = 1.0;
  static const double maxScale = 4.0;
  static const EditorViewportTransform identity = EditorViewportTransform();

  final double scale;
  final Offset offset;

  bool get isZoomed => scale > 1.001;

  /// 将缩放比例与平移偏移量限制在视口可用范围内，防止图片移出可视区。
  EditorViewportTransform clamped({
    required Size viewportSize,
    required Size contentSize,
    double edgeMargin = 12.0,
  }) {
    final s = scale.clamp(minScale, maxScale);
    if (s <= 1.001) {
      return identity;
    }
    final availW = math.max(0.0, viewportSize.width - edgeMargin * 2);
    final availH = math.max(0.0, viewportSize.height - edgeMargin * 2);
    final maxDx = math.max(0.0, (contentSize.width * s - availW) / 2.0);
    final maxDy = math.max(0.0, (contentSize.height * s - availH) / 2.0);
    return EditorViewportTransform(
      scale: s,
      offset: Offset(
        offset.dx.clamp(-maxDx, maxDx),
        offset.dy.clamp(-maxDy, maxDy),
      ),
    );
  }

  /// 生成作用于视口坐标系的列主序 4x4 变换矩阵。
  Matrix4 toMatrix4(Size viewportSize) {
    final cx = viewportSize.width / 2.0;
    final cy = viewportSize.height / 2.0;
    final tx = cx + offset.dx - cx * scale;
    final ty = cy + offset.dy - cy * scale;
    return Matrix4(
      scale, 0, 0, 0,
      0, scale, 0, 0,
      0, 0, 1, 0,
      tx, ty, 0, 1,
    );
  }

  /// 将视口触摸坐标通过逆变换映射回未缩放图片局部坐标（相对 [baseRect.topLeft]）。
  Offset screenToImageLocal({
    required Offset screenPoint,
    required Size viewportSize,
    required Rect baseRect,
  }) {
    final cx = viewportSize.width / 2.0;
    final cy = viewportSize.height / 2.0;
    final safeScale = scale.clamp(minScale, maxScale);
    final contentX = cx + (screenPoint.dx - cx - offset.dx) / safeScale;
    final contentY = cy + (screenPoint.dy - cy - offset.dy) / safeScale;
    return Offset(contentX - baseRect.left, contentY - baseRect.top);
  }

  /// 将视口触摸坐标精准映射回图片归一化 0..1 坐标。
  Offset screenToNormalized({
    required Offset screenPoint,
    required Size viewportSize,
    required Rect baseRect,
  }) {
    final local = screenToImageLocal(
      screenPoint: screenPoint,
      viewportSize: viewportSize,
      baseRect: baseRect,
    );
    final safeW = baseRect.width > 0 ? baseRect.width : 1.0;
    final safeH = baseRect.height > 0 ? baseRect.height : 1.0;
    return Offset(
      (local.dx / safeW).clamp(0.0, 1.0),
      (local.dy / safeH).clamp(0.0, 1.0),
    );
  }

  /// 基于双指手势起始锚点计算新的缩放与平移状态，保持双指焦点下的内容不漂移。
  static EditorViewportTransform fromPinch({
    required EditorViewportTransform start,
    required Offset startFocal,
    required Offset currentFocal,
    required double scaleFactor,
    required Size viewportSize,
    required Size contentSize,
    double edgeMargin = 12.0,
  }) {
    final nextScale = (start.scale * scaleFactor).clamp(minScale, maxScale);
    final center = Offset(viewportSize.width / 2.0, viewportSize.height / 2.0);
    final effectiveRatio = nextScale / start.scale;
    final rawOffset = (currentFocal - center) -
        (startFocal - center - start.offset) * effectiveRatio;
    return EditorViewportTransform(
      scale: nextScale,
      offset: rawOffset,
    ).clamped(
      viewportSize: viewportSize,
      contentSize: contentSize,
      edgeMargin: edgeMargin,
    );
  }
}

/// 编辑历史栈控制器（支持撤销 / 重做 / 重置）。
class EditorHistoryController {
  EditorHistoryController({
    EditorDocumentSnapshot initial = const EditorDocumentSnapshot(),
    this.maxSteps = 60,
  }) : _current = initial;

  final int maxSteps;
  EditorDocumentSnapshot _current;
  final List<EditorDocumentSnapshot> _undoStack = [];
  final List<EditorDocumentSnapshot> _redoStack = [];

  EditorDocumentSnapshot get current => _current;
  bool get canUndo => _undoStack.isNotEmpty;
  bool get canRedo => _redoStack.isNotEmpty;

  void push(EditorDocumentSnapshot next) {
    _undoStack.add(_current);
    if (_undoStack.length > maxSteps) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
    _current = next;
  }

  /// 就地更新当前快照（如拖拽过程中不产生历史帧，抬手再提交）。
  void replaceCurrent(EditorDocumentSnapshot next) {
    _current = next;
  }

  EditorDocumentSnapshot? undo() {
    if (_undoStack.isEmpty) return null;
    _redoStack.add(_current);
    _current = _undoStack.removeLast();
    return _current;
  }

  EditorDocumentSnapshot? redo() {
    if (_redoStack.isEmpty) return null;
    _undoStack.add(_current);
    _current = _redoStack.removeLast();
    return _current;
  }

  void resetToInitial() {
    if (!_current.isDirty) return;
    push(const EditorDocumentSnapshot());
  }
}
