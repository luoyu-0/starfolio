import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../app/providers.dart';
import '../../core/constants/system_categories.dart';
import '../../data/database/app_database.dart';
import '../../shared/widgets/app_toast.dart';
import '../../shared/widgets/asset_thumbnail.dart';
import '../../shared/widgets/drag_select_auto_scroller.dart';
enum _PickerSourceMode { folder, virtualAlbum }

/// QQ 风格全屏相册选图器：
/// - 支持「文件夹视图」（系统目录）与「虚拟相册视图」（应用内自定义/系统分类）双视图切换；
/// - 顶部居中「最近照片 ⌄」相册下拉切换（含封面与数量），样式双视图完全统一；
/// - 默认全部照片严格按最新时间置顶排序；
/// - 右上角编号勾选圈，点图片或左下角「预览」全屏左右滑动预览并勾选；
/// - 支持 3000+ 大相册滚动分页懒加载与跨视图混选。
Future<List<AssetEntity>> showGalleryAssetPicker({
  required BuildContext context,
  required int maxSelection,
  String title = '选择图片',
}) async {
  AppDatabase? db;
  try {
    db = ProviderScope.containerOf(context, listen: false)
        .read(appDatabaseProvider);
  } catch (_) {
    db = null;
  }

  final permission = await PhotoManager.requestPermissionExtend(
    requestOption: const PermissionRequestOption(
      androidPermission: AndroidPermission(
        type: RequestType.image,
        mediaLocation: false,
      ),
    ),
  );
  if (!permission.hasAccess) {
    if (context.mounted) {
      showAppSnackBar(context, '未获得相册权限，无法选择图片');
    }
    return const [];
  }

  final filterOption = FilterOptionGroup(
    orders: const [
      OrderOption(type: OrderOptionType.createDate, asc: false),
      OrderOption(type: OrderOptionType.updateDate, asc: false),
    ],
  );
  final paths = await PhotoManager.getAssetPathList(
    type: RequestType.image,
    hasAll: true,
    filterOption: filterOption,
  );
  if (paths.isEmpty) return const [];

  final albumInfos = <_PickerAlbumInfo>[];
  for (final p in paths) {
    final count = await p.assetCountAsync;
    if (count <= 0) continue;
    String? coverId;
    try {
      final first = await p.getAssetListPaged(page: 0, size: 1);
      if (first.isNotEmpty) coverId = first.first.id;
    } catch (_) {
      coverId = null;
    }
    albumInfos.add(
      _PickerAlbumInfo(
        entity: p,
        name: p.isAll ? '最近照片' : p.name,
        count: count,
        coverId: coverId,
        isAll: p.isAll,
      ),
    );
  }
  if (albumInfos.isEmpty) return const [];

  albumInfos.sort((a, b) {
    if (a.isAll != b.isAll) return a.isAll ? -1 : 1;
    return b.count.compareTo(a.count);
  });

  final initialAlbum = albumInfos.first;
  final firstPage = await initialAlbum.entity.getAssetListPaged(
    page: 0,
    size: 120,
  );

  // 读取本应用已索引的虚拟相册列表（如调用上下文不在 ProviderScope 内则安全回退为空）。
  final resolvedDb = db;
  final virtualAlbums = <_VirtualAlbumInfo>[];
  if (resolvedDb != null) {
    try {
      final allIndexed = await resolvedDb.getAllIndexedPhotos();
      if (allIndexed.isNotEmpty) {
        virtualAlbums.add(
          _VirtualAlbumInfo(
            id: SystemCategories.allPhotos,
            name: SystemCategories.allPhotosName,
            count: allIndexed.length,
            coverId: allIndexed.first.mediaStoreId,
            isSystem: true,
          ),
        );
      }
      final summaries = await resolvedDb.getCategorySummaries(
        includeSystem: true,
      );
      for (final s in summaries) {
        if (s.photoCount <= 0) continue;
        virtualAlbums.add(
          _VirtualAlbumInfo(
            id: s.category.id,
            name: s.category.name,
            count: s.photoCount,
            coverId: s.coverMediaStoreId,
            isSystem: s.category.isSystem,
          ),
        );
      }
    } catch (_) {
      virtualAlbums.clear();
    }
  }

  if (!context.mounted) return const [];

  final picked = await Navigator.of(context).push<List<AssetEntity>>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _GalleryPickerPage(
        title: title,
        albums: albumInfos,
        virtualAlbums: virtualAlbums,
        database: db,
        initialAlbum: initialAlbum,
        initialAssets: firstPage,
        maxSelection: maxSelection,
      ),
    ),
  );
  return picked ?? const [];
}

class _VirtualAlbumInfo {
  const _VirtualAlbumInfo({
    required this.id,
    required this.name,
    required this.count,
    required this.coverId,
    required this.isSystem,
  });

  final String id;
  final String name;
  final int count;
  final String? coverId;
  final bool isSystem;
}

class _PickerAlbumInfo {
  const _PickerAlbumInfo({
    required this.entity,
    required this.name,
    required this.count,
    required this.coverId,
    required this.isAll,
  });

  final AssetPathEntity entity;
  final String name;
  final int count;
  final String? coverId;
  final bool isAll;
}

class _GalleryPickerPage extends StatefulWidget {
  const _GalleryPickerPage({
    required this.title,
    required this.albums,
    required this.virtualAlbums,
    required this.database,
    required this.initialAlbum,
    required this.initialAssets,
    required this.maxSelection,
  });

  final String title;
  final List<_PickerAlbumInfo> albums;
  final List<_VirtualAlbumInfo> virtualAlbums;
  final AppDatabase? database;
  final _PickerAlbumInfo initialAlbum;
  final List<AssetEntity> initialAssets;
  final int maxSelection;

  @override
  State<_GalleryPickerPage> createState() => _GalleryPickerPageState();
}

class _GalleryPickerPageState extends State<_GalleryPickerPage>
    with TickerProviderStateMixin {
  static const int _pageSize = 120;
  final List<AssetEntity> _selected = [];
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _gridViewportKey = GlobalKey();
  final DragSelectItemRegistry _dragRegistry = DragSelectItemRegistry();
  late final DragSelectAutoScroller _dragAutoScroller;
  bool _isDragSelecting = false;
  bool _dragSelectValue = true;
  int _dragStartIdx = -1;
  int _dragLastIdx = -1;
  List<AssetEntity> _dragBaseSelected = const [];
  bool _dragLimitNotified = false;

  _PickerSourceMode _sourceMode = _PickerSourceMode.folder;
  late _PickerAlbumInfo _currentAlbum = widget.initialAlbum;
  _VirtualAlbumInfo? _currentVirtualAlbum;
  List<String> _virtualMediaIds = const [];
  late List<AssetEntity> _assets = List.from(widget.initialAssets);
  int _nextPage = 1;
  bool _loadingAlbum = false;
  bool _loadingMore = false;
  bool _albumDropdownOpen = false;
  int _loadToken = 0;

  bool get _hasVirtualAlbums =>
      widget.database != null && widget.virtualAlbums.isNotEmpty;

  String get _activeAlbumName =>
      _sourceMode == _PickerSourceMode.virtualAlbum &&
              _currentVirtualAlbum != null
          ? _currentVirtualAlbum!.name
          : _currentAlbum.name;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _dragAutoScroller = DragSelectAutoScroller(
      vsync: this,
      scrollController: _scrollController,
      viewportKey: _gridViewportKey,
      onAutoScrollStep: (globalPos) {
        if (!_isDragSelecting || _dragStartIdx < 0) return;
        _updateDragSelectionAt(globalPos, fromAutoScroll: true);
      },
    );
  }

  @override
  void dispose() {
    _dragAutoScroller.dispose();
    _dragRegistry.clear();
    _scrollController.dispose();
    super.dispose();
  }

  void _onLongPressStart(LongPressStartDetails details) {
    final hitIdx = _dragRegistry.hitTestIndex(details.globalPosition);
    if (hitIdx < 0 || hitIdx >= _assets.length) return;
    final asset = _assets[hitIdx];
    final alreadySelected = _selected.any((e) => e.id == asset.id);
    if (!alreadySelected && _selected.length >= widget.maxSelection) {
      showAppSnackBar(context, '最多只能选择 ${widget.maxSelection} 张图片');
      return;
    }
    _dragRegistry.triggerSelectionHaptic(minInterval: Duration.zero);
    _dragBaseSelected = List<AssetEntity>.from(_selected);
    _dragStartIdx = hitIdx;
    _dragLastIdx = hitIdx;
    _dragSelectValue = !alreadySelected;
    _dragLimitNotified = false;
    _isDragSelecting = true;
    _dragAutoScroller.updatePointer(details.globalPosition);
    setState(() {
      if (_dragSelectValue) {
        if (!_selected.any((e) => e.id == asset.id) &&
            _selected.length < widget.maxSelection) {
          _selected.add(asset);
        }
      } else {
        _selected.removeWhere((e) => e.id == asset.id);
      }
    });
  }

  void _onLongPressMoveUpdate(LongPressMoveUpdateDetails details) {
    if (!_isDragSelecting || _dragStartIdx < 0) return;
    _dragAutoScroller.updatePointer(details.globalPosition);
    _updateDragSelectionAt(details.globalPosition);
  }

  void _updateDragSelectionAt(
    Offset globalPosition, {
    bool fromAutoScroll = false,
  }) {
    if (_assets.isEmpty || _dragStartIdx < 0) return;
    final hitIdx = _dragRegistry.hitTestIndex(
      globalPosition,
      allowNearestFallback: true,
    );
    if (hitIdx < 0 || hitIdx >= _assets.length || hitIdx == _dragLastIdx) {
      return;
    }
    _dragLastIdx = hitIdx;
    if (!fromAutoScroll || (hitIdx % 2 == 0)) {
      _dragRegistry.triggerSelectionHaptic();
    }
    final lo = (_dragStartIdx < hitIdx ? _dragStartIdx : hitIdx)
        .clamp(0, _assets.length - 1);
    final hi = (_dragStartIdx < hitIdx ? hitIdx : _dragStartIdx)
        .clamp(lo, _assets.length - 1);
    final next = List<AssetEntity>.from(_dragBaseSelected);
    var hitLimit = false;
    for (var i = lo; i <= hi; i++) {
      final candidate = _assets[i];
      final existingIdx = next.indexWhere((e) => e.id == candidate.id);
      if (_dragSelectValue) {
        if (existingIdx == -1) {
          if (next.length < widget.maxSelection) {
            next.add(candidate);
          } else {
            hitLimit = true;
          }
        }
      } else if (existingIdx != -1) {
        next.removeAt(existingIdx);
      }
    }
    if (hitLimit && !_dragLimitNotified) {
      _dragLimitNotified = true;
      showAppSnackBar(context, '最多只能选择 ${widget.maxSelection} 张图片');
    }
    setState(() {
      _selected
        ..clear()
        ..addAll(next);
    });
  }

  void _finishDragSelect() {
    _dragAutoScroller.stop();
    if (!_isDragSelecting) return;
    _isDragSelecting = false;
    _dragStartIdx = -1;
    _dragLastIdx = -1;
    _dragBaseSelected = const [];
    _dragLimitNotified = false;
  }

  void _onScroll() {
    if (_loadingMore || _loadingAlbum) return;
    if (_sourceMode == _PickerSourceMode.virtualAlbum) {
      if (_nextPage * _pageSize >= _virtualMediaIds.length) return;
    } else if (_assets.length >= _currentAlbum.count) {
      return;
    }
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 420) {
      _loadNextPage();
    }
  }

  Future<List<AssetEntity>> _resolveMediaIdsPage(List<String> ids) async {
    final resolved = <AssetEntity>[];
    for (final id in ids) {
      try {
        final asset = await AssetEntity.fromId(id);
        if (asset != null) resolved.add(asset);
      } catch (_) {
        // 忽略已移除资源
      }
    }
    return resolved;
  }

  Future<void> _switchSourceMode(_PickerSourceMode mode) async {
    if (_sourceMode == mode) return;
    if (mode == _PickerSourceMode.virtualAlbum && !_hasVirtualAlbums) {
      return;
    }
    setState(() {
      _sourceMode = mode;
      _albumDropdownOpen = true;
    });
  }

  Future<void> _switchAlbum(_PickerAlbumInfo album) async {
    final isSame = _sourceMode == _PickerSourceMode.folder &&
        album.entity.id == _currentAlbum.entity.id;
    setState(() {
      _albumDropdownOpen = false;
      _sourceMode = _PickerSourceMode.folder;
      _currentVirtualAlbum = null;
      if (!isSame) {
        _currentAlbum = album;
        _virtualMediaIds = const [];
        _loadingAlbum = true;
        _assets = const [];
        _nextPage = 0;
      }
    });
    if (isSame) return;

    final token = ++_loadToken;
    try {
      final firstPage = await album.entity.getAssetListPaged(
        page: 0,
        size: _pageSize,
      );
      if (!mounted || token != _loadToken) return;
      setState(() {
        _assets = List<AssetEntity>.from(firstPage);
        _nextPage = 1;
        _loadingAlbum = false;
      });
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
    } catch (_) {
      if (!mounted || token != _loadToken) return;
      setState(() => _loadingAlbum = false);
    }
  }

  Future<void> _switchVirtualAlbum(_VirtualAlbumInfo album) async {
    final db = widget.database;
    if (db == null) return;
    final isSame = _sourceMode == _PickerSourceMode.virtualAlbum &&
        _currentVirtualAlbum?.id == album.id;
    setState(() {
      _albumDropdownOpen = false;
      _sourceMode = _PickerSourceMode.virtualAlbum;
      if (!isSame) {
        _currentVirtualAlbum = album;
        _virtualMediaIds = const [];
        _loadingAlbum = true;
        _assets = const [];
        _nextPage = 0;
      }
    });
    if (isSame) return;

    final token = ++_loadToken;
    try {
      List<String> mediaIds;
      if (album.id == SystemCategories.allPhotos) {
        final list = await db.getAllIndexedPhotos();
        mediaIds = list.map((e) => e.mediaStoreId).toList(growable: false);
      } else if (album.id == SystemCategories.duplicates) {
        final groups = await db.getDuplicateGroups();
        final seen = <String>{};
        mediaIds = [
          for (final g in groups)
            for (final p in g.photos)
              if (seen.add(p.mediaStoreId)) p.mediaStoreId,
        ];
      } else {
        final list = await db.getPhotosByCategory(album.id);
        mediaIds = list.map((e) => e.mediaStoreId).toList(growable: false);
      }
      final firstSlice = mediaIds.take(_pageSize).toList(growable: false);
      final firstAssets = await _resolveMediaIdsPage(firstSlice);
      if (!mounted || token != _loadToken) return;
      setState(() {
        _virtualMediaIds = mediaIds;
        _assets = firstAssets;
        _nextPage = 1;
        _loadingAlbum = false;
      });
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
    } catch (_) {
      if (!mounted || token != _loadToken) return;
      setState(() => _loadingAlbum = false);
    }
  }

  Future<void> _loadNextPage() async {
    final token = _loadToken;
    setState(() => _loadingMore = true);
    try {
      if (_sourceMode == _PickerSourceMode.virtualAlbum) {
        final start = _nextPage * _pageSize;
        if (start >= _virtualMediaIds.length) return;
        final end = (start + _pageSize).clamp(0, _virtualMediaIds.length);
        final slice = _virtualMediaIds.sublist(start, end);
        final pageItems = await _resolveMediaIdsPage(slice);
        if (!mounted || token != _loadToken) return;
        setState(() {
          _assets.addAll(pageItems);
          _nextPage++;
        });
      } else {
        final pageItems = await _currentAlbum.entity.getAssetListPaged(
          page: _nextPage,
          size: _pageSize,
        );
        if (!mounted || token != _loadToken) return;
        setState(() {
          _assets.addAll(pageItems);
          _nextPage++;
        });
      }
    } finally {
      if (mounted && token == _loadToken) {
        setState(() => _loadingMore = false);
      }
    }
  }

  void _toggleSelect(AssetEntity asset) {
    setState(() {
      final idx = _selected.indexWhere((e) => e.id == asset.id);
      if (idx != -1) {
        _selected.removeAt(idx);
      } else if (_selected.length < widget.maxSelection) {
        _selected.add(asset);
      } else {
        showAppSnackBar(context, '最多只能选择 ${widget.maxSelection} 张图片');
      }
    });
  }

  Future<void> _openPreview(List<AssetEntity> list, int initialIndex) async {
    if (list.isEmpty) return;
    final confirmed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _PickerPreviewPage(
          assets: list,
          initialIndex: initialIndex.clamp(0, list.length - 1),
          selected: _selected,
          maxSelection: widget.maxSelection,
          onToggle: _toggleSelect,
        ),
      ),
    );
    if (!mounted) return;
    setState(() {});
    if (confirmed == true && _selected.isNotEmpty) {
      Navigator.of(context).pop(List<AssetEntity>.from(_selected));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final width = MediaQuery.sizeOf(context).width;
    final crossAxisCount = width >= 1000
        ? 6
        : width >= 680
            ? 5
            : 4;

    return Scaffold(
      backgroundColor: scheme.surface,
      body: SafeArea(
        child: Column(
          children: [
            // 顶部居中「最近照片 ⌄」相册切换栏
            Container(
              height: 52,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              decoration: BoxDecoration(
                color: scheme.surface,
                border: Border(
                  bottom: BorderSide(
                    color: scheme.outlineVariant.withValues(alpha: 0.4),
                  ),
                ),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: IconButton(
                      tooltip: '关闭',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ),
                  InkWell(
                    borderRadius: BorderRadius.circular(99),
                    onTap: () => setState(
                      () => _albumDropdownOpen = !_albumDropdownOpen,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 7,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 168),
                            child: Text(
                              _activeAlbumName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                          const SizedBox(width: 2),
                          AnimatedRotation(
                            turns: _albumDropdownOpen ? 0.5 : 0.0,
                            duration: const Duration(milliseconds: 180),
                            child: const Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 22,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Stack(
                key: _gridViewportKey,
                children: [
                  _loadingAlbum
                      ? const Center(child: CircularProgressIndicator())
                      : _assets.isEmpty
                          ? Center(
                              child: Text(
                                '该相册暂无图片',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyMedium
                                    ?.copyWith(color: scheme.onSurfaceVariant),
                              ),
                            )
                          : RawGestureDetector(
                              gestures: {
                                LongPressGestureRecognizer:
                                    GestureRecognizerFactoryWithHandlers<
                                        LongPressGestureRecognizer>(
                                  () => LongPressGestureRecognizer(
                                    duration: const Duration(milliseconds: 240),
                                  ),
                                  (instance) {
                                    instance
                                      ..onLongPressStart = _onLongPressStart
                                      ..onLongPressMoveUpdate =
                                          _onLongPressMoveUpdate
                                      ..onLongPressEnd = (_) {
                                        _finishDragSelect();
                                      }
                                      ..onLongPressCancel = _finishDragSelect;
                                  },
                                ),
                              },
                              child: GridView.builder(
                                controller: _scrollController,
                                padding: const EdgeInsets.all(2),
                                gridDelegate:
                                    SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: crossAxisCount,
                                  crossAxisSpacing: 2,
                                  mainAxisSpacing: 2,
                                ),
                                itemCount: _assets.length +
                                    (_loadingMore ? crossAxisCount : 0),
                                itemBuilder: (context, index) {
                                  if (index >= _assets.length) {
                                    return ColoredBox(
                                      color: scheme.surfaceContainer,
                                    );
                                  }
                                  final asset = _assets[index];
                                  final selIdx = _selected
                                      .indexWhere((e) => e.id == asset.id);
                                  final isSelected = selIdx != -1;
                                  return DragSelectTileTracker(
                                    registry: _dragRegistry,
                                    index: index,
                                    child: _PickerGridCell(
                                      asset: asset,
                                      selectedNumber:
                                          isSelected ? selIdx + 1 : null,
                                      onTapImage: () =>
                                          _openPreview(_assets, index),
                                      onTapCheckbox: () => _toggleSelect(asset),
                                    ),
                                  );
                                },
                              ),
                            ),
                  if (_albumDropdownOpen) ...[
                    Positioned.fill(
                      child: GestureDetector(
                        onTap: () =>
                            setState(() => _albumDropdownOpen = false),
                        child: ColoredBox(
                          color: Colors.black.withValues(alpha: 0.45),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: MediaQuery.sizeOf(context).height * 0.60,
                        ),
                        child: Material(
                          color: scheme.surfaceContainerHigh,
                          elevation: 8,
                          borderRadius: const BorderRadius.vertical(
                            bottom: Radius.circular(20),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_hasVirtualAlbums)
                                Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(16, 12, 16, 6),
                                  child: SizedBox(
                                    width: double.infinity,
                                    child: SegmentedButton<_PickerSourceMode>(
                                      showSelectedIcon: false,
                                      segments: const [
                                        ButtonSegment(
                                          value: _PickerSourceMode.folder,
                                          icon: Icon(
                                            Icons.folder_outlined,
                                            size: 16,
                                          ),
                                          label: Text('文件夹'),
                                        ),
                                        ButtonSegment(
                                          value: _PickerSourceMode.virtualAlbum,
                                          icon: Icon(
                                            Icons.collections_outlined,
                                            size: 16,
                                          ),
                                          label: Text('虚拟相册'),
                                        ),
                                      ],
                                      selected: {_sourceMode},
                                      onSelectionChanged: (next) =>
                                          _switchSourceMode(next.first),
                                    ),
                                  ),
                                ),
                              Flexible(
                                child: _sourceMode ==
                                        _PickerSourceMode.virtualAlbum
                                    ? ListView.separated(
                                        shrinkWrap: true,
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 8,
                                        ),
                                        itemCount: widget.virtualAlbums.length,
                                        separatorBuilder: (_, _) => Divider(
                                          height: 1,
                                          indent: 72,
                                          color: scheme.outlineVariant
                                              .withValues(alpha: 0.35),
                                        ),
                                        itemBuilder: (context, idx) {
                                          final info =
                                              widget.virtualAlbums[idx];
                                          final active =
                                              _currentVirtualAlbum?.id ==
                                                  info.id;
                                          return _buildDropdownAlbumRow(
                                            context: context,
                                            name: info.name,
                                            count: info.count,
                                            coverId: info.coverId,
                                            active: active,
                                            fallbackIcon: info.isSystem
                                                ? Icons.auto_awesome_outlined
                                                : Icons.folder_special_outlined,
                                            onTap: () =>
                                                _switchVirtualAlbum(info),
                                          );
                                        },
                                      )
                                    : ListView.separated(
                                        shrinkWrap: true,
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 8,
                                        ),
                                        itemCount: widget.albums.length,
                                        separatorBuilder: (_, _) => Divider(
                                          height: 1,
                                          indent: 72,
                                          color: scheme.outlineVariant
                                              .withValues(alpha: 0.35),
                                        ),
                                        itemBuilder: (context, idx) {
                                          final info = widget.albums[idx];
                                          final active = info.entity.id ==
                                                  _currentAlbum.entity.id &&
                                              _currentVirtualAlbum == null;
                                          return _buildDropdownAlbumRow(
                                            context: context,
                                            name: info.name,
                                            count: info.count,
                                            coverId: info.coverId,
                                            active: active,
                                            fallbackIcon: Icons.photo_outlined,
                                            onTap: () => _switchAlbum(info),
                                          );
                                        },
                                      ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            // 底部栏：预览 + 确定
            Container(
              height: 58,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: scheme.surface,
                border: Border(
                  top: BorderSide(
                    color: scheme.outlineVariant.withValues(alpha: 0.4),
                  ),
                ),
              ),
              child: Row(
                children: [
                  TextButton(
                    onPressed: _selected.isEmpty
                        ? null
                        : () => _openPreview(
                              List<AssetEntity>.from(_selected),
                              0,
                            ),
                    child: Text(
                      _selected.isEmpty ? '预览' : '预览 (${_selected.length})',
                    ),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: _selected.isEmpty
                        ? null
                        : () => Navigator.of(context).pop(
                              List<AssetEntity>.from(_selected),
                            ),
                    child: Text(
                      '确定 (${_selected.length}/${widget.maxSelection})',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
  Widget _buildDropdownAlbumRow({
    required BuildContext context,
    required String name,
    required int count,
    required String? coverId,
    required bool active,
    required IconData fallbackIcon,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      leading: SizedBox(
        width: 48,
        height: 48,
        child: (coverId != null && coverId.isNotEmpty)
            ? AssetThumbnail(
                mediaStoreId: coverId,
                size: 160,
                borderRadius: BorderRadius.circular(8),
              )
            : DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(fallbackIcon, size: 20),
              ),
      ),
      title: RichText(
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        text: TextSpan(
          style: Theme.of(context).textTheme.bodyLarge,
          children: [
            TextSpan(
              text: name,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            TextSpan(
              text: '  ($count)',
              style: TextStyle(
                fontSize: 13,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      trailing: active ? Icon(Icons.check_rounded, color: scheme.primary) : null,
      onTap: onTap,
    );
  }
}

class _PickerGridCell extends StatelessWidget {
  const _PickerGridCell({
    required this.asset,
    required this.selectedNumber,
    required this.onTapImage,
    required this.onTapCheckbox,
  });

  final AssetEntity asset;
  final int? selectedNumber;
  final VoidCallback onTapImage;
  final VoidCallback onTapCheckbox;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isSelected = selectedNumber != null;

    return GestureDetector(
      onTap: onTapImage,
      child: Stack(
        fit: StackFit.expand,
        children: [
          AssetThumbnail(
            mediaStoreId: asset.id,
            size: 240,
          ),
          if (isSelected)
            ColoredBox(color: Colors.black.withValues(alpha: 0.28)),
          Positioned(
            top: 0,
            right: 0,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTapCheckbox,
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  width: 24,
                  height: 24,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isSelected
                        ? scheme.primary
                        : Colors.black.withValues(alpha: 0.36),
                    border: Border.all(
                      color: isSelected
                          ? scheme.primary
                          : Colors.white.withValues(alpha: 0.9),
                      width: 1.8,
                    ),
                  ),
                  child: isSelected
                      ? Text(
                          '$selectedNumber',
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        )
                      : null,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PickerPreviewPage extends StatefulWidget {
  const _PickerPreviewPage({
    required this.assets,
    required this.initialIndex,
    required this.selected,
    required this.maxSelection,
    required this.onToggle,
  });

  final List<AssetEntity> assets;
  final int initialIndex;
  final List<AssetEntity> selected;
  final int maxSelection;
  final ValueChanged<AssetEntity> onToggle;

  @override
  State<_PickerPreviewPage> createState() => _PickerPreviewPageState();
}

class _PickerPreviewPageState extends State<_PickerPreviewPage> {
  late final PageController _controller =
      PageController(initialPage: widget.initialIndex);
  late int _currentIndex = widget.initialIndex;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final currentAsset = widget.assets[_currentIndex];
    final selIdx = widget.selected.indexWhere((e) => e.id == currentAsset.id);
    final isSelected = selIdx != -1;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          PageView.builder(
            controller: _controller,
            itemCount: widget.assets.length,
            onPageChanged: (idx) => setState(() => _currentIndex = idx),
            itemBuilder: (context, idx) {
              return InteractiveViewer(
                minScale: 1.0,
                maxScale: 4.0,
                child: Center(
                  child: AssetThumbnail(
                    mediaStoreId: widget.assets[idx].id,
                    size: 1280,
                    fit: BoxFit.contain,
                  ),
                ),
              );
            },
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(false),
                      icon: const Icon(
                        Icons.arrow_back_rounded,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      '${_currentIndex + 1}/${widget.assets.length}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    InkWell(
                      borderRadius: BorderRadius.circular(99),
                      onTap: () {
                        widget.onToggle(currentAsset);
                        setState(() {});
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 24,
                              height: 24,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: isSelected
                                    ? scheme.primary
                                    : Colors.black.withValues(alpha: 0.4),
                                border: Border.all(
                                  color: isSelected
                                      ? scheme.primary
                                      : Colors.white,
                                  width: 1.8,
                                ),
                              ),
                              child: isSelected
                                  ? Text(
                                      '${selIdx + 1}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: scheme.onPrimary,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    )
                                  : null,
                            ),
                            const SizedBox(width: 6),
                            const Text(
                              '选择',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 13.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    FilledButton(
                      onPressed: widget.selected.isEmpty
                          ? null
                          : () => Navigator.of(context).pop(true),
                      child: Text(
                        '确定 (${widget.selected.length}/${widget.maxSelection})',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
