import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:uuid/uuid.dart';

import '../../app/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/domain_models.dart';
import '../../shared/widgets/app_toast.dart';
import 'image_editor_models.dart';
import 'image_editor_renderer.dart';

class ImageEditSaveResult {
  const ImageEditSaveResult({
    required this.overwritten,
    this.savedPath,
    this.mediaStoreId,
  });

  final bool overwritten;
  final String? savedPath;
  final String? mediaStoreId;
}

class ImageEditorPage extends ConsumerStatefulWidget {
  const ImageEditorPage({
    super.key,
    required this.photo,
    @visibleForTesting this.debugInitialImage,
  });

  final PhotoWithClassification photo;
  final ui.Image? debugInitialImage;

  @override
  ConsumerState<ImageEditorPage> createState() => _ImageEditorPageState();
}

class _ImageEditorPageState extends ConsumerState<ImageEditorPage> {
  static const List<Color> _presetColors = [
    Color(0xFFFFFFFF),
    Color(0xFF94A3B8),
    Color(0xFF111827),
    Color(0xFFEF4444),
    Color(0xFFF97316),
    Color(0xFFFACC15),
    Color(0xFF22C55E),
    Color(0xFF3B82F6),
    Color(0xFF8B5CF6),
  ];

  final _history = EditorHistoryController();
  ui.Image? _sourceImage;
  ui.Image? _mosaicImage;
  String _originalFilePath = '';
  bool _loading = true;
  bool _saving = false;
  String? _loadError;

  EditorPrimaryMode _mode = EditorPrimaryMode.markup;
  MarkupTool _tool = MarkupTool.brush;
  Color _activeColor = const Color(0xFF3B82F6);
  double _strokeSlider = 0.28; // 0..1 映射为不同工具笔触粗细
  EditorShapeKind _shapeKind = EditorShapeKind.rect;
  bool _shapeFilled = false;
  bool _paramsPanelVisible = true;
  bool _overwriteOriginal = false;
  String? _selectedItemId;

  // 实时绘制临时态
  List<Offset>? _draftPoints;
  Offset? _draftShapeStart;
  Offset? _draftShapeEnd;

  // 裁切拖拽临时态
  String? _activeCropHandle;
  Offset? _cropDragAnchor;
  Rect? _cropDragStartRect;
  Offset? _cropDragStartNorm;

  // 对象拖拽临时态
  Offset? _itemDragStartNorm;
  Offset? _itemDragStartCenter;
  double? _itemResizeStartDist;
  double? _itemResizeStartScale;
  bool _itemResizing = false;

  @override
  void initState() {
    super.initState();
    final injected = widget.debugInitialImage;
    if (injected != null) {
      _sourceImage = injected;
      _loading = false;
      unawaited(_prepareMosaic(injected));
    } else {
      unawaited(_loadImage());
    }
  }

  @override
  void dispose() {
    if (widget.debugInitialImage == null) {
      _sourceImage?.dispose();
    }
    _mosaicImage?.dispose();
    super.dispose();
  }

  Future<void> _prepareMosaic(ui.Image image) async {
    try {
      final mosaic = await buildMosaicImage(image, targetShortSide: 44);
      if (!mounted) {
        mosaic.dispose();
        return;
      }
      _mosaicImage?.dispose();
      setState(() => _mosaicImage = mosaic);
    } catch (_) {}
  }

  Future<void> _loadImage() async {
    try {
      final asset = await AssetEntity.fromId(widget.photo.mediaStoreId);
      File? file = await asset?.file;
      if (file == null || !await file.exists()) {
        final uri = widget.photo.contentUri.trim();
        if (uri.isNotEmpty && !uri.startsWith('content://')) {
          final fallback = File(uri);
          if (await fallback.exists()) file = fallback;
        }
      }
      if (file == null || !await file.exists()) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _loadError = '未找到可读取的原图文件';
        });
        return;
      }
      _originalFilePath = file.absolute.path;
      final rawBytes = await file.readAsBytes();
      final codec = await ui.instantiateImageCodec(rawBytes);
      final frame = await codec.getNextFrame();
      final img = frame.image;
      codec.dispose();
      if (!mounted) {
        img.dispose();
        return;
      }
      setState(() {
        _sourceImage = img;
        _loading = false;
      });
      await _prepareMosaic(img);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = '图片解码失败：$e';
      });
    }
  }

  double get _currentStrokeRatio {
    switch (_tool) {
      case MarkupTool.mosaic:
        return 0.028 + _strokeSlider * 0.065;
      case MarkupTool.eraser:
        return 0.024 + _strokeSlider * 0.065;
      case MarkupTool.shape:
        return 0.005 + _strokeSlider * 0.020;
      case MarkupTool.text:
        return 0.044 + _strokeSlider * 0.068;
      case MarkupTool.signature:
        return 0.005 + _strokeSlider * 0.016;
      case MarkupTool.brush:
        return 0.006 + _strokeSlider * 0.036;
    }
  }

  List<SavedSignatureTemplate> _readSavedSignatures() {
    final raw = ref.watch(settingsProvider.select((s) => s.savedSignaturesJson));
    return raw
        .map(SavedSignatureTemplate.fromJsonString)
        .whereType<SavedSignatureTemplate>()
        .toList(growable: false);
  }

  Future<void> _saveSignatureTemplate(SavedSignatureTemplate tpl) async {
    final settings = ref.read(settingsProvider);
    final next = [
      tpl.toJsonString(),
      ...settings.savedSignaturesJson,
    ].take(8).toList(growable: false);
    await ref
        .read(settingsProvider.notifier)
        .update(settings.copyWith(savedSignaturesJson: next));
  }

  Future<void> _deleteSignatureTemplate(String id) async {
    final settings = ref.read(settingsProvider);
    final next = settings.savedSignaturesJson.where((raw) {
      final parsed = SavedSignatureTemplate.fromJsonString(raw);
      return parsed != null && parsed.id != id;
    }).toList(growable: false);
    await ref
        .read(settingsProvider.notifier)
        .update(settings.copyWith(savedSignaturesJson: next));
  }

  void _undo() {
    if (!_history.canUndo) return;
    setState(() {
      _history.undo();
      _selectedItemId = null;
    });
  }

  void _redo() {
    if (!_history.canRedo) return;
    setState(() {
      _history.redo();
      _selectedItemId = null;
    });
  }

  Future<bool> _confirmDiscardIfDirty() async {
    if (!_history.current.isDirty) return true;
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('放弃当前编辑？'),
        content: const Text('尚未保存的裁切与标记修改将会丢失。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('继续编辑'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('放弃'),
          ),
        ],
      ),
    );
    return leave == true;
  }

  Future<void> _handleSave() async {
    final img = _sourceImage;
    if (img == null || _saving) return;

    if (_overwriteOriginal) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('确认覆盖原图？'),
          content: const Text('覆盖后原图内容将不可恢复，建议保留原图并另存为新图。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(ctx).colorScheme.error,
              ),
              child: const Text('确认覆盖'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }

    setState(() => _saving = true);
    try {
      final bytes = await exportEditedImageJpeg(
        sourceImage: img,
        mosaicImage: _mosaicImage,
        snapshot: _history.current,
      );
      final now = DateTime.now();
      final ts =
          '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';
      final origName = widget.photo.displayName;
      final dot = origName.lastIndexOf('.');
      final stem = dot > 0 ? origName.substring(0, dot) : origName;
      final fileName = _overwriteOriginal ? origName : '${stem}_edit_$ts.jpg';

      final res = await ref.read(nativeFileOpsServiceProvider).saveEditedImage(
            bytes: bytes,
            originalPath: _originalFilePath,
            fileName: fileName,
            overwrite: _overwriteOriginal,
          );
      if (!mounted) return;
      if (!res.ok) {
        setState(() => _saving = false);
        showAppSnackBar(context, res.error ?? '保存失败，请重试');
        return;
      }
      Navigator.of(context).pop(
        ImageEditSaveResult(
          overwritten: res.overwritten,
          savedPath: res.savedPath,
          mediaStoreId: res.mediaStoreId,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showAppSnackBar(context, '保存失败：$e');
    }
  }

  Future<void> _openTextDialog({TextAnnotation? existing}) async {
    final res = await showDialog<({String text, TextBadgeStyle style})>(
      context: context,
      builder: (_) => _TextInputDialog(
        initialText: existing?.text ?? '',
        initialStyle: existing?.badgeStyle ?? TextBadgeStyle.translucent,
      ),
    );
    if (res == null || res.text.trim().isEmpty || !mounted) return;
    final currentAnns = List<EditorAnnotation>.from(_history.current.annotations);
    if (existing != null) {
      final idx = currentAnns.indexWhere(
        (a) => a is TextAnnotation && a.id == existing.id,
      );
      if (idx >= 0) {
        currentAnns[idx] = existing.copyWith(
          text: res.text.trim(),
          badgeStyle: res.style,
          color: _activeColor,
        );
        setState(() {
          _history.push(_history.current.copyWith(annotations: currentAnns));
          _selectedItemId = existing.id;
        });
      }
    } else {
      final ann = TextAnnotation(
        id: const Uuid().v4(),
        text: res.text.trim(),
        position: const Offset(0.5, 0.5),
        color: _activeColor,
        fontSizeRatio: _currentStrokeRatio.clamp(0.044, 0.12),
        badgeStyle: res.style,
      );
      currentAnns.add(ann);
      setState(() {
        _history.push(_history.current.copyWith(annotations: currentAnns));
        _selectedItemId = ann.id;
      });
    }
  }

  Future<void> _openSignaturePad() async {
    final template = await showDialog<SavedSignatureTemplate>(
      context: context,
      builder: (_) => _SignaturePadDialog(initialColor: _activeColor),
    );
    if (template == null || !mounted) return;
    await _saveSignatureTemplate(template);
    if (!mounted) return;
    _insertSignature(template);
  }

  void _insertSignature(SavedSignatureTemplate template) {
    final ann = SignatureAnnotation(
      id: const Uuid().v4(),
      strokes: template.strokes,
      center: const Offset(0.72, 0.80),
      aspectRatio: template.aspectRatio,
      color: _activeColor,
      strokeWidthRatio: _currentStrokeRatio.clamp(0.005, 0.018),
    );
    final next = List<EditorAnnotation>.from(_history.current.annotations)
      ..add(ann);
    setState(() {
      _history.push(_history.current.copyWith(annotations: next));
      _selectedItemId = ann.id;
    });
  }

  void _deleteSelectedItem() {
    final id = _selectedItemId;
    if (id == null) return;
    final next = _history.current.annotations.where((a) {
      if (a is TextAnnotation) return a.id != id;
      if (a is SignatureAnnotation) return a.id != id;
      return true;
    }).toList(growable: false);
    setState(() {
      _history.push(_history.current.copyWith(annotations: next));
      _selectedItemId = null;
    });
  }

  Future<void> _openCustomColorDialog() async {
    final picked = await showDialog<Color>(
      context: context,
      builder: (_) => _CustomColorDialog(initialColor: _activeColor),
    );
    if (picked == null || !mounted) return;
    _applyColor(picked);
  }

  void _applyColor(Color color) {
    setState(() {
      _activeColor = color;
      if (_selectedItemId != null) {
        final next = _history.current.annotations.map((a) {
          if (a is TextAnnotation && a.id == _selectedItemId) {
            return a.copyWith(color: color);
          }
          if (a is SignatureAnnotation && a.id == _selectedItemId) {
            return a.copyWith(color: color);
          }
          return a;
        }).toList(growable: false);
        _history.push(_history.current.copyWith(annotations: next));
      }
    });
  }

  void _applyStrokeSlider(double value) {
    setState(() {
      _strokeSlider = value;
      if (_selectedItemId != null) {
        final ratio = _currentStrokeRatio;
        final next = _history.current.annotations.map((a) {
          if (a is TextAnnotation && a.id == _selectedItemId) {
            return a.copyWith(fontSizeRatio: ratio.clamp(0.044, 0.12));
          }
          if (a is SignatureAnnotation && a.id == _selectedItemId) {
            return a.copyWith(strokeWidthRatio: ratio.clamp(0.005, 0.018));
          }
          return a;
        }).toList(growable: false);
        _history.replaceCurrent(_history.current.copyWith(annotations: next));
      }
    });
  }

  void _rotateBy(int deltaTurns) {
    final nextTransform = _history.current.transform.rotateBy(deltaTurns);
    setState(() {
      _history.push(_history.current.copyWith(transform: nextTransform));
    });
  }

  void _toggleFlipHorizontal() {
    final t = _history.current.transform;
    final nextTransform = t.copyWith(flipHorizontal: !t.flipHorizontal);
    setState(() {
      _history.push(_history.current.copyWith(transform: nextTransform));
    });
  }

  void _selectAspectPreset(CropAspectPreset preset) {
    final img = _sourceImage;
    if (img == null) return;
    final nextTransform = _history.current.transform.applyAspectPreset(
      preset,
      rawWidth: img.width.toDouble(),
      rawHeight: img.height.toDouble(),
    );
    setState(() {
      _history.push(_history.current.copyWith(transform: nextTransform));
    });
  }

  void _resetCrop() {
    setState(() {
      _history.push(
        _history.current.copyWith(transform: const EditorTransform()),
      );
    });
  }

  EditorAnnotation? _findSelectedItem() {
    final id = _selectedItemId;
    if (id == null) return null;
    for (final a in _history.current.annotations) {
      if (a is TextAnnotation && a.id == id) return a;
      if (a is SignatureAnnotation && a.id == id) return a;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final g = StarfolioGlassTheme.of(context);
    final savedSignatures = _readSavedSignatures();
    final isLandscape =
        MediaQuery.sizeOf(context).width > MediaQuery.sizeOf(context).height &&
            MediaQuery.sizeOf(context).height < 620;

    return PopScope(
      canPop: !_history.current.isDirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final ok = await _confirmDiscardIfDirty();
        if (ok && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: g.isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        child: Scaffold(
          backgroundColor:
              g.isDark ? const Color(0xFF0A0D16) : const Color(0xFFF3F5F9),
          body: SafeArea(
            child: Column(
              children: [
                _buildTopBar(context, g),
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : _loadError != null
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text(_loadError!),
                              ),
                            )
                          : _buildCanvasArea(context, g),
                ),
                if (!_loading && _loadError == null)
                  _buildBottomControls(
                    context,
                    g,
                    savedSignatures,
                    compact: isLandscape,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(BuildContext context, StarfolioGlassTheme g) {
    final scheme = Theme.of(context).colorScheme;
    final circleBg =
        g.isDark ? const Color(0x24FFFFFF) : Colors.white.withValues(alpha: 0.92);
    final borderColor =
        g.isDark ? const Color(0x30FFFFFF) : const Color(0x14000000);

    Widget circleBtn({
      required IconData icon,
      required VoidCallback? onTap,
      required String tooltip,
    }) {
      return Tooltip(
        message: tooltip,
        child: Material(
          color: circleBg,
          shape: CircleBorder(side: BorderSide(color: borderColor)),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: 38,
              height: 38,
              child: Icon(
                icon,
                size: 20,
                color: onTap != null
                    ? scheme.onSurface
                    : scheme.onSurface.withValues(alpha: 0.30),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      child: Row(
        children: [
          circleBtn(
            icon: Icons.close_rounded,
            tooltip: '关闭',
            onTap: () async {
              final ok = await _confirmDiscardIfDirty();
              if (ok && context.mounted) Navigator.of(context).pop();
            },
          ),
          const SizedBox(width: 8),
          circleBtn(
            icon: Icons.undo_rounded,
            tooltip: '撤销',
            onTap: _history.canUndo ? _undo : null,
          ),
          const SizedBox(width: 6),
          circleBtn(
            icon: Icons.redo_rounded,
            tooltip: '重做',
            onTap: _history.canRedo ? _redo : null,
          ),
          const Spacer(),
          FilledButton(
            onPressed: (_saving || _sourceImage == null) ? null : _handleSave,
            style: FilledButton.styleFrom(
              backgroundColor: circleBg,
              foregroundColor: scheme.onSurface,
              minimumSize: const Size(0, 38),
              padding: const EdgeInsets.symmetric(horizontal: 18),
              shape: StadiumBorder(side: BorderSide(color: borderColor)),
            ),
            child: _saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(
                    _overwriteOriginal ? '覆盖' : '保存',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
          ),
          const SizedBox(width: 6),
          PopupMenuButton<String>(
            tooltip: '保存选项',
            onSelected: (value) {
              if (value == 'copy') {
                setState(() => _overwriteOriginal = false);
                showAppSnackBar(context, '已切换为：另存为新图（推荐）');
              } else if (value == 'overwrite') {
                setState(() => _overwriteOriginal = true);
                showAppSnackBar(context, '已切换为：覆盖原图');
              } else if (value == 'reset') {
                setState(() {
                  _history.resetToInitial();
                  _selectedItemId = null;
                });
                showAppSnackBar(context, '已重置全部编辑');
              }
            },
            itemBuilder: (_) => [
              CheckedPopupMenuItem<String>(
                value: 'copy',
                checked: !_overwriteOriginal,
                child: const Text('另存为新图（推荐）'),
              ),
              CheckedPopupMenuItem<String>(
                value: 'overwrite',
                checked: _overwriteOriginal,
                child: const Text('覆盖原图'),
              ),
              const PopupMenuDivider(),
              const PopupMenuItem<String>(
                value: 'reset',
                child: Text('重置全部编辑'),
              ),
            ],
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: circleBg,
                shape: BoxShape.circle,
                border: Border.all(color: borderColor),
              ),
              child: Icon(Icons.more_vert_rounded, size: 20, color: scheme.onSurface),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCanvasArea(BuildContext context, StarfolioGlassTheme g) {
    final img = _sourceImage!;
    final snapshot = _history.current;
    final rawW = img.width.toDouble();
    final rawH = img.height.toDouble();
    final canvasAspect = _mode == EditorPrimaryMode.crop
        ? snapshot.transform.orientedAspectRatio(rawW, rawH)
        : snapshot.transform.croppedAspectRatio(rawW, rawH);

    return LayoutBuilder(
      builder: (context, constraints) {
        const pad = 12.0;
        final availW = math.max(100.0, constraints.maxWidth - pad * 2);
        final availH = math.max(100.0, constraints.maxHeight - pad * 2);
        double drawW;
        double drawH;
        if (availW / availH > canvasAspect) {
          drawH = availH;
          drawW = drawH * canvasAspect;
        } else {
          drawW = availW;
          drawH = drawW / canvasAspect;
        }
        final canvasSize = Size(drawW, drawH);

        return Center(
          child: SizedBox(
            width: drawW,
            height: drawH,
            child: _mode == EditorPrimaryMode.crop
                ? _buildCropCanvas(img, canvasSize)
                : _buildMarkupCanvas(img, canvasSize),
          ),
        );
      },
    );
  }

  Widget _buildCropCanvas(ui.Image img, Size size) {
    final transform = _history.current.transform;
    final orientedRatio = transform.orientedAspectRatio(
      img.width.toDouble(),
      img.height.toDouble(),
    );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: (details) {
        final local = details.localPosition;
        final norm = Offset(
          (local.dx / size.width).clamp(0.0, 1.0),
          (local.dy / size.height).clamp(0.0, 1.0),
        );
        final rect = transform.cropRect;
        final pxRect = Rect.fromLTRB(
          rect.left * size.width,
          rect.top * size.height,
          rect.right * size.width,
          rect.bottom * size.height,
        );
        const hitRadius = 28.0;
        if ((local - pxRect.topLeft).distance <= hitRadius) {
          _activeCropHandle = 'tl';
          _cropDragAnchor = rect.bottomRight;
        } else if ((local - pxRect.topRight).distance <= hitRadius) {
          _activeCropHandle = 'tr';
          _cropDragAnchor = rect.bottomLeft;
        } else if ((local - pxRect.bottomLeft).distance <= hitRadius) {
          _activeCropHandle = 'bl';
          _cropDragAnchor = rect.topRight;
        } else if ((local - pxRect.bottomRight).distance <= hitRadius) {
          _activeCropHandle = 'br';
          _cropDragAnchor = rect.topLeft;
        } else if (pxRect.contains(local)) {
          _activeCropHandle = 'move';
          _cropDragStartRect = rect;
          _cropDragStartNorm = norm;
        } else {
          _activeCropHandle = null;
        }
      },
      onPanUpdate: (details) {
        final handle = _activeCropHandle;
        if (handle == null) return;
        final norm = Offset(
          (details.localPosition.dx / size.width).clamp(0.0, 1.0),
          (details.localPosition.dy / size.height).clamp(0.0, 1.0),
        );
        Rect nextRect = transform.cropRect;
        if (handle == 'move' &&
            _cropDragStartRect != null &&
            _cropDragStartNorm != null) {
          nextRect = EditorTransform.shiftCropRect(
            _cropDragStartRect!,
            norm - _cropDragStartNorm!,
          );
        } else if (_cropDragAnchor != null) {
          nextRect = EditorTransform.resizeCropCorner(
            current: transform.cropRect,
            anchor: _cropDragAnchor!,
            moving: norm,
            targetRatio: transform.aspectPreset.aspectRatio,
            orientedRatio: orientedRatio,
          );
        }
        setState(() {
          _history.replaceCurrent(
            _history.current.copyWith(
              transform: transform.copyWith(cropRect: nextRect),
            ),
          );
        });
      },
      onPanEnd: (_) {
        if (_activeCropHandle != null) {
          final currentRect = _history.current.transform.cropRect;
          if (_cropDragStartRect != currentRect) {
            // 将本次手势作为一条撤销节点
            final before = _history.current.copyWith(
              transform: transform.copyWith(
                cropRect: _cropDragStartRect ?? transform.cropRect,
              ),
            );
            final after = _history.current;
            _history.replaceCurrent(before);
            _history.push(after);
          }
        }
        _activeCropHandle = null;
        _cropDragAnchor = null;
        _cropDragStartRect = null;
        _cropDragStartNorm = null;
      },
      child: CustomPaint(
        size: size,
        painter: _CropCanvasPainter(
          image: img,
          transform: transform,
        ),
      ),
    );
  }

  Widget _buildMarkupCanvas(ui.Image img, Size size) {
    final snapshot = _history.current;
    final previewAnns = <EditorAnnotation>[
      ...snapshot.annotations,
      if (_draftPoints != null && _draftPoints!.isNotEmpty)
        if (_tool == MarkupTool.brush)
          BrushStrokeAnnotation(
            points: _draftPoints!,
            color: _activeColor,
            strokeWidthRatio: _currentStrokeRatio,
          )
        else if (_tool == MarkupTool.mosaic)
          MosaicStrokeAnnotation(
            points: _draftPoints!,
            strokeWidthRatio: _currentStrokeRatio,
          )
        else if (_tool == MarkupTool.eraser)
          EraserStrokeAnnotation(
            points: _draftPoints!,
            strokeWidthRatio: _currentStrokeRatio,
          ),
      if (_tool == MarkupTool.shape &&
          _draftShapeStart != null &&
          _draftShapeEnd != null)
        ShapeAnnotation(
          kind: _shapeKind,
          start: _draftShapeStart!,
          end: _draftShapeEnd!,
          color: _activeColor,
          strokeWidthRatio: _currentStrokeRatio,
          filled: _shapeFilled,
        ),
    ];

    Offset toNorm(Offset local) => Offset(
          (local.dx / size.width).clamp(0.0, 1.0),
          (local.dy / size.height).clamp(0.0, 1.0),
        );

    String? hitTestOverlay(Offset local) {
      for (var i = snapshot.annotations.length - 1; i >= 0; i--) {
        final ann = snapshot.annotations[i];
        if (ann is TextAnnotation) {
          final box = computeTextBounds(ann, size).inflate(10);
          if (box.contains(local)) return ann.id;
        } else if (ann is SignatureAnnotation) {
          final box = computeSignatureBounds(ann, size).inflate(10);
          if (box.contains(local)) return ann.id;
        }
      }
      return null;
    }

    bool hitResizeHandle(Offset local, String itemId) {
      for (final ann in snapshot.annotations) {
        if (ann is TextAnnotation && ann.id == itemId) {
          final box = computeTextBounds(ann, size).inflate(5);
          return (local - box.bottomRight).distance <= 22;
        }
        if (ann is SignatureAnnotation && ann.id == itemId) {
          final box = computeSignatureBounds(ann, size).inflate(5);
          return (local - box.bottomRight).distance <= 22;
        }
      }
      return false;
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (details) {
        final hit = hitTestOverlay(details.localPosition);
        if (hit != null) {
          setState(() => _selectedItemId = hit);
        } else if (_selectedItemId != null) {
          setState(() => _selectedItemId = null);
        } else if (_tool == MarkupTool.text) {
          _openTextDialog();
        }
      },
      onPanStart: (details) {
        final local = details.localPosition;
        final norm = toNorm(local);

        // 优先命中选中对象的右下角缩放点
        if (_selectedItemId != null && hitResizeHandle(local, _selectedItemId!)) {
          final selected = _findSelectedItem();
          if (selected is TextAnnotation) {
            final centerPx = Offset(
              selected.position.dx * size.width,
              selected.position.dy * size.height,
            );
            _itemResizing = true;
            _itemResizeStartDist = (local - centerPx).distance.clamp(12.0, 9999.0);
            _itemResizeStartScale = selected.scale;
            return;
          }
          if (selected is SignatureAnnotation) {
            final centerPx = Offset(
              selected.center.dx * size.width,
              selected.center.dy * size.height,
            );
            _itemResizing = true;
            _itemResizeStartDist = (local - centerPx).distance.clamp(12.0, 9999.0);
            _itemResizeStartScale = selected.scale;
            return;
          }
        }

        // 命中文字/签名对象进入拖动模式
        final hitId = hitTestOverlay(local);
        if (hitId != null &&
            (_tool == MarkupTool.text ||
                _tool == MarkupTool.signature ||
                hitId == _selectedItemId)) {
          setState(() => _selectedItemId = hitId);
          final selected = _findSelectedItem();
          _itemResizing = false;
          _itemDragStartNorm = norm;
          if (selected is TextAnnotation) {
            _itemDragStartCenter = selected.position;
          } else if (selected is SignatureAnnotation) {
            _itemDragStartCenter = selected.center;
          }
          return;
        }

        // 否则按当前标记工具落笔绘制，并收起参数浮板扩大视野
        if (_tool == MarkupTool.brush ||
            _tool == MarkupTool.mosaic ||
            _tool == MarkupTool.eraser) {
          setState(() {
            _selectedItemId = null;
            _paramsPanelVisible = false;
            _draftPoints = [norm];
          });
        } else if (_tool == MarkupTool.shape) {
          setState(() {
            _selectedItemId = null;
            _paramsPanelVisible = false;
            _draftShapeStart = norm;
            _draftShapeEnd = norm;
          });
        }
      },
      onPanUpdate: (details) {
        final local = details.localPosition;
        final norm = toNorm(local);

        if (_itemResizing &&
            _selectedItemId != null &&
            _itemResizeStartDist != null &&
            _itemResizeStartScale != null) {
          final next = _history.current.annotations.map((a) {
            if (a is TextAnnotation && a.id == _selectedItemId) {
              final c = Offset(
                a.position.dx * size.width,
                a.position.dy * size.height,
              );
              final factor = (local - c).distance / _itemResizeStartDist!;
              return a.copyWith(scale: _itemResizeStartScale! * factor);
            }
            if (a is SignatureAnnotation && a.id == _selectedItemId) {
              final c = Offset(
                a.center.dx * size.width,
                a.center.dy * size.height,
              );
              final factor = (local - c).distance / _itemResizeStartDist!;
              return a.copyWith(scale: _itemResizeStartScale! * factor);
            }
            return a;
          }).toList(growable: false);
          setState(() {
            _history.replaceCurrent(_history.current.copyWith(annotations: next));
          });
          return;
        }

        if (_itemDragStartNorm != null &&
            _itemDragStartCenter != null &&
            _selectedItemId != null) {
          final delta = norm - _itemDragStartNorm!;
          final target = Offset(
            (_itemDragStartCenter!.dx + delta.dx).clamp(0.05, 0.95),
            (_itemDragStartCenter!.dy + delta.dy).clamp(0.05, 0.95),
          );
          final next = _history.current.annotations.map((a) {
            if (a is TextAnnotation && a.id == _selectedItemId) {
              return a.copyWith(position: target);
            }
            if (a is SignatureAnnotation && a.id == _selectedItemId) {
              return a.copyWith(center: target);
            }
            return a;
          }).toList(growable: false);
          setState(() {
            _history.replaceCurrent(_history.current.copyWith(annotations: next));
          });
          return;
        }

        if (_draftPoints != null) {
          setState(() {
            _draftPoints = [..._draftPoints!, norm];
          });
        } else if (_draftShapeStart != null) {
          setState(() {
            _draftShapeEnd = norm;
          });
        }
      },
      onPanEnd: (_) {
        if (_itemResizing || _itemDragStartNorm != null) {
          _itemResizing = false;
          _itemDragStartNorm = null;
          _itemDragStartCenter = null;
          _itemResizeStartDist = null;
          _itemResizeStartScale = null;
          return;
        }

        if (_draftPoints != null && _draftPoints!.isNotEmpty) {
          final points = List<Offset>.unmodifiable(_draftPoints!);
          EditorAnnotation? ann;
          if (_tool == MarkupTool.brush) {
            ann = BrushStrokeAnnotation(
              points: points,
              color: _activeColor,
              strokeWidthRatio: _currentStrokeRatio,
            );
          } else if (_tool == MarkupTool.mosaic) {
            ann = MosaicStrokeAnnotation(
              points: points,
              strokeWidthRatio: _currentStrokeRatio,
            );
          } else if (_tool == MarkupTool.eraser) {
            ann = EraserStrokeAnnotation(
              points: points,
              strokeWidthRatio: _currentStrokeRatio,
            );
          }
          setState(() {
            if (ann != null) {
              final next =
                  List<EditorAnnotation>.from(_history.current.annotations)
                    ..add(ann);
              _history.push(_history.current.copyWith(annotations: next));
            }
            _draftPoints = null;
          });
        } else if (_draftShapeStart != null && _draftShapeEnd != null) {
          final dist = (_draftShapeEnd! - _draftShapeStart!).distance;
          setState(() {
            if (dist >= 0.015) {
              final ann = ShapeAnnotation(
                kind: _shapeKind,
                start: _draftShapeStart!,
                end: _draftShapeEnd!,
                color: _activeColor,
                strokeWidthRatio: _currentStrokeRatio,
                filled: _shapeFilled,
              );
              final next =
                  List<EditorAnnotation>.from(_history.current.annotations)
                    ..add(ann);
              _history.push(_history.current.copyWith(annotations: next));
            }
            _draftShapeStart = null;
            _draftShapeEnd = null;
          });
        }
      },
      child: CustomPaint(
        size: size,
        painter: _MarkupCanvasPainter(
          image: img,
          mosaicImage: _mosaicImage,
          transform: snapshot.transform,
          annotations: previewAnns,
          selectedItemId: _selectedItemId,
        ),
      ),
    );
  }

  Widget _buildBottomControls(
    BuildContext context,
    StarfolioGlassTheme g,
    List<SavedSignatureTemplate> savedSignatures, {
    required bool compact,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final panelBg =
        g.isDark ? const Color(0xF0151A2A) : Colors.white.withValues(alpha: 0.96);
    final borderColor =
        g.isDark ? const Color(0x2EFFFFFF) : const Color(0x12000000);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_mode == EditorPrimaryMode.crop)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: 10,
                vertical: compact ? 6 : 10,
              ),
              decoration: BoxDecoration(
                color: panelBg,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: borderColor),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: g.isDark ? 0.35 : 0.06),
                    blurRadius: 16,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final preset in CropAspectPreset.values) ...[
                          ChoiceChip(
                            label: Text(preset.label),
                            visualDensity: VisualDensity.compact,
                            selected:
                                _history.current.transform.aspectPreset == preset,
                            onSelected: (_) => _selectAspectPreset(preset),
                          ),
                          const SizedBox(width: 6),
                        ],
                      ],
                    ),
                  ),
                  SizedBox(height: compact ? 4 : 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _CompactToolAction(
                        icon: Icons.rotate_left_rounded,
                        label: '左旋90°',
                        onTap: () => _rotateBy(-1),
                      ),
                      _CompactToolAction(
                        icon: Icons.rotate_right_rounded,
                        label: '右旋90°',
                        onTap: () => _rotateBy(1),
                      ),
                      _CompactToolAction(
                        icon: Icons.flip_rounded,
                        label: '镜像',
                        onTap: _toggleFlipHorizontal,
                      ),
                      _CompactToolAction(
                        icon: Icons.restart_alt_rounded,
                        label: '重置裁切',
                        onTap: _resetCrop,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          )
        else ...[
          if (_paramsPanelVisible)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Container(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    compact ? 8 : 12,
                    16,
                    compact ? 8 : 12,
                  ),
                  decoration: BoxDecoration(
                    color: panelBg,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: borderColor),
                    boxShadow: [
                      BoxShadow(
                        color:
                            Colors.black.withValues(alpha: g.isDark ? 0.35 : 0.08),
                        blurRadius: 20,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: _buildToolParamsContent(
                    context,
                    g,
                    savedSignatures,
                    compact: compact,
                  ),
                ),
              ),
            ),
          // 6 项标记工具胶囊栏（严格不含贴纸）
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                decoration: BoxDecoration(
                  color: panelBg,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: borderColor),
                  boxShadow: [
                    BoxShadow(
                      color:
                          Colors.black.withValues(alpha: g.isDark ? 0.28 : 0.05),
                      blurRadius: 12,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _MarkupToolButton(
                      icon: Icons.edit_rounded,
                      label: '画笔',
                      selected: _tool == MarkupTool.brush,
                      onTap: () => _selectMarkupTool(MarkupTool.brush),
                    ),
                    _MarkupToolButton(
                      icon: Icons.grid_on_rounded,
                      label: '马赛克',
                      selected: _tool == MarkupTool.mosaic,
                      onTap: () => _selectMarkupTool(MarkupTool.mosaic),
                    ),
                    _MarkupToolButton(
                      icon: Icons.cleaning_services_outlined,
                      label: '橡皮',
                      selected: _tool == MarkupTool.eraser,
                      onTap: () => _selectMarkupTool(MarkupTool.eraser),
                    ),
                    _MarkupToolButton(
                      icon: Icons.category_outlined,
                      label: '图形',
                      selected: _tool == MarkupTool.shape,
                      onTap: () => _selectMarkupTool(MarkupTool.shape),
                    ),
                    _MarkupToolButton(
                      icon: Icons.title_rounded,
                      label: '文字',
                      selected: _tool == MarkupTool.text,
                      onTap: () => _selectMarkupTool(MarkupTool.text),
                    ),
                    _MarkupToolButton(
                      icon: Icons.draw_rounded,
                      label: '签名',
                      selected: _tool == MarkupTool.signature,
                      onTap: () => _selectMarkupTool(MarkupTool.signature),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
        // 底层主模式切换：裁切 | 标记
        Padding(
          padding: EdgeInsets.only(bottom: compact ? 4 : 8, top: 2),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _PrimaryModePill(
                icon: Icons.crop_rotate_rounded,
                label: '裁切',
                selected: _mode == EditorPrimaryMode.crop,
                accent: scheme.primary,
                onTap: () => setState(() {
                  _mode = EditorPrimaryMode.crop;
                  _selectedItemId = null;
                }),
              ),
              const SizedBox(width: 14),
              _PrimaryModePill(
                icon: Icons.gesture_rounded,
                label: '标记',
                selected: _mode == EditorPrimaryMode.markup,
                accent: scheme.primary,
                onTap: () => setState(() {
                  _mode = EditorPrimaryMode.markup;
                  _paramsPanelVisible = true;
                }),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _selectMarkupTool(MarkupTool tool) {
    setState(() {
      if (_tool == tool) {
        _paramsPanelVisible = !_paramsPanelVisible;
      } else {
        _tool = tool;
        _paramsPanelVisible = true;
      }
      if (tool != MarkupTool.text && tool != MarkupTool.signature) {
        _selectedItemId = null;
      }
    });
  }

  Widget _buildToolParamsContent(
    BuildContext context,
    StarfolioGlassTheme g,
    List<SavedSignatureTemplate> savedSignatures, {
    required bool compact,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final selected = _findSelectedItem();

    if (_tool == MarkupTool.mosaic || _tool == MarkupTool.eraser) {
      return Row(
        children: [
          Text(
            _tool == MarkupTool.mosaic ? '粗细' : '橡皮大小',
            style: Theme.of(context).textTheme.labelMedium,
          ),
          Expanded(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 14,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 9),
                activeTrackColor: const Color(0xFFF59E0B),
                inactiveTrackColor:
                    g.isDark ? const Color(0x28FFFFFF) : const Color(0xFFE5E7EB),
                thumbColor: Colors.white,
              ),
              child: Slider(
                value: _strokeSlider,
                onChanged: _applyStrokeSlider,
              ),
            ),
          ),
        ],
      );
    }

    if (_tool == MarkupTool.signature) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              FilledButton.tonalIcon(
                onPressed: _openSignaturePad,
                icon: const Icon(Icons.draw_rounded, size: 17),
                label: const Text('手写新签名'),
              ),
              const SizedBox(width: 8),
              if (selected is SignatureAnnotation)
                OutlinedButton.icon(
                  onPressed: _deleteSelectedItem,
                  icon: const Icon(Icons.delete_outline_rounded, size: 17),
                  label: const Text('删除'),
                ),
            ],
          ),
          if (savedSignatures.isNotEmpty) ...[
            const SizedBox(height: 8),
            SizedBox(
              height: 46,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: savedSignatures.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (ctx, idx) {
                  final tpl = savedSignatures[idx];
                  return GestureDetector(
                    onTap: () => _insertSignature(tpl),
                    onLongPress: () => _deleteSignatureTemplate(tpl.id),
                    child: Container(
                      width: 86,
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: g.isDark
                            ? const Color(0x1FFFFFFF)
                            : const Color(0xFFF3F4F6),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: scheme.outline),
                      ),
                      child: CustomPaint(
                        painter: _SignatureThumbPainter(
                          strokes: tpl.strokes,
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
          const SizedBox(height: 8),
          _buildColorGrid(compact: compact),
        ],
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_tool == MarkupTool.shape) ...[
          Row(
            children: [
              for (final (kind, icon, tip) in const [
                (EditorShapeKind.rect, Icons.crop_square_rounded, '矩形'),
                (EditorShapeKind.oval, Icons.circle_outlined, '圆形'),
                (EditorShapeKind.arrow, Icons.arrow_outward_rounded, '箭头'),
                (EditorShapeKind.line, Icons.horizontal_rule_rounded, '直线'),
              ])
                IconButton(
                  tooltip: tip,
                  visualDensity: VisualDensity.compact,
                  isSelected: _shapeKind == kind,
                  onPressed: () => setState(() => _shapeKind = kind),
                  icon: Icon(
                    icon,
                    color: _shapeKind == kind
                        ? scheme.primary
                        : scheme.onSurfaceVariant,
                  ),
                ),
              const Spacer(),
              if (_shapeKind == EditorShapeKind.rect ||
                  _shapeKind == EditorShapeKind.oval)
                FilterChip(
                  label: const Text('实心'),
                  visualDensity: VisualDensity.compact,
                  selected: _shapeFilled,
                  onSelected: (v) => setState(() => _shapeFilled = v),
                ),
            ],
          ),
          const SizedBox(height: 4),
        ],
        if (_tool == MarkupTool.text) ...[
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              FilledButton.tonalIcon(
                onPressed: () => _openTextDialog(),
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text('添加文字'),
              ),
              if (selected is TextAnnotation) ...[
                OutlinedButton.icon(
                  onPressed: () => _openTextDialog(existing: selected),
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: const Text('修改'),
                ),
                OutlinedButton.icon(
                  onPressed: _deleteSelectedItem,
                  icon: const Icon(Icons.delete_outline_rounded, size: 16),
                  label: const Text('删除'),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
        ],
        // 复刻图 1 的宽圆角粗细滑杆
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: compact ? 12 : 16,
            thumbShape: RoundSliderThumbShape(
              enabledThumbRadius: compact ? 8 : 10,
            ),
            activeTrackColor: const Color(0xFFF59E0B),
            inactiveTrackColor:
                g.isDark ? const Color(0x28FFFFFF) : const Color(0xFFE5E7EB),
            thumbColor: Colors.white,
          ),
          child: Slider(
            value: _strokeSlider,
            onChanged: _applyStrokeSlider,
          ),
        ),
        SizedBox(height: compact ? 2 : 6),
        _buildColorGrid(compact: compact),
      ],
    );
  }

  Widget _buildColorGrid({required bool compact}) {
    final swatchSize = compact ? 26.0 : 30.0;
    final items = <Widget>[
      for (final c in _presetColors)
        GestureDetector(
          onTap: () => _applyColor(c),
          child: Container(
            width: swatchSize,
            height: swatchSize,
            decoration: BoxDecoration(
              color: c,
              shape: BoxShape.circle,
              border: Border.all(
                color: c == const Color(0xFFFFFFFF)
                    ? const Color(0x33000000)
                    : Colors.transparent,
              ),
              boxShadow: _activeColor.toARGB32() == c.toARGB32()
                  ? [
                      const BoxShadow(
                        color: Colors.white,
                        spreadRadius: 2,
                      ),
                      BoxShadow(
                        color: c == const Color(0xFFFFFFFF)
                            ? const Color(0xFF3B82F6)
                            : c,
                        spreadRadius: 4,
                      ),
                    ]
                  : null,
            ),
          ),
        ),
      // 彩虹色盘按钮
      GestureDetector(
        onTap: _openCustomColorDialog,
        child: Container(
          width: swatchSize,
          height: swatchSize,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: SweepGradient(
              colors: [
                Color(0xFFFF0000),
                Color(0xFFFFFF00),
                Color(0xFF00FF00),
                Color(0xFF00FFFF),
                Color(0xFF0000FF),
                Color(0xFFFF00FF),
                Color(0xFFFF0000),
              ],
            ),
          ),
        ),
      ),
    ];

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      runSpacing: compact ? 8 : 10,
      spacing: 12,
      children: items,
    );
  }
}

class _CropCanvasPainter extends CustomPainter {
  const _CropCanvasPainter({
    required this.image,
    required this.transform,
  });

  final ui.Image image;
  final EditorTransform transform;

  @override
  void paint(Canvas canvas, Size size) {
    final full = Offset.zero & size;
    // 绘制完整的旋转+翻转底图
    paintTransformedBaseImage(
      canvas: canvas,
      image: image,
      transform: transform.copyWith(cropRect: EditorTransform.fullRect),
      dst: full,
      filterQuality: FilterQuality.medium,
    );

    final crop = transform.cropRect;
    final cropPx = Rect.fromLTRB(
      crop.left * size.width,
      crop.top * size.height,
      crop.right * size.width,
      crop.bottom * size.height,
    );

    // 暗化裁切外区域
    final overlay = Path()
      ..addRect(full)
      ..addRect(cropPx)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(overlay, Paint()..color = const Color(0x99000000));

    // 九宫格辅助线
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.45)
      ..strokeWidth = 0.8;
    for (var i = 1; i <= 2; i++) {
      final dx = cropPx.left + cropPx.width * i / 3;
      final dy = cropPx.top + cropPx.height * i / 3;
      canvas.drawLine(Offset(dx, cropPx.top), Offset(dx, cropPx.bottom), gridPaint);
      canvas.drawLine(Offset(cropPx.left, dy), Offset(cropPx.right, dy), gridPaint);
    }

    // 裁切白框与四角加粗 L 型手柄
    canvas.drawRect(
      cropPx,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
    final cornerPaint = Paint()
      ..color = Colors.white
      ..strokeWidth = 3.6
      ..strokeCap = StrokeCap.square;
    final arm = math.min(22.0, math.min(cropPx.width, cropPx.height) * 0.25);
    void drawCorner(Offset origin, double dx, double dy) {
      canvas.drawLine(origin, origin + Offset(dx * arm, 0), cornerPaint);
      canvas.drawLine(origin, origin + Offset(0, dy * arm), cornerPaint);
    }

    drawCorner(cropPx.topLeft, 1, 1);
    drawCorner(cropPx.topRight, -1, 1);
    drawCorner(cropPx.bottomLeft, 1, -1);
    drawCorner(cropPx.bottomRight, -1, -1);
  }

  @override
  bool shouldRepaint(covariant _CropCanvasPainter oldDelegate) {
    return oldDelegate.image != image || oldDelegate.transform != transform;
  }
}

class _MarkupCanvasPainter extends CustomPainter {
  const _MarkupCanvasPainter({
    required this.image,
    required this.mosaicImage,
    required this.transform,
    required this.annotations,
    required this.selectedItemId,
  });

  final ui.Image image;
  final ui.Image? mosaicImage;
  final EditorTransform transform;
  final List<EditorAnnotation> annotations;
  final String? selectedItemId;

  @override
  void paint(Canvas canvas, Size size) {
    paintTransformedBaseImage(
      canvas: canvas,
      image: image,
      transform: transform,
      dst: Offset.zero & size,
      filterQuality: FilterQuality.medium,
    );
    paintAnnotations(
      canvas: canvas,
      size: size,
      annotations: annotations,
      mosaicImage: mosaicImage,
      transformForMosaic: transform,
      selectedItemId: selectedItemId,
    );
  }

  @override
  bool shouldRepaint(covariant _MarkupCanvasPainter oldDelegate) {
    return oldDelegate.image != image ||
        oldDelegate.mosaicImage != mosaicImage ||
        oldDelegate.transform != transform ||
        oldDelegate.annotations != annotations ||
        oldDelegate.selectedItemId != selectedItemId;
  }
}

class _MarkupToolButton extends StatelessWidget {
  const _MarkupToolButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? scheme.primary.withValues(alpha: 0.14)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 20,
              color: selected ? scheme.primary : scheme.onSurfaceVariant,
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? scheme.primary : scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CompactToolAction extends StatelessWidget {
  const _CompactToolAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20, color: scheme.onSurface),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _PrimaryModePill extends StatelessWidget {
  const _PrimaryModePill({
    required this.icon,
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected ? accent.withValues(alpha: 0.14) : Colors.transparent,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 17,
                color: selected ? accent : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? accent : scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TextInputDialog extends StatefulWidget {
  const _TextInputDialog({
    required this.initialText,
    required this.initialStyle,
  });

  final String initialText;
  final TextBadgeStyle initialStyle;

  @override
  State<_TextInputDialog> createState() => _TextInputDialogState();
}

class _TextInputDialogState extends State<_TextInputDialog> {
  late final TextEditingController _ctrl =
      TextEditingController(text: widget.initialText);
  late TextBadgeStyle _style = widget.initialStyle;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('输入文字标记'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _ctrl,
            autofocus: true,
            maxLines: 3,
            minLines: 1,
            decoration: const InputDecoration(hintText: '输入要添加的文字'),
          ),
          const SizedBox(height: 12),
          SegmentedButton<TextBadgeStyle>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: TextBadgeStyle.none, label: Text('无底')),
              ButtonSegment(
                value: TextBadgeStyle.translucent,
                label: Text('半透'),
              ),
              ButtonSegment(value: TextBadgeStyle.solid, label: Text('实底')),
            ],
            selected: {_style},
            onSelectionChanged: (s) => setState(() => _style = s.first),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(
            (text: _ctrl.text.trim(), style: _style),
          ),
          child: const Text('确定'),
        ),
      ],
    );
  }
}

class _SignaturePadDialog extends StatefulWidget {
  const _SignaturePadDialog({required this.initialColor});

  final Color initialColor;

  @override
  State<_SignaturePadDialog> createState() => _SignaturePadDialogState();
}

class _SignaturePadDialogState extends State<_SignaturePadDialog> {
  final List<List<Offset>> _strokes = [];
  List<Offset>? _activeStroke;
  final Size _padSize = const Size(300, 140);

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('手写签名'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: _padSize.width,
            height: _padSize.height,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: Theme.of(context).colorScheme.outline,
              ),
            ),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (d) {
                setState(() {
                  _activeStroke = [d.localPosition];
                });
              },
              onPanUpdate: (d) {
                if (_activeStroke == null) return;
                setState(() {
                  _activeStroke = [..._activeStroke!, d.localPosition];
                });
              },
              onPanEnd: (_) {
                if (_activeStroke != null && _activeStroke!.isNotEmpty) {
                  setState(() {
                    _strokes.add(_activeStroke!);
                    _activeStroke = null;
                  });
                }
              },
              child: CustomPaint(
                painter: _SignaturePadPainter(
                  strokes: [
                    ..._strokes,
                    ?_activeStroke,
                  ],
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => setState(() {
                _strokes.clear();
                _activeStroke = null;
              }),
              icon: const Icon(Icons.clear_rounded, size: 16),
              label: const Text('重写'),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _strokes.isEmpty
              ? null
              : () {
                  final normalized = _normalizeStrokes(_strokes, _padSize);
                  Navigator.of(context).pop(normalized);
                },
          child: const Text('使用签名'),
        ),
      ],
    );
  }

  SavedSignatureTemplate _normalizeStrokes(
    List<List<Offset>> raw,
    Size padSize,
  ) {
    var minX = padSize.width;
    var maxX = 0.0;
    var minY = padSize.height;
    var maxY = 0.0;
    for (final s in raw) {
      for (final p in s) {
        minX = math.min(minX, p.dx);
        maxX = math.max(maxX, p.dx);
        minY = math.min(minY, p.dy);
        maxY = math.max(maxY, p.dy);
      }
    }
    const pad = 6.0;
    minX = (minX - pad).clamp(0.0, padSize.width);
    maxX = (maxX + pad).clamp(minX + 12.0, padSize.width);
    minY = (minY - pad).clamp(0.0, padSize.height);
    maxY = (maxY + pad).clamp(minY + 12.0, padSize.height);
    final w = math.max(12.0, maxX - minX);
    final h = math.max(12.0, maxY - minY);

    return SavedSignatureTemplate(
      id: const Uuid().v4(),
      aspectRatio: (w / h).clamp(0.6, 5.0),
      strokes: [
        for (final s in raw)
          [
            for (final p in s)
              Offset(
                ((p.dx - minX) / w).clamp(0.0, 1.0),
                ((p.dy - minY) / h).clamp(0.0, 1.0),
              ),
          ],
      ],
    );
  }
}

class _SignaturePadPainter extends CustomPainter {
  const _SignaturePadPainter({required this.strokes, required this.color});

  final List<List<Offset>> strokes;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final s in strokes) {
      if (s.length == 1) {
        canvas.drawPoints(ui.PointMode.points, s, paint);
      } else if (s.length > 1) {
        final path = Path()..moveTo(s.first.dx, s.first.dy);
        for (var i = 1; i < s.length; i++) {
          final prev = s[i - 1];
          final curr = s[i];
          path.quadraticBezierTo(
            prev.dx,
            prev.dy,
            (prev.dx + curr.dx) / 2,
            (prev.dy + curr.dy) / 2,
          );
        }
        path.lineTo(s.last.dx, s.last.dy);
        canvas.drawPath(path, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SignaturePadPainter oldDelegate) => true;
}

class _SignatureThumbPainter extends CustomPainter {
  const _SignatureThumbPainter({required this.strokes, required this.color});

  final List<List<Offset>> strokes;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final s in strokes) {
      if (s.isEmpty) continue;
      final path = Path()
        ..moveTo(s.first.dx * size.width, s.first.dy * size.height);
      for (var i = 1; i < s.length; i++) {
        path.lineTo(s[i].dx * size.width, s[i].dy * size.height);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SignatureThumbPainter oldDelegate) =>
      oldDelegate.strokes != strokes || oldDelegate.color != color;
}

class _CustomColorDialog extends StatefulWidget {
  const _CustomColorDialog({required this.initialColor});

  final Color initialColor;

  @override
  State<_CustomColorDialog> createState() => _CustomColorDialogState();
}

class _CustomColorDialogState extends State<_CustomColorDialog> {
  late HSVColor _hsv = HSVColor.fromColor(widget.initialColor);

  @override
  Widget build(BuildContext context) {
    final color = _hsv.toColor();
    return AlertDialog(
      title: const Text('自定义颜色'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            height: 44,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: Theme.of(context).colorScheme.outline,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              const SizedBox(width: 36, child: Text('色相')),
              Expanded(
                child: Slider(
                  value: _hsv.hue,
                  max: 360,
                  onChanged: (v) =>
                      setState(() => _hsv = _hsv.withHue(v)),
                ),
              ),
            ],
          ),
          Row(
            children: [
              const SizedBox(width: 36, child: Text('饱和')),
              Expanded(
                child: Slider(
                  value: _hsv.saturation,
                  onChanged: (v) =>
                      setState(() => _hsv = _hsv.withSaturation(v)),
                ),
              ),
            ],
          ),
          Row(
            children: [
              const SizedBox(width: 36, child: Text('明度')),
              Expanded(
                child: Slider(
                  value: _hsv.value,
                  onChanged: (v) =>
                      setState(() => _hsv = _hsv.withValue(v)),
                ),
              ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(color),
          child: const Text('应用'),
        ),
      ],
    );
  }
}
