import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../shared/widgets/asset_thumbnail.dart';

/// 基于 photo_manager 的轻量相册选择器弹窗（供 Dry-Run 与参考样图复用，避免额外插件）。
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
  final assets = await recent.getAssetListPaged(page: 0, size: 120);
  if (!context.mounted) return const [];

  final picked = await showModalBottomSheet<List<AssetEntity>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => _GalleryPickerSheet(
      title: title,
      assets: assets,
      maxSelection: maxSelection,
    ),
  );
  return picked ?? const [];
}

class _GalleryPickerSheet extends StatefulWidget {
  const _GalleryPickerSheet({
    required this.title,
    required this.assets,
    required this.maxSelection,
  });

  final String title;
  final List<AssetEntity> assets;
  final int maxSelection;

  @override
  State<_GalleryPickerSheet> createState() => _GalleryPickerSheetState();
}

class _GalleryPickerSheetState extends State<_GalleryPickerSheet> {
  final List<AssetEntity> _selected = [];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final height = MediaQuery.sizeOf(context).height * 0.72;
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
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ),
                  FilledButton(
                    onPressed: _selected.isEmpty
                        ? null
                        : () => Navigator.of(context).pop(_selected),
                    child: Text('确定 (${_selected.length}/${widget.maxSelection})'),
                  ),
                ],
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
                itemCount: widget.assets.length,
                itemBuilder: (context, index) {
                  final asset = widget.assets[index];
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
