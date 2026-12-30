import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../data/models/domain_models.dart';
import '../../shared/widgets/asset_thumbnail.dart';
import '../../shared/widgets/section_card.dart';
import 'photo_detail_page.dart';

class CategoryPhotosPage extends ConsumerStatefulWidget {
  const CategoryPhotosPage({
    super.key,
    required this.categoryId,
    required this.categoryName,
    required this.categoryColor,
    required this.isSystem,
  });

  final String categoryId;
  final String categoryName;
  final Color categoryColor;
  final bool isSystem;

  @override
  ConsumerState<CategoryPhotosPage> createState() => _CategoryPhotosPageState();
}

class _CategoryPhotosPageState extends ConsumerState<CategoryPhotosPage> {
  List<PhotoWithClassification>? _photos;
  String? _error;
  bool _loading = true;
  final Set<String> _selectedIds = {};

  bool get _selectionMode => _selectedIds.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _loadPhotos();
  }

  Future<void> _loadPhotos() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await ref
          .read(appDatabaseProvider)
          .getPhotosByCategory(widget.categoryId);
      if (!mounted) return;
      setState(() {
        _photos = list;
        _loading = false;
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

  Future<void> _openDetail(PhotoWithClassification photo) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => PhotoDetailPage(photoId: photo.photoId),
      ),
    );
    if (!mounted) return;
    ref.read(dataRevisionProvider.notifier).state++;
    await _loadPhotos();
  }

  Future<void> _batchMoveCategory() async {
    final categories =
        await ref.read(allCategoriesWithSystemProvider.future);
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
                    fontWeight: FontWeight.w700,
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
                subtitle: cat.isSystem ? const Text('系统兜底类') : null,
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
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('已将 ${_selectedIds.length} 张照片归入「${picked.name}」（人工覆盖）'),
      ),
    );
    setState(() => _selectedIds.clear());
    await _loadPhotos();
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final crossAxisCount = width >= 1100
        ? 5
        : width >= 720
            ? 4
            : 3;

    return Scaffold(
      appBar: AppBar(
        leading: _selectionMode
            ? IconButton(
                tooltip: '取消多选',
                onPressed: () => setState(() => _selectedIds.clear()),
                icon: const Icon(Icons.close_rounded),
              )
            : null,
        title: Text(
          _selectionMode
              ? '已选 ${_selectedIds.length} 张'
              : widget.categoryName,
        ),
        actions: [
          if (_selectionMode)
            FilledButton.icon(
              onPressed: _batchMoveCategory,
              icon: const Icon(Icons.drive_file_move_outline, size: 18),
              label: const Text('改分类'),
            ),
          if (_selectionMode) const SizedBox(width: 12),
        ],
      ),
      body: SafeArea(
        top: false,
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
                    ? const EmptyStateView(
                        icon: Icons.photo_outlined,
                        title: '此分类暂无照片',
                        message: '扫描并分类新图后，匹配该规则的照片会出现在这里。',
                      )
                    : Column(
                        children: [
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            color: widget.categoryColor.withValues(alpha: 0.08),
                            child: Text(
                              '虚拟视图 · 共 ${_photos!.length} 张（长按可多选批量改分类，未改动磁盘原文件）',
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ),
                          Expanded(
                            child: GridView.builder(
                              padding: const EdgeInsets.all(12),
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: crossAxisCount,
                                crossAxisSpacing: 8,
                                mainAxisSpacing: 8,
                                childAspectRatio: 0.84,
                              ),
                              itemCount: _photos!.length,
                              itemBuilder: (context, index) {
                                final item = _photos![index];
                                final selected =
                                    _selectedIds.contains(item.photoId);
                                return _PhotoGridTile(
                                  photo: item,
                                  selected: selected,
                                  selectionMode: _selectionMode,
                                  onTap: () {
                                    if (_selectionMode) {
                                      setState(() {
                                        if (selected) {
                                          _selectedIds.remove(item.photoId);
                                        } else {
                                          _selectedIds.add(item.photoId);
                                        }
                                      });
                                    } else {
                                      _openDetail(item);
                                    }
                                  },
                                  onLongPress: () {
                                    setState(() {
                                      _selectedIds.add(item.photoId);
                                    });
                                  },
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

class _PhotoGridTile extends StatelessWidget {
  const _PhotoGridTile({
    required this.photo,
    required this.selected,
    required this.selectionMode,
    required this.onTap,
    required this.onLongPress,
  });

  final PhotoWithClassification photo;
  final bool selected;
  final bool selectionMode;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: selected ? scheme.primary : scheme.outline,
          width: selected ? 2.2 : 1,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  AssetThumbnail(mediaStoreId: photo.mediaStoreId, size: 280),
                  if (photo.privacyFlag)
                    Positioned(
                      top: 6,
                      left: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.red.shade700.withValues(alpha: 0.88),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text(
                          '隐私',
                          style: TextStyle(color: Colors.white, fontSize: 10),
                        ),
                      ),
                    ),
                  if (selectionMode)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: CircleAvatar(
                        radius: 12,
                        backgroundColor: selected
                            ? scheme.primary
                            : Colors.black.withValues(alpha: 0.45),
                        child: Icon(
                          selected ? Icons.check_rounded : Icons.circle_outlined,
                          size: 15,
                          color: Colors.white,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              child: Text(
                photo.displayTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
