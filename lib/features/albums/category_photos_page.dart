import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:uuid/uuid.dart';

import '../../app/providers.dart';
import '../../core/constants/system_categories.dart';
import '../../core/theme/app_theme.dart';
import '../../data/database/app_database.dart';
import '../../data/models/domain_models.dart';
import '../../data/services/native_file_ops_service.dart';
import '../../shared/widgets/app_toast.dart';
import '../../shared/widgets/asset_thumbnail.dart';
import '../../shared/widgets/liquid_glass.dart';
import '../../shared/widgets/motion_widgets.dart';
import '../../shared/widgets/photo_selection_badge.dart';
import '../../shared/widgets/section_card.dart';
import '../pipeline/classification_pipeline.dart';
import '../rules/gallery_picker_dialog.dart';
import 'photo_detail_page.dart';
import 'privacy_lock_gate.dart';

enum _PhotoQuickFilter {
  all,
  favorites,
  hasOcr,
  screenshot,
  gif,
  portrait,
  landscape,
}

class _MonthGroup {
  const _MonthGroup({required this.label, required this.photos});

  final String label;
  final List<PhotoWithClassification> photos;
}

class CategoryPhotosPage extends ConsumerStatefulWidget {
  const CategoryPhotosPage({
    super.key,
    required this.categoryId,
    required this.categoryName,
    required this.categoryColor,
    required this.isSystem,
    this.sourceAlbumPath,
    this.sourceAlbumTitle,
  });

  final String categoryId;
  final String categoryName;
  final Color categoryColor;
  final bool isSystem;

  /// 可选：按本机来源相对路径（如 `DCIM/Camera`）筛选浏览，无缝复用时间轴、筛选、多选与看图。
  final String? sourceAlbumPath;
  final String? sourceAlbumTitle;

  @override
  ConsumerState<CategoryPhotosPage> createState() => _CategoryPhotosPageState();
}

class _CategoryPhotosPageState extends ConsumerState<CategoryPhotosPage>
    with SingleTickerProviderStateMixin {
  final ScrollController _scrollController = ScrollController();
  late final AnimationController _relayoutController;
  late final CurvedAnimation _relayoutCurve;
  Map<String, Offset> _relayoutDeltas = const {};
  List<PhotoWithClassification>? _photos;
  String? _error;
  bool _loading = true;
  bool _organizing = false;
  bool _isPinned = false;
  PhotoSortOrder _sortOrder = PhotoSortOrder.newestFirst;
  _PhotoQuickFilter _quickFilter = _PhotoQuickFilter.all;
  final Set<String> _selectedIds = {};
  final Set<String> _removingIds = {};
  bool _inSelectionMode = false;

  // 右侧自动弹出日期滑动条（ValueNotifier 局部刷新，避免滚动时全页 setState）
  final ValueNotifier<({double fraction, bool visible, bool dragging, String label})>
      _scrollerNotifier = ValueNotifier(
    (fraction: 0.0, visible: false, dragging: false, label: ''),
  );
  Timer? _scrollerHideTimer;
  List<PhotoWithClassification> _currentDisplayList = const [];

  // 短长按滑动多选状态
  final Map<String, GlobalKey> _tileKeys = {};
  bool _isDragSelecting = false;
  bool _dragSelectValue = true;
  int _dragStartIdx = -1;
  int _dragLastIdx = -1;
  Set<String> _dragBaseSelected = const {};
  final GlobalKey _gridAreaKey = GlobalKey();

  bool get _selectionMode => _inSelectionMode;
  bool get _isSourceAlbum =>
      widget.sourceAlbumPath != null &&
      widget.sourceAlbumPath!.trim().isNotEmpty;
  String get _effectiveTitle =>
      (_isSourceAlbum && (widget.sourceAlbumTitle?.trim().isNotEmpty ?? false))
          ? widget.sourceAlbumTitle!.trim()
          : widget.categoryName;
  bool get _isUncategorized =>
      !_isSourceAlbum && widget.categoryId == SystemCategories.uncategorized;
  bool get _isAllPhotos =>
      !_isSourceAlbum && widget.categoryId == SystemCategories.allPhotos;
  bool get _isFavorites =>
      !_isSourceAlbum && widget.categoryId == SystemCategories.favorites;
  bool get _isTrash =>
      !_isSourceAlbum && widget.categoryId == SystemCategories.trash;
  bool get _isVideos =>
      !_isSourceAlbum && widget.categoryId == SystemCategories.videos;
  bool get _isExcluded =>
      !_isSourceAlbum && widget.categoryId == SystemCategories.excluded;
  bool get _isCustomCategory =>
      !_isSourceAlbum &&
      !widget.isSystem &&
      !_isAllPhotos &&
      !_isFavorites &&
      !_isTrash &&
      !_isVideos;
  bool get _useMonthGrouping =>
      !_isTrash &&
      (_sortOrder == PhotoSortOrder.newestFirst ||
          _sortOrder == PhotoSortOrder.oldestFirst);

  static String _formatStorageMb(int bytes) {
    if (bytes <= 0) return '0 MB';
    if (bytes >= 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
    }
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  static TrashStorageSummary _computeFallbackTrashSummary(
    List<PhotoWithClassification> photos,
  ) {
    if (photos.isEmpty) return TrashStorageSummary.empty;
    final cutoff = DateTime.now().subtract(const Duration(days: 30));
    var totalBytes = 0;
    final expiredIds = <String>[];
    for (final p in photos) {
      totalBytes += p.fileSize;
      final deletedAt = p.deletedAt;
      if (deletedAt != null && !deletedAt.isAfter(cutoff)) {
        expiredIds.add(p.photoId);
      }
    }
    return TrashStorageSummary(
      totalCount: photos.length,
      totalBytes: totalBytes,
      expiredCount: expiredIds.length,
      expiredPhotoIds: List.unmodifiable(expiredIds),
    );
  }

  static bool _isGifPhoto(PhotoWithClassification photo) {
    if (photo.isVideo) return false;
    return photo.mimeType.toLowerCase().contains('gif') ||
        photo.displayName.toLowerCase().endsWith('.gif');
  }

  static String _formatVideoDuration(int durationMs) {
    final totalSeconds = (durationMs / 1000).round().clamp(0, 359999);
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    final mm = minutes.toString().padLeft(2, '0');
    final ss = seconds.toString().padLeft(2, '0');
    if (hours > 0) {
      return '$hours:$mm:$ss';
    }
    return '$mm:$ss';
  }

  static ({String stem, String ext}) _splitFileName(String displayName) {
    final trimmed = displayName.trim();
    final dotIdx = trimmed.lastIndexOf('.');
    if (dotIdx <= 0 || dotIdx == trimmed.length - 1) {
      return (stem: trimmed, ext: '');
    }
    return (
      stem: trimmed.substring(0, dotIdx),
      ext: trimmed.substring(dotIdx),
    );
  }

  @override
  void initState() {
    super.initState();
    _relayoutController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    );
    _relayoutCurve = CurvedAnimation(
      parent: _relayoutController,
      curve: const Cubic(0.22, 1.0, 0.36, 1.0),
    );
    _relayoutController.addStatusListener((status) {
      if (status == AnimationStatus.completed && _relayoutDeltas.isNotEmpty) {
        if (mounted) {
          setState(() => _relayoutDeltas = const {});
        }
      }
    });
    _scrollController.addListener(_onScroll);
    _loadPhotos();
  }

  @override
  void dispose() {
    _scrollerHideTimer?.cancel();
    _scrollerNotifier.dispose();
    _relayoutCurve.dispose();
    _relayoutController.dispose();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  String _formatDateBubble(PhotoWithClassification photo) {
    final dt = photo.dateTaken ?? photo.dateModified;
    return '${dt.year}年${dt.month}月${dt.day}日';
  }

  void _scheduleHideScroller() {
    _scrollerHideTimer?.cancel();
    _scrollerHideTimer = Timer(const Duration(milliseconds: 1400), () {
      if (!mounted) return;
      final cur = _scrollerNotifier.value;
      if (cur.dragging) return;
      _scrollerNotifier.value = (
        fraction: cur.fraction,
        visible: false,
        dragging: false,
        label: cur.label,
      );
    });
  }

  void _onScroll() {
    if (_scrollerNotifier.value.dragging || !_scrollController.hasClients) {
      return;
    }
    final max = _scrollController.position.maxScrollExtent;
    if (max <= 120) return;
    final frac = (_scrollController.position.pixels / max).clamp(0.0, 1.0);
    final items = _currentDisplayList;
    String label = '';
    if (_useMonthGrouping && items.isNotEmpty) {
      final idx = (frac * (items.length - 1)).round().clamp(0, items.length - 1);
      label = _formatDateBubble(items[idx]);
    }
    _scrollerNotifier.value = (
      fraction: frac,
      visible: true,
      dragging: false,
      label: label,
    );
    _scheduleHideScroller();
  }

  List<PhotoWithClassification> get _displayPhotos {
    final raw = _photos ?? const <PhotoWithClassification>[];
    final filtered = raw.where((p) {
      if (_isTrash) return true;
      switch (_quickFilter) {
        case _PhotoQuickFilter.all:
          return true;
        case _PhotoQuickFilter.favorites:
          return p.isFavorite;
        case _PhotoQuickFilter.hasOcr:
          return _isVideos ? true : p.ocrText.trim().isNotEmpty;
        case _PhotoQuickFilter.screenshot:
          if (_isVideos) return true;
          final lowerPath = p.relativePath.toLowerCase();
          final lowerName = p.displayName.toLowerCase();
          return lowerPath.contains('screenshot') ||
              lowerName.contains('screenshot') ||
              lowerPath.contains('截图') ||
              lowerPath.contains('截屏');
        case _PhotoQuickFilter.gif:
          return _isVideos ? true : _isGifPhoto(p);
        case _PhotoQuickFilter.portrait:
          return p.width > 0 && p.height > p.width;
        case _PhotoQuickFilter.landscape:
          return p.height > 0 && p.width > p.height;
      }
    }).toList();

    filtered.sort((a, b) {
      final tA = (_isTrash
              ? (a.deletedAt ?? a.dateTaken ?? a.dateModified)
              : (a.dateTaken ?? a.dateModified))
          .millisecondsSinceEpoch;
      final tB = (_isTrash
              ? (b.deletedAt ?? b.dateTaken ?? b.dateModified)
              : (b.dateTaken ?? b.dateModified))
          .millisecondsSinceEpoch;
      switch (_sortOrder) {
        case PhotoSortOrder.newestFirst:
          final cmp = tB.compareTo(tA);
          return cmp != 0
              ? cmp
              : b.dateModified.compareTo(a.dateModified);
        case PhotoSortOrder.oldestFirst:
          final cmp = tA.compareTo(tB);
          return cmp != 0
              ? cmp
              : a.dateModified.compareTo(b.dateModified);
        case PhotoSortOrder.largestFirst:
          final cmp = b.fileSize.compareTo(a.fileSize);
          return cmp != 0 ? cmp : tB.compareTo(tA);
        case PhotoSortOrder.confidenceDesc:
          if (_isTrash || _isVideos) {
            return tB.compareTo(tA);
          }
          final cA = a.confidence ?? -1.0;
          final cB = b.confidence ?? -1.0;
          final cmp = cB.compareTo(cA);
          return cmp != 0 ? cmp : tB.compareTo(tA);
      }
    });
    return filtered;
  }

  List<_MonthGroup> _groupByMonth(List<PhotoWithClassification> items) {
    final map = <String, List<PhotoWithClassification>>{};
    for (final p in items) {
      final dt = p.dateTaken ?? p.dateModified;
      final key = '${dt.year}年${dt.month}月';
      map.putIfAbsent(key, () => <PhotoWithClassification>[]).add(p);
    }
    return map.entries
        .map((e) => _MonthGroup(label: e.key, photos: e.value))
        .toList(growable: false);
  }

  Future<void> _loadPhotos({bool silent = false}) async {
    final showFullLoading = !silent && _photos == null;
    if (showFullLoading || _error != null) {
      setState(() {
        if (showFullLoading) _loading = true;
        _error = null;
      });
    }
    try {
      final db = ref.read(appDatabaseProvider);
      final list = _isSourceAlbum
          ? await db.getPhotosBySourceAlbum(
              widget.sourceAlbumPath!,
              sortOrder: _sortOrder,
            )
          : _isTrash
              ? await db.getTrashPhotos(sortOrder: _sortOrder)
              : _isFavorites
                  ? await db.getFavoritePhotos(sortOrder: _sortOrder)
                  : _isVideos
                      ? await db.getVideoPhotos(sortOrder: _sortOrder)
                      : _isAllPhotos
                          ? await db.getAllIndexedPhotos()
                          : await db.getPhotosByCategory(widget.categoryId);
      bool pinned = _isPinned;
      if (_isCustomCategory) {
        final cats = await db.getAllCategories(includeSystem: false);
        for (final c in cats) {
          if (c.id == widget.categoryId) {
            pinned = c.pinned;
            break;
          }
        }
      }
      if (!mounted) return;
      setState(() {
        _photos = list;
        _isPinned = pinned;
        _loading = false;
        _removingIds.clear();
        _selectedIds.removeWhere((id) => !list.any((p) => p.photoId == id));
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  /// 在更新列表的同一帧同步预计算留存瓦片的二维位移差（FLIP First-Invert），
  /// 确保新布局首帧即停留在原坐标、零 1 帧瞬移闪跳，随后由 GPU `Transform.translate` 平滑滑入新坑位。
  Map<String, Offset> _computeSameFrameRelayoutDeltas({
    required List<PhotoWithClassification> beforeDisplay,
    required List<PhotoWithClassification> afterDisplay,
    required Set<String> removeSet,
    required int crossAxisCount,
  }) {
    final visiblePos = <String, Offset>{};
    double tileHeight = 0.0;
    for (final entry in _tileKeys.entries) {
      if (removeSet.contains(entry.key)) continue;
      final ctx = entry.value.currentContext;
      if (ctx == null) continue;
      final box = ctx.findRenderObject();
      if (box is RenderBox && box.hasSize && box.attached) {
        visiblePos[entry.key] = box.localToGlobal(Offset.zero);
        if (tileHeight <= 0) tileHeight = box.size.height;
      }
    }
    if (visiblePos.isEmpty || tileHeight <= 0) return const {};

    final beforeGroups = _useMonthGrouping
        ? _groupByMonth(beforeDisplay)
        : [_MonthGroup(label: '__all__', photos: beforeDisplay)];
    final afterGroups = _useMonthGrouping
        ? _groupByMonth(afterDisplay)
        : [_MonthGroup(label: '__all__', photos: afterDisplay)];

    final beforeSlotPos = <String, Map<int, Offset>>{};
    final beforeRowCount = <String, int>{};
    for (final g in beforeGroups) {
      beforeRowCount[g.label] =
          ((g.photos.length + crossAxisCount - 1) ~/ crossAxisCount);
      final slots = <int, Offset>{};
      for (var i = 0; i < g.photos.length; i++) {
        final pid = g.photos[i].photoId;
        final pos = visiblePos[pid];
        if (pos != null) {
          slots[i] = pos;
        } else {
          // 已被删格子的坐标也采集出来作为前移项的目标槽位。
          final ctx = _tileKeys[pid]?.currentContext;
          final box = ctx?.findRenderObject();
          if (box is RenderBox && box.hasSize && box.attached) {
            slots[i] = box.localToGlobal(Offset.zero);
          }
        }
      }
      beforeSlotPos[g.label] = slots;
    }

    final afterRowCount = <String, int>{
      for (final g in afterGroups)
        g.label: ((g.photos.length + crossAxisCount - 1) ~/ crossAxisCount),
    };
    final rowPitch = tileHeight + 4.0;
    const groupHeaderApproxHeight = 40.0;

    // 累计前序分组行数变化或整组消失带来的垂直上移量。
    final groupShiftY = <String, double>{};
    var accumulatedShiftY = 0.0;
    for (final g in beforeGroups) {
      groupShiftY[g.label] = accumulatedShiftY;
      final oldRows = beforeRowCount[g.label] ?? 0;
      final newRows = afterRowCount[g.label] ?? 0;
      if (newRows == 0 && oldRows > 0) {
        accumulatedShiftY += oldRows * rowPitch +
            (_useMonthGrouping ? groupHeaderApproxHeight : 0.0);
      } else if (newRows < oldRows) {
        accumulatedShiftY += (oldRows - newRows) * rowPitch;
      }
    }

    final deltas = <String, Offset>{};
    for (final g in afterGroups) {
      final slots = beforeSlotPos[g.label];
      if (slots == null || slots.isEmpty) continue;
      final shiftY = groupShiftY[g.label] ?? 0.0;
      for (var newIdx = 0; newIdx < g.photos.length; newIdx++) {
        final pid = g.photos[newIdx].photoId;
        final oldPos = visiblePos[pid];
        final targetBase = slots[newIdx];
        if (oldPos == null || targetBase == null) continue;
        final expectedNewPos = Offset(targetBase.dx, targetBase.dy - shiftY);
        final delta = oldPos - expectedNewPos;
        if (delta.distance > 0.5) {
          deltas[pid] = delta;
        }
      }
    }
    return deltas;
  }

  /// 对目标照片执行原位缩小淡出退场，并在移除同帧通过 FLIP 坐标插值让留存瓦片平滑滑行补位（零 1 帧瞬移闪跳）。
  Future<void> _animateRemoveFromLocalList(
    Iterable<String> photoIds, {
    required Future<void> Function() commitDb,
  }) async {
    final removeSet = photoIds.toSet();
    if (removeSet.isEmpty) return;
    final reduceMotion =
        mounted && MediaQuery.disableAnimationsOf(context);

    // 若上一轮补位动画仍在运行，先定格清理再采集干净坐标。
    if (_relayoutController.isAnimating || _relayoutDeltas.isNotEmpty) {
      _relayoutController.stop();
      _relayoutDeltas = const {};
    }

    setState(() {
      _removingIds.addAll(removeSet);
      _selectedIds.removeAll(removeSet);
      if (_selectedIds.isEmpty) {
        _inSelectionMode = false;
      }
    });
    final animDelay = reduceMotion
        ? Future<void>.value()
        : Future<void>.delayed(const Duration(milliseconds: 165));
    try {
      await Future.wait<void>([commitDb(), animDelay]);
      if (!mounted) return;

      final nextPhotos = (_photos ?? const [])
          .where((p) => !removeSet.contains(p.photoId))
          .toList(growable: false);
      final screenW = MediaQuery.sizeOf(context).width;
      final crossAxisCount = screenW >= 900
          ? 8
          : screenW >= 600
              ? 6
              : 4;

      final afterDisplay = _currentDisplayList
          .where((p) => !removeSet.contains(p.photoId))
          .toList(growable: false);

      final initialDeltas = reduceMotion
          ? const <String, Offset>{}
          : _computeSameFrameRelayoutDeltas(
              beforeDisplay: _currentDisplayList,
              afterDisplay: afterDisplay,
              removeSet: removeSet,
              crossAxisCount: crossAxisCount,
            );

      setState(() {
        _photos = nextPhotos;
        _removingIds.removeAll(removeSet);
        for (final id in removeSet) {
          _tileKeys.remove(id);
        }
        _relayoutDeltas = initialDeltas;
      });

      if (initialDeltas.isNotEmpty) {
        _relayoutController.forward(from: 0.0);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _removingIds.removeAll(removeSet));
      }
      rethrow;
    }
  }

  Future<void> _openDetail(
    List<PhotoWithClassification> displayList,
    int index,
  ) async {
    final photo = displayList[index];
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => PhotoDetailPage(
          photoId: photo.photoId,
          initialPhotos: displayList,
          initialIndex: index,
        ),
      ),
    );
    if (!mounted) return;
    ref.read(dataRevisionProvider.notifier).state++;
    await _loadPhotos();
  }

  Future<void> _togglePinCategory() async {
    if (!_isCustomCategory) return;
    final next = !_isPinned;
    await ref.read(appDatabaseProvider).setCategoryPinned(widget.categoryId, next);
    ref.read(dataRevisionProvider.notifier).state++;
    if (!mounted) return;
    setState(() => _isPinned = next);
    showAppSnackBar(context, next ? '已置顶该相册' : '已取消置顶');
  }

  Future<void> _pickCategoryCover() async {
    final list = _photos ?? const [];
    if (list.isEmpty) {
      showAppSnackBar(context, '当前相册暂无照片可设为封面');
      return;
    }
    final picked = await showModalBottomSheet<PhotoWithClassification>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(ctx).height * 0.62,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '选择「${widget.categoryName}」封面图',
                    style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
              ),
              Expanded(
                child: GridView.builder(
                  padding: const EdgeInsets.all(8),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    crossAxisSpacing: 4,
                    mainAxisSpacing: 4,
                  ),
                  itemCount: list.length,
                  itemBuilder: (_, idx) {
                    final item = list[idx];
                    return InkWell(
                      onTap: () => Navigator.of(ctx).pop(item),
                      child: AssetThumbnail(
                        mediaStoreId: item.mediaStoreId,
                        size: 200,
                        borderRadius: BorderRadius.circular(8),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    await ref
        .read(appDatabaseProvider)
        .setCategoryCover(widget.categoryId, picked.mediaStoreId);
    ref.read(dataRevisionProvider.notifier).state++;
    if (!mounted) return;
    showAppSnackBar(context, '已更新相册封面');
  }

  /// 支持用户手动从设备相册选择照片移入当前相册（标记人工覆盖，不被重跑覆盖）。
  Future<void> _manualAddPhotos() async {
    final assets = await showGalleryAssetPicker(
      context: context,
      maxSelection: 50,
      title: '添加照片到「${widget.categoryName}」',
    );
    if (assets.isEmpty || !mounted) return;

    final db = ref.read(appDatabaseProvider);
    final now = DateTime.now().millisecondsSinceEpoch;
    final photoIds = <String>[];
    for (final asset in assets) {
      final existing = await db.getPhotoByMediaStoreId(asset.id);
      final photoId = existing?.id ?? const Uuid().v4();
      final file = await asset.file;
      final fileSize = (file != null && await file.exists())
          ? await file.length()
          : (existing?.fileSize ?? 0);
      final dateModifiedMs = asset.modifiedDateTime.millisecondsSinceEpoch;
      final dateTakenMs = asset.createDateTime.millisecondsSinceEpoch;
      final displayName = asset.title?.trim().isNotEmpty == true
          ? asset.title!.trim()
          : '${asset.id}.jpg';

      await db.upsertPhoto(
        PhotosCompanion.insert(
          id: photoId,
          mediaStoreId: asset.id,
          contentUri: Value(file?.path ?? existing?.contentUri ?? ''),
          relativePath: Value(asset.relativePath ?? existing?.relativePath ?? ''),
          displayName: displayName,
          fileHash: Value(existing?.fileHash ?? ''),
          perceptualHash: Value(existing?.perceptualHash ?? ''),
          fileSize: Value(fileSize),
          dateTaken: Value(dateTakenMs > 0 ? dateTakenMs : existing?.dateTaken),
          dateModified: dateModifiedMs,
          width: Value(asset.width),
          height: Value(asset.height),
          mimeType: Value(asset.mimeType ?? 'image/jpeg'),
          status: const Value(PhotoStatus.classified),
          updatedAt: now,
        ),
      );
      photoIds.add(photoId);
    }

    await db.manualOverrideCategory(
      photoIds: photoIds,
      categoryId: widget.categoryId,
    );
    ref.read(dataRevisionProvider.notifier).state++;
    if (!mounted) return;
    showAppSnackBar(context, '已将 ${photoIds.length} 张照片移入「${widget.categoryName}」');
    await _loadPhotos();
  }

  void _onLongPressStart(
    LongPressStartDetails details,
    List<PhotoWithClassification> displayList,
  ) {
    final hitIdx = _hitTestPhotoIndex(details.globalPosition, displayList);
    if (hitIdx < 0) return;
    HapticFeedback.selectionClick();
    final photoId = displayList[hitIdx].photoId;
    final alreadySelected = _selectedIds.contains(photoId);
    _dragBaseSelected = Set<String>.from(_selectedIds);
    _dragStartIdx = hitIdx;
    _dragLastIdx = hitIdx;
    _dragSelectValue = !alreadySelected;
    _isDragSelecting = true;
    setState(() {
      _inSelectionMode = true;
      if (_dragSelectValue) {
        _selectedIds.add(photoId);
      } else {
        _selectedIds.remove(photoId);
      }
    });
  }

  void _onLongPressMoveUpdate(
    LongPressMoveUpdateDetails details,
    List<PhotoWithClassification> displayList,
  ) {
    if (!_isDragSelecting || _dragStartIdx < 0) return;
    _maybeAutoScrollDuringDrag(details.globalPosition);
    final hitIdx = _hitTestPhotoIndex(details.globalPosition, displayList);
    if (hitIdx < 0 || hitIdx == _dragLastIdx) return;
    _dragLastIdx = hitIdx;
    final lo = _dragStartIdx < hitIdx ? _dragStartIdx : hitIdx;
    final hi = _dragStartIdx < hitIdx ? hitIdx : _dragStartIdx;
    final next = Set<String>.from(_dragBaseSelected);
    for (var i = lo; i <= hi; i++) {
      final id = displayList[i].photoId;
      if (_dragSelectValue) {
        next.add(id);
      } else {
        next.remove(id);
      }
    }
    setState(() {
      _selectedIds
        ..clear()
        ..addAll(next);
    });
  }

  void _onLongPressEnd(LongPressEndDetails details) {
    if (!_isDragSelecting) return;
    _isDragSelecting = false;
    _dragStartIdx = -1;
    _dragLastIdx = -1;
    _dragBaseSelected = const {};
  }

  int _hitTestPhotoIndex(
    Offset globalPosition,
    List<PhotoWithClassification> displayList,
  ) {
    for (var i = 0; i < displayList.length; i++) {
      final key = _tileKeys[displayList[i].photoId];
      final ctx = key?.currentContext;
      if (ctx == null) continue;
      final ro = ctx.findRenderObject();
      if (ro is! RenderBox || !ro.hasSize || !ro.attached) continue;
      final topLeft = ro.localToGlobal(Offset.zero);
      final rect = topLeft & ro.size;
      if (rect.contains(globalPosition)) return i;
    }
    return -1;
  }

  void _maybeAutoScrollDuringDrag(Offset globalPosition) {
    if (!_scrollController.hasClients) return;
    final areaBox =
        _gridAreaKey.currentContext?.findRenderObject() as RenderBox?;
    if (areaBox == null || !areaBox.hasSize) return;
    final top = areaBox.localToGlobal(Offset.zero).dy;
    final bottom = top + areaBox.size.height;
    final maxScroll = _scrollController.position.maxScrollExtent;
    final current = _scrollController.offset;
    const edge = 72.0;
    const step = 18.0;
    if (globalPosition.dy < top + edge && current > 0) {
      _scrollController.jumpTo((current - step).clamp(0.0, maxScroll));
    } else if (globalPosition.dy > bottom - edge && current < maxScroll) {
      _scrollController.jumpTo((current + step).clamp(0.0, maxScroll));
    }
  }

  Future<void> _batchMoveCategory() async {
    final categories = (await ref.read(allCategoriesWithSystemProvider.future))
        .where((c) => c.id != SystemCategories.duplicates)
        .toList();
    if (!mounted) return;
    final picked = await showModalBottomSheet<CategoryRuleModel>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Text(
              '将已选 ${_selectedIds.length} 张照片移至…',
              style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: 8),
            for (final cat in categories)
              ListTile(
                leading: CircleAvatar(
                  radius: 12,
                  backgroundColor: Color(cat.colorValue),
                ),
                title: Text(cat.name),
                subtitle: cat.isSystem ? const Text('系统兜底') : null,
                onTap: () => Navigator.of(ctx).pop(cat),
              ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;

    await ref.read(appDatabaseProvider).manualOverrideCategory(
          photoIds: _selectedIds.toList(growable: false),
          categoryId: picked.id,
        );
    ref.read(dataRevisionProvider.notifier).state++;
    if (!mounted) return;
    showAppSnackBar(context, '已将 ${_selectedIds.length} 张照片归入「${picked.name}」');
    setState(() {
      _selectedIds.clear();
      _inSelectionMode = false;
    });
    await _loadPhotos();
  }

  Future<void> _promptAllFilesPermission({required String reason}) async {
    final nativeOps = ref.read(nativeFileOpsServiceProvider);
    final goGrant = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('需要文件管理权限'),
        content: Text(reason),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('暂不'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('去开启'),
          ),
        ],
      ),
    );
    if (goGrant == true) await nativeOps.requestAllFilesAccess();
  }

  Future<void> _batchPhysicalOrganize() async {
    final allPhotos = _photos ?? const [];
    final targets = allPhotos
        .where((p) => _selectedIds.contains(p.photoId))
        .toList(growable: false);
    if (targets.isEmpty) return;

    final nativeOps = ref.read(nativeFileOpsServiceProvider);
    final hasAccess = await nativeOps.hasAllFilesAccess();
    if (!mounted) return;
    if (!hasAccess) {
      await _promptAllFilesPermission(
        reason: '物理移动或重命名原文件需要开启“所有文件访问权限”。操作全程记录账本，可随时一键撤销。',
      );
      return;
    }

    var settings = ref.read(settingsProvider);
    final hasCameraPhotos = targets.any(
      (p) =>
          NativeFileOpsService.isCameraPath(p.relativePath) ||
          NativeFileOpsService.isCameraPath(p.contentUri),
    );
    if (hasCameraPhotos && !settings.cameraRiskConfirmed) {
      final confirmRisk = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('相机目录保护提示'),
          content: const Text(
            '所选照片包含 DCIM/Camera 相机原图。若开启了系统云相册自动同步，物理移动可能导致云端误判。可在「设置 → 整理与命名」中保持“相机目录仅虚拟分类”。是否继续？',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('我已了解'),
            ),
          ],
        ),
      );
      if (confirmRisk != true || !mounted) return;
      settings = settings.copyWith(cameraRiskConfirmed: true);
      await ref.read(settingsProvider.notifier).update(settings);
    }

    if (!mounted) return;
    final actionType = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Text(
              '物理整理 ${targets.length} 张原文件',
              style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: 8),
            for (final mode in const [
              PhysicalActionType.moveAndRename,
              PhysicalActionType.move,
              PhysicalActionType.rename,
            ])
              ListTile(
                leading: const Icon(Icons.drive_file_move_outline),
                title: Text(PhysicalActionType.label(mode)),
                subtitle: Text(
                  mode == PhysicalActionType.moveAndRename
                      ? '移入对应分类目录并按命名模板改名'
                      : mode == PhysicalActionType.move
                          ? '保留原文件名，仅移动到对应目录'
                          : '保留原目录，仅按模板重命名',
                ),
                onTap: () => Navigator.of(ctx).pop(mode),
              ),
          ],
        ),
      ),
    );
    if (actionType == null || !mounted) return;

    setState(() => _organizing = true);
    try {
      final cats = await ref.read(allCategoriesWithSystemProvider.future);
      final summary = await ref
          .read(physicalOrganizerServiceProvider)
          .organizePhotos(
            photos: targets,
            categoryMap: {for (final c in cats) c.id: c},
            actionType: actionType,
            namingTemplate: settings.namingTemplate,
            cameraVirtualOnly: settings.cameraVirtualOnly,
          );
      ref.read(dataRevisionProvider.notifier).state++;
      if (!mounted) return;
      showAppSnackBar(context, '已整理 ${summary.succeeded} 张'
            '${summary.skippedCamera > 0 ? ' · 相机保护跳过 ${summary.skippedCamera}' : ''}'
            '${summary.skippedAppResource > 0 ? ' · 应用资源保护跳过 ${summary.skippedAppResource}' : ''}'
            '${summary.failed > 0 ? ' · 失败 ${summary.failed}' : ''}'
            '（可在设置 → 整理记录中一键撤销）');
      setState(() {
      _selectedIds.clear();
      _inSelectionMode = false;
    });
      await _loadPhotos();
    } finally {
      if (mounted) setState(() => _organizing = false);
    }
  }

  Future<void> _shareSelected() async {
    final allPhotos = _photos ?? const [];
    final targets = allPhotos
        .where((p) => _selectedIds.contains(p.photoId))
        .toList(growable: false);
    if (targets.isEmpty) return;

    final ok = await ref.read(nativeFileOpsServiceProvider).shareMediaBatch(
          items: [
            for (final item in targets)
              (
                mediaStoreId: item.mediaStoreId,
                mimeType: item.mimeType,
                isVideo: item.isVideo,
              ),
          ],
          title: '分享 ${targets.length} 项内容',
        );
    if (!mounted || ok) return;
    showAppSnackBar(context, '暂时无法调起系统分享，请确认选中文件仍存在');
  }

  bool get _allSelectedAreFavorite {
    final allPhotos = _photos ?? const [];
    if (_selectedIds.isEmpty) return false;
    final selected = allPhotos.where((p) => _selectedIds.contains(p.photoId));
    return selected.isNotEmpty && selected.every((p) => p.isFavorite);
  }

  Future<void> _toggleFavoriteSelected() async {
    final ids = _selectedIds.toList(growable: false);
    if (ids.isEmpty) return;
    final targetFav = !_allSelectedAreFavorite;
    await ref.read(appDatabaseProvider).setPhotosFavoriteBatch(ids, targetFav);
    ref.read(dataRevisionProvider.notifier).state++;
    if (!mounted) return;
    showAppSnackBar(
      context,
      targetFav ? '已收藏 ${ids.length} 项' : '已取消收藏 ${ids.length} 项',
    );
    await _loadPhotos();
    if (mounted) {
      setState(() {
        _selectedIds.clear();
        _inSelectionMode = false;
      });
    }
  }

  Future<void> _softDeleteSelected() async {
    final allPhotos = _photos ?? const [];
    final targets = allPhotos
        .where((p) => _selectedIds.contains(p.photoId))
        .toList(growable: false);
    if (targets.isEmpty) return;

    final ids = targets.map((e) => e.photoId).toList(growable: false);
    final db = ref.read(appDatabaseProvider);
    final revNotifier = ref.read(dataRevisionProvider.notifier);

    try {
      await _animateRemoveFromLocalList(
        ids,
        commitDb: () async {
          await db.movePhotosToTrash(ids);
          revNotifier.state++;
        },
      );
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      showAppSnackBarWithMessenger(
        messenger,
        '已移入回收站（${ids.length} 项）',
        action: SnackBarAction(
          label: '撤销',
          onPressed: () async {
            await db.restorePhotosFromTrash(ids);
            revNotifier.state++;
            if (mounted) {
              await _loadPhotos(silent: true);
            }
          },
        ),
      );
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(context, '移入回收站失败：$e');
    }
  }

  Future<void> _restoreSelectedFromTrash() async {
    final ids = _selectedIds.toList(growable: false);
    if (ids.isEmpty) return;
    try {
      await _animateRemoveFromLocalList(
        ids,
        commitDb: () async {
          await ref.read(appDatabaseProvider).restorePhotosFromTrash(ids);
          ref.read(dataRevisionProvider.notifier).state++;
        },
      );
      if (!mounted) return;
      showAppSnackBar(context, '已恢复 ${ids.length} 项');
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(context, '恢复失败：$e');
    }
  }

  Future<void> _permanentlyDeleteTargets(
    List<PhotoWithClassification> targets, {
    required bool isEmptyAll,
    String? customTitle,
    String? customMessage,
    String? confirmLabel,
    String? successMessagePrefix,
  }) async {
    if (targets.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          customTitle ??
              (isEmptyAll
                  ? '清空回收站？'
                  : '彻底删除所选 ${targets.length} 项？'),
        ),
        content: Text(
          customMessage ??
              (isEmptyAll
                  ? '将调用系统相册永久删除回收站中的全部 ${targets.length} 项原文件，此操作不可撤销。'
                  : '将调用系统相册永久删除所选原文件，此操作不可撤销。'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(confirmLabel ?? (isEmptyAll ? '确认清空' : '彻底删除')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _organizing = true);
    try {
      final deletedMediaIds = await PhotoManager.editor
          .deleteWithIds(targets.map((e) => e.mediaStoreId).toList());
      if (deletedMediaIds.isEmpty) {
        if (mounted) {
          showAppSnackBar(context, '未删除任何文件（可能已取消系统授权）');
        }
        return;
      }
      final deletedPhotoIds = targets
          .where((p) => deletedMediaIds.contains(p.mediaStoreId))
          .map((p) => p.photoId)
          .toList(growable: false);
      await _animateRemoveFromLocalList(
        deletedPhotoIds,
        commitDb: () async {
          await ref
              .read(appDatabaseProvider)
              .permanentlyDeletePhotos(deletedPhotoIds);
          ref.read(dataRevisionProvider.notifier).state++;
        },
      );
      if (!mounted) return;
      showAppSnackBar(
        context,
        successMessagePrefix != null
            ? '$successMessagePrefix（彻底删除 ${deletedPhotoIds.length} 项）'
            : (isEmptyAll
                ? '已清空回收站（彻底删除 ${deletedPhotoIds.length} 项）'
                : '已彻底删除 ${deletedPhotoIds.length} 项'),
      );
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(context, '彻底删除失败：$e');
    } finally {
      if (mounted) setState(() => _organizing = false);
    }
  }

  Future<void> _emptyTrash() async {
    final targets = _photos ?? const <PhotoWithClassification>[];
    if (targets.isEmpty) return;
    await _permanentlyDeleteTargets(targets, isEmptyAll: true);
  }

  Future<void> _cleanExpiredTrash(List<String> expiredIds) async {
    final expiredSet = expiredIds.toSet();
    final targets = (_photos ?? const <PhotoWithClassification>[])
        .where((p) => expiredSet.contains(p.photoId))
        .toList(growable: false);
    if (targets.isEmpty) return;
    await _permanentlyDeleteTargets(
      targets,
      isEmptyAll: false,
      customTitle: '清理 30 天前回收站内容？',
      customMessage:
          '将调用系统相册永久删除超过 30 天未清理的 ${targets.length} 项原文件，此操作不可撤销。',
      confirmLabel: '确认清理',
      successMessagePrefix: '已清理 30 天前过期项',
    );
  }

  Future<void> _batchPermanentlyDeleteSelected() async {
    final allPhotos = _photos ?? const [];
    final targets = allPhotos
        .where((p) => _selectedIds.contains(p.photoId))
        .toList(growable: false);
    await _permanentlyDeleteTargets(targets, isEmptyAll: false);
  }

  Future<void> _batchMoveVideosToAppFolder() async {
    final allPhotos = _photos ?? const [];
    final targets = allPhotos
        .where((p) => _selectedIds.contains(p.photoId))
        .toList(growable: false);
    if (targets.isEmpty) return;

    setState(() => _organizing = true);
    try {
      final summary = await ref
          .read(physicalOrganizerServiceProvider)
          .moveVideosToAppFolder(videos: targets);
      if (!mounted) return;
      if (summary.needsAllFilesPermission) {
        await _promptAllFilesPermission(
          reason:
              '移动视频至 ${AppDefaults.defaultVideoFolder} 需要开启“所有文件访问权限”。操作全程记录账本，可随时一键撤销。',
        );
        return;
      }
      ref.read(dataRevisionProvider.notifier).state++;
      setState(() {
        _selectedIds.clear();
        _inSelectionMode = false;
      });
      await _loadPhotos();
      if (!mounted) return;
      showAppSnackBar(context, '已移至 ${AppDefaults.defaultVideoFolder}：${summary.succeeded} 个'
            '${summary.skippedAppResource > 0 ? ' · 跳过受保护文件 ${summary.skippedAppResource}' : ''}'
            '${summary.failed > 0 ? ' · 失败 ${summary.failed}' : ''}');
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(context, '移动视频失败：$e');
    } finally {
      if (mounted) setState(() => _organizing = false);
    }
  }

  Future<void> _renameSingleSelected() async {
    if (_selectedIds.length != 1) return;
    final selectedId = _selectedIds.first;
    final allPhotos = _photos ?? const [];
    PhotoWithClassification? target;
    for (final item in allPhotos) {
      if (item.photoId == selectedId) {
        target = item;
        break;
      }
    }
    if (target == null) return;

    final parts = _splitFileName(target.displayName);
    final newStem = await showDialog<String>(
      context: context,
      builder: (_) => _RenameMediaDialog(
        title: '修改文件名',
        initialStem: parts.stem,
        extension: parts.ext,
      ),
    );
    if (newStem == null || newStem.isEmpty || !mounted) return;

    setState(() => _organizing = true);
    try {
      final summary = await ref
          .read(physicalOrganizerServiceProvider)
          .renamePhotoOrVideo(item: target, newStemName: newStem);
      if (!mounted) return;
      if (summary.needsAllFilesPermission) {
        await _promptAllFilesPermission(
          reason: '修改原文件名需要开启“所有文件访问权限”。操作全程记录账本，可随时一键撤销。',
        );
        return;
      }
      if (summary.succeeded > 0) {
        ref.read(dataRevisionProvider.notifier).state++;
        setState(() {
          _selectedIds.clear();
          _inSelectionMode = false;
        });
        await _loadPhotos();
        if (!mounted) return;
        showAppSnackBar(
          context,
          '已修改文件名为「${summary.updatedDisplayName ?? '$newStem${parts.ext}'}」',
        );
      } else {
        showAppSnackBar(
          context,
          summary.errors.isNotEmpty ? summary.errors.first : '修改文件名失败',
        );
      }
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(context, '修改文件名失败：$e');
    } finally {
      if (mounted) setState(() => _organizing = false);
    }
  }

  void _onScrollerDrag(double fraction, List<PhotoWithClassification> items) {
    _scrollerHideTimer?.cancel();
    final clamped = fraction.clamp(0.0, 1.0);
    String label = '';
    if (_useMonthGrouping && items.isNotEmpty) {
      final idx = (clamped * (items.length - 1)).round().clamp(0, items.length - 1);
      label = _formatDateBubble(items[idx]);
    }
    _scrollerNotifier.value = (
      fraction: clamped,
      visible: true,
      dragging: true,
      label: label,
    );
    if (_scrollController.hasClients) {
      final max = _scrollController.position.maxScrollExtent;
      _scrollController.jumpTo(clamped * max);
    }
  }

  void _onScrollerDragEnd() {
    final cur = _scrollerNotifier.value;
    _scrollerNotifier.value = (
      fraction: cur.fraction,
      visible: true,
      dragging: false,
      label: cur.label,
    );
    _scheduleHideScroller();
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final g = StarfolioGlassTheme.of(context);
    final bottomSafe = MediaQuery.viewPaddingOf(context).bottom;
    final crossAxisCount = width >= 900
        ? 8
        : width >= 600
            ? 6
            : 4;
    final displayList = _displayPhotos;
    _currentDisplayList = displayList;
    final monthGroups =
        _useMonthGrouping ? _groupByMonth(displayList) : const <_MonthGroup>[];
    final allSelected = displayList.isNotEmpty &&
        displayList.every((p) => _selectedIds.contains(p.photoId));
    final trashSummary = _isTrash
        ? (ref.watch(trashStorageSummaryProvider).valueOrNull ??
            _computeFallbackTrashSummary(_photos ?? const []))
        : null;

    final page = PopScope(
      canPop: !_selectionMode,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selectionMode) {
          setState(() {
            _inSelectionMode = false;
            _selectedIds.clear();
          });
        }
      },
      child: LiquidGlassBackground(
        child: Scaffold(
          resizeToAvoidBottomInset: false,
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            leading: _selectionMode
                ? IconButton(
                    tooltip: '退出多选',
                    onPressed: () => setState(() {
                      _inSelectionMode = false;
                      _selectedIds.clear();
                    }),
                    icon: const Icon(Icons.close_rounded),
                  )
                : null,
            title: AnimatedSwitcher(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 160),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: Text(
                _selectionMode
                    ? '已选 ${_selectedIds.length} ${(_isTrash || _isVideos) ? '项' : '张'}'
                    : _effectiveTitle,
                key: ValueKey(
                  _selectionMode
                      ? 'sel_${_selectedIds.length}'
                      : 'cat_$_effectiveTitle',
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            actions: [
              if (_selectionMode)
                TextButton(
                  onPressed: () {
                    setState(() {
                      if (allSelected) {
                        _selectedIds.clear();
                      } else {
                        _selectedIds.addAll(displayList.map((e) => e.photoId));
                      }
                    });
                  },
                  child: Text(allSelected ? '取消全选' : '全选'),
                )
              else ...[
                if (_isTrash && (_photos?.isNotEmpty ?? false))
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.error,
                    ),
                    onPressed: _organizing ? null : _emptyTrash,
                    icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                    label: const Text('清空回收站'),
                  ),
                if (_isUncategorized)
                  TextButton.icon(
                    onPressed: () {
                      ref
                          .read(classificationPipelineProvider.notifier)
                          .startOrResumeClassification();
                      showAppSnackBar(context, '已开始从「待归类」调用百炼 API 自动分类');
                    },
                    icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                    label: const Text('AI 分类'),
                  ),
                if (_isExcluded)
                  IconButton(
                    tooltip: '隐私锁设置',
                    onPressed: () => showPrivacyLockSetupDialog(context),
                    icon: const Icon(Icons.lock_outline_rounded),
                  ),
                PopupMenuButton<PhotoSortOrder>(
                  tooltip: '排序',
                  icon: const Icon(Icons.sort_rounded),
                  onSelected: (order) => setState(() => _sortOrder = order),
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: PhotoSortOrder.newestFirst,
                      child: Text('时间最新优先'),
                    ),
                    const PopupMenuItem(
                      value: PhotoSortOrder.oldestFirst,
                      child: Text('时间最早优先'),
                    ),
                    const PopupMenuItem(
                      value: PhotoSortOrder.largestFirst,
                      child: Text('文件最大优先'),
                    ),
                    if (!_isTrash && !_isVideos)
                      const PopupMenuItem(
                        value: PhotoSortOrder.confidenceDesc,
                        child: Text('AI 把握度优先'),
                      ),
                  ],
                ),
                if (_isCustomCategory)
                  PopupMenuButton<String>(
                    tooltip: '更多',
                    onSelected: (v) {
                      if (v == 'pin') _togglePinCategory();
                      if (v == 'cover') _pickCategoryCover();
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'pin',
                        child: Text(_isPinned ? '取消置顶' : '置顶相册'),
                      ),
                      const PopupMenuItem(
                        value: 'cover',
                        child: Text('设置自定义封面'),
                      ),
                    ],
                  ),
              ],
            ],
          ),
          body: SafeArea(
            top: false,
            bottom: false,
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? EmptyStateView(
                        icon: Icons.error_outline,
                        title: '加载失败',
                        message: _error!,
                        action: FilledButton(
                          onPressed: _loadPhotos,
                          child: const Text('重试'),
                        ),
                      )
                    : (_photos == null || _photos!.isEmpty)
                        ? EmptyStateView(
                            icon: _isTrash
                                ? Icons.delete_outline_rounded
                                : _isVideos
                                    ? Icons.videocam_off_outlined
                                    : Icons.photo_outlined,
                            title: _isTrash
                                ? '回收站为空'
                                : _isVideos
                                    ? '暂无本地视频'
                                    : '此相簿暂无照片',
                            message: _isTrash
                                ? '删除的照片或视频会先暂存在这里，可随时恢复或彻底清空。'
                                : _isVideos
                                    ? '扫描设备相册后，本地视频会自动收纳在这里。'
                                    : _isCustomCategory
                                        ? '可以等待 AI 自动归类，或点右下角「+」手动移入照片。'
                                        : '扫描新图或完成整理后，对应照片会显示在这里。',
                            action: _isCustomCategory
                                ? FilledButton.icon(
                                    onPressed: _manualAddPhotos,
                                    icon: const Icon(
                                      Icons.add_photo_alternate_outlined,
                                      size: 18,
                                    ),
                                    label: const Text('手动添加照片'),
                                  )
                                : null,
                          )
                        : Stack(
                            key: _gridAreaKey,
                            children: [
                              RawGestureDetector(
                                gestures: {
                                  LongPressGestureRecognizer:
                                      GestureRecognizerFactoryWithHandlers<
                                          LongPressGestureRecognizer>(
                                    () => LongPressGestureRecognizer(
                                      duration: const Duration(milliseconds: 240),
                                    ),
                                    (instance) {
                                      instance
                                        ..onLongPressStart = (d) {
                                          _onLongPressStart(d, displayList);
                                        }
                                        ..onLongPressMoveUpdate = (d) {
                                          _onLongPressMoveUpdate(d, displayList);
                                        }
                                        ..onLongPressEnd = _onLongPressEnd
                                        ..onLongPressCancel = () {
                                          _isDragSelecting = false;
                                          _dragStartIdx = -1;
                                          _dragLastIdx = -1;
                                          _dragBaseSelected = const {};
                                        };
                                    },
                                  ),
                                },
                                child: CustomScrollView(
                                  controller: _scrollController,
                                  slivers: [
                                if (_isTrash &&
                                    trashSummary != null &&
                                    !trashSummary.isEmpty)
                                  SliverPadding(
                                    padding: const EdgeInsets.fromLTRB(
                                      12,
                                      6,
                                      12,
                                      8,
                                    ),
                                    sliver: SliverToBoxAdapter(
                                      child: _buildTrashStorageBanner(
                                        context,
                                        trashSummary,
                                      ),
                                    ),
                                  ),
                                if (!_isTrash)
                                  SliverToBoxAdapter(
                                    child: SingleChildScrollView(
                                      scrollDirection: Axis.horizontal,
                                      padding: const EdgeInsets.fromLTRB(
                                        10,
                                        4,
                                        10,
                                        8,
                                      ),
                                      child: Row(
                                        children: [
                                          for (final (f, label) in _isVideos
                                              ? const [
                                                  (_PhotoQuickFilter.all, '全部'),
                                                  (
                                                    _PhotoQuickFilter.favorites,
                                                    '已收藏'
                                                  ),
                                                  (
                                                    _PhotoQuickFilter.portrait,
                                                    '竖屏'
                                                  ),
                                                  (
                                                    _PhotoQuickFilter.landscape,
                                                    '横屏'
                                                  ),
                                                ]
                                              : [
                                                  (_PhotoQuickFilter.all, '全部'),
                                                  if (!_isFavorites)
                                                    (
                                                      _PhotoQuickFilter
                                                          .favorites,
                                                      '已收藏'
                                                    ),
                                                  (
                                                    _PhotoQuickFilter.hasOcr,
                                                    '含文字'
                                                  ),
                                                  (
                                                    _PhotoQuickFilter
                                                        .screenshot,
                                                    '截图'
                                                  ),
                                                  (_PhotoQuickFilter.gif, 'GIF'),
                                                  (
                                                    _PhotoQuickFilter.portrait,
                                                    '竖屏'
                                                  ),
                                                  (
                                                    _PhotoQuickFilter.landscape,
                                                    '横屏'
                                                  ),
                                                ]) ...[
                                            CompactGlassPill(
                                              label: label,
                                              selected: _quickFilter == f,
                                              onTap: () => setState(
                                                () => _quickFilter = f,
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                if (displayList.isEmpty)
                                  const SliverFillRemaining(
                                    hasScrollBody: false,
                                    child: EmptyStateView(
                                      icon: Icons.filter_list_off_rounded,
                                      title: '当前筛选无匹配照片',
                                      message: '切换筛选条件或点击「全部」查看。',
                                    ),
                                  )
                                else if (_useMonthGrouping) ...[
                                  for (final group in monthGroups) ...[
                                    SliverToBoxAdapter(
                                      child: Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                          14,
                                          12,
                                          12,
                                          6,
                                        ),
                                        child: Row(
                                          children: [
                                            Text(
                                              group.label,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .titleSmall
                                                  ?.copyWith(
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                            ),
                                            const SizedBox(width: 6),
                                            Text(
                                              '${group.photos.length}',
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .labelSmall
                                                  ?.copyWith(
                                                    color: Theme.of(context)
                                                        .colorScheme
                                                        .onSurfaceVariant,
                                                  ),
                                            ),
                                            const Spacer(),
                                            if (_selectionMode)
                                              TextButton(
                                                style: TextButton.styleFrom(
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                ),
                                                onPressed: () {
                                                  setState(() {
                                                    final allInGroup = group
                                                        .photos
                                                        .every((p) =>
                                                            _selectedIds
                                                                .contains(
                                                                    p.photoId));
                                                    for (final p
                                                        in group.photos) {
                                                      if (allInGroup) {
                                                        _selectedIds
                                                            .remove(p.photoId);
                                                      } else {
                                                        _selectedIds
                                                            .add(p.photoId);
                                                      }
                                                    }
                                                  });
                                                },
                                                child: const Text('全选本月'),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    SliverPadding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                      ),
                                      sliver: _buildGridSliver(
                                        items: group.photos,
                                        fullDisplayList: displayList,
                                        crossAxisCount: crossAxisCount,
                                      ),
                                    ),
                                  ],
                                ] else
                                  SliverPadding(
                                    padding: const EdgeInsets.fromLTRB(
                                      8,
                                      6,
                                      8,
                                      0,
                                    ),
                                    sliver: _buildGridSliver(
                                      items: displayList,
                                      fullDisplayList: displayList,
                                      crossAxisCount: crossAxisCount,
                                    ),
                                  ),
                                SliverToBoxAdapter(
                                  child: SizedBox(
                                    height: (_selectionMode ? 104 : 84) +
                                        bottomSafe,
                                  ),
                                ),
                                ],
                              ),
                            ),
                            // 顶部/底部渐变羽化边界（参考原生相册视觉）
                            Positioned(
                              top: 0,
                              left: 0,
                              right: 0,
                              height: 22,
                              child: IgnorePointer(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        g.backgroundBase.withValues(alpha: 0.72),
                                        g.backgroundBase.withValues(alpha: 0.0),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              bottom: 0,
                              left: 0,
                              right: 0,
                              height: 44 + bottomSafe,
                              child: IgnorePointer(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.bottomCenter,
                                      end: Alignment.topCenter,
                                      colors: [
                                        g.backgroundBase.withValues(alpha: 0.85),
                                        g.backgroundBase.withValues(alpha: 0.0),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            // 滚动时自动弹出的右侧滑条（按时间排序时展示具体日期气泡）
                            if (!_selectionMode)
                              Positioned(
                                top: 56,
                                bottom: 92 + bottomSafe,
                                right: 2,
                                child: ValueListenableBuilder<
                                    ({
                                      double fraction,
                                      bool visible,
                                      bool dragging,
                                      String label
                                    })>(
                                  valueListenable: _scrollerNotifier,
                                  builder: (_, s, _) => _TimelineFastScroller(
                                    fraction: s.fraction,
                                    visible: s.visible,
                                    dragging: s.dragging,
                                    label: _useMonthGrouping ? s.label : '',
                                    onDrag: (f) =>
                                        _onScrollerDrag(f, displayList),
                                    onDragEnd: _onScrollerDragEnd,
                                  ),
                                ),
                              ),
                            // 自定义分类右下角悬浮圆形加号按钮
                            Positioned(
                              right: 20,
                              bottom: 20 + bottomSafe,
                              child: IgnorePointer(
                                ignoring: !(_isCustomCategory && !_selectionMode),
                                child: AnimatedFloatingOverlay(
                                  visible: _isCustomCategory && !_selectionMode,
                                  slideBegin: const Offset(0, 0.18),
                                  scaleBegin: 0.78,
                                  scaleAlignment: Alignment.center,
                                  child: SizedBox(
                                    width: 56,
                                    height: 56,
                                    child: FloatingActionButton(
                                      shape: const CircleBorder(),
                                      tooltip: '添加照片',
                                      backgroundColor: g.accent,
                                      foregroundColor: Colors.white,
                                      elevation: 6,
                                      onPressed: _manualAddPhotos,
                                      child: const Icon(
                                        Icons.add_rounded,
                                        size: 28,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              left: 14,
                              right: 14,
                              bottom: 14 + bottomSafe,
                              child: IgnorePointer(
                                ignoring: !_selectionMode,
                                child: AnimatedFloatingOverlay(
                                  visible: _selectionMode,
                                  slideBegin: const Offset(0, 0.24),
                                  scaleBegin: 0.95,
                                  scaleAlignment: Alignment.bottomCenter,
                                  child: LiquidGlassSurface(
                                    borderRadius: BorderRadius.circular(24),
                                    blurSigma: 14,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 6,
                                    ),
                                    child: _buildSelectionActionsRow(context),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
          ),
        ),
      ),
    );
    return _isExcluded ? PrivacyLockGate(child: page) : page;
  }

  Widget _buildTrashStorageBanner(
    BuildContext context,
    TrashStorageSummary summary,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final hasExpired = summary.hasExpired;
    final accentColor = hasExpired ? scheme.error : const Color(0xFFD97706);

    return GlassSurfaceCard(
      borderRadius: BorderRadius.circular(18),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  hasExpired
                      ? Icons.auto_delete_outlined
                      : Icons.storage_rounded,
                  size: 18,
                  color: accentColor,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '回收站照片仍占本地存储 ${_formatStorageMb(summary.totalBytes)}（共 ${summary.totalCount} 张）',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            height: 1.3,
                          ),
                    ),
                    if (hasExpired) ...[
                      const SizedBox(height: 3),
                      Text(
                        '其中 ${summary.expiredCount} 张已超过 30 天，建议清理释放空间',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: scheme.error,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (hasExpired)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: scheme.error,
                    side: BorderSide(
                      color: scheme.error.withValues(alpha: 0.45),
                    ),
                  ),
                  onPressed: _organizing
                      ? null
                      : () => _cleanExpiredTrash(summary.expiredPhotoIds),
                  icon: const Icon(Icons.schedule_rounded, size: 16),
                  label: const Text('清理 30 天前'),
                ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  backgroundColor: scheme.error,
                  foregroundColor: scheme.onError,
                ),
                onPressed: _organizing ? null : _emptyTrash,
                icon: const Icon(Icons.delete_sweep_outlined, size: 16),
                label: const Text('一键清空'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSelectionActionsRow(BuildContext context) {
    final hasSelection = _selectedIds.isNotEmpty;
    final isSingle = _selectedIds.length == 1;
    final busy = _organizing;

    if (_isTrash) {
      return Row(
        children: [
          Expanded(
            child: _SelectionBarAction(
              icon: Icons.restore_rounded,
              label: '恢复',
              onTap: (!hasSelection || busy)
                  ? null
                  : _restoreSelectedFromTrash,
            ),
          ),
          Expanded(
            child: _SelectionBarAction(
              icon: Icons.delete_forever_outlined,
              label: busy ? '删除中' : '彻底删除',
              destructive: true,
              onTap: (!hasSelection || busy)
                  ? null
                  : _batchPermanentlyDeleteSelected,
            ),
          ),
        ],
      );
    }

    if (_isVideos) {
      final unfav = _allSelectedAreFavorite;
      return Row(
        children: [
          Expanded(
            child: _SelectionBarAction(
              icon: Icons.share_outlined,
              label: '分享',
              onTap: (!hasSelection || busy) ? null : _shareSelected,
            ),
          ),
          Expanded(
            child: _SelectionBarAction(
              icon: unfav
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              label: unfav ? '取消收藏' : '收藏',
              onTap: (!hasSelection || busy) ? null : _toggleFavoriteSelected,
            ),
          ),
          Expanded(
            child: _SelectionBarAction(
              icon: Icons.drive_file_move_outline,
              label: busy ? '移动中' : '移至视频目录',
              onTap: (!hasSelection || busy)
                  ? null
                  : _batchMoveVideosToAppFolder,
            ),
          ),
          if (isSingle)
            Expanded(
              child: _SelectionBarAction(
                icon: Icons.drive_file_rename_outline,
                label: '修改文件名',
                onTap: busy ? null : _renameSingleSelected,
              ),
            ),
          Expanded(
            child: _SelectionBarAction(
              icon: Icons.delete_outline_rounded,
              label: '删除',
              destructive: true,
              onTap: (!hasSelection || busy) ? null : _softDeleteSelected,
            ),
          ),
        ],
      );
    }

    final unfav = _allSelectedAreFavorite;
    return Row(
      children: [
        Expanded(
          child: _SelectionBarAction(
            icon: Icons.share_outlined,
            label: '分享',
            onTap: (!hasSelection || busy) ? null : _shareSelected,
          ),
        ),
        Expanded(
          child: _SelectionBarAction(
            icon: unfav
                ? Icons.favorite_rounded
                : Icons.favorite_border_rounded,
            label: unfav ? '取消' : '收藏',
            onTap: (!hasSelection || busy) ? null : _toggleFavoriteSelected,
          ),
        ),
        Expanded(
          child: _SelectionBarAction(
            icon: Icons.drive_file_move_outline,
            label: '改分类',
            onTap: (!hasSelection || busy) ? null : _batchMoveCategory,
          ),
        ),
        if (isSingle)
          Expanded(
            child: _SelectionBarAction(
              icon: Icons.drive_file_rename_outline,
              label: '修改文件名',
              onTap: busy ? null : _renameSingleSelected,
            ),
          ),
        Expanded(
          child: _SelectionBarAction(
            icon: Icons.folder_copy_outlined,
            label: busy ? '整理中' : '物理整理',
            onTap: (!hasSelection || busy) ? null : _batchPhysicalOrganize,
          ),
        ),
        Expanded(
          child: _SelectionBarAction(
            icon: Icons.delete_outline_rounded,
            label: '删除',
            destructive: true,
            onTap: (!hasSelection || busy) ? null : _softDeleteSelected,
          ),
        ),
      ],
    );
  }

  Widget _buildGridSliver({
    required List<PhotoWithClassification> items,
    required List<PhotoWithClassification> fullDisplayList,
    required int crossAxisCount,
  }) {
    return SliverGrid.builder(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        crossAxisSpacing: 4,
        mainAxisSpacing: 4,
        childAspectRatio: 0.78,
      ),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        final selected = _selectedIds.contains(item.photoId);
        final removing = _removingIds.contains(item.photoId);
        final tileKey = _tileKeys.putIfAbsent(item.photoId, GlobalKey.new);
        final relayoutDelta = _relayoutDeltas[item.photoId];
        final tile = _PhotoGridTile(
          key: ValueKey('tile_${item.photoId}'),
          photo: item,
          selected: selected,
          removing: removing,
          selectionMode: _selectionMode,
          onTap: () {
            if (removing) return;
            final globalIdx =
                fullDisplayList.indexWhere((e) => e.photoId == item.photoId);
            _openDetail(fullDisplayList, globalIdx >= 0 ? globalIdx : 0);
          },
          onToggleSelection: () {
            if (removing) return;
            setState(() {
              if (selected) {
                _selectedIds.remove(item.photoId);
              } else {
                _selectedIds.add(item.photoId);
              }
            });
          },
        );
        return KeyedSubtree(
          key: tileKey,
          child: relayoutDelta == null
              ? tile
              : AnimatedBuilder(
                  animation: _relayoutCurve,
                  child: RepaintBoundary(child: tile),
                  builder: (_, child) {
                    final offset = Offset.lerp(
                      relayoutDelta,
                      Offset.zero,
                      _relayoutCurve.value,
                    )!;
                    return Transform.translate(offset: offset, child: child);
                  },
                ),
        );
      },
    );
  }
}

class _TimelineFastScroller extends StatefulWidget {
  const _TimelineFastScroller({
    required this.fraction,
    required this.visible,
    required this.dragging,
    required this.label,
    required this.onDrag,
    required this.onDragEnd,
  });

  final double fraction;
  final bool visible;
  final bool dragging;
  final String label;
  final ValueChanged<double> onDrag;
  final VoidCallback onDragEnd;

  @override
  State<_TimelineFastScroller> createState() => _TimelineFastScrollerState();
}

class _TimelineFastScrollerState extends State<_TimelineFastScroller> {
  final GlobalKey _trackKey = GlobalKey();

  void _updateFromGlobal(Offset globalPosition, double trackH) {
    final box = _trackKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final local = box.globalToLocal(globalPosition);
    widget.onDrag(((local.dy - 20.0) / trackH).clamp(0.0, 1.0));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final showBar = widget.visible || widget.dragging;
    return LayoutBuilder(
      builder: (context, constraints) {
        final trackH = (constraints.maxHeight - 40).clamp(1.0, 2000.0);
        final topOffset = (widget.fraction * trackH).clamp(0.0, trackH);
        final hitTop = (topOffset - 8).clamp(0.0, (constraints.maxHeight - 56).clamp(0.0, 2000.0));
        return SizedBox(
          key: _trackKey,
          width: 32,
          height: constraints.maxHeight,
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 200),
            opacity: showBar ? 1.0 : 0.0,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                if (showBar && widget.label.isNotEmpty)
                  Positioned(
                    right: 34,
                    top: topOffset + 4,
                    child: IgnorePointer(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.surface.withValues(alpha: 0.94),
                          borderRadius: BorderRadius.circular(99),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.16),
                              blurRadius: 10,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Text(
                          widget.label,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  right: 0,
                  top: hitTop,
                  width: 32,
                  height: 56,
                  child: IgnorePointer(
                    ignoring: !showBar,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onVerticalDragStart: (d) =>
                          _updateFromGlobal(d.globalPosition, trackH),
                      onVerticalDragUpdate: (d) =>
                          _updateFromGlobal(d.globalPosition, trackH),
                      onVerticalDragEnd: (_) => widget.onDragEnd(),
                      onVerticalDragCancel: widget.onDragEnd,
                      child: Center(
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 120),
                          width: widget.dragging ? 26 : 22,
                          height: 40,
                          decoration: BoxDecoration(
                            color: scheme.surface.withValues(alpha: 0.92),
                            borderRadius: BorderRadius.circular(99),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.16),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Icon(
                            Icons.unfold_more_rounded,
                            size: 15,
                            color: widget.dragging
                                ? scheme.primary
                                : scheme.onSurface,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _RenameMediaDialog extends StatefulWidget {
  const _RenameMediaDialog({
    required this.title,
    required this.initialStem,
    required this.extension,
  });

  final String title;
  final String initialStem;
  final String extension;

  @override
  State<_RenameMediaDialog> createState() => _RenameMediaDialogState();
}

class _RenameMediaDialogState extends State<_RenameMediaDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialStem);
  String? _errorText;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _controller.text.trim();
    if (trimmed.isEmpty) {
      setState(() => _errorText = '文件名不能为空');
      return;
    }
    Navigator.of(context).pop(trimmed);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    autofocus: true,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _submit(),
                    onChanged: (_) {
                      if (_errorText != null) {
                        setState(() => _errorText = null);
                      }
                    },
                    decoration: InputDecoration(
                      labelText: '新文件名',
                      hintText: '输入新名称（自动保留后缀）',
                      errorText: _errorText,
                    ),
                  ),
                ),
                if (widget.extension.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      widget.extension,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '仅在原目录就地修改磁盘文件名，保留原扩展名并记录到整理账本。',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('确认修改'),
        ),
      ],
    );
  }
}

class _SelectionBarAction extends StatelessWidget {
  const _SelectionBarAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final enabled = onTap != null;
    final baseColor = destructive ? scheme.error : scheme.primary;
    final fg = enabled
        ? baseColor
        : scheme.onSurface.withValues(alpha: 0.36);

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 19, color: fg),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PhotoGridTile extends StatelessWidget {
  const _PhotoGridTile({
    super.key,
    required this.photo,
    required this.selected,
    this.removing = false,
    required this.selectionMode,
    required this.onTap,
    this.onToggleSelection,
  });

  final PhotoWithClassification photo;
  final bool selected;
  final bool removing;
  final bool selectionMode;
  final VoidCallback onTap;
  final VoidCallback? onToggleSelection;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isGif = _CategoryPhotosPageState._isGifPhoto(photo);
    final isVideo = photo.isVideo;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final animDuration =
        reduceMotion ? Duration.zero : const Duration(milliseconds: 180);

    return AnimatedScale(
      scale: removing ? 0.76 : 1.0,
      duration: animDuration,
      curve: Curves.easeOutCubic,
      child: AnimatedOpacity(
        opacity: removing ? 0.0 : 1.0,
        duration: animDuration,
        curve: Curves.easeOutCubic,
        child: GlassSurfaceCard(
          borderRadius: BorderRadius.circular(10),
          padding: EdgeInsets.zero,
          onTap: onTap,
          child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(9),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Hero(
                    tag: 'photo_${photo.photoId}',
                    child: AssetThumbnail(
                      mediaStoreId: photo.mediaStoreId,
                      size: 240,
                      isGif: isGif,
                    ),
                  ),
                  if (photo.privacyFlag)
                    Positioned(
                      top: 4,
                      left: 4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.red.shade700.withValues(alpha: 0.9),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: const Text(
                          '隐私',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    top: 0,
                    right: 0,
                    child: IgnorePointer(
                      ignoring: !selectionMode,
                      child: AnimatedSwitcher(
                        duration: animDuration,
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        transitionBuilder: (child, animation) =>
                            FadeTransition(
                          opacity: animation,
                          child: ScaleTransition(
                            scale: Tween<double>(begin: 0.72, end: 1.0)
                                .animate(animation),
                            child: child,
                          ),
                        ),
                        child: selectionMode
                            ? GestureDetector(
                                key: const ValueKey('badge_on'),
                                behavior: HitTestBehavior.opaque,
                                onTap: onToggleSelection ?? onTap,
                                child: Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(12, 4, 4, 12),
                                  child: PhotoSelectionBadge(
                                    selected: selected,
                                    size: 20,
                                    borderWidth: 1.6,
                                    selectedColor: scheme.primary,
                                    selectedIcon: Icons.check_rounded,
                                  ),
                                ),
                              )
                            : const SizedBox.shrink(
                                key: ValueKey('badge_off'),
                              ),
                      ),
                    ),
                  ),
                  if (photo.isFavorite)
                    const Positioned(
                      left: 5,
                      bottom: 5,
                      child: Icon(
                        Icons.favorite_rounded,
                        size: 14,
                        color: Color(SystemCategories.favoritesColor),
                        shadows: [
                          Shadow(
                            color: Color(0xAA000000),
                            blurRadius: 4,
                          ),
                        ],
                      ),
                    ),
                  if (isVideo)
                    Positioned(
                      right: 4,
                      bottom: 4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.66),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.play_arrow_rounded,
                              size: 11,
                              color: Colors.white,
                            ),
                            const SizedBox(width: 1),
                            Text(
                              _CategoryPhotosPageState._formatVideoDuration(
                                photo.durationMs,
                              ),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w600,
                                height: 1.1,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else if (isGif)
                    Positioned(
                      right: 4,
                      bottom: 4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.66),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: const Text(
                          'GIF',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.2,
                            height: 1.1,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
            child: Text(
              photo.displayTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
        ],
      ),
    ),
      ),
    );
  }
}
