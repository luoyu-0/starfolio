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
import '../../shared/widgets/motion_widgets.dart';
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

enum _MarkupGestureMode {
  idle,
  suppressedByPanel,
  singlePending,
  drawing,
  itemDrag,
  itemResize,
  pinchZoom,
}

class _ImageEditorPageState extends ConsumerState<ImageEditorPage> {
  // 精选 10 个常用预设色（固定 2 行 × 5 列）
  static const List<Color> _presetColors = [
    Color(0xFFFFFFFF), // 白
    Color(0xFFCBD5E1), // 浅灰
    Color(0xFF111827), // 黑
    Color(0xFFEF4444), // 正红
    Color(0xFFF97316), // 活力橙
    Color(0xFFFACC15), // 明黄
    Color(0xFF22C55E), // 翠绿
    Color(0xFF0EA5E9), // 天蓝
    Color(0xFF4F46E5), // 靛蓝
    Color(0xFF8B5CF6), // 紫罗兰
  ];

  static const double _topBarHeight = 52.0;
  static const double _canvasEdgePad = 12.0;

  final _history = EditorHistoryController();
  ui.Image? _sourceImage;
  ui.Image? _mosaicImage;
  String _originalFilePath = '';
  bool _loading = true;
  bool _saving = false;
  String? _loadError;

  EditorPrimaryMode _mode = EditorPrimaryMode.markup;
  MarkupTool _tool = MarkupTool.brush;
  Color _activeColor = const Color(0xFF0EA5E9);
  double _strokeSlider = 0.28; // 0..1 映射为不同工具笔触粗细
  EditorShapeKind _shapeKind = EditorShapeKind.rect;
  bool _shapeFilled = false;
  bool _paramsPanelVisible = true;
  bool _overwriteOriginal = false;
  String? _selectedItemId;

  // 标记画布视口缩放与平移状态（1.0x..4.0x）
  EditorViewportTransform _viewport = EditorViewportTransform.identity;
  final Map<int, Offset> _activePointers = <int, Offset>{};
  _MarkupGestureMode _gestureMode = _MarkupGestureMode.idle;
  int? _singlePointerId;
  Offset? _singleDownPos;
  bool _singleMoved = false;
  int? _pinchPointerA;
  int? _pinchPointerB;
  Offset _pinchStartFocal = Offset.zero;
  double _pinchStartDist = 1.0;
  EditorViewportTransform _pinchStartViewport = EditorViewportTransform.identity;

  // 实时绘制临时态
  List<Offset>? _draftPoints;
  Offset? _draftShapeStart;
  Offset? _draftShapeEnd;

  // 裁切拖拽临时态
  int _cropActivePointers = 0;
  bool _cropSuppressGesture = false;
  String? _activeCropHandle;
  Offset? _cropDragAnchor;
  Rect? _cropDragStartRect;
  Offset? _cropDragStartNorm;

  // 对象拖拽/缩放临时态
  EditorDocumentSnapshot? _itemPreGestureSnapshot;
  bool _itemMutatedInGesture = false;
  Offset? _itemDragStartNorm;
  Offset? _itemDragStartCenter;
  double? _itemResizeStartDist;
  double? _itemResizeStartScale;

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

  void _resetZoomState() {
    _viewport = EditorViewportTransform.identity;
    _activePointers.clear();
    _gestureMode = _MarkupGestureMode.idle;
    _singlePointerId = null;
    _singleDownPos = null;
    _singleMoved = false;
    _pinchPointerA = null;
    _pinchPointerB = null;
    _draftPoints = null;
    _draftShapeStart = null;
    _draftShapeEnd = null;
    _cropActivePointers = 0;
    _cropSuppressGesture = false;
    _clearItemGestureState();
  }

  void _resetZoom() {
    if (!_viewport.isZoomed && _viewport.offset == Offset.zero) return;
    setState(_resetZoomState);
  }

  void _clearItemGestureState() {
    _itemPreGestureSnapshot = null;
    _itemMutatedInGesture = false;
    _itemDragStartNorm = null;
    _itemDragStartCenter = null;
    _itemResizeStartDist = null;
    _itemResizeStartScale = null;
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
    final size = MediaQuery.sizeOf(context);
    final isLandscape = size.width > size.height && size.height < 620;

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
          resizeToAvoidBottomInset: false,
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
                          : _buildCanvasViewportStack(
                              context,
                              g,
                              savedSignatures,
                              compact: isLandscape,
                            ),
                ),
                if (!_loading && _loadError == null)
                  _buildFixedBottomDock(
                    context,
                    g,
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

    return SizedBox(
      height: _topBarHeight,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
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
            circleBtn(
              icon: Icons.more_horiz_rounded,
              tooltip: '保存选项',
              onTap: () => _showEditorOptionsMenu(g),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showEditorOptionsMenu(StarfolioGlassTheme g) async {
    final mediaQuery = MediaQuery.of(context);
    final topOffset = mediaQuery.viewPadding.top + _topBarHeight + 6.0;
    final canReset = _history.current.isDirty || _history.canUndo;

    final selected = await showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭保存选项',
      barrierColor: Colors.black.withValues(alpha: 0.12),
      transitionDuration: const Duration(milliseconds: 170),
      pageBuilder: (dialogCtx, animation, secondaryAnimation) {
        final isDark = Theme.of(dialogCtx).brightness == Brightness.dark;
        final scheme = Theme.of(dialogCtx).colorScheme;
        final bgColor = isDark
            ? const Color(0xDF1C212E)
            : const Color(0xF0FFFFFF);
        final borderColor = isDark
            ? Colors.white.withValues(alpha: 0.16)
            : Colors.white.withValues(alpha: 0.90);
        final dividerColor = scheme.outlineVariant.withValues(
          alpha: isDark ? 0.34 : 0.45,
        );

        Widget optionTile({
          required String value,
          required IconData icon,
          required String title,
          String? subtitle,
          bool selectedItem = false,
          bool destructive = false,
          bool enabled = true,
        }) {
          final fg = !enabled
              ? scheme.onSurface.withValues(alpha: 0.36)
              : destructive
                  ? scheme.error
                  : selectedItem
                      ? scheme.primary
                      : scheme.onSurface;
          return Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: enabled ? () => Navigator.of(dialogCtx).pop(value) : null,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: selectedItem
                      ? scheme.primary.withValues(alpha: isDark ? 0.20 : 0.10)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    Icon(icon, size: 19, color: fg),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: selectedItem
                                  ? FontWeight.w700
                                  : FontWeight.w600,
                              color: fg,
                            ),
                          ),
                          if (subtitle != null) ...[
                            const SizedBox(height: 1),
                            Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: scheme.onSurfaceVariant.withValues(
                                  alpha: enabled ? 0.85 : 0.45,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (selectedItem) ...[
                      const SizedBox(width: 6),
                      Icon(
                        Icons.check_rounded,
                        size: 17,
                        color: scheme.primary,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        }

        return Stack(
          children: [
            Positioned(
              top: topOffset,
              right: 12,
              child: Material(
                color: Colors.transparent,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: 214,
                    maxWidth: 244,
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: BackdropFilter(
                      filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: bgColor,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: borderColor, width: 0.9),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(
                                alpha: isDark ? 0.42 : 0.14,
                              ),
                              blurRadius: 22,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
                              child: Text(
                                '保存方式',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            optionTile(
                              value: 'copy',
                              icon: Icons.copy_all_rounded,
                              title: '另存为新图',
                              subtitle: '保留原图（推荐）',
                              selectedItem: !_overwriteOriginal,
                            ),
                            const SizedBox(height: 2),
                            optionTile(
                              value: 'overwrite',
                              icon: Icons.save_as_rounded,
                              title: '覆盖原图',
                              subtitle: '直接替换当前文件',
                              selectedItem: _overwriteOriginal,
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              child: Divider(
                                height: 1,
                                thickness: 0.8,
                                color: dividerColor,
                              ),
                            ),
                            optionTile(
                              value: 'reset',
                              icon: Icons.restart_alt_rounded,
                              title: '重置全部编辑',
                              destructive: true,
                              enabled: canReset,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
      transitionBuilder: (ctx, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.90, end: 1.0).animate(curved),
            alignment: Alignment.topRight,
            child: child,
          ),
        );
      },
    );

    if (!mounted || selected == null) return;
    if (selected == 'copy') {
      setState(() => _overwriteOriginal = false);
      showAppSnackBar(context, '已切换为：另存为新图（推荐）');
    } else if (selected == 'overwrite') {
      setState(() => _overwriteOriginal = true);
      showAppSnackBar(context, '已切换为：覆盖原图');
    } else if (selected == 'reset') {
      setState(() {
        _history.resetToInitial();
        _selectedItemId = null;
        _resetZoomState();
      });
      showAppSnackBar(context, '已重置全部编辑');
    }
  }

  Rect _computeBaseImageRect(Size viewportSize, double canvasAspect) {
    final availW = math.max(80.0, viewportSize.width - _canvasEdgePad * 2);
    final availH = math.max(80.0, viewportSize.height - _canvasEdgePad * 2);
    double drawW;
    double drawH;
    if (availW / availH > canvasAspect) {
      drawH = availH;
      drawW = drawH * canvasAspect;
    } else {
      drawW = availW;
      drawH = drawW / canvasAspect;
    }
    final left = (viewportSize.width - drawW) / 2.0;
    final top = (viewportSize.height - drawH) / 2.0;
    return Rect.fromLTWH(left, top, drawW, drawH);
  }

  Widget _buildCanvasViewportStack(
    BuildContext context,
    StarfolioGlassTheme g,
    List<SavedSignatureTemplate> savedSignatures, {
    required bool compact,
  }) {
    final img = _sourceImage!;
    final snapshot = _history.current;
    final rawW = img.width.toDouble();
    final rawH = img.height.toDouble();
    final canvasAspect = _mode == EditorPrimaryMode.crop
        ? snapshot.transform.orientedAspectRatio(rawW, rawH)
        : snapshot.transform.croppedAspectRatio(rawW, rawH);

    return LayoutBuilder(
      key: const ValueKey('editor_canvas_viewport'),
      builder: (context, constraints) {
        final viewportSize = constraints.biggest;
        final baseRect = _computeBaseImageRect(viewportSize, canvasAspect);

        final showZoomReset =
            _mode == EditorPrimaryMode.markup && _viewport.isZoomed;

        return Stack(
          children: [
            Positioned.fill(
              child: ClipRect(
                child: _mode == EditorPrimaryMode.crop
                    ? _buildCropCanvas(img, viewportSize, baseRect)
                    : _buildMarkupCanvas(img, viewportSize, baseRect),
              ),
            ),
            Positioned(
              top: 10,
              right: 14,
              child: IgnorePointer(
                ignoring: !showZoomReset,
                child: AnimatedFloatingOverlay(
                  visible: showZoomReset,
                  slideBegin: const Offset(0, -0.2),
                  scaleBegin: 0.90,
                  scaleAlignment: Alignment.topRight,
                  child: _buildZoomResetPill(context, g),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 8,
              child: IgnorePointer(
                ignoring: !_paramsPanelVisible,
                child: AnimatedFloatingOverlay(
                  visible: _paramsPanelVisible,
                  slideBegin: const Offset(0, 0.16),
                  scaleBegin: 0.95,
                  scaleAlignment: Alignment.bottomCenter,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: _mode == EditorPrimaryMode.crop ? 480 : 400,
                          maxHeight: math.max(72.0, viewportSize.height - 16),
                        ),
                        child: SingleChildScrollView(
                          physics: const ClampingScrollPhysics(),
                          child: _buildFloatingPanel(
                            context,
                            g,
                            savedSignatures,
                            compact: compact,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildZoomResetPill(BuildContext context, StarfolioGlassTheme g) {
    final scheme = Theme.of(context).colorScheme;
    final bg = g.isDark
        ? const Color(0xDC151A2A)
        : Colors.white.withValues(alpha: 0.94);
    final border = g.isDark ? const Color(0x36FFFFFF) : const Color(0x18000000);

    return Material(
      key: const ValueKey('editor_zoom_reset_btn'),
      color: bg,
      shape: StadiumBorder(side: BorderSide(color: border)),
      elevation: 2,
      shadowColor: Colors.black.withValues(alpha: g.isDark ? 0.45 : 0.12),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: _resetZoom,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.center_focus_strong_rounded,
                size: 15,
                color: scheme.primary,
              ),
              const SizedBox(width: 5),
              Text(
                '100% 复位',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCropCanvas(ui.Image img, Size viewportSize, Rect baseRect) {
    final transform = _history.current.transform;
    final size = baseRect.size;
    final orientedRatio = transform.orientedAspectRatio(
      img.width.toDouble(),
      img.height.toDouble(),
    );

    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) {
        _cropActivePointers++;
        if (_cropActivePointers == 1 && _paramsPanelVisible) {
          _cropSuppressGesture = true;
          setState(() => _paramsPanelVisible = false);
        }
      },
      onPointerUp: (_) {
        _cropActivePointers = math.max(0, _cropActivePointers - 1);
        if (_cropActivePointers == 0) {
          _cropSuppressGesture = false;
        }
      },
      onPointerCancel: (_) {
        _cropActivePointers = math.max(0, _cropActivePointers - 1);
        if (_cropActivePointers == 0) {
          _cropSuppressGesture = false;
        }
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: (details) {
          if (_cropSuppressGesture) return;
          final local = details.localPosition - baseRect.topLeft;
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
            _cropDragStartRect = rect;
          } else if ((local - pxRect.topRight).distance <= hitRadius) {
            _activeCropHandle = 'tr';
            _cropDragAnchor = rect.bottomLeft;
            _cropDragStartRect = rect;
          } else if ((local - pxRect.bottomLeft).distance <= hitRadius) {
            _activeCropHandle = 'bl';
            _cropDragAnchor = rect.topRight;
            _cropDragStartRect = rect;
          } else if ((local - pxRect.bottomRight).distance <= hitRadius) {
            _activeCropHandle = 'br';
            _cropDragAnchor = rect.topLeft;
            _cropDragStartRect = rect;
          } else if (pxRect.contains(local)) {
            _activeCropHandle = 'move';
            _cropDragStartRect = rect;
            _cropDragStartNorm = norm;
          } else {
            _activeCropHandle = null;
          }
        },
        onPanUpdate: (details) {
          if (_cropSuppressGesture) return;
          final handle = _activeCropHandle;
          if (handle == null) return;
          final local = details.localPosition - baseRect.topLeft;
          final norm = Offset(
            (local.dx / size.width).clamp(0.0, 1.0),
            (local.dy / size.height).clamp(0.0, 1.0),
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
            if (_cropDragStartRect != null && _cropDragStartRect != currentRect) {
              // 将本次手势作为一条撤销节点
              final before = _history.current.copyWith(
                transform: transform.copyWith(cropRect: _cropDragStartRect!),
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
        child: SizedBox(
          width: viewportSize.width,
          height: viewportSize.height,
          child: Stack(
            children: [
              Positioned.fromRect(
                rect: baseRect,
                child: CustomPaint(
                  key: const ValueKey('editor_canvas_surface'),
                  size: size,
                  painter: _CropCanvasPainter(
                    image: img,
                    transform: transform,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String? _hitTestOverlay(
    Offset imageLocal,
    Size imageSize,
    double viewportScale,
  ) {
    final annotations = _history.current.annotations;
    final pad = 10.0 / viewportScale.clamp(1.0, EditorViewportTransform.maxScale);
    for (var i = annotations.length - 1; i >= 0; i--) {
      final ann = annotations[i];
      if (ann is TextAnnotation) {
        final box = computeTextBounds(ann, imageSize).inflate(pad);
        if (box.contains(imageLocal)) return ann.id;
      } else if (ann is SignatureAnnotation) {
        final box = computeSignatureBounds(ann, imageSize).inflate(pad);
        if (box.contains(imageLocal)) return ann.id;
      }
    }
    return null;
  }

  bool _hitResizeHandle(
    Offset imageLocal,
    Size imageSize,
    String itemId,
    double viewportScale,
  ) {
    final radius =
        24.0 / viewportScale.clamp(1.0, EditorViewportTransform.maxScale);
    for (final ann in _history.current.annotations) {
      if (ann is TextAnnotation && ann.id == itemId) {
        final box = computeTextBounds(ann, imageSize).inflate(5);
        return (imageLocal - box.bottomRight).distance <= radius;
      }
      if (ann is SignatureAnnotation && ann.id == itemId) {
        final box = computeSignatureBounds(ann, imageSize).inflate(5);
        return (imageLocal - box.bottomRight).distance <= radius;
      }
    }
    return false;
  }

  void _anchorPinchFromActivePointers(EditorViewportTransform currentViewport) {
    final keys = _activePointers.keys.toList(growable: false);
    if (keys.length < 2) return;
    _pinchPointerA = keys[0];
    _pinchPointerB = keys[1];
    final pA = _activePointers[_pinchPointerA!]!;
    final pB = _activePointers[_pinchPointerB!]!;
    _pinchStartFocal = (pA + pB) / 2.0;
    _pinchStartDist = math.max(1.0, (pA - pB).distance);
    _pinchStartViewport = currentViewport;
  }

  void _handleMarkupPointerDown(
    PointerDownEvent event,
    Size viewportSize,
    Rect baseRect,
    EditorViewportTransform effectiveViewport,
  ) {
    _activePointers[event.pointer] = event.localPosition;

    if (_activePointers.length == 1) {
      // 悬浮参数面板展开时，首次触摸画布仅收起浮板并消费整次手势，绝不落笔
      if (_paramsPanelVisible) {
        _gestureMode = _MarkupGestureMode.suppressedByPanel;
        setState(() => _paramsPanelVisible = false);
        return;
      }

      _singlePointerId = event.pointer;
      _singleDownPos = event.localPosition;
      _singleMoved = false;

      final imageLocal = effectiveViewport.screenToImageLocal(
        screenPoint: event.localPosition,
        viewportSize: viewportSize,
        baseRect: baseRect,
      );
      final norm = effectiveViewport.screenToNormalized(
        screenPoint: event.localPosition,
        viewportSize: viewportSize,
        baseRect: baseRect,
      );
      final imageSize = baseRect.size;

      // 1. 优先命中选中对象的右下角缩放手柄
      if (_selectedItemId != null &&
          _hitResizeHandle(
            imageLocal,
            imageSize,
            _selectedItemId!,
            effectiveViewport.scale,
          )) {
        final selected = _findSelectedItem();
        if (selected is TextAnnotation) {
          final centerPx = Offset(
            selected.position.dx * imageSize.width,
            selected.position.dy * imageSize.height,
          );
          _gestureMode = _MarkupGestureMode.itemResize;
          _itemPreGestureSnapshot = _history.current;
          _itemMutatedInGesture = false;
          _itemResizeStartDist =
              (imageLocal - centerPx).distance.clamp(12.0, 9999.0);
          _itemResizeStartScale = selected.scale;
          return;
        }
        if (selected is SignatureAnnotation) {
          final centerPx = Offset(
            selected.center.dx * imageSize.width,
            selected.center.dy * imageSize.height,
          );
          _gestureMode = _MarkupGestureMode.itemResize;
          _itemPreGestureSnapshot = _history.current;
          _itemMutatedInGesture = false;
          _itemResizeStartDist =
              (imageLocal - centerPx).distance.clamp(12.0, 9999.0);
          _itemResizeStartScale = selected.scale;
          return;
        }
      }

      // 2. 命中文字/签名对象进入拖动模式
      final hitId = _hitTestOverlay(
        imageLocal,
        imageSize,
        effectiveViewport.scale,
      );
      if (hitId != null &&
          (_tool == MarkupTool.text ||
              _tool == MarkupTool.signature ||
              hitId == _selectedItemId)) {
        _gestureMode = _MarkupGestureMode.itemDrag;
        _itemPreGestureSnapshot = _history.current;
        _itemMutatedInGesture = false;
        _itemDragStartNorm = norm;
        setState(() => _selectedItemId = hitId);
        final selected = _findSelectedItem();
        if (selected is TextAnnotation) {
          _itemDragStartCenter = selected.position;
        } else if (selected is SignatureAnnotation) {
          _itemDragStartCenter = selected.center;
        }
        return;
      }

      // 3. 画笔/马赛克/橡皮/图形在图片区域内落笔绘制草稿
      final hitTolerance = 16.0 / effectiveViewport.scale;
      final insideImage =
          (Offset.zero & imageSize).inflate(hitTolerance).contains(imageLocal);
      if (insideImage &&
          (_tool == MarkupTool.brush ||
              _tool == MarkupTool.mosaic ||
              _tool == MarkupTool.eraser)) {
        _gestureMode = _MarkupGestureMode.drawing;
        setState(() {
          _selectedItemId = null;
          _draftPoints = [norm];
        });
        return;
      }
      if (insideImage && _tool == MarkupTool.shape) {
        _gestureMode = _MarkupGestureMode.drawing;
        setState(() {
          _selectedItemId = null;
          _draftShapeStart = norm;
          _draftShapeEnd = norm;
        });
        return;
      }

      // 4. 其他情况（文字工具空白处点击、点击取消选中等）等待抬手确认
      _gestureMode = _MarkupGestureMode.singlePending;
      return;
    }

    // 第二指及以上落下：若当前处于面板收起拦截态则继续屏蔽，否则取消草稿并切入双指缩放平移
    if (_gestureMode == _MarkupGestureMode.suppressedByPanel) {
      return;
    }

    final hadDraft =
        _draftPoints != null || _draftShapeStart != null || _draftShapeEnd != null;
    final hadItemEdit = (_gestureMode == _MarkupGestureMode.itemDrag ||
            _gestureMode == _MarkupGestureMode.itemResize) &&
        _itemPreGestureSnapshot != null;

    if (hadDraft || hadItemEdit) {
      setState(() {
        _draftPoints = null;
        _draftShapeStart = null;
        _draftShapeEnd = null;
        if (hadItemEdit) {
          _history.replaceCurrent(_itemPreGestureSnapshot!);
        }
        _clearItemGestureState();
      });
    } else {
      _clearItemGestureState();
    }

    final needAnchor = _gestureMode != _MarkupGestureMode.pinchZoom ||
        _pinchPointerA == null ||
        _pinchPointerB == null;
    _gestureMode = _MarkupGestureMode.pinchZoom;
    if (needAnchor) {
      _anchorPinchFromActivePointers(effectiveViewport);
    }
  }

  void _handleMarkupPointerMove(
    PointerMoveEvent event,
    Size viewportSize,
    Rect baseRect,
    EditorViewportTransform effectiveViewport,
  ) {
    if (!_activePointers.containsKey(event.pointer)) return;
    _activePointers[event.pointer] = event.localPosition;

    switch (_gestureMode) {
      case _MarkupGestureMode.idle:
      case _MarkupGestureMode.suppressedByPanel:
        return;
      case _MarkupGestureMode.pinchZoom:
        if (_pinchPointerA == null || _pinchPointerB == null) return;
        final pA = _activePointers[_pinchPointerA!];
        final pB = _activePointers[_pinchPointerB!];
        if (pA == null || pB == null) return;
        final currFocal = (pA + pB) / 2.0;
        final currDist = math.max(1.0, (pA - pB).distance);
        final nextViewport = EditorViewportTransform.fromPinch(
          start: _pinchStartViewport,
          startFocal: _pinchStartFocal,
          currentFocal: currFocal,
          scaleFactor: currDist / _pinchStartDist,
          viewportSize: viewportSize,
          contentSize: baseRect.size,
          edgeMargin: _canvasEdgePad,
        );
        setState(() => _viewport = nextViewport);
        return;
      case _MarkupGestureMode.singlePending:
        if (event.pointer == _singlePointerId && _singleDownPos != null) {
          if ((event.localPosition - _singleDownPos!).distance > 8.0) {
            _singleMoved = true;
          }
        }
        return;
      case _MarkupGestureMode.itemResize:
        if (event.pointer != _singlePointerId ||
            _selectedItemId == null ||
            _itemResizeStartDist == null ||
            _itemResizeStartScale == null) {
          return;
        }
        final imageLocal = effectiveViewport.screenToImageLocal(
          screenPoint: event.localPosition,
          viewportSize: viewportSize,
          baseRect: baseRect,
        );
        final imageSize = baseRect.size;
        final next = _history.current.annotations.map((a) {
          if (a is TextAnnotation && a.id == _selectedItemId) {
            final c = Offset(
              a.position.dx * imageSize.width,
              a.position.dy * imageSize.height,
            );
            final factor = (imageLocal - c).distance / _itemResizeStartDist!;
            return a.copyWith(scale: _itemResizeStartScale! * factor);
          }
          if (a is SignatureAnnotation && a.id == _selectedItemId) {
            final c = Offset(
              a.center.dx * imageSize.width,
              a.center.dy * imageSize.height,
            );
            final factor = (imageLocal - c).distance / _itemResizeStartDist!;
            return a.copyWith(scale: _itemResizeStartScale! * factor);
          }
          return a;
        }).toList(growable: false);
        _itemMutatedInGesture = true;
        setState(() {
          _history.replaceCurrent(_history.current.copyWith(annotations: next));
        });
        return;
      case _MarkupGestureMode.itemDrag:
        if (event.pointer != _singlePointerId ||
            _selectedItemId == null ||
            _itemDragStartNorm == null ||
            _itemDragStartCenter == null) {
          return;
        }
        if (_singleDownPos != null &&
            (event.localPosition - _singleDownPos!).distance > 4.0) {
          _singleMoved = true;
        }
        final norm = effectiveViewport.screenToNormalized(
          screenPoint: event.localPosition,
          viewportSize: viewportSize,
          baseRect: baseRect,
        );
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
        _itemMutatedInGesture = true;
        setState(() {
          _history.replaceCurrent(_history.current.copyWith(annotations: next));
        });
        return;
      case _MarkupGestureMode.drawing:
        if (event.pointer != _singlePointerId) return;
        final norm = effectiveViewport.screenToNormalized(
          screenPoint: event.localPosition,
          viewportSize: viewportSize,
          baseRect: baseRect,
        );
        if (_draftPoints != null) {
          setState(() {
            _draftPoints = [..._draftPoints!, norm];
          });
        } else if (_draftShapeStart != null) {
          setState(() {
            _draftShapeEnd = norm;
          });
        }
        return;
    }
  }

  void _handleMarkupPointerUpOrCancel(
    int pointer,
    Offset localPosition,
    Size viewportSize,
    Rect baseRect,
    EditorViewportTransform effectiveViewport, {
    required bool cancelled,
  }) {
    _activePointers.remove(pointer);

    if (_gestureMode == _MarkupGestureMode.pinchZoom) {
      if (pointer == _pinchPointerA || pointer == _pinchPointerB) {
        _pinchPointerA = null;
        _pinchPointerB = null;
        if (_activePointers.length >= 2) {
          _anchorPinchFromActivePointers(effectiveViewport);
        }
      }
      if (_activePointers.isEmpty) {
        if (_viewport.scale < 1.02) {
          setState(() => _viewport = EditorViewportTransform.identity);
        }
        _gestureMode = _MarkupGestureMode.idle;
      }
      return;
    }

    if (_gestureMode == _MarkupGestureMode.suppressedByPanel) {
      if (_activePointers.isEmpty) {
        _gestureMode = _MarkupGestureMode.idle;
      }
      return;
    }

    if (pointer == _singlePointerId) {
      switch (_gestureMode) {
        case _MarkupGestureMode.drawing:
          if (cancelled) {
            setState(() {
              _draftPoints = null;
              _draftShapeStart = null;
              _draftShapeEnd = null;
            });
          } else {
            _commitActiveDraft();
          }
        case _MarkupGestureMode.itemDrag:
        case _MarkupGestureMode.itemResize:
          if (cancelled && _itemPreGestureSnapshot != null) {
            setState(() {
              _history.replaceCurrent(_itemPreGestureSnapshot!);
            });
          } else if (_itemMutatedInGesture && _itemPreGestureSnapshot != null) {
            final after = _history.current;
            _history.replaceCurrent(_itemPreGestureSnapshot!);
            _history.push(after);
          }
          _clearItemGestureState();
        case _MarkupGestureMode.singlePending:
          if (!cancelled && !_singleMoved) {
            final imageLocal = effectiveViewport.screenToImageLocal(
              screenPoint: localPosition,
              viewportSize: viewportSize,
              baseRect: baseRect,
            );
            final hit = _hitTestOverlay(
              imageLocal,
              baseRect.size,
              effectiveViewport.scale,
            );
            if (hit != null) {
              setState(() => _selectedItemId = hit);
            } else if (_selectedItemId != null) {
              setState(() => _selectedItemId = null);
            } else if (_tool == MarkupTool.text &&
                (Offset.zero & baseRect.size).contains(imageLocal)) {
              unawaited(_openTextDialog());
            }
          }
        case _MarkupGestureMode.idle:
        case _MarkupGestureMode.suppressedByPanel:
        case _MarkupGestureMode.pinchZoom:
          break;
      }
      _singlePointerId = null;
      _singleDownPos = null;
      _singleMoved = false;
    }

    if (_activePointers.isEmpty) {
      _gestureMode = _MarkupGestureMode.idle;
    }
  }

  void _commitActiveDraft() {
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
          final next = List<EditorAnnotation>.from(_history.current.annotations)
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
          final next = List<EditorAnnotation>.from(_history.current.annotations)
            ..add(ann);
          _history.push(_history.current.copyWith(annotations: next));
        }
        _draftShapeStart = null;
        _draftShapeEnd = null;
      });
    }
  }

  Widget _buildMarkupCanvas(ui.Image img, Size viewportSize, Rect baseRect) {
    final snapshot = _history.current;
    final effectiveViewport = _viewport.clamped(
      viewportSize: viewportSize,
      contentSize: baseRect.size,
      edgeMargin: _canvasEdgePad,
    );
    final zoomMatrix = effectiveViewport.toMatrix4(viewportSize);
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

    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (e) => _handleMarkupPointerDown(
        e,
        viewportSize,
        baseRect,
        effectiveViewport,
      ),
      onPointerMove: (e) => _handleMarkupPointerMove(
        e,
        viewportSize,
        baseRect,
        effectiveViewport,
      ),
      onPointerUp: (e) => _handleMarkupPointerUpOrCancel(
        e.pointer,
        e.localPosition,
        viewportSize,
        baseRect,
        effectiveViewport,
        cancelled: false,
      ),
      onPointerCancel: (e) => _handleMarkupPointerUpOrCancel(
        e.pointer,
        e.localPosition,
        viewportSize,
        baseRect,
        effectiveViewport,
        cancelled: true,
      ),
      child: SizedBox(
        width: viewportSize.width,
        height: viewportSize.height,
        child: Transform(
          transform: zoomMatrix,
          child: Stack(
            children: [
              Positioned.fromRect(
                rect: baseRect,
                child: CustomPaint(
                  key: const ValueKey('editor_canvas_surface'),
                  size: baseRect.size,
                  painter: _MarkupCanvasPainter(
                    image: img,
                    mosaicImage: _mosaicImage,
                    transform: snapshot.transform,
                    annotations: previewAnns,
                    selectedItemId: _selectedItemId,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFloatingPanel(
    BuildContext context,
    StarfolioGlassTheme g,
    List<SavedSignatureTemplate> savedSignatures, {
    required bool compact,
  }) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final panelBg =
        g.isDark ? const Color(0xF2151A2A) : Colors.white.withValues(alpha: 0.96);
    final borderColor =
        g.isDark ? const Color(0x2EFFFFFF) : const Color(0x14000000);
    final isCrop = _mode == EditorPrimaryMode.crop;
    final radius = BorderRadius.circular(isCrop ? 20 : 22);
    final padding = isCrop
        ? EdgeInsets.symmetric(horizontal: 12, vertical: compact ? 6 : 8)
        : EdgeInsets.fromLTRB(
            16,
            compact ? 8 : 12,
            16,
            compact ? 8 : 12,
          );

    // 仅在真正改变结构布局（模式/子工具/文字与签名选中态）时触发内容切换，
    // 避免调滑杆或选色时反复重建内部控件。
    final bool hasEditableSelection =
        (_tool == MarkupTool.text || _tool == MarkupTool.signature) &&
            _selectedItemId != null;
    final panelKey = isCrop
        ? const ValueKey('crop_aspect_panel')
        : ValueKey('markup_$_tool:$hasEditableSelection');

    final Widget innerContent = isCrop
        ? SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < CropAspectPreset.values.length; i++) ...[
                  if (i > 0) const SizedBox(width: 6),
                  ChoiceChip(
                    label: Text(CropAspectPreset.values[i].label),
                    visualDensity: VisualDensity.compact,
                    selected: _history.current.transform.aspectPreset ==
                        CropAspectPreset.values[i],
                    onSelected: (_) =>
                        _selectAspectPreset(CropAspectPreset.values[i]),
                  ),
                ],
              ],
            ),
          )
        : _buildToolParamsContent(
            context,
            g,
            savedSignatures,
            compact: compact,
          );

    final sizeDuration =
        reduceMotion ? Duration.zero : const Duration(milliseconds: 240);
    final switchDuration =
        reduceMotion ? Duration.zero : const Duration(milliseconds: 200);
    final switchReverse =
        reduceMotion ? Duration.zero : const Duration(milliseconds: 110);

    return AnimatedContainer(
      key: const ValueKey('editor_floating_panel'),
      duration: sizeDuration,
      curve: const Cubic(0.2, 0.0, 0.0, 1.0),
      decoration: BoxDecoration(
        color: panelBg,
        borderRadius: radius,
        border: Border.all(color: borderColor),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: g.isDark ? 0.38 : 0.08),
            blurRadius: isCrop ? 18 : 20,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: AnimatedSize(
          duration: sizeDuration,
          reverseDuration: sizeDuration,
          curve: const Cubic(0.2, 0.0, 0.0, 1.0),
          alignment: Alignment.bottomCenter,
          child: AnimatedPadding(
            duration: sizeDuration,
            curve: const Cubic(0.2, 0.0, 0.0, 1.0),
            padding: padding,
            child: AnimatedSwitcher(
              duration: switchDuration,
              reverseDuration: switchReverse,
              switchInCurve: const Interval(
                0.22,
                1.0,
                curve: Curves.easeOutCubic,
              ),
              switchOutCurve: const Interval(
                0.55,
                1.0,
                curve: Curves.easeInQuad,
              ),
              layoutBuilder: (currentChild, previousChildren) {
                return Stack(
                  alignment: Alignment.bottomCenter,
                  clipBehavior: Clip.none,
                  children: [
                    for (final prev in previousChildren)
                      IgnorePointer(
                        child: Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: prev,
                        ),
                      ),
                    ?currentChild,
                  ],
                );
              },
              transitionBuilder: (child, animation) {
                if (reduceMotion) return child;
                final isIncoming = child.key == panelKey;
                if (!isIncoming) {
                  return FadeTransition(opacity: animation, child: child);
                }
                return FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, 0.035),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                );
              },
              child: KeyedSubtree(
                key: panelKey,
                child: innerContent,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFixedBottomDock(
    BuildContext context,
    StarfolioGlassTheme g, {
    required bool compact,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final panelBg =
        g.isDark ? const Color(0xF0151A2A) : Colors.white.withValues(alpha: 0.96);
    final borderColor =
        g.isDark ? const Color(0x2EFFFFFF) : const Color(0x12000000);
    final toolbarHeight = compact ? 54.0 : 60.0;
    final modeBarHeight = compact ? 38.0 : 44.0;
    final totalDockHeight = toolbarHeight + modeBarHeight + 12.0;

    return SizedBox(
      key: const ValueKey('editor_bottom_dock'),
      height: totalDockHeight,
      child: Column(
        children: [
          const SizedBox(height: 4),
          // 中层固定高度工具条：裁切态与标记态保持完全一致的容器尺寸
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Container(
                  height: toolbarHeight,
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                  decoration: BoxDecoration(
                    color: panelBg,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: borderColor),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black
                            .withValues(alpha: g.isDark ? 0.28 : 0.05),
                        blurRadius: 12,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: AnimatedSwitcher(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 180),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    child: _mode == EditorPrimaryMode.crop
                        ? Row(
                            key: const ValueKey('crop_bar'),
                            children: [
                              Expanded(
                                child: _MarkupToolButton(
                                  icon: Icons.aspect_ratio_rounded,
                                  label: '比例',
                                  selected: _paramsPanelVisible,
                                  compact: compact,
                                  onTap: () => setState(
                                    () => _paramsPanelVisible =
                                        !_paramsPanelVisible,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: _MarkupToolButton(
                                  icon: Icons.rotate_left_rounded,
                                  label: '左旋90°',
                                  selected: false,
                                  compact: compact,
                                  onTap: () => _rotateBy(-1),
                                ),
                              ),
                              Expanded(
                                child: _MarkupToolButton(
                                  icon: Icons.rotate_right_rounded,
                                  label: '右旋90°',
                                  selected: false,
                                  compact: compact,
                                  onTap: () => _rotateBy(1),
                                ),
                              ),
                              Expanded(
                                child: _MarkupToolButton(
                                  icon: Icons.flip_rounded,
                                  label: '镜像',
                                  selected:
                                      _history.current.transform.flipHorizontal,
                                  compact: compact,
                                  onTap: _toggleFlipHorizontal,
                                ),
                              ),
                              Expanded(
                                child: _MarkupToolButton(
                                  icon: Icons.restart_alt_rounded,
                                  label: '重置',
                                  selected: false,
                                  compact: compact,
                                  onTap: _resetCrop,
                                ),
                              ),
                            ],
                          )
                        : Row(
                            key: const ValueKey('markup_bar'),
                            children: [
                              Expanded(
                                child: _MarkupToolButton(
                                  icon: Icons.edit_rounded,
                                  label: '画笔',
                                  selected: _tool == MarkupTool.brush,
                                  compact: compact,
                                  onTap: () =>
                                      _selectMarkupTool(MarkupTool.brush),
                                ),
                              ),
                              Expanded(
                                child: _MarkupToolButton(
                                  icon: Icons.grid_on_rounded,
                                  label: '马赛克',
                                  selected: _tool == MarkupTool.mosaic,
                                  compact: compact,
                                  onTap: () =>
                                      _selectMarkupTool(MarkupTool.mosaic),
                                ),
                              ),
                              Expanded(
                                child: _MarkupToolButton(
                                  icon: Icons.cleaning_services_outlined,
                                  label: '橡皮',
                                  selected: _tool == MarkupTool.eraser,
                                  compact: compact,
                                  onTap: () =>
                                      _selectMarkupTool(MarkupTool.eraser),
                                ),
                              ),
                              Expanded(
                                child: _MarkupToolButton(
                                  icon: Icons.category_outlined,
                                  label: '图形',
                                  selected: _tool == MarkupTool.shape,
                                  compact: compact,
                                  onTap: () =>
                                      _selectMarkupTool(MarkupTool.shape),
                                ),
                              ),
                              Expanded(
                                child: _MarkupToolButton(
                                  icon: Icons.title_rounded,
                                  label: '文字',
                                  selected: _tool == MarkupTool.text,
                                  compact: compact,
                                  onTap: () =>
                                      _selectMarkupTool(MarkupTool.text),
                                ),
                              ),
                              Expanded(
                                child: _MarkupToolButton(
                                  icon: Icons.draw_rounded,
                                  label: '签名',
                                  selected: _tool == MarkupTool.signature,
                                  compact: compact,
                                  onTap: () =>
                                      _selectMarkupTool(MarkupTool.signature),
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          // 底层固定高度主模式切换：裁切 | 标记
          SizedBox(
            height: modeBarHeight,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _PrimaryModePill(
                  icon: Icons.crop_rotate_rounded,
                  label: '裁切',
                  selected: _mode == EditorPrimaryMode.crop,
                  accent: scheme.primary,
                  onTap: () {
                    if (_mode == EditorPrimaryMode.crop) return;
                    setState(() {
                      _mode = EditorPrimaryMode.crop;
                      _selectedItemId = null;
                      _paramsPanelVisible = true;
                      _resetZoomState();
                    });
                  },
                ),
                const SizedBox(width: 14),
                _PrimaryModePill(
                  icon: Icons.gesture_rounded,
                  label: '标记',
                  selected: _mode == EditorPrimaryMode.markup,
                  accent: scheme.primary,
                  onTap: () {
                    if (_mode == EditorPrimaryMode.markup) return;
                    setState(() {
                      _mode = EditorPrimaryMode.markup;
                      _paramsPanelVisible = true;
                    });
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
        ],
      ),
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
          _buildColorGrid(context, g, compact: compact),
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
        // 宽圆角粗细滑杆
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
        SizedBox(height: compact ? 4 : 8),
        _buildColorGrid(context, g, compact: compact),
      ],
    );
  }

  Widget _buildColorGrid(
    BuildContext context,
    StarfolioGlassTheme g, {
    required bool compact,
  }) {
    final swatchSize = compact ? 26.0 : 30.0;
    final scheme = Theme.of(context).colorScheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var row = 0; row < 2; row++) ...[
          if (row > 0) SizedBox(height: compact ? 8 : 10),
          Row(
            children: [
              for (var col = 0; col < 5; col++)
                Expanded(
                  child: Center(
                    child: _buildColorSwatch(
                      index: row * 5 + col,
                      color: _presetColors[row * 5 + col],
                      size: swatchSize,
                      isDark: g.isDark,
                      accent: scheme.primary,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildColorSwatch({
    required int index,
    required Color color,
    required double size,
    required bool isDark,
    required Color accent,
  }) {
    final selected = _activeColor.toARGB32() == color.toARGB32();
    final isLightSwatch = color.computeLuminance() > 0.52;
    final checkColor = isLightSwatch ? const Color(0xFF111827) : Colors.white;
    final outerDiameter = size + 8.0;

    final Color outerRingColor;
    if (color.toARGB32() == 0xFFFFFFFF) {
      outerRingColor = accent;
    } else if (color.toARGB32() == 0xFF111827 && isDark) {
      outerRingColor = Colors.white;
    } else {
      outerRingColor = color;
    }
    final innerGapColor = isDark ? const Color(0xFF0F172A) : Colors.white;
    final subtleBorder = isLightSwatch
        ? const Color(0x33000000)
        : (isDark ? const Color(0x38FFFFFF) : const Color(0x14000000));

    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        key: ValueKey('editor_color_swatch_$index'),
        behavior: HitTestBehavior.opaque,
        onTap: () => _applyColor(color),
        child: SizedBox(
          width: outerDiameter,
          height: outerDiameter,
          child: Center(
            child: selected
                ? Container(
                    width: outerDiameter,
                    height: outerDiameter,
                    padding: const EdgeInsets.all(2.2),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: innerGapColor,
                      border: Border.all(
                        color: outerRingColor,
                        width: 2.2,
                      ),
                    ),
                    child: Container(
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: subtleBorder,
                          width: 0.8,
                        ),
                      ),
                      child: Center(
                        child: Icon(
                          Icons.check_rounded,
                          size: size * 0.56,
                          color: checkColor,
                        ),
                      ),
                    ),
                  )
                : Container(
                    width: size,
                    height: size,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: subtleBorder,
                        width: 1.0,
                      ),
                    ),
                  ),
          ),
        ),
      ),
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
    this.compact = false,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        height: double.infinity,
        padding: EdgeInsets.symmetric(
          horizontal: 4,
          vertical: compact ? 3 : 5,
        ),
        decoration: BoxDecoration(
          color: selected
              ? scheme.primary.withValues(alpha: 0.14)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: compact ? 18 : 20,
              color: selected ? scheme.primary : scheme.onSurfaceVariant,
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10,
                height: 1.15,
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
