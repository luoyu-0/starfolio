import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../app/providers.dart';
import '../../core/constants/system_categories.dart';
import '../../core/utils/formatters.dart';
import '../../data/models/domain_models.dart';
import '../../data/services/external_picker_service.dart';
import '../../shared/widgets/app_toast.dart';
import '../../shared/widgets/asset_thumbnail.dart';
import '../../shared/widgets/drag_select_auto_scroller.dart';
import '../../shared/widgets/liquid_glass.dart';
import '../../shared/widgets/photo_selection_badge.dart';
enum _ExtPickerSourceMode { virtualAlbum, folder }

class _ExtSelectableItem {
  const _ExtSelectableItem({
    required this.mediaStoreId,
    required this.mimeType,
    required this.isVideo,
    required this.displayName,
    this.durationMs = 0,
  });

  final String mediaStoreId;
  final String mimeType;
  final bool isVideo;
  final String displayName;
  final int durationMs;
}

class _ExtVirtualAlbum {
  const _ExtVirtualAlbum({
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

class _ExtFolderAlbum {
  const _ExtFolderAlbum({
    required this.entity,
    required this.name,
    required this.count,
    required this.coverId,
  });

  final AssetPathEntity entity;
  final String name;
  final int count;
  final String? coverId;
}

/// 面向外部 App（`ACTION_PICK` / `ACTION_GET_CONTENT`）的星匣选图器：
/// - 优先展示「虚拟相册」（AI 分类与全部照片）并支持离线 FTS5 搜图（搜角色/标题/OCR）；
/// - 兼容切换到「系统文件夹」浏览手机原生目录（避免未索引照片漏选）；
/// - 支持单选与多选（上限 50 项），确定后经原生通道附带临时读权限回传 URI。
class ExternalMediaPickerPage extends ConsumerStatefulWidget {
  const ExternalMediaPickerPage({
    super.key,
    required this.request,
  });

  final ExternalPickerRequest request;

  @override
  ConsumerState<ExternalMediaPickerPage> createState() =>
      _ExternalMediaPickerPageState();
}

class _ExternalMediaPickerPageState
    extends ConsumerState<ExternalMediaPickerPage>
    with TickerProviderStateMixin {
  static const int _maxMultiSelection = 50;
  static const int _pageSize = 120;

  final ScrollController _scrollCtrl = ScrollController();
  final GlobalKey _gridViewportKey = GlobalKey();
  final DragSelectItemRegistry _dragRegistry = DragSelectItemRegistry();
  late final DragSelectAutoScroller _dragAutoScroller;
  bool _isDragSelecting = false;
  bool _dragSelectValue = true;
  int _dragStartIdx = -1;
  int _dragLastIdx = -1;
  List<_ExtSelectableItem> _dragBaseSelected = const [];
  bool _dragLimitNotified = false;
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  Timer? _searchDebounce;

  _ExtPickerSourceMode _sourceMode = _ExtPickerSourceMode.virtualAlbum;
  List<_ExtVirtualAlbum> _virtualAlbums = const [];
  List<_ExtFolderAlbum> _folderAlbums = const [];
  _ExtVirtualAlbum? _activeVirtual;
  _ExtFolderAlbum? _activeFolder;

  List<_ExtSelectableItem> _items = const [];
  List<String> _folderMediaIds = const [];
  final List<_ExtSelectableItem> _selected = [];

  bool _loading = true;
  bool _loadingMore = false;
  bool _dropdownOpen = false;
  bool _searchOpen = false;
  bool _submitting = false;
  int _nextPage = 0;
  int _loadToken = 0;

  int get _maxSelection =>
      widget.request.allowMultiple ? _maxMultiSelection : 1;

  String get _activeAlbumTitle {
    if (_searchOpen && _searchCtrl.text.trim().isNotEmpty) {
      return '搜索结果';
    }
    if (_sourceMode == _ExtPickerSourceMode.virtualAlbum) {
      return _activeVirtual?.name ?? '星匣相册';
    }
    return _activeFolder?.name ?? '最近照片';
  }

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    _dragAutoScroller = DragSelectAutoScroller(
      vsync: this,
      scrollController: _scrollCtrl,
      viewportKey: _gridViewportKey,
      onAutoScrollStep: (globalPos) {
        if (!_isDragSelecting || _dragStartIdx < 0) return;
        _updateDragSelectionAt(globalPos, fromAutoScroll: true);
      },
    );
    _bootstrap();
  }

  @override
  void dispose() {
    _dragAutoScroller.dispose();
    _dragRegistry.clear();
    _searchDebounce?.cancel();
    _scrollCtrl.dispose();
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _onLongPressStart(LongPressStartDetails details) {
    if (!widget.request.allowMultiple) return;
    final hitIdx = _dragRegistry.hitTestIndex(details.globalPosition);
    if (hitIdx < 0 || hitIdx >= _items.length) return;
    final item = _items[hitIdx];
    final alreadySelected =
        _selected.any((e) => e.mediaStoreId == item.mediaStoreId);
    if (!alreadySelected && _selected.length >= _maxSelection) {
      showAppSnackBar(context, '单次最多选择 $_maxSelection 项');
      return;
    }
    _dragRegistry.triggerSelectionHaptic(minInterval: Duration.zero);
    _dragBaseSelected = List<_ExtSelectableItem>.from(_selected);
    _dragStartIdx = hitIdx;
    _dragLastIdx = hitIdx;
    _dragSelectValue = !alreadySelected;
    _dragLimitNotified = false;
    _isDragSelecting = true;
    _dragAutoScroller.updatePointer(details.globalPosition);
    setState(() {
      if (_dragSelectValue) {
        if (!_selected.any((e) => e.mediaStoreId == item.mediaStoreId) &&
            _selected.length < _maxSelection) {
          _selected.add(item);
        }
      } else {
        _selected.removeWhere((e) => e.mediaStoreId == item.mediaStoreId);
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
    if (_items.isEmpty || _dragStartIdx < 0) return;
    final hitIdx = _dragRegistry.hitTestIndex(
      globalPosition,
      allowNearestFallback: true,
    );
    if (hitIdx < 0 || hitIdx >= _items.length || hitIdx == _dragLastIdx) {
      return;
    }
    _dragLastIdx = hitIdx;
    if (!fromAutoScroll || (hitIdx % 2 == 0)) {
      _dragRegistry.triggerSelectionHaptic();
    }
    final lo = (_dragStartIdx < hitIdx ? _dragStartIdx : hitIdx)
        .clamp(0, _items.length - 1);
    final hi = (_dragStartIdx < hitIdx ? hitIdx : _dragStartIdx)
        .clamp(lo, _items.length - 1);
    final next = List<_ExtSelectableItem>.from(_dragBaseSelected);
    var hitLimit = false;
    for (var i = lo; i <= hi; i++) {
      final candidate = _items[i];
      final existingIdx =
          next.indexWhere((e) => e.mediaStoreId == candidate.mediaStoreId);
      if (_dragSelectValue) {
        if (existingIdx == -1) {
          if (next.length < _maxSelection) {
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
      showAppSnackBar(context, '单次最多选择 $_maxSelection 项');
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

  bool _matchesRequestFilter(PhotoWithClassification p) {
    if (p.isTrashed || p.privacyFlag) return false;
    if (p.status == PhotoStatus.sensitive ||
        p.status == PhotoStatus.excluded ||
        p.status == PhotoStatus.missing) {
      return false;
    }
    if (p.isVideo) return widget.request.acceptVideos;
    return widget.request.acceptImages;
  }

  _ExtSelectableItem _fromPhoto(PhotoWithClassification p) {
    return _ExtSelectableItem(
      mediaStoreId: p.mediaStoreId,
      mimeType: p.mimeType,
      isVideo: p.isVideo,
      displayName: p.displayTitle,
      durationMs: p.durationMs,
    );
  }

  _ExtSelectableItem _fromAsset(AssetEntity asset) {
    final isVideo = asset.type == AssetType.video;
    final mime = (asset.mimeType?.trim().isNotEmpty == true)
        ? asset.mimeType!.trim()
        : (isVideo ? 'video/*' : 'image/*');
    return _ExtSelectableItem(
      mediaStoreId: asset.id,
      mimeType: mime,
      isVideo: isVideo,
      displayName: asset.title?.trim() ?? asset.id,
      durationMs: asset.duration * 1000,
    );
  }

  Future<void> _bootstrap() async {
    final db = ref.read(appDatabaseProvider);
    final virtuals = <_ExtVirtualAlbum>[];

    try {
      if (widget.request.acceptImages) {
        final allImages = (await db.getAllIndexedPhotos())
            .where(_matchesRequestFilter)
            .toList(growable: false);
        if (allImages.isNotEmpty) {
          virtuals.add(
            _ExtVirtualAlbum(
              id: SystemCategories.allPhotos,
              name: SystemCategories.allPhotosName,
              count: allImages.length,
              coverId: allImages.first.mediaStoreId,
              isSystem: true,
            ),
          );
        }
      }

      final favorites = (await db.getFavoritePhotos())
          .where(_matchesRequestFilter)
          .toList(growable: false);
      if (favorites.isNotEmpty) {
        virtuals.add(
          _ExtVirtualAlbum(
            id: SystemCategories.favorites,
            name: SystemCategories.favoritesName,
            count: favorites.length,
            coverId: favorites.first.mediaStoreId,
            isSystem: true,
          ),
        );
      }

      if (widget.request.acceptImages) {
        final summaries =
            await db.getCategorySummaries(includeSystem: true);
        for (final s in summaries) {
          if (s.category.id == SystemCategories.excluded ||
              s.category.id == SystemCategories.duplicates ||
              s.photoCount <= 0) {
            continue;
          }
          virtuals.add(
            _ExtVirtualAlbum(
              id: s.category.id,
              name: s.category.name,
              count: s.photoCount,
              coverId: s.coverMediaStoreId,
              isSystem: s.category.isSystem,
            ),
          );
        }
      }

      if (widget.request.acceptVideos) {
        final videos = (await db.getVideoPhotos())
            .where(_matchesRequestFilter)
            .toList(growable: false);
        if (videos.isNotEmpty) {
          virtuals.add(
            _ExtVirtualAlbum(
              id: SystemCategories.videos,
              name: SystemCategories.videosName,
              count: videos.length,
              coverId: videos.first.mediaStoreId,
              isSystem: true,
            ),
          );
        }
      }
    } catch (_) {
      virtuals.clear();
    }

    if (!mounted) return;
    _virtualAlbums = virtuals;

    if (virtuals.isNotEmpty) {
      _sourceMode = _ExtPickerSourceMode.virtualAlbum;
      await _selectVirtualAlbum(virtuals.first);
    } else {
      _sourceMode = _ExtPickerSourceMode.folder;
      await _ensureFolderAlbumsLoaded();
      if (_folderAlbums.isNotEmpty && mounted) {
        await _selectFolderAlbum(_folderAlbums.first);
      } else if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _ensureFolderAlbumsLoaded() async {
    if (_folderAlbums.isNotEmpty) return;
    try {
      final requestType =
          (widget.request.acceptImages && widget.request.acceptVideos)
              ? RequestType.common
              : (widget.request.acceptVideos
                  ? RequestType.video
                  : RequestType.image);
      final permission = await PhotoManager.requestPermissionExtend(
        requestOption: PermissionRequestOption(
          androidPermission: AndroidPermission(
            type: requestType,
            mediaLocation: false,
          ),
        ),
      );
      if (!permission.hasAccess) return;
      final paths = await PhotoManager.getAssetPathList(
        type: requestType,
        hasAll: true,
        filterOption: FilterOptionGroup(
          orders: const [
            OrderOption(type: OrderOptionType.createDate, asc: false),
            OrderOption(type: OrderOptionType.updateDate, asc: false),
          ],
        ),
      );
      final infos = <_ExtFolderAlbum>[];
      for (final p in paths) {
        final count = await p.assetCountAsync;
        if (count <= 0) continue;
        String? coverId;
        try {
          final first = await p.getAssetListPaged(page: 0, size: 1);
          if (first.isNotEmpty) coverId = first.first.id;
        } catch (_) {}
        infos.add(
          _ExtFolderAlbum(
            entity: p,
            name: p.isAll ? '最近照片' : p.name,
            count: count,
            coverId: coverId,
          ),
        );
      }
      infos.sort((a, b) {
        if (a.entity.isAll != b.entity.isAll) return a.entity.isAll ? -1 : 1;
        return b.count.compareTo(a.count);
      });
      if (!mounted) return;
      _folderAlbums = infos;
    } catch (_) {}
  }

  Future<void> _selectVirtualAlbum(_ExtVirtualAlbum album) async {
    final token = ++_loadToken;
    setState(() {
      _sourceMode = _ExtPickerSourceMode.virtualAlbum;
      _activeVirtual = album;
      _dropdownOpen = false;
      _loading = true;
      _items = const [];
      _folderMediaIds = const [];
      _nextPage = 0;
    });

    try {
      final db = ref.read(appDatabaseProvider);
      List<PhotoWithClassification> rows;
      if (album.id == SystemCategories.allPhotos) {
        rows = await db.getAllIndexedPhotos();
      } else if (album.id == SystemCategories.favorites) {
        rows = await db.getFavoritePhotos();
      } else if (album.id == SystemCategories.videos) {
        rows = await db.getVideoPhotos();
      } else {
        rows = await db.getPhotosByCategory(album.id);
      }
      if (!mounted || token != _loadToken) return;
      final filtered = rows
          .where(_matchesRequestFilter)
          .map(_fromPhoto)
          .toList(growable: false);
      setState(() {
        _items = filtered;
        _loading = false;
      });
      if (_scrollCtrl.hasClients) _scrollCtrl.jumpTo(0);
    } catch (_) {
      if (!mounted || token != _loadToken) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _selectFolderAlbum(_ExtFolderAlbum album) async {
    final token = ++_loadToken;
    setState(() {
      _sourceMode = _ExtPickerSourceMode.folder;
      _activeFolder = album;
      _dropdownOpen = false;
      _loading = true;
      _items = const [];
      _folderMediaIds = const [];
      _nextPage = 0;
    });

    try {
      final page = await album.entity.getAssetListPaged(page: 0, size: _pageSize);
      if (!mounted || token != _loadToken) return;
      setState(() {
        _items = page.map(_fromAsset).toList(growable: true);
        _folderMediaIds = page.map((e) => e.id).toList(growable: true);
        _nextPage = 1;
        _loading = false;
      });
      if (_scrollCtrl.hasClients) _scrollCtrl.jumpTo(0);
    } catch (_) {
      if (!mounted || token != _loadToken) return;
      setState(() => _loading = false);
    }
  }

  void _onScroll() {
    if (_sourceMode != _ExtPickerSourceMode.folder ||
        _searchOpen ||
        _loading ||
        _loadingMore) {
      return;
    }
    final folder = _activeFolder;
    if (folder == null || _items.length >= folder.count) return;
    if (_scrollCtrl.position.pixels >=
        _scrollCtrl.position.maxScrollExtent - 420) {
      _loadMoreFolderPage();
    }
  }

  Future<void> _loadMoreFolderPage() async {
    final folder = _activeFolder;
    if (folder == null) return;
    final token = _loadToken;
    setState(() => _loadingMore = true);
    try {
      final page = await folder.entity.getAssetListPaged(
        page: _nextPage,
        size: _pageSize,
      );
      if (!mounted || token != _loadToken) return;
      final existing = _folderMediaIds.toSet();
      final nextItems = <_ExtSelectableItem>[];
      for (final asset in page) {
        if (existing.add(asset.id)) {
          nextItems.add(_fromAsset(asset));
          _folderMediaIds.add(asset.id);
        }
      }
      setState(() {
        _items = [..._items, ...nextItems];
        _nextPage++;
      });
    } finally {
      if (mounted && token == _loadToken) {
        setState(() => _loadingMore = false);
      }
    }
  }

  void _onSearchChanged(String raw) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 220), () {
      if (!mounted) return;
      final q = raw.trim();
      if (q.isEmpty) {
        if (_sourceMode == _ExtPickerSourceMode.virtualAlbum &&
            _activeVirtual != null) {
          _selectVirtualAlbum(_activeVirtual!);
        } else if (_activeFolder != null) {
          _selectFolderAlbum(_activeFolder!);
        }
        return;
      }
      _runSearch(q);
    });
  }

  Future<void> _runSearch(String query) async {
    final token = ++_loadToken;
    setState(() => _loading = true);
    try {
      final rows = await ref.read(appDatabaseProvider).searchPhotos(query);
      if (!mounted || token != _loadToken) return;
      final filtered = rows
          .where(_matchesRequestFilter)
          .map(_fromPhoto)
          .toList(growable: false);
      setState(() {
        _items = filtered;
        _loading = false;
      });
      if (_scrollCtrl.hasClients) _scrollCtrl.jumpTo(0);
    } catch (_) {
      if (!mounted || token != _loadToken) return;
      setState(() => _loading = false);
    }
  }

  void _toggleSelect(_ExtSelectableItem item) {
    setState(() {
      final idx =
          _selected.indexWhere((e) => e.mediaStoreId == item.mediaStoreId);
      if (idx >= 0) {
        _selected.removeAt(idx);
        return;
      }
      if (!widget.request.allowMultiple) {
        _selected
          ..clear()
          ..add(item);
        return;
      }
      if (_selected.length >= _maxSelection) {
        showAppSnackBar(context, '最多只能选择 $_maxSelection 项');
        return;
      }
      _selected.add(item);
    });
  }

  Future<void> _confirmPick() async {
    if (_selected.isEmpty || _submitting) return;
    setState(() => _submitting = true);
    try {
      final ok = await ref.read(externalPickerServiceProvider).completePick(
            [
              for (final item in _selected)
                (
                  mediaStoreId: item.mediaStoreId,
                  mimeType: item.mimeType,
                  isVideo: item.isVideo,
                ),
            ],
          );
      if (!mounted) return;
      if (!ok) {
        showAppSnackBar(context, '回传所选文件失败，请重试');
        setState(() => _submitting = false);
      }
    } catch (_) {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _cancelPick() async {
    await ref.read(externalPickerServiceProvider).cancelPick();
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

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_dropdownOpen) {
          setState(() => _dropdownOpen = false);
          return;
        }
        if (_searchOpen) {
          setState(() {
            _searchOpen = false;
            _searchCtrl.clear();
          });
          if (_sourceMode == _ExtPickerSourceMode.virtualAlbum &&
              _activeVirtual != null) {
            _selectVirtualAlbum(_activeVirtual!);
          } else if (_activeFolder != null) {
            _selectFolderAlbum(_activeFolder!);
          }
          return;
        }
        _cancelPick();
      },
      child: LiquidGlassBackground(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: SafeArea(
            child: Column(
              children: [
                // 顶栏：关闭 + 相册切换下拉 / 搜索输入框
                Container(
                  height: 54,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    color: scheme.surface.withValues(alpha: 0.72),
                    border: Border(
                      bottom: BorderSide(
                        color: scheme.outlineVariant.withValues(alpha: 0.35),
                      ),
                    ),
                  ),
                  child: _searchOpen
                      ? Row(
                          children: [
                            IconButton(
                              tooltip: '退出搜索',
                              onPressed: () {
                                setState(() {
                                  _searchOpen = false;
                                  _searchCtrl.clear();
                                });
                                if (_sourceMode ==
                                        _ExtPickerSourceMode.virtualAlbum &&
                                    _activeVirtual != null) {
                                  _selectVirtualAlbum(_activeVirtual!);
                                } else if (_activeFolder != null) {
                                  _selectFolderAlbum(_activeFolder!);
                                }
                              },
                              icon: const Icon(Icons.arrow_back_rounded),
                            ),
                            Expanded(
                              child: TextField(
                                controller: _searchCtrl,
                                focusNode: _searchFocus,
                                onChanged: _onSearchChanged,
                                textInputAction: TextInputAction.search,
                                decoration: const InputDecoration(
                                  hintText: '搜索角色、AI 标题、标签或文字…',
                                  border: InputBorder.none,
                                  isDense: true,
                                ),
                              ),
                            ),
                            if (_searchCtrl.text.isNotEmpty)
                              IconButton(
                                tooltip: '清空',
                                onPressed: () {
                                  _searchCtrl.clear();
                                  _onSearchChanged('');
                                  setState(() {});
                                },
                                icon: const Icon(Icons.clear_rounded, size: 18),
                              ),
                          ],
                        )
                      : Stack(
                          alignment: Alignment.center,
                          children: [
                            Align(
                              alignment: Alignment.centerLeft,
                              child: IconButton(
                                tooltip: '取消',
                                onPressed: _cancelPick,
                                icon: const Icon(Icons.close_rounded),
                              ),
                            ),
                            InkWell(
                              borderRadius: BorderRadius.circular(99),
                              onTap: () async {
                                if (!_dropdownOpen &&
                                    _sourceMode ==
                                        _ExtPickerSourceMode.folder) {
                                  await _ensureFolderAlbumsLoaded();
                                }
                                if (!mounted) return;
                                setState(
                                  () => _dropdownOpen = !_dropdownOpen,
                                );
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 7,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    ConstrainedBox(
                                      constraints:
                                          const BoxConstraints(maxWidth: 168),
                                      child: Text(
                                        _activeAlbumTitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium
                                            ?.copyWith(
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                    ),
                                    const SizedBox(width: 2),
                                    AnimatedRotation(
                                      turns: _dropdownOpen ? 0.5 : 0.0,
                                      duration:
                                          const Duration(milliseconds: 180),
                                      child: const Icon(
                                        Icons.keyboard_arrow_down_rounded,
                                        size: 22,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            Align(
                              alignment: Alignment.centerRight,
                              child: IconButton(
                                tooltip: '搜索',
                                onPressed: () {
                                  setState(() {
                                    _dropdownOpen = false;
                                    _searchOpen = true;
                                  });
                                  WidgetsBinding.instance.addPostFrameCallback(
                                    (_) => _searchFocus.requestFocus(),
                                  );
                                },
                                icon: const Icon(Icons.search_rounded),
                              ),
                            ),
                          ],
                        ),
                ),

                // 主网格 + 下拉面板
                Expanded(
                  child: Stack(
                    key: _gridViewportKey,
                    children: [
                      _loading
                          ? const Center(child: CircularProgressIndicator())
                          : _items.isEmpty
                              ? Center(
                                  child: Text(
                                    _searchOpen
                                        ? '未找到匹配的图片或视频'
                                        : '当前相册暂无可用媒体',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                        ),
                                  ),
                                )
                              : RawGestureDetector(
                                  gestures: widget.request.allowMultiple
                                      ? {
                                          LongPressGestureRecognizer:
                                              GestureRecognizerFactoryWithHandlers<
                                                  LongPressGestureRecognizer>(
                                            () => LongPressGestureRecognizer(
                                              duration: const Duration(
                                                milliseconds: 240,
                                              ),
                                            ),
                                            (instance) {
                                              instance
                                                ..onLongPressStart =
                                                    _onLongPressStart
                                                ..onLongPressMoveUpdate =
                                                    _onLongPressMoveUpdate
                                                ..onLongPressEnd = (_) {
                                                  _finishDragSelect();
                                                }
                                                ..onLongPressCancel =
                                                    _finishDragSelect;
                                            },
                                          ),
                                        }
                                      : const {},
                                  child: GridView.builder(
                                    controller: _scrollCtrl,
                                    padding: const EdgeInsets.all(2),
                                    gridDelegate:
                                        SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: crossAxisCount,
                                      crossAxisSpacing: 2,
                                      mainAxisSpacing: 2,
                                    ),
                                    itemCount: _items.length +
                                        (_loadingMore ? crossAxisCount : 0),
                                    itemBuilder: (context, index) {
                                      if (index >= _items.length) {
                                        return ColoredBox(
                                          color: scheme.surfaceContainer,
                                        );
                                      }
                                      final item = _items[index];
                                      final selIdx = _selected.indexWhere(
                                        (e) =>
                                            e.mediaStoreId == item.mediaStoreId,
                                      );
                                      final selectedNumber =
                                          selIdx >= 0 ? selIdx + 1 : null;
                                      return DragSelectTileTracker(
                                        registry: _dragRegistry,
                                        index: index,
                                        child: GestureDetector(
                                          onTap: () => _toggleSelect(item),
                                          child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          AssetThumbnail(
                                            mediaStoreId: item.mediaStoreId,
                                            size: 280,
                                            fit: BoxFit.cover,
                                          ),
                                          if (selectedNumber != null)
                                            ColoredBox(
                                              color: Colors.black
                                                  .withValues(alpha: 0.28),
                                            ),
                                          Positioned(
                                            top: 5,
                                            right: 5,
                                            child: (widget
                                                        .request.allowMultiple &&
                                                    selectedNumber != null)
                                                ? Container(
                                                    width: 22,
                                                    height: 22,
                                                    alignment: Alignment.center,
                                                    decoration: BoxDecoration(
                                                      color: Theme.of(context)
                                                          .colorScheme
                                                          .primary,
                                                      shape: BoxShape.circle,
                                                      border: Border.all(
                                                        color: Colors.white,
                                                        width: 1.8,
                                                      ),
                                                      boxShadow: [
                                                        BoxShadow(
                                                          color: Colors.black
                                                              .withValues(
                                                            alpha: 0.24,
                                                          ),
                                                          blurRadius: 4,
                                                          offset: const Offset(
                                                            0,
                                                            1,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                    child: Text(
                                                      '$selectedNumber',
                                                      style: const TextStyle(
                                                        color: Colors.white,
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                      ),
                                                    ),
                                                  )
                                                : PhotoSelectionBadge(
                                                    selected:
                                                        selectedNumber != null,
                                                    size: 22,
                                                  ),
                                          ),
                                          if (item.isVideo)
                                            Positioned(
                                              left: 4,
                                              bottom: 4,
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 5,
                                                  vertical: 2,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: Colors.black
                                                      .withValues(alpha: 0.62),
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                ),
                                                child: Text(
                                                  AppFormatters.formatDurationMs(
                                                    item.durationMs,
                                                  ),
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 9.5,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                      if (_dropdownOpen) ...[
                        Positioned.fill(
                          child: GestureDetector(
                            onTap: () => setState(() => _dropdownOpen = false),
                            child: ColoredBox(
                              color: Colors.black.withValues(alpha: 0.42),
                            ),
                          ),
                        ),
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxHeight:
                                  MediaQuery.sizeOf(context).height * 0.58,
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
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      16,
                                      12,
                                      16,
                                      6,
                                    ),
                                    child: SizedBox(
                                      width: double.infinity,
                                      child: SegmentedButton<
                                          _ExtPickerSourceMode>(
                                        showSelectedIcon: false,
                                        segments: const [
                                          ButtonSegment(
                                            value: _ExtPickerSourceMode
                                                .virtualAlbum,
                                            icon: Icon(
                                              Icons.collections_outlined,
                                              size: 16,
                                            ),
                                            label: Text('虚拟相册'),
                                          ),
                                          ButtonSegment(
                                            value: _ExtPickerSourceMode.folder,
                                            icon: Icon(
                                              Icons.folder_outlined,
                                              size: 16,
                                            ),
                                            label: Text('系统文件夹'),
                                          ),
                                        ],
                                        selected: {_sourceMode},
                                        onSelectionChanged: (next) async {
                                          final mode = next.first;
                                          if (mode ==
                                              _ExtPickerSourceMode.folder) {
                                            await _ensureFolderAlbumsLoaded();
                                          }
                                          if (!mounted) return;
                                          setState(() => _sourceMode = mode);
                                        },
                                      ),
                                    ),
                                  ),
                                  Flexible(
                                    child: _sourceMode ==
                                            _ExtPickerSourceMode.virtualAlbum
                                        ? (_virtualAlbums.isEmpty
                                            ? const Padding(
                                                padding: EdgeInsets.all(24),
                                                child: Text('暂无已索引的虚拟相册，请切换至系统文件夹'),
                                              )
                                            : ListView.separated(
                                                shrinkWrap: true,
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  vertical: 8,
                                                ),
                                                itemCount:
                                                    _virtualAlbums.length,
                                                separatorBuilder: (_, _) =>
                                                    const Divider(
                                                  height: 1,
                                                  indent: 68,
                                                ),
                                                itemBuilder: (ctx, idx) {
                                                  final a = _virtualAlbums[idx];
                                                  return _buildAlbumRow(
                                                    ctx,
                                                    name: a.name,
                                                    count: a.count,
                                                    coverId: a.coverId,
                                                    active:
                                                        _activeVirtual?.id ==
                                                            a.id,
                                                    onTap: () =>
                                                        _selectVirtualAlbum(a),
                                                  );
                                                },
                                              ))
                                        : (_folderAlbums.isEmpty
                                            ? const Padding(
                                                padding: EdgeInsets.all(24),
                                                child: Text('未读取到系统文件夹，请确认相册权限'),
                                              )
                                            : ListView.separated(
                                                shrinkWrap: true,
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  vertical: 8,
                                                ),
                                                itemCount: _folderAlbums.length,
                                                separatorBuilder: (_, _) =>
                                                    const Divider(
                                                  height: 1,
                                                  indent: 68,
                                                ),
                                                itemBuilder: (ctx, idx) {
                                                  final a = _folderAlbums[idx];
                                                  return _buildAlbumRow(
                                                    ctx,
                                                    name: a.name,
                                                    count: a.count,
                                                    coverId: a.coverId,
                                                    active: _activeFolder
                                                            ?.entity.id ==
                                                        a.entity.id,
                                                    onTap: () =>
                                                        _selectFolderAlbum(a),
                                                  );
                                                },
                                              )),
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

                // 底部确认栏
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                  decoration: BoxDecoration(
                    color: scheme.surface.withValues(alpha: 0.85),
                    border: Border(
                      top: BorderSide(
                        color: scheme.outlineVariant.withValues(alpha: 0.35),
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.request.allowMultiple
                              ? '已选 ${_selected.length}/$_maxSelection'
                              : (_selected.isEmpty ? '请选择 1 项' : '已选 1 项'),
                          style:
                              Theme.of(context).textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                        ),
                      ),
                      FilledButton(
                        onPressed: (_selected.isEmpty || _submitting)
                            ? null
                            : _confirmPick,
                        child: Text(
                          _selected.isEmpty
                              ? '确定'
                              : '确定 (${_selected.length})',
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAlbumRow(
    BuildContext context, {
    required String name,
    required int count,
    required String? coverId,
    required bool active,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      onTap: onTap,
      leading: SizedBox(
        width: 44,
        height: 44,
        child: coverId != null && coverId.isNotEmpty
            ? AssetThumbnail(
                mediaStoreId: coverId,
                size: 120,
                borderRadius: BorderRadius.circular(10),
              )
            : Container(
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.photo_outlined, size: 20),
              ),
      ),
      title: Text(
        name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontWeight: active ? FontWeight.w700 : FontWeight.w500),
      ),
      subtitle: Text('$count 项'),
      trailing: active
          ? Icon(Icons.check_rounded, color: scheme.primary)
          : null,
    );
  }
}
