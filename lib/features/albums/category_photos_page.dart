import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/constants/system_categories.dart';
import '../../data/models/domain_models.dart';
import '../../data/services/native_file_ops_service.dart';
import '../../shared/widgets/asset_thumbnail.dart';
import '../../shared/widgets/liquid_glass.dart';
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
  bool _organizing = false;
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
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已将 ${_selectedIds.length} 张照片归入「${picked.name}」')),
    );
    setState(() => _selectedIds.clear());
    await _loadPhotos();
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
      final goGrant = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('需要文件管理权限'),
          content: const Text(
            '物理移动或重命名原文件需要开启“所有文件访问权限”。操作全程记录账本，可随时一键撤销。',
          ),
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '已整理 ${summary.succeeded} 张'
            '${summary.skippedCamera > 0 ? ' · 相机保护跳过 ${summary.skippedCamera}' : ''}'
            '${summary.failed > 0 ? ' · 失败 ${summary.failed}' : ''}'
            '（可在设置 → 整理记录中一键撤销）',
          ),
        ),
      );
      setState(() => _selectedIds.clear());
      await _loadPhotos();
    } finally {
      if (mounted) setState(() => _organizing = false);
    }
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
      backgroundColor: Colors.transparent,
      body: LiquidGlassBackground(
        child: Scaffold(
          backgroundColor: Colors.transparent,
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
              if (_selectionMode && !widget.isSystem)
                TextButton(
                  onPressed: _organizing ? null : _batchPhysicalOrganize,
                  child: Text(_organizing ? '整理中…' : '物理整理'),
                ),
              if (_selectionMode)
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: FilledButton(
                    onPressed: _batchMoveCategory,
                    child: const Text('改分类'),
                  ),
                ),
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
                            title: '此相簿暂无照片',
                            message: '扫描新图或完成整理后，对应照片会显示在这里。',
                          )
                        : Column(
                            children: [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  0,
                                  16,
                                  8,
                                ),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    '共 ${_photos!.length} 张 · 长按可多选改分类或物理整理原文件',
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurfaceVariant,
                                        ),
                                  ),
                                ),
                              ),
                              Expanded(
                                child: GridView.builder(
                                  padding: const EdgeInsets.fromLTRB(
                                    12,
                                    4,
                                    12,
                                    24,
                                  ),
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
    return GlassSurfaceCard(
      borderRadius: BorderRadius.circular(14),
      padding: EdgeInsets.zero,
      onTap: onTap,
      child: GestureDetector(
        onLongPress: onLongPress,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: selected
                ? Border.all(color: scheme.primary, width: 2.2)
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(13),
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      AssetThumbnail(
                        mediaStoreId: photo.mediaStoreId,
                        size: 280,
                      ),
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
                              color: Colors.red.shade700.withValues(alpha: 0.9),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              '隐私',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                              ),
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
                              selected
                                  ? Icons.check_rounded
                                  : Icons.circle_outlined,
                              size: 15,
                              color: Colors.white,
                            ),
                          ),
                        ),
                    ],
                  ),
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
      ),
    );
  }
}
