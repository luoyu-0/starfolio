import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../app/providers.dart';
import '../../core/constants/system_categories.dart';
import '../../core/utils/naming_formatter.dart';
import '../../data/models/domain_models.dart';
import '../../data/services/native_file_ops_service.dart';
import '../../shared/widgets/asset_thumbnail.dart';
import '../../shared/widgets/liquid_glass.dart';
import '../../shared/widgets/section_card.dart';
import '../pipeline/classification_pipeline.dart';
import '../settings/character_glossary_sheet.dart';

/// 原生级全屏沉浸式大图浏览器：
/// - 支持整相簿左右滑切图、双击/双指缩放、下拉跟手关闭、上滑打开 AI 详情抽屉；
/// - 底部悬浮液态玻璃操作栏：分享（原生 Intent）、改分类、物理整理、详情、删除。
class PhotoDetailPage extends ConsumerStatefulWidget {
  const PhotoDetailPage({
    super.key,
    required this.photoId,
    this.initialPhotos,
    this.initialIndex = 0,
  });

  final String photoId;
  final List<PhotoWithClassification>? initialPhotos;
  final int initialIndex;

  @override
  ConsumerState<PhotoDetailPage> createState() => _PhotoDetailPageState();
}

class _PhotoDetailPageState extends ConsumerState<PhotoDetailPage> {
  late PageController _pageController;
  List<PhotoWithClassification> _photos = const [];
  int _currentIndex = 0;
  bool _loading = true;
  bool _chromeVisible = true;
  bool _isZoomed = false;
  bool _organizing = false;
  double _dragOffsetY = 0.0;

  PhotoWithClassification? get _currentPhoto =>
      (_photos.isNotEmpty && _currentIndex >= 0 && _currentIndex < _photos.length)
          ? _photos[_currentIndex]
          : null;

  @override
  void initState() {
    super.initState();
    final passed = widget.initialPhotos;
    if (passed != null && passed.isNotEmpty) {
      _photos = List<PhotoWithClassification>.from(passed);
      final idx = widget.initialIndex.clamp(0, _photos.length - 1);
      final found = _photos.indexWhere((e) => e.photoId == widget.photoId);
      _currentIndex = found >= 0 ? found : idx;
      _loading = false;
      _pageController = PageController(initialPage: _currentIndex);
    } else {
      _pageController = PageController();
      _loadSingle();
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _loadSingle() async {
    setState(() => _loading = true);
    final detail =
        await ref.read(appDatabaseProvider).getPhotoDetail(widget.photoId);
    if (!mounted) return;
    setState(() {
      _photos = detail != null ? [detail] : const [];
      _currentIndex = 0;
      _loading = false;
    });
  }

  Future<void> _refreshCurrentPhoto() async {
    final cur = _currentPhoto;
    if (cur == null) return;
    final detail =
        await ref.read(appDatabaseProvider).getPhotoDetail(cur.photoId);
    if (!mounted || detail == null) return;
    setState(() {
      final copy = List<PhotoWithClassification>.from(_photos);
      if (_currentIndex < copy.length) {
        copy[_currentIndex] = detail;
        _photos = copy;
      }
    });
  }

  Future<void> _shareCurrent() async {
    final photo = _currentPhoto;
    if (photo == null) return;
    final ok = await ref.read(nativeFileOpsServiceProvider).sharePhoto(
          mediaStoreId: photo.mediaStoreId,
          mimeType: photo.mimeType,
          title: '分享「${photo.displayTitle}」',
        );
    if (!mounted || ok) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('暂时无法调起系统分享，请确认原图仍存在')),
    );
  }

  Future<void> _changeCategory() async {
    final photo = _currentPhoto;
    if (photo == null) return;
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
              '调整分类',
              style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: 8),
            for (final cat in categories)
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                leading: CircleAvatar(
                  radius: 12,
                  backgroundColor: Color(cat.colorValue),
                ),
                title: Text(cat.name),
                trailing: cat.id == photo.categoryId
                    ? const Icon(Icons.check_rounded)
                    : null,
                onTap: () => Navigator.of(ctx).pop(cat),
              ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    await ref.read(appDatabaseProvider).manualOverrideCategory(
          photoIds: [photo.photoId],
          categoryId: picked.id,
        );
    ref.read(dataRevisionProvider.notifier).state++;
    await _refreshCurrentPhoto();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已归入「${picked.name}」')),
    );
  }

  Future<void> _physicalOrganizeCurrent() async {
    final photo = _currentPhoto;
    if (photo == null) return;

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
    final isCamera = NativeFileOpsService.isCameraPath(photo.relativePath) ||
        NativeFileOpsService.isCameraPath(photo.contentUri);
    if (isCamera && !settings.cameraRiskConfirmed) {
      final confirmRisk = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('相机目录保护提示'),
          content: const Text(
            '该照片位于 DCIM/Camera。若开启了系统云相册同步，物理移动可能导致云端误判。是否继续？',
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
              '物理整理此照片',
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
            photos: [photo],
            categoryMap: {for (final c in cats) c.id: c},
            actionType: actionType,
            namingTemplate: settings.namingTemplate,
            cameraVirtualOnly: settings.cameraVirtualOnly,
          );
      ref.read(dataRevisionProvider.notifier).state++;
      await _refreshCurrentPhoto();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            summary.succeeded > 0
                ? '已完成物理整理（可在设置 → 整理记录中撤销）'
                : (summary.skippedCamera > 0
                    ? '已受相机目录保护跳过（可在设置中关闭保护）'
                    : (summary.errors.isNotEmpty
                        ? summary.errors.first
                        : '物理整理未执行')),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _organizing = false);
    }
  }

  Future<void> _deleteCurrent() async {
    final photo = _currentPhoto;
    if (photo == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除这张照片？'),
        content: const Text('将调用系统相册确认删除原图，此操作不可撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确认删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      final deleted =
          await PhotoManager.editor.deleteWithIds([photo.mediaStoreId]);
      if (deleted.isEmpty || !mounted) return;
      await ref.read(appDatabaseProvider).deletePhotoRecords([photo.photoId]);
      ref.read(dataRevisionProvider.notifier).state++;
      if (!mounted) return;

      final remaining = List<PhotoWithClassification>.from(_photos)
        ..removeAt(_currentIndex);
      if (remaining.isEmpty) {
        Navigator.of(context).pop();
        return;
      }
      setState(() {
        _photos = remaining;
        if (_currentIndex >= remaining.length) {
          _currentIndex = remaining.length - 1;
        }
      });
      if (_pageController.hasClients) {
        _pageController.jumpToPage(_currentIndex);
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已删除照片')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('删除失败：$e')),
      );
    }
  }

  Future<void> _requeueForAi() async {
    final photo = _currentPhoto;
    if (photo == null) return;
    await ref.read(appDatabaseProvider).requeuePhotoForAi(photo.photoId);
    ref.read(dataRevisionProvider.notifier).state++;
    await _refreshCurrentPhoto();
    if (!mounted) return;
    ref.read(classificationPipelineProvider.notifier).startOrResumeClassification();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已加入待归类并触发 AI 重新识别')),
    );
  }

  Future<void> _addCurrentToCharacterGlossary() async {
    final photo = _currentPhoto;
    if (photo == null) return;
    final asset = await AssetEntity.fromId(photo.mediaStoreId);
    if (!mounted) return;
    if (asset == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('原图不可访问，无法提取角色特征')),
      );
      return;
    }
    await showCharacterProfileEditorDialog(
      context,
      initialAsset: asset,
      initialHintName: photo.suggestedName?.trim().isNotEmpty == true
          ? photo.suggestedName!.trim()
          : null,
    );
  }

  Future<void> _openFolder(
    String folderPath, {
    String? mediaStoreId,
    String? mimeType,
  }) async {
    final trimmed = folderPath.trim();
    if (trimmed.isEmpty) return;
    final ok = await ref.read(nativeFileOpsServiceProvider).openFolder(
          trimmed,
          mediaStoreId: mediaStoreId,
          mimeType: mimeType,
        );
    if (!mounted || ok) return;
    await Clipboard.setData(ClipboardData(text: trimmed));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('未找到可用的文件管理器，已复制文件夹路径')),
    );
  }

  Future<void> _showDetailsSheet() async {
    final photo = _currentPhoto;
    if (photo == null) return;
    final template = ref.read(settingsProvider).namingTemplate;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => _PhotoMetaSheet(
        photo: photo,
        namingTemplate: template,
        onRequeueAi: () {
          Navigator.of(ctx).pop();
          _requeueForAi();
        },
        onAddToGlossary: () {
          Navigator.of(ctx).pop();
          _addCurrentToCharacterGlossary();
        },
        onOpenFolder: () => _openFolder(
          photo.relativePath,
          mediaStoreId: photo.mediaStoreId,
          mimeType: photo.mimeType,
        ),
      ),
    );
  }

  void _onVerticalDragUpdate(DragUpdateDetails details) {
    if (_isZoomed) return;
    if (details.delta.dy > 0 || _dragOffsetY > 0) {
      setState(() {
        _dragOffsetY = (_dragOffsetY + details.delta.dy).clamp(0.0, 260.0);
      });
    }
  }

  void _onVerticalDragEnd(DragEndDetails details) {
    if (_isZoomed) return;
    final velocity = details.primaryVelocity ?? 0;
    if (_dragOffsetY > 110 || velocity > 650) {
      Navigator.of(context).pop();
      return;
    }
    if (velocity < -500 && _dragOffsetY <= 4) {
      _showDetailsSheet();
    }
    if (_dragOffsetY != 0) {
      setState(() => _dragOffsetY = 0.0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final photo = _currentPhoto;
    final bgOpacity = (1.0 - (_dragOffsetY / 320.0)).clamp(0.35, 1.0);
    final dragScale = (1.0 - (_dragOffsetY / 900.0)).clamp(0.84, 1.0);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.black,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: Colors.black.withValues(alpha: bgOpacity),
        body: _loading
            ? const Center(
                child: CircularProgressIndicator(color: Colors.white),
              )
            : photo == null
                ? SafeArea(
                    child: Column(
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: IconButton(
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(
                              Icons.arrow_back_rounded,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        const Expanded(
                          child: EmptyStateView(
                            icon: Icons.broken_image_outlined,
                            title: '照片记录不存在',
                            message: '可能已被系统相册移除。',
                          ),
                        ),
                      ],
                    ),
                  )
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onTap: () =>
                            setState(() => _chromeVisible = !_chromeVisible),
                        onVerticalDragUpdate: _onVerticalDragUpdate,
                        onVerticalDragEnd: _onVerticalDragEnd,
                        child: Transform.translate(
                          offset: Offset(0, _dragOffsetY),
                          child: Transform.scale(
                            scale: dragScale,
                            child: PageView.builder(
                              controller: _pageController,
                              physics: _isZoomed
                                  ? const NeverScrollableScrollPhysics()
                                  : const PageScrollPhysics(),
                              itemCount: _photos.length,
                              onPageChanged: (idx) {
                                setState(() {
                                  _currentIndex = idx;
                                  _isZoomed = false;
                                });
                              },
                              itemBuilder: (context, idx) {
                                final item = _photos[idx];
                                return _ZoomablePhotoSlide(
                                  key: ValueKey(item.photoId),
                                  photo: item,
                                  onZoomChanged: (zoomed) {
                                    if (idx == _currentIndex &&
                                        _isZoomed != zoomed) {
                                      setState(() => _isZoomed = zoomed);
                                    }
                                  },
                                );
                              },
                            ),
                          ),
                        ),
                      ),
                      // 顶部悬浮栏
                      AnimatedPositioned(
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOutCubic,
                        top: _chromeVisible ? 0 : -110,
                        left: 0,
                        right: 0,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.black.withValues(alpha: 0.70),
                                Colors.transparent,
                              ],
                            ),
                          ),
                          child: SafeArea(
                            bottom: false,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(6, 4, 12, 16),
                              child: Row(
                                children: [
                                  IconButton(
                                    onPressed: () =>
                                        Navigator.of(context).pop(),
                                    icon: const Icon(
                                      Icons.arrow_back_rounded,
                                      color: Colors.white,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          photo.displayTitle,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 15,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        Text(
                                          '${_formatDateTime(photo.dateTaken ?? photo.dateModified)}'
                                          '${_photos.length > 1 ? ' · ${_currentIndex + 1}/${_photos.length}' : ''}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: Colors.white
                                                .withValues(alpha: 0.78),
                                            fontSize: 11.5,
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
                      ),
                      // 底部液态玻璃动作栏
                      AnimatedPositioned(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        bottom: _chromeVisible ? 0 : -120,
                        left: 0,
                        right: 0,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.bottomCenter,
                              end: Alignment.topCenter,
                              colors: [
                                Colors.black.withValues(alpha: 0.72),
                                Colors.transparent,
                              ],
                            ),
                          ),
                          child: SafeArea(
                            top: false,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                              child: Center(
                                child: ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 520),
                                  child: LiquidGlassSurface(
                                    borderRadius: BorderRadius.circular(28),
                                    blurSigma: 14,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 6,
                                    ),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceAround,
                                      children: [
                                        _ViewerActionButton(
                                          icon: Icons.share_outlined,
                                          label: '分享',
                                          onTap: _shareCurrent,
                                        ),
                                        _ViewerActionButton(
                                          icon: Icons.drive_file_move_outline,
                                          label: '改分类',
                                          onTap: _changeCategory,
                                        ),
                                        _ViewerActionButton(
                                          icon: Icons.folder_copy_outlined,
                                          label: _organizing ? '整理中' : '物理整理',
                                          onTap: _organizing
                                              ? null
                                              : _physicalOrganizeCurrent,
                                        ),
                                        _ViewerActionButton(
                                          icon: Icons.info_outline_rounded,
                                          label: '详情',
                                          onTap: _showDetailsSheet,
                                        ),
                                        _ViewerActionButton(
                                          icon: Icons.delete_outline_rounded,
                                          label: '删除',
                                          onTap: _deleteCurrent,
                                          destructive: true,
                                        ),
                                      ],
                                    ),
                                  ),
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
  }

  static String _formatDateTime(DateTime dt) {
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '${dt.year}-$m-$d $hh:$mm';
  }
}

class _ZoomablePhotoSlide extends StatefulWidget {
  const _ZoomablePhotoSlide({
    super.key,
    required this.photo,
    required this.onZoomChanged,
  });

  final PhotoWithClassification photo;
  final ValueChanged<bool> onZoomChanged;

  @override
  State<_ZoomablePhotoSlide> createState() => _ZoomablePhotoSlideState();
}

class _ZoomablePhotoSlideState extends State<_ZoomablePhotoSlide> {
  final TransformationController _transformCtrl = TransformationController();
  TapDownDetails? _doubleTapDetails;

  @override
  void initState() {
    super.initState();
    _transformCtrl.addListener(_notifyZoom);
  }

  @override
  void dispose() {
    _transformCtrl.removeListener(_notifyZoom);
    _transformCtrl.dispose();
    super.dispose();
  }

  void _notifyZoom() {
    final scale = _transformCtrl.value.getMaxScaleOnAxis();
    widget.onZoomChanged(scale > 1.02);
  }

  void _handleDoubleTap() {
    final scale = _transformCtrl.value.getMaxScaleOnAxis();
    if (scale > 1.05) {
      _transformCtrl.value = Matrix4.identity();
      return;
    }
    final pos = _doubleTapDetails?.localPosition ?? Offset.zero;
    const zoom = 2.5;
    _transformCtrl.value = Matrix4.identity()
      ..translateByDouble(-pos.dx * (zoom - 1), -pos.dy * (zoom - 1), 0, 1)
      ..scaleByDouble(zoom, zoom, 1, 1);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onDoubleTapDown: (d) => _doubleTapDetails = d,
      onDoubleTap: _handleDoubleTap,
      child: InteractiveViewer(
        transformationController: _transformCtrl,
        minScale: 1.0,
        maxScale: 4.5,
        child: Center(
          child: Hero(
            tag: 'photo_${widget.photo.photoId}',
            child: AssetThumbnail(
              mediaStoreId: widget.photo.mediaStoreId,
              size: 1440,
              fit: BoxFit.contain,
              fullResolution: false,
            ),
          ),
        ),
      ),
    );
  }
}

class _ViewerActionButton extends StatelessWidget {
  const _ViewerActionButton({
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
    final fg = destructive
        ? Theme.of(context).colorScheme.error
        : Theme.of(context).colorScheme.onSurface;
    return Expanded(
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 20, color: onTap == null ? fg.withValues(alpha: 0.45) : fg),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: onTap == null ? fg.withValues(alpha: 0.45) : fg,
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

class _PhotoMetaSheet extends StatelessWidget {
  const _PhotoMetaSheet({
    required this.photo,
    required this.namingTemplate,
    required this.onRequeueAi,
    required this.onAddToGlossary,
    required this.onOpenFolder,
  });

  final PhotoWithClassification photo;
  final String namingTemplate;
  final VoidCallback onRequeueAi;
  final VoidCallback onAddToGlossary;
  final VoidCallback onOpenFolder;

  @override
  Widget build(BuildContext context) {
    final renamedPreview = NamingFormatter.formatFileName(
      template: namingTemplate,
      categoryName: photo.categoryName ?? SystemCategories.uncategorizedName,
      suggestedTitle: photo.suggestedName ?? photo.displayName,
      originalFileName: photo.displayName,
      dateTaken: photo.dateTaken,
      dateModified: photo.dateModified,
    );
    final catColor = Color(
      photo.categoryColorValue ?? SystemCategories.uncategorizedColor,
    );
    final sizeText = photo.fileSize <= 0
        ? '未知'
        : photo.fileSize < 1024 * 1024
            ? '${(photo.fileSize / 1024).toStringAsFixed(0)} KB'
            : '${(photo.fileSize / (1024 * 1024)).toStringAsFixed(2)} MB';

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.78,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '照片详情与 AI 信息',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
                if (photo.isManualOverride)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: catColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      '已手动确认',
                      style: TextStyle(fontSize: 11, color: catColor),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: catColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    photo.categoryName ?? SystemCategories.uncategorizedName,
                    style: TextStyle(
                      color: catColor,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (photo.confidence != null && photo.confidence! > 0)
                  Text(
                    '把握度 ${(photo.confidence! * 100).toStringAsFixed(0)}%',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                    ),
                    onPressed: onRequeueAi,
                    icon: const Icon(Icons.auto_awesome_outlined, size: 16),
                    label: const Text(
                      '重新 AI 分类',
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                    ),
                    onPressed: onAddToGlossary,
                    icon: const Icon(
                      Icons.person_add_alt_1_outlined,
                      size: 16,
                    ),
                    label: const Text(
                      '记入角色词典',
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _InfoRow(label: '原文件名', value: photo.displayName),
            const SizedBox(height: 6),
            _InfoRow(label: '智能标题', value: photo.displayTitle),
            const SizedBox(height: 6),
            _InfoRow(label: '命名预览', value: renamedPreview),
            const SizedBox(height: 6),
            _InfoRow(
              label: '尺寸大小',
              value:
                  '${photo.width > 0 ? '${photo.width}×${photo.height}' : '未知'} · $sizeText',
            ),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 72,
                  child: Text(
                    '所在文件夹',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                ),
                Expanded(
                  child: photo.relativePath.trim().isEmpty
                      ? Text(
                          '—',
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(fontWeight: FontWeight.w600),
                        )
                      : InkWell(
                          borderRadius: BorderRadius.circular(6),
                          onTap: onOpenFolder,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  photo.relativePath,
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                        fontWeight: FontWeight.w600,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary,
                                        decoration: TextDecoration.underline,
                                        decorationColor: Theme.of(context)
                                            .colorScheme
                                            .primary
                                            .withValues(alpha: 0.55),
                                      ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(
                                Icons.open_in_new_rounded,
                                size: 13,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                            ],
                          ),
                        ),
                ),
              ],
            ),
            if ((photo.reason ?? '').isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                '归类说明',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 4),
              Text(photo.reason!),
            ],
            if (photo.tags.isNotEmpty) ...[
              const SizedBox(height: 10),
              Builder(
                builder: (context) {
                  final scheme = Theme.of(context).colorScheme;
                  final isDark =
                      Theme.of(context).brightness == Brightness.dark;
                  return Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final tag in photo.tags)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 3.5,
                          ),
                          decoration: BoxDecoration(
                            color: catColor.withValues(
                              alpha: isDark ? 0.16 : 0.08,
                            ),
                            borderRadius: BorderRadius.circular(99),
                            border: Border.all(
                              color: catColor.withValues(
                                alpha: isDark ? 0.28 : 0.16,
                              ),
                              width: 0.8,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '#',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: catColor.withValues(
                                    alpha: isDark ? 0.85 : 0.72,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 2),
                              Text(
                                tag,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: scheme.onSurface.withValues(
                                    alpha: 0.88,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
            const Divider(height: 24),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '图片文字（离线识别）',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
                if (photo.ocrText.isNotEmpty)
                  IconButton(
                    tooltip: '复制文字',
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: photo.ocrText));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('已复制文字')),
                      );
                    },
                    icon: const Icon(Icons.copy_rounded, size: 18),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            SelectableText(
              photo.ocrText.isEmpty ? '（未识别到明显文字）' : photo.ocrText,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: photo.ocrText.isEmpty
                        ? Theme.of(context).colorScheme.onSurfaceVariant
                        : null,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 72,
          child: Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
        ),
        Expanded(
          child: SelectableText(
            value.isEmpty ? '—' : value,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
          ),
        ),
      ],
    );
  }
}
