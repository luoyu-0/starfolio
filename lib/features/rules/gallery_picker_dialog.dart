import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../shared/widgets/asset_thumbnail.dart';

/// 基于 photo_manager 的分页相册选择器（支持 3000+ 大相册滚动懒加载）。
Future<List<AssetEntity>> showGalleryAssetPicker({
  required BuildContext context,
  required int maxSelection,
  String title = '选择图片',
}) async {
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
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('未获得相册权限，无法选择图片')),
      );
    }
    return const [];
  }

  final paths = await PhotoManager.getAssetPathList(
    type: RequestType.image,
    hasAll: true,
  );
  if (paths.isEmpty) return const [];
  final recent = paths.firstWhere((e) => e.isAll, orElse: () => paths.first);
  final total = await recent.assetCountAsync;
  final firstPage = await recent.getAssetListPaged(page: 0, size: 120);
  if (!context.mounted) return const [];

  final picked = await showModalBottomSheet<List<AssetEntity>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => _GalleryPickerSheet(
      title: title,
      album: recent,
      totalCount: total,
      initialAssets: firstPage,
      maxSelection: maxSelection,
    ),
  );
  return picked ?? const [];
}

class _GalleryPickerSheet extends StatefulWidget {
  const _GalleryPickerSheet({
    required this.title,
    required this.album,
    required this.totalCount,
    required this.initialAssets,
    required this.maxSelection,
  });

  final String title;
  final AssetPathEntity album;
  final int totalCount;
  final List<AssetEntity> initialAssets;
  final int maxSelection;

  @override
  State<_GalleryPickerSheet> createState() => _GalleryPickerSheetState();
}

class _GalleryPickerSheetState extends State<_GalleryPickerSheet> {
  static const int _pageSize = 120;
  final List<AssetEntity> _selected = [];
  late final List<AssetEntity> _assets = List.from(widget.initialAssets);
  final ScrollController _scrollController = ScrollController();
  int _nextPage = 1;
  bool _loadingMore = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_loadingMore || _assets.length >= widget.totalCount) return;
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 360) {
      _loadNextPage();
    }
  }

  Future<void> _loadNextPage() async {
    setState(() => _loadingMore = true);
    try {
      final pageItems = await widget.album.getAssetListPaged(
        page: _nextPage,
        size: _pageSize,
      );
      if (!mounted) return;
      setState(() {
        _assets.addAll(pageItems);
        _nextPage++;
      });
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final height = MediaQuery.sizeOf(context).height * 0.76;
    return SafeArea(
      child: SizedBox(
        height: height,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ),
                  FilledButton(
                    onPressed: _selected.isEmpty
                        ? null
                        : () => Navigator.of(context).pop(_selected),
                    child: Text(
                      '确定 (${_selected.length}/${widget.maxSelection})',
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: GridView.builder(
                controller: _scrollController,
                padding: const EdgeInsets.all(8),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 4,
                  crossAxisSpacing: 4,
                  mainAxisSpacing: 4,
                ),
                itemCount: _assets.length + (_loadingMore ? 4 : 0),
                itemBuilder: (context, index) {
                  if (index >= _assets.length) {
                    return DecoratedBox(
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                    );
                  }
                  final asset = _assets[index];
                  final selectedIndex =
                      _selected.indexWhere((e) => e.id == asset.id);
                  final isSelected = selectedIndex != -1;
                  return InkWell(
                    onTap: () {
                      setState(() {
                        if (isSelected) {
                          _selected.removeAt(selectedIndex);
                        } else if (_selected.length < widget.maxSelection) {
                          _selected.add(asset);
                        }
                      });
                    },
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        AssetThumbnail(
                          mediaStoreId: asset.id,
                          size: 200,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        if (isSelected)
                          Positioned(
                            top: 4,
                            right: 4,
                            child: CircleAvatar(
                              radius: 11,
                              backgroundColor: scheme.primary,
                              child: Text(
                                '${selectedIndex + 1}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
