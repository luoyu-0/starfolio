import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:starfolio/features/editor/image_editor_models.dart';

void main() {
  group('EditorTransform', () {
    test('rotates 90 degrees and flips horizontally', () {
      const base = EditorTransform();
      expect(base.isIdentity, isTrue);

      final rotated = base.rotateBy(1);
      expect(rotated.quarterTurns, 1);
      expect(rotated.isIdentity, isFalse);
      expect(rotated.orientedAspectRatio(200, 100), closeTo(0.5, 1e-6));

      final rotatedBack = rotated.rotateBy(-1);
      expect(rotatedBack.quarterTurns, 0);
      expect(rotatedBack.isIdentity, isTrue);

      final flipped = base.copyWith(flipHorizontal: true);
      expect(flipped.flipHorizontal, isTrue);
      expect(flipped.isIdentity, isFalse);
    });

    test('applies 1:1 square aspect preset centered on landscape photo', () {
      const base = EditorTransform();
      final sq = base.applyAspectPreset(
        CropAspectPreset.square,
        rawWidth: 2000,
        rawHeight: 1000,
      );
      expect(sq.aspectPreset, CropAspectPreset.square);
      expect(sq.cropRect.width, closeTo(0.5, 1e-6));
      expect(sq.cropRect.height, closeTo(1.0, 1e-6));
      expect(sq.cropRect.left, closeTo(0.25, 1e-6));
      expect(sq.cropRect.top, closeTo(0.0, 1e-6));
      expect(sq.croppedAspectRatio(2000, 1000), closeTo(1.0, 1e-6));
    });

    test('shifts and resizes crop rect while staying clamped and locked', () {
      const rect = Rect.fromLTWH(0.25, 0.0, 0.5, 1.0);
      final shifted = EditorTransform.shiftCropRect(rect, const Offset(0.9, 0.2));
      expect(shifted.left, closeTo(0.5, 1e-6));
      expect(shifted.right, closeTo(1.0, 1e-6));
      expect(shifted.top, closeTo(0.0, 1e-6));

      final resized = EditorTransform.resizeCropCorner(
        current: rect,
        anchor: const Offset(0.25, 0.0),
        moving: const Offset(0.65, 0.6),
        targetRatio: 1.0,
        orientedRatio: 2.0,
      );
      final actualRatio = 2.0 * (resized.width / resized.height);
      expect(actualRatio, closeTo(1.0, 1e-5));
      expect(resized.right, lessThanOrEqualTo(1.0));
      expect(resized.bottom, lessThanOrEqualTo(1.0));
    });
  });

  group('EditorHistoryController', () {
    test('supports push, undo, redo, and resetToInitial', () {
      final history = EditorHistoryController();
      expect(history.canUndo, isFalse);
      expect(history.canRedo, isFalse);

      final s1 = history.current.copyWith(
        transform: const EditorTransform(quarterTurns: 1),
      );
      history.push(s1);
      expect(history.canUndo, isTrue);
      expect(history.current.transform.quarterTurns, 1);

      final s2 = history.current.copyWith(
        annotations: const [
          BrushStrokeAnnotation(
            points: [Offset(0.1, 0.1), Offset(0.5, 0.5)],
            color: Colors.blue,
            strokeWidthRatio: 0.02,
          ),
        ],
      );
      history.push(s2);
      expect(history.current.annotations.length, 1);

      final undone = history.undo();
      expect(undone?.annotations, isEmpty);
      expect(undone?.transform.quarterTurns, 1);
      expect(history.canRedo, isTrue);

      final redone = history.redo();
      expect(redone?.annotations.length, 1);

      history.resetToInitial();
      expect(history.current.isDirty, isFalse);
      expect(history.canUndo, isTrue);
    });
  });

  group('SavedSignatureTemplate & 6 annotations', () {
    test('round-trips signature JSON and rejects malformed input', () {
      const tpl = SavedSignatureTemplate(
        id: 'sig-1',
        aspectRatio: 2.5,
        strokes: [
          [Offset(0.05, 0.2), Offset(0.4, 0.8), Offset(0.95, 0.3)],
        ],
      );
      final encoded = tpl.toJsonString();
      final decoded = SavedSignatureTemplate.fromJsonString(encoded);
      expect(decoded, isNotNull);
      expect(decoded!.id, 'sig-1');
      expect(decoded.aspectRatio, closeTo(2.5, 1e-4));
      expect(decoded.strokes.single.length, 3);
      expect(SavedSignatureTemplate.fromJsonString('not-json'), isNull);
      expect(SavedSignatureTemplate.fromJsonString('{"id":"","strokes":[]}'), isNull);
    });

    test('constructs all 6 annotation types cleanly', () {
      const list = <EditorAnnotation>[
        BrushStrokeAnnotation(
          points: [Offset(0.1, 0.1)],
          color: Colors.red,
          strokeWidthRatio: 0.015,
        ),
        MosaicStrokeAnnotation(
          points: [Offset(0.2, 0.2)],
          strokeWidthRatio: 0.04,
        ),
        EraserStrokeAnnotation(
          points: [Offset(0.2, 0.2)],
          strokeWidthRatio: 0.03,
        ),
        ShapeAnnotation(
          kind: EditorShapeKind.arrow,
          start: Offset(0.1, 0.2),
          end: Offset(0.6, 0.7),
          color: Colors.green,
          strokeWidthRatio: 0.01,
        ),
        TextAnnotation(
          id: 't1',
          text: '星匣',
          position: Offset(0.5, 0.5),
          color: Colors.white,
          badgeStyle: TextBadgeStyle.translucent,
        ),
        SignatureAnnotation(
          id: 's1',
          strokes: [
            [Offset(0.1, 0.5), Offset(0.9, 0.5)],
          ],
          center: Offset(0.7, 0.8),
          aspectRatio: 2.0,
          color: Colors.black,
        ),
      ];
      expect(list.length, 6);
    });
  });

  group('EditorViewportTransform', () {
    test('clamps scale and pan offset within viewport bounds', () {
      const viewport = Size(400, 600);
      const content = Size(300, 400);

      expect(EditorViewportTransform.identity.isZoomed, isFalse);

      final under = const EditorViewportTransform(
        scale: 0.5,
        offset: Offset(100, -100),
      ).clamped(viewportSize: viewport, contentSize: content);
      expect(under.scale, 1.0);
      expect(under.offset, Offset.zero);
      expect(under.isZoomed, isFalse);

      final over = const EditorViewportTransform(
        scale: 9.0,
        offset: Offset(9999, -9999),
      ).clamped(viewportSize: viewport, contentSize: content);
      expect(over.scale, EditorViewportTransform.maxScale);
      expect(over.isZoomed, isTrue);
      // maxDx = (300*4 - (400-24)) / 2 = 412, maxDy = (400*4 - (600-24)) / 2 = 512
      expect(over.offset.dx, closeTo(412.0, 1e-6));
      expect(over.offset.dy, closeTo(-512.0, 1e-6));
    });

    test('maps screen coordinates back to exact image local and normalized coords', () {
      const viewport = Size(400, 600);
      const baseRect = Rect.fromLTWH(50, 100, 300, 400);
      const transform = EditorViewportTransform(
        scale: 2.5,
        offset: Offset(40, -30),
      );
      final matrix = transform.toMatrix4(viewport);

      // 已知原图归一化坐标 (0.25, 0.75) -> 视口内未缩放坐标 (125, 400)
      const normExpected = Offset(0.25, 0.75);
      final rawInViewport = Offset(
        baseRect.left + normExpected.dx * baseRect.width,
        baseRect.top + normExpected.dy * baseRect.height,
      );
      final transformed = MatrixUtils.transformPoint(matrix, rawInViewport);

      final recoveredLocal = transform.screenToImageLocal(
        screenPoint: transformed,
        viewportSize: viewport,
        baseRect: baseRect,
      );
      expect(recoveredLocal.dx, closeTo(75.0, 1e-4));
      expect(recoveredLocal.dy, closeTo(300.0, 1e-4));

      final recoveredNorm = transform.screenToNormalized(
        screenPoint: transformed,
        viewportSize: viewport,
        baseRect: baseRect,
      );
      expect(recoveredNorm.dx, closeTo(normExpected.dx, 1e-5));
      expect(recoveredNorm.dy, closeTo(normExpected.dy, 1e-5));
    });

    test('fromPinch anchors focal content point under moving fingers', () {
      const viewport = Size(400, 600);
      const content = Size(300, 400);
      const baseRect = Rect.fromLTWH(50, 100, 300, 400);
      const start = EditorViewportTransform.identity;
      const startFocal = Offset(170, 260);
      const currentFocal = Offset(210, 290);

      final beforeLocal = start.screenToImageLocal(
        screenPoint: startFocal,
        viewportSize: viewport,
        baseRect: baseRect,
      );

      final next = EditorViewportTransform.fromPinch(
        start: start,
        startFocal: startFocal,
        currentFocal: currentFocal,
        scaleFactor: 2.0,
        viewportSize: viewport,
        contentSize: content,
      );
      expect(next.scale, closeTo(2.0, 1e-6));

      final afterLocal = next.screenToImageLocal(
        screenPoint: currentFocal,
        viewportSize: viewport,
        baseRect: baseRect,
      );
      expect(afterLocal.dx, closeTo(beforeLocal.dx, 1e-4));
      expect(afterLocal.dy, closeTo(beforeLocal.dy, 1e-4));
    });
  });
}
