import 'dart:async';
import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:uuid/uuid.dart';

import '../../app/providers.dart';
import '../../core/constants/system_categories.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/media_path_guard.dart';
import '../../data/models/domain_models.dart';
import '../../data/services/inline_video_controller.dart';
import '../../data/services/media_scan_service.dart';
import '../../data/services/native_file_ops_service.dart';
import '../../data/services/physical_organizer_service.dart';
import '../../shared/widgets/app_toast.dart';
import '../../shared/widgets/asset_thumbnail.dart';
import '../../shared/widgets/liquid_glass.dart';
import '../../shared/widgets/motion_widgets.dart';
import '../../shared/widgets/section_card.dart';
import '../editor/image_editor_page.dart';
import '../pipeline/classification_pipeline.dart';
import '../settings/character_glossary_sheet.dart';
import 'widgets/folder_opener_picker_sheet.dart';
import 'widgets/photo_detail_dialogs.dart';
import 'widgets/photo_meta_sheet.dart';

/// 原生级全屏沉浸式媒体浏览器（支持照片、GIF 动图、视频与回收站）：
/// - 支持整相簿左右滑切图、双击/双指缩放、下拉跟手关闭、上滑打开详情抽屉；
/// - 动图原字节多帧流畅播放，视频支持应用内原生播放器直接播放（进度条/暂停/静音/重播 + 外部打开兜底）；
/// - 底部悬浮液态玻璃操作栏按媒体类型与回收站状态自适应：
///   - 照片：分享、改分类、物理整理、详情、删除（移入回收站）+ 更多菜单修改文件名；
///   - 视频：分享、修改文件名、移至视频目录、详情、删除（移入回收站）；
///   - 回收站：恢复、详情、彻底删除。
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
  bool _isVideoScrubbing = false;
  bool _isCurrentVideoPlaying = false;
  int _videoAutoPlaySignal = 0;
  Timer? _chromeAutoHideTimer;
  int _pointerCount = 0;
  final Set<int> _activePointers = <int>{};
  bool _reclassifying = false;
  bool _organizing = false;
  bool _openingFolder = false;
  bool _openingExternalVideo = false;
  bool _moreMenuOpen = false;
  double _dragOffsetY = 0.0;
  VoidCallback? _refreshDetailsSheet;
  String? _lastReclassifyMessage;
  bool? _lastReclassifyOk;
  TeachAiPrompt? _teachAiPrompt;
  Timer? _teachAiAutoHideTimer;
  bool _teachingBusy = false;

  PhotoWithClassification? get _currentPhoto =>
      (_photos.isNotEmpty && _currentIndex >= 0 && _currentIndex < _photos.length)
          ? _photos[_currentIndex]
          : null;

  static bool _isGifPhoto(PhotoWithClassification photo) {
    if (photo.isVideo) return false;
    final lowerMime = photo.mimeType.toLowerCase();
    final lowerName = photo.displayName.toLowerCase();
    return lowerMime.contains('gif') || lowerName.endsWith('.gif');
  }

  static ({String stem, String extension}) _splitFileName(String displayName) {
    final trimmed = displayName.trim();
    final dotIndex = trimmed.lastIndexOf('.');
    if (dotIndex <= 0 || dotIndex >= trimmed.length - 1) {
      return (stem: trimmed, extension: '');
    }
    final rawExt = trimmed.substring(dotIndex);
    if (rawExt.length > 10) {
      return (stem: trimmed, extension: '');
    }
    final cleaned = rawExt.replaceAll(RegExp(r'[^.A-Za-z0-9]'), '');
    if (!cleaned.startsWith('.') || cleaned.length < 2) {
      return (stem: trimmed, extension: '');
    }
    return (
      stem: trimmed.substring(0, dotIndex),
      extension: cleaned,
    );
  }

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
    _chromeAutoHideTimer?.cancel();
    _chromeAutoHideTimer = null;
    _teachAiAutoHideTimer?.cancel();
    _teachAiAutoHideTimer = null;
    _activePointers.clear();
    _pointerCount = 0;
    _refreshDetailsSheet = null;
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
    final ok = await ref.read(nativeFileOpsServiceProvider).shareMedia(
          mediaStoreId: photo.mediaStoreId,
          mimeType: photo.mimeType,
          title: '分享「${photo.displayTitle}」',
          isVideo: photo.isVideo,
        );
    if (!mounted || ok) return;
    showAppSnackBar(context, photo.isVideo
              ? '暂时无法调起系统分享，请确认原视频仍存在'
              : '暂时无法调起系统分享，请确认原图仍存在');
  }

  Future<void> _toggleFavoriteCurrent() async {
    final photo = _currentPhoto;
    if (photo == null) return;
    final nextFav = !photo.isFavorite;
    setState(() {
      _photos[_currentIndex] = photo.copyWithFavorite(nextFav);
    });
    await ref
        .read(appDatabaseProvider)
        .setPhotoFavorite(photo.photoId, nextFav);
    if (!mounted) return;
    ref.read(dataRevisionProvider.notifier).state++;
    showAppSnackBar(context, nextFav ? '已收藏' : '已取消收藏');
  }

  Future<void> _editCurrentPhoto() async {
    final photo = _currentPhoto;
    if (photo == null || photo.isVideo || photo.isTrashed) return;
    final result = await Navigator.of(context).push<ImageEditSaveResult>(
      MaterialPageRoute(
        builder: (_) => ImageEditorPage(photo: photo),
      ),
    );
    if (result == null || !mounted) return;
    // 刷新相册索引与缩略图缓存，覆盖原图时强制重新拉取。
    if (result.overwritten) {
      PaintingBinding.instance.imageCache.clear();
    } else {
      unawaited(
        ref.read(classificationPipelineProvider.notifier).scanOnly(),
      );
    }
    ref.read(dataRevisionProvider.notifier).state++;
    final updated =
        await ref.read(appDatabaseProvider).getPhotoDetail(photo.photoId);
    if (updated != null && mounted && _currentIndex < _photos.length) {
      setState(() {
        _photos[_currentIndex] = updated;
      });
    }
    if (!mounted) return;
    showAppSnackBar(
      context,
      result.overwritten ? '已覆盖保存编辑结果' : '已另存编辑副本到相册',
    );
  }

  void _scheduleAutoHideChromeForVideo() {
    _chromeAutoHideTimer?.cancel();
    if (!_isCurrentVideoPlaying || _isVideoScrubbing || !_chromeVisible) return;
    _chromeAutoHideTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted || !_isCurrentVideoPlaying || _isVideoScrubbing) return;
      setState(() => _chromeVisible = false);
    });
  }

  Future<void> _openVideoExternally() async {
    final photo = _currentPhoto;
    if (photo == null || !photo.isVideo || _openingExternalVideo) return;
    setState(() => _openingExternalVideo = true);
    try {
      String? filePath;
      try {
        final asset = await AssetEntity.fromId(photo.mediaStoreId);
        final file = await asset?.file;
        if (file != null && file.path.trim().isNotEmpty) {
          filePath = file.path.trim();
        }
      } catch (_) {}
      if ((filePath == null || filePath.isEmpty) &&
          photo.contentUri.trim().isNotEmpty &&
          !photo.contentUri.trim().startsWith('content://')) {
        filePath = photo.contentUri.trim();
      }
      if (!mounted) return;
      final ok = await ref.read(nativeFileOpsServiceProvider).openVideo(
            mediaStoreId: photo.mediaStoreId,
            filePath: filePath,
            mimeType: photo.mimeType,
          );
      if (!mounted || ok) return;
      showAppSnackBar(context, '未找到可用的视频播放器，请确认原视频仍存在');
    } finally {
      if (mounted) setState(() => _openingExternalVideo = false);
    }
  }

  Future<bool> _promptAllFilesAccessDialog({required String reason}) async {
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
    if (goGrant == true && mounted) {
      await ref.read(nativeFileOpsServiceProvider).requestAllFilesAccess();
      return true;
    }
    return false;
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
    if (!mounted) return;
    ref.read(dataRevisionProvider.notifier).state++;
    await _refreshCurrentPhoto();
    if (!mounted) return;

    final updatedPhoto = _currentPhoto ?? photo;
    if (!picked.isSystem && !SystemCategories.isSystemId(picked.id)) {
      _showTeachAiPrompt(
        TeachAiPrompt(
          photoId: updatedPhoto.photoId,
          icon: Icons.auto_awesome_outlined,
          message: '已移入「${picked.name}」，要将此图加入参考样图让 AI 记住吗？',
          actionLabel: '加入样图',
          onAction: () => _addPhotoToCategoryReferenceImages(
            photo: updatedPhoto,
            category: picked,
          ),
        ),
      );
    } else {
      showAppSnackBar(context, '已归入「${picked.name}」');
    }
  }

  void _showTeachAiPrompt(TeachAiPrompt prompt) {
    _teachAiAutoHideTimer?.cancel();
    setState(() => _teachAiPrompt = prompt);
    _teachAiAutoHideTimer = Timer(const Duration(seconds: 7), () {
      if (!mounted) return;
      if (_teachAiPrompt?.id == prompt.id) {
        setState(() => _teachAiPrompt = null);
      }
    });
  }

  void _dismissTeachAiPrompt() {
    _teachAiAutoHideTimer?.cancel();
    _teachAiAutoHideTimer = null;
    if (_teachAiPrompt != null && mounted) {
      setState(() => _teachAiPrompt = null);
    }
  }

  Future<void> _addPhotoToCategoryReferenceImages({
    required PhotoWithClassification photo,
    required CategoryRuleModel category,
  }) async {
    if (_teachingBusy) return;
    setState(() => _teachingBusy = true);
    _dismissTeachAiPrompt();
    try {
      final db = ref.read(appDatabaseProvider);
      final latestCategories = await db.getAllCategories(includeSystem: false);
      CategoryRuleModel? target;
      for (final c in latestCategories) {
        if (c.id == category.id) {
          target = c;
          break;
        }
      }
      if (target == null) {
        if (mounted) showAppSnackBar(context, '未找到对应自定义分类，可能已被删除');
        return;
      }

      if (target.referenceImages.length >=
          AppDefaults.maxReferenceImagesPerRule) {
        if (mounted) {
          showAppSnackBar(
            context,
            '「${target.name}」参考样图已达上限（${AppDefaults.maxReferenceImagesPerRule} 张）',
          );
        }
        return;
      }

      File? srcFile;
      try {
        final asset = await AssetEntity.fromId(photo.mediaStoreId);
        srcFile = await asset?.file;
      } catch (_) {}
      if ((srcFile == null || !await srcFile.exists()) &&
          photo.contentUri.trim().isNotEmpty &&
          !photo.contentUri.trim().startsWith('content://')) {
        final candidate = File(photo.contentUri.trim());
        if (await candidate.exists()) {
          srcFile = candidate;
        }
      }
      if (srcFile == null || !await srcFile.exists()) {
        if (mounted) showAppSnackBar(context, '原图不可访问，无法加入参考样图');
        return;
      }

      final srcBytes = await srcFile.readAsBytes();
      final srcDigest = sha256.convert(srcBytes).toString();
      for (final existingPath in target.referenceImages) {
        final existingFile = File(existingPath);
        if (!await existingFile.exists()) continue;
        try {
          final existingBytes = await existingFile.readAsBytes();
          if (sha256.convert(existingBytes).toString() == srcDigest) {
            if (mounted) {
              showAppSnackBar(context, '此图已在「${target.name}」的参考样图中');
            }
            return;
          }
        } catch (_) {}
      }

      final appDir = await getApplicationDocumentsDirectory();
      final refDir = Directory(p.join(appDir.path, 'reference_images'));
      if (!refDir.existsSync()) {
        await refDir.create(recursive: true);
      }
      final ext = p.extension(srcFile.path).isEmpty
          ? '.jpg'
          : p.extension(srcFile.path);
      final targetPath = p.join(refDir.path, '${const Uuid().v4()}$ext');
      await srcFile.copy(targetPath);

      final updatedRefs = <String>[...target.referenceImages, targetPath];
      await db.upsertCategory(
        target.copyWith(
          referenceImages: updatedRefs,
          updatedAt: DateTime.now(),
        ),
      );
      if (!mounted) return;
      ref.read(dataRevisionProvider.notifier).state++;
      showAppSnackBar(
        context,
        '已加入「${target.name}」参考样图（${updatedRefs.length}/${AppDefaults.maxReferenceImagesPerRule}）',
      );
    } catch (e) {
      if (mounted) showAppSnackBar(context, '加入参考样图失败：$e');
    } finally {
      if (mounted) setState(() => _teachingBusy = false);
    }
  }

  Future<void> _editSuggestedTitle() async {
    final photo = _currentPhoto;
    if (photo == null || photo.isVideo || photo.isTrashed) return;

    final initialTitle = (photo.suggestedName?.trim().isNotEmpty == true)
        ? photo.suggestedName!.trim()
        : photo.displayTitle;
    final edited = await showDialog<String>(
      context: context,
      builder: (ctx) => EditAiTitleDialog(initialTitle: initialTitle),
    );
    final trimmed = edited?.trim() ?? '';
    if (trimmed.isEmpty || trimmed == initialTitle || !mounted) return;

    await ref.read(appDatabaseProvider).manualOverrideCategory(
          photoIds: [photo.photoId],
          categoryId: photo.categoryId ?? SystemCategories.uncategorized,
          suggestedName: trimmed,
        );
    if (!mounted) return;
    ref.read(dataRevisionProvider.notifier).state++;
    await _refreshCurrentPhoto();
    _refreshDetailsSheet?.call();
    if (!mounted) return;

    final updatedPhoto = _currentPhoto ?? photo;
    _showTeachAiPrompt(
      TeachAiPrompt(
        photoId: updatedPhoto.photoId,
        icon: Icons.person_add_alt_1_outlined,
        message: '已更新智能标题，要提取该角色特征到常驻词典吗？',
        actionLabel: '提取特征',
        onAction: () => _openCharacterGlossaryForPhoto(
          photo: updatedPhoto,
          hintName: trimmed,
        ),
      ),
    );
  }

  Future<void> _openCharacterGlossaryForPhoto({
    required PhotoWithClassification photo,
    required String hintName,
  }) async {
    _dismissTeachAiPrompt();
    AssetEntity? asset;
    try {
      asset = await AssetEntity.fromId(photo.mediaStoreId);
    } catch (_) {}
    if (!mounted) return;
    if (asset != null) {
      await showCharacterProfileEditorDialog(
        context,
        initialAsset: asset,
        initialHintName: hintName.trim().isNotEmpty ? hintName.trim() : null,
      );
    } else {
      await showCharacterGlossarySheet(context);
    }
  }

  void _handleVideoFrameCaptured(VideoFrameCaptureResult result) {
    if (!mounted) return;
    if (result.ok) {
      unawaited(
        ref.read(classificationPipelineProvider.notifier).scanOnly(),
      );
      ref.read(dataRevisionProvider.notifier).state++;
      showAppSnackBar(context, '已截取当前帧并保存到相册');
    } else {
      showAppSnackBar(
        context,
        result.errorMessage?.trim().isNotEmpty == true
            ? result.errorMessage!.trim()
            : '截取当前帧失败',
      );
    }
  }

  /// 物理移动单张照片至用户选定或新建的目标相册文件夹。
  Future<void> _physicalMoveToFolderCurrent() async {
    final photo = _currentPhoto;
    if (photo == null || photo.isVideo || photo.isTrashed || _organizing) {
      return;
    }

    final nativeOps = ref.read(nativeFileOpsServiceProvider);
    final hasAccess = await nativeOps.hasAllFilesAccess();
    if (!mounted) return;
    if (!hasAccess) {
      await _promptAllFilesAccessDialog(
        reason: '物理移动原文件到其他相册文件夹需要开启“所有文件访问权限”。操作全程记录账本，可随时一键撤销。',
      );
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
    List<AlbumFolderInfo> albums = const [];
    try {
      albums = await ref.read(mediaScanServiceProvider).fetchAlbums();
    } catch (_) {
      albums = const [];
    }
    if (!mounted) return;
    List<CategoryRuleModel> categories = const [];
    try {
      categories = await ref.read(allCategoriesWithSystemProvider.future);
    } catch (_) {
      categories = const [];
    }
    if (!mounted) return;

    final candidates = _buildFolderCandidates(
      albums: albums,
      categories: categories,
    );
    final currentRelNorm =
        PhysicalOrganizerService.sanitizeTargetRelativeFolder(
      photo.relativePath,
    ).toLowerCase();

    final pickedFolder = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => MoveTargetFolderSheet(
        candidates: candidates,
        currentRelativeFolderLower: currentRelNorm,
      ),
    );
    if (pickedFolder == null || pickedFolder.trim().isEmpty || !mounted) {
      return;
    }

    setState(() => _organizing = true);
    try {
      final summary = await ref
          .read(physicalOrganizerServiceProvider)
          .movePhotoToFolder(
            photo: photo,
            targetRelativeFolder: pickedFolder,
          );
      if (!mounted) return;
      if (summary.needsAllFilesPermission) {
        await _promptAllFilesAccessDialog(
          reason: '物理移动原文件需要开启“所有文件访问权限”。操作全程记录账本，可随时一键撤销。',
        );
        return;
      }
      if (summary.succeeded > 0) {
        ref.read(dataRevisionProvider.notifier).state++;
        await _refreshCurrentPhoto();
        if (!mounted) return;
        final cleaned =
            PhysicalOrganizerService.sanitizeTargetRelativeFolder(pickedFolder);
        showAppSnackBar(
          context,
          '已移动至 $cleaned（可在设置 → 整理记录中撤销）',
        );
      } else {
        showAppSnackBar(
          context,
          summary.errors.isNotEmpty ? summary.errors.first : '移动未执行',
        );
      }
    } finally {
      if (mounted) setState(() => _organizing = false);
    }
  }

  List<FolderCandidate> _buildFolderCandidates({
    required List<AlbumFolderInfo> albums,
    required List<CategoryRuleModel> categories,
  }) {
    final byPath = <String, FolderCandidate>{};

    for (final album in albums) {
      final rel = PhysicalOrganizerService.sanitizeTargetRelativeFolder(
        album.relativePath.isNotEmpty ? album.relativePath : album.name,
      );
      if (rel.isEmpty || MediaPathGuard.isAppOrCacheResourcePath(rel, rel)) {
        continue;
      }
      final key = rel.toLowerCase();
      byPath[key] = FolderCandidate(
        name: album.name.trim().isNotEmpty
            ? album.name.trim()
            : rel.split('/').last,
        relativePath: rel,
        assetCount: album.assetCount,
        sampleMediaStoreId: album.sampleMediaStoreId,
        isCategoryPreset: false,
      );
    }

    for (final cat in categories) {
      if (cat.isSystem) continue;
      final rel = PhysicalOrganizerService.sanitizeTargetRelativeFolder(
        cat.targetFolder.trim().isNotEmpty
            ? cat.targetFolder
            : '${AppDefaults.defaultTargetFolderRoot}/${cat.name}',
      );
      if (rel.isEmpty || MediaPathGuard.isAppOrCacheResourcePath(rel, rel)) {
        continue;
      }
      final key = rel.toLowerCase();
      byPath.putIfAbsent(
        key,
        () => FolderCandidate(
          name: cat.name,
          relativePath: rel,
          assetCount: 0,
          sampleMediaStoreId: cat.coverMediaStoreId,
          isCategoryPreset: true,
        ),
      );
    }

    if (byPath.isEmpty) {
      const defaultRel = AppDefaults.defaultTargetFolderRoot;
      byPath[defaultRel.toLowerCase()] = const FolderCandidate(
        name: 'Sorted',
        relativePath: defaultRel,
        assetCount: 0,
        sampleMediaStoreId: '',
        isCategoryPreset: true,
      );
    }

    final list = byPath.values.toList(growable: false)
      ..sort((a, b) {
        if (a.assetCount != b.assetCount) {
          return b.assetCount.compareTo(a.assetCount);
        }
        return a.name.compareTo(b.name);
      });
    return list;
  }

  Future<void> _moveVideoToAppFolder() async {
    final photo = _currentPhoto;
    if (photo == null || !photo.isVideo || photo.isTrashed || _organizing) {
      return;
    }
    setState(() => _organizing = true);
    try {
      final summary = await ref
          .read(physicalOrganizerServiceProvider)
          .moveVideosToAppFolder(videos: [photo]);
      if (!mounted) return;
      if (summary.needsAllFilesPermission) {
        await _promptAllFilesAccessDialog(
          reason:
              '将视频移至 ${AppDefaults.defaultVideoFolder} 需要开启“所有文件访问权限”。操作全程记录账本，可随时一键撤销。',
        );
        return;
      }
      if (summary.succeeded > 0) {
        ref.read(dataRevisionProvider.notifier).state++;
        await _refreshCurrentPhoto();
        if (!mounted) return;
        showAppSnackBar(context, '已移至 ${AppDefaults.defaultVideoFolder}（可在设置 → 整理记录中撤销）');
      } else {
        showAppSnackBar(context, summary.errors.isNotEmpty ? summary.errors.first : '视频移动未执行');
      }
    } finally {
      if (mounted) setState(() => _organizing = false);
    }
  }

  Future<void> _renameCurrent() async {
    final photo = _currentPhoto;
    if (photo == null || photo.isTrashed || _organizing) return;
    final parts = _splitFileName(photo.displayName);
    final newStem = await showDialog<String>(
      context: context,
      builder: (ctx) => RenameMediaDialog(
        initialStem: parts.stem,
        preservedExtension: parts.extension,
        isVideo: photo.isVideo,
      ),
    );
    if (newStem == null || newStem.trim().isEmpty || !mounted) return;

    setState(() => _organizing = true);
    try {
      final summary = await ref
          .read(physicalOrganizerServiceProvider)
          .renamePhotoOrVideo(
            item: photo,
            newStemName: newStem.trim(),
          );
      if (!mounted) return;
      if (summary.needsAllFilesPermission) {
        await _promptAllFilesAccessDialog(
          reason: '修改原文件名需要开启“所有文件访问权限”。操作全程记录账本，可随时一键撤销。',
        );
        return;
      }
      if (summary.succeeded > 0) {
        final refreshed = await ref
            .read(appDatabaseProvider)
            .getPhotoDetail(photo.photoId);
        if (!mounted) return;
        final updatedName =
            refreshed?.displayName ?? summary.updatedDisplayName ?? photo.displayName;
        final updatedItem = refreshed ??
            PhotoWithClassification(
              photoId: photo.photoId,
              mediaStoreId: photo.mediaStoreId,
              contentUri: summary.updatedPath ?? photo.contentUri,
              relativePath: photo.relativePath,
              displayName: updatedName,
              fileSize: photo.fileSize,
              dateTaken: photo.dateTaken,
              dateModified: photo.dateModified,
              width: photo.width,
              height: photo.height,
              mimeType: photo.mimeType,
              mediaType: photo.mediaType,
              durationMs: photo.durationMs,
              deletedAt: photo.deletedAt,
              ocrText: photo.ocrText,
              privacyFlag: photo.privacyFlag,
              privacyHitReason: photo.privacyHitReason,
              status: photo.status,
              errorMessage: photo.errorMessage,
              perceptualHash: photo.perceptualHash,
              duplicateGroupId: photo.duplicateGroupId,
              duplicateKind: photo.duplicateKind,
              categoryId: photo.categoryId,
              categoryName: photo.categoryName,
              categoryColorValue: photo.categoryColorValue,
              confidence: photo.confidence,
              secondaryCategoryId: photo.secondaryCategoryId,
              suggestedName: photo.suggestedName,
              reason: photo.reason,
              tags: photo.tags,
              isManualOverride: photo.isManualOverride,
              modelName: photo.modelName,
            );
        setState(() {
          final copy = List<PhotoWithClassification>.from(_photos);
          if (_currentIndex >= 0 && _currentIndex < copy.length) {
            copy[_currentIndex] = updatedItem;
            _photos = copy;
          }
        });
        ref.read(dataRevisionProvider.notifier).state++;
        showAppSnackBar(context, '已修改文件名为「$updatedName」');
      } else {
        showAppSnackBar(
          context,
          summary.errors.isNotEmpty ? summary.errors.first : '修改文件名失败',
        );
      }
    } finally {
      if (mounted) setState(() => _organizing = false);
    }
  }

  void _removeItemAtAndSync(int index) {
    final remaining = List<PhotoWithClassification>.from(_photos)
      ..removeAt(index);
    if (remaining.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _photos = remaining;
      _isZoomed = false;
      _dragOffsetY = 0.0;
      if (_currentIndex >= remaining.length) {
        _currentIndex = remaining.length - 1;
      }
    });
    if (_pageController.hasClients) {
      _pageController.jumpToPage(_currentIndex);
    }
  }

  Future<void> _moveCurrentToTrash() async {
    final photo = _currentPhoto;
    if (photo == null || photo.isTrashed) return;
    final removedIndex = _currentIndex;
    final db = ref.read(appDatabaseProvider);
    final revisionNotifier = ref.read(dataRevisionProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);

    try {
      await db.movePhotosToTrash([photo.photoId]);
      revisionNotifier.state++;
      if (!mounted) return;
      _removeItemAtAndSync(removedIndex);
      showAppSnackBarWithMessenger(messenger, photo.isVideo ? '已将视频移入回收站' : '已移入回收站', action: SnackBarAction(
            label: '撤销',
            onPressed: () async {
              await db.restorePhotosFromTrash([photo.photoId]);
              revisionNotifier.state++;
              if (!mounted) return;
              final restored = await db.getPhotoDetail(photo.photoId);
              if (!mounted || restored == null) return;
              setState(() {
                final copy = List<PhotoWithClassification>.from(_photos);
                final insertAt = removedIndex.clamp(0, copy.length);
                copy.insert(insertAt, restored);
                _photos = copy;
                _currentIndex = insertAt;
              });
              if (_pageController.hasClients) {
                _pageController.jumpToPage(_currentIndex);
              }
            },
          ));
    } catch (e) {
      if (!mounted) return;
      showAppSnackBarWithMessenger(messenger, '移入回收站失败：$e');
    }
  }

  Future<void> _restoreCurrentFromTrash() async {
    final photo = _currentPhoto;
    if (photo == null || !photo.isTrashed) return;
    final removedIndex = _currentIndex;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(appDatabaseProvider)
          .restorePhotosFromTrash([photo.photoId]);
      if (!mounted) return;
      ref.read(dataRevisionProvider.notifier).state++;
      _removeItemAtAndSync(removedIndex);
      showAppSnackBarWithMessenger(messenger, photo.isVideo ? '已恢复视频' : '已从回收站恢复');
    } catch (e) {
      if (!mounted) return;
      showAppSnackBarWithMessenger(messenger, '恢复失败：$e');
    }
  }

  Future<void> _permanentlyDeleteCurrent() async {
    final photo = _currentPhoto;
    if (photo == null || !photo.isTrashed) return;
    final removedIndex = _currentIndex;
    final messenger = ScaffoldMessenger.of(context);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(photo.isVideo ? '彻底删除这个视频？' : '彻底删除这张照片？'),
        content: const Text(
          '将调用系统相册永久删除原文件并清空本地记录，此操作不可撤销。',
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
            child: const Text('彻底删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      final deleted =
          await PhotoManager.editor.deleteWithIds([photo.mediaStoreId]);
      if (deleted.isEmpty || !mounted) return;
      await ref
          .read(appDatabaseProvider)
          .permanentlyDeletePhotos([photo.photoId]);
      if (!mounted) return;
      ref.read(dataRevisionProvider.notifier).state++;
      _removeItemAtAndSync(removedIndex);
      showAppSnackBarWithMessenger(messenger, photo.isVideo ? '已彻底删除视频' : '已彻底删除照片');
    } catch (e) {
      if (!mounted) return;
      showAppSnackBarWithMessenger(messenger, '彻底删除失败：$e');
    }
  }

  Future<void> _requeueForAi() async {
    final photo = _currentPhoto;
    if (photo == null || photo.isVideo || photo.isTrashed || _reclassifying) {
      return;
    }
    final targetPhotoId = photo.photoId;
    setState(() {
      _reclassifying = true;
      _lastReclassifyMessage = null;
      _lastReclassifyOk = null;
    });
    _refreshDetailsSheet?.call();
    try {
      final result = await ref
          .read(classificationPipelineProvider.notifier)
          .reclassifySinglePhoto(targetPhotoId);
      if (!mounted) return;
      if (result.photo != null) {
        setState(() {
          final copy = List<PhotoWithClassification>.from(_photos);
          final idx = copy.indexWhere((e) => e.photoId == targetPhotoId);
          if (idx >= 0) {
            copy[idx] = result.photo!;
            _photos = copy;
          }
        });
      }
      _lastReclassifyMessage = result.message;
      _lastReclassifyOk = result.ok;
      showAppSnackBar(context, result.message);
    } catch (e) {
      if (!mounted) return;
      final msg = '重新识别失败：$e';
      _lastReclassifyMessage = msg;
      _lastReclassifyOk = false;
      showAppSnackBar(context, msg);
    } finally {
      if (mounted) {
        setState(() => _reclassifying = false);
        _refreshDetailsSheet?.call();
      }
    }
  }

  Future<void> _addCurrentToCharacterGlossary() async {
    final photo = _currentPhoto;
    if (photo == null) return;
    final asset = await AssetEntity.fromId(photo.mediaStoreId);
    if (!mounted) return;
    if (asset == null) {
      showAppSnackBar(context, '原图不可访问，无法提取角色特征');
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
    PhotoWithClassification photo, {
    bool forceChoose = false,
  }) async {
    final trimmed = photo.relativePath.trim();
    if (trimmed.isEmpty || _openingFolder) return;
    setState(() => _openingFolder = true);
    try {
      final nativeOps = ref.read(nativeFileOpsServiceProvider);
      final options = await nativeOps.queryFolderOpeners(
        folderPath: trimmed,
        mediaStoreId: photo.mediaStoreId,
        mimeType: photo.mimeType,
        isVideo: photo.isVideo,
      );
      if (!mounted) return;

      final settings = ref.read(settingsProvider);
      final savedDefaultId = settings.defaultFolderOpenerId.trim();

      if (!forceChoose && savedDefaultId.isNotEmpty) {
        FolderOpenerOption? matched;
        for (final opt in options) {
          if (opt.id == savedDefaultId) {
            matched = opt;
            break;
          }
        }
        if (matched != null) {
          final ok = await nativeOps.openFolderWithOption(
            option: matched,
            folderPath: trimmed,
            mediaStoreId: photo.mediaStoreId,
            mimeType: photo.mimeType,
            isVideo: photo.isVideo,
          );
          if (!mounted || ok) return;
          // 默认应用启动失败时自动清除失效默认，避免死锁，并继续弹出列表重选。
          await ref.read(settingsProvider.notifier).update(
                settings.copyWith(
                  defaultFolderOpenerId: '',
                  defaultFolderOpenerLabel: '',
                ),
              );
          if (!mounted) return;
          showAppSnackBar(context, '默认应用「${matched.label}」启动失败，请重新选择');
        } else {
          await ref.read(settingsProvider.notifier).update(
                settings.copyWith(
                  defaultFolderOpenerId: '',
                  defaultFolderOpenerLabel: '',
                ),
              );
          if (!mounted) return;
          showAppSnackBar(context, '原默认定位应用不可用，请重新选择');
        }
      }

      final currentSettings = ref.read(settingsProvider);
      final picked = await showModalBottomSheet<FolderOpenerPickResult>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) => FolderOpenerPickerSheet(
          folderPath: trimmed,
          options: options,
          currentDefaultId: currentSettings.defaultFolderOpenerId,
          onCopyPath: () async {
            await Clipboard.setData(ClipboardData(text: trimmed));
            if (!ctx.mounted) return;
            Navigator.of(ctx).pop();
            if (!mounted) return;
            showAppSnackBar(context, '已复制文件夹路径');
          },
          onClearDefault: () async {
            final latest = ref.read(settingsProvider);
            await ref.read(settingsProvider.notifier).update(
                  latest.copyWith(
                    defaultFolderOpenerId: '',
                    defaultFolderOpenerLabel: '',
                  ),
                );
            if (!mounted) return;
            showAppSnackBar(context, '已切换为：每次手动选择');
          },
        ),
      );
      if (picked == null || !mounted) return;

      final selectedOption = picked.option;
      if (picked.setAsDefault) {
        final latest = ref.read(settingsProvider);
        await ref.read(settingsProvider.notifier).update(
              latest.copyWith(
                defaultFolderOpenerId: selectedOption.id,
                defaultFolderOpenerLabel: selectedOption.label,
              ),
            );
      }

      final ok = await nativeOps.openFolderWithOption(
        option: selectedOption,
        folderPath: trimmed,
        mediaStoreId: photo.mediaStoreId,
        mimeType: photo.mimeType,
        isVideo: photo.isVideo,
      );
      if (!mounted) return;
      if (ok) {
        if (picked.setAsDefault) {
          showAppSnackBar(
            context,
            '已设「${selectedOption.label}」为默认（长按定位或设置页可改回每次选择）',
          );
        }
        return;
      }
      if (picked.setAsDefault) {
        final latest = ref.read(settingsProvider);
        await ref.read(settingsProvider.notifier).update(
              latest.copyWith(
                defaultFolderOpenerId: '',
                defaultFolderOpenerLabel: '',
              ),
            );
      }
      await Clipboard.setData(ClipboardData(text: trimmed));
      if (!mounted) return;
      showAppSnackBar(context, '无法启动「${selectedOption.label}」，已复制文件夹路径');
    } finally {
      if (mounted) setState(() => _openingFolder = false);
    }
  }

  Future<void> _showDetailsSheet() async {
    final photo = _currentPhoto;
    if (photo == null) return;
    final template = ref.read(settingsProvider).namingTemplate;
    final targetPhotoId = photo.photoId;
    _lastReclassifyMessage = null;
    _lastReclassifyOk = null;
    var sheetActive = true;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          _refreshDetailsSheet = () {
            if (sheetActive && sheetCtx.mounted) {
              setSheetState(() {});
            }
          };
          final latestPhoto = _photos.firstWhere(
            (e) => e.photoId == targetPhotoId,
            orElse: () => _currentPhoto ?? photo,
          );
          return PhotoMetaSheet(
            photo: latestPhoto,
            namingTemplate: template,
            reclassifyFeedback: _lastReclassifyMessage,
            reclassifyOk: _lastReclassifyOk,
            onPlayVideo: () {
              Navigator.of(ctx).pop();
              setState(() => _videoAutoPlaySignal++);
            },
            onOpenFolder: () {
              Navigator.of(ctx).pop();
              _openFolder(latestPhoto);
            },
            onChooseFolderOpener: () {
              Navigator.of(ctx).pop();
              _openFolder(latestPhoto, forceChoose: true);
            },
            onEditSuggestedTitle: latestPhoto.isVideo || latestPhoto.isTrashed
                ? null
                : () {
                    Navigator.of(ctx).pop();
                    _editSuggestedTitle();
                  },
          );
        },
      ),
    );
    sheetActive = false;
    _refreshDetailsSheet = null;
    _lastReclassifyMessage = null;
    _lastReclassifyOk = null;
  }

  /// 弹出参考图 3 的右下角悬浮磨砂「更多」菜单，将低频操作统一收口。
  Future<void> _showMoreMenu() async {
    final photo = _currentPhoto;
    if (photo == null || photo.isTrashed) return;
    _chromeAutoHideTimer?.cancel();
    if (!_moreMenuOpen) {
      setState(() => _moreMenuOpen = true);
    }
    VoidCallback? selectedAction;
    try {
      final hasPath = photo.relativePath.trim().isNotEmpty;
      final defaultOpenerLabel =
          ref.read(settingsProvider).defaultFolderOpenerLabel.trim();
      final mediaQuery = MediaQuery.of(context);
      final bottomOffset = mediaQuery.viewPadding.bottom + 94.0;
      final maxMenuHeight = (mediaQuery.size.height * 0.62).clamp(220.0, 540.0);

      selectedAction = await showGeneralDialog<VoidCallback?>(
        context: context,
        barrierDismissible: true,
        barrierLabel: '关闭更多菜单',
        barrierColor: Colors.black.withValues(alpha: 0.14),
        transitionDuration: const Duration(milliseconds: 180),
        pageBuilder: (dialogCtx, animation, secondaryAnimation) {
          final isDark = Theme.of(dialogCtx).brightness == Brightness.dark;
          final scheme = Theme.of(dialogCtx).colorScheme;
          final bgColor = isDark
              ? const Color(0xD91F2430)
              : const Color(0xEBFFFFFF);
          final borderColor = isDark
              ? Colors.white.withValues(alpha: 0.16)
              : Colors.white.withValues(alpha: 0.85);
          final dividerColor = scheme.outlineVariant.withValues(
            alpha: isDark ? 0.36 : 0.45,
          );

          List<Widget> buildItems() {
            void pick(VoidCallback action) {
              Navigator.of(dialogCtx).pop(action);
            }

            if (photo.isVideo) {
              return [
                MoreMenuTile(
                  icon: Icons.info_outline_rounded,
                  label: '详情',
                  onTap: () => pick(_showDetailsSheet),
                ),
                MoreMenuTile(
                  icon: Icons.drive_file_rename_outline_rounded,
                  label: '修改文件名',
                  enabled: !_organizing,
                  onTap: () => pick(_renameCurrent),
                ),
                MoreMenuTile(
                  icon: Icons.drive_file_move_outline,
                  label: '移至视频目录',
                  enabled: !_organizing,
                  onTap: () => pick(_moveVideoToAppFolder),
                ),
                if (hasPath)
                  MoreMenuTile(
                    icon: Icons.my_location_rounded,
                    label: '定位文件所在位置',
                    subtitle: defaultOpenerLabel.isNotEmpty
                        ? '默认：$defaultOpenerLabel（长按重选）'
                        : null,
                    onTap: () => pick(() => _openFolder(photo)),
                    onLongPress: () =>
                        pick(() => _openFolder(photo, forceChoose: true)),
                  ),
              ];
            }

            return [
              MoreMenuTile(
                icon: Icons.info_outline_rounded,
                label: '详情',
                onTap: () => pick(_showDetailsSheet),
              ),
              MoreMenuTile(
                icon: Icons.label_outline_rounded,
                label: '改分类',
                onTap: () => pick(_changeCategory),
              ),
              MoreMenuTile(
                icon: Icons.title_rounded,
                label: '编辑智能标题',
                onTap: () => pick(_editSuggestedTitle),
              ),
              MoreMenuTile(
                icon: Icons.auto_awesome_outlined,
                label: _reclassifying ? '识别中…' : '重新 AI 分类',
                enabled: !_reclassifying,
                loading: _reclassifying,
                onTap: () => pick(_requeueForAi),
              ),
              MoreMenuTile(
                icon: Icons.person_add_alt_1_outlined,
                label: '记入角色词典',
                onTap: () => pick(_addCurrentToCharacterGlossary),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 4,
                ),
                child: Divider(height: 1, thickness: 0.8, color: dividerColor),
              ),
              MoreMenuTile(
                icon: Icons.drive_file_rename_outline_rounded,
                label: '修改文件名',
                enabled: !_organizing,
                onTap: () => pick(_renameCurrent),
              ),
              MoreMenuTile(
                icon: Icons.drive_file_move_outline,
                label: '物理移动到',
                enabled: !_organizing,
                onTap: () => pick(_physicalMoveToFolderCurrent),
              ),
              if (hasPath)
                MoreMenuTile(
                  icon: Icons.my_location_rounded,
                  label: '定位文件所在位置',
                  subtitle: defaultOpenerLabel.isNotEmpty
                      ? '默认：$defaultOpenerLabel（长按重选）'
                      : null,
                  onTap: () => pick(() => _openFolder(photo)),
                  onLongPress: () =>
                      pick(() => _openFolder(photo, forceChoose: true)),
                ),
            ];
          }

          return Stack(
            children: [
              Positioned(
                right: 16,
                bottom: bottomOffset,
                child: Material(
                  color: Colors.transparent,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minWidth: 216,
                      maxWidth: 248,
                      maxHeight: maxMenuHeight,
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(22),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                        child: Container(
                          decoration: BoxDecoration(
                            color: bgColor,
                            borderRadius: BorderRadius.circular(22),
                            border: Border.all(color: borderColor, width: 0.9),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(
                                  alpha: isDark ? 0.42 : 0.16,
                                ),
                                blurRadius: 24,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: buildItems(),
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
              alignment: Alignment.bottomRight,
              child: child,
            ),
          );
        },
      );
    } finally {
      if (mounted) {
        setState(() => _moreMenuOpen = false);
      } else {
        _moreMenuOpen = false;
      }
      if (mounted && _isCurrentVideoPlaying) {
        _scheduleAutoHideChromeForVideo();
      }
    }

    if (mounted && selectedAction != null) {
      selectedAction();
    }
  }

  void _onPointerDown(PointerDownEvent event) {
    final wasMultiTouch = _pointerCount >= 2;
    _activePointers.add(event.pointer);
    final nextCount = _activePointers.length;
    final isMultiTouch = nextCount >= 2;
    if (wasMultiTouch != isMultiTouch || (isMultiTouch && _dragOffsetY != 0)) {
      setState(() {
        _pointerCount = nextCount;
        if (isMultiTouch && _dragOffsetY != 0) {
          _dragOffsetY = 0.0;
        }
      });
    } else {
      _pointerCount = nextCount;
    }
  }

  void _onPointerUpOrCancel(PointerEvent event) {
    final wasMultiTouch = _pointerCount >= 2;
    _activePointers.remove(event.pointer);
    final nextCount = _activePointers.length;
    final isMultiTouch = nextCount >= 2;
    if (wasMultiTouch != isMultiTouch) {
      setState(() => _pointerCount = nextCount);
    } else {
      _pointerCount = nextCount;
    }
  }

  void _onVerticalDragUpdate(DragUpdateDetails details) {
    if (_isZoomed || _pointerCount >= 2) return;
    if (details.delta.dy > 0 || _dragOffsetY > 0) {
      setState(() {
        _dragOffsetY = (_dragOffsetY + details.delta.dy).clamp(0.0, 260.0);
      });
    }
  }

  void _onVerticalDragEnd(DragEndDetails details) {
    if (_isZoomed || _pointerCount >= 2) {
      if (_dragOffsetY != 0) {
        setState(() => _dragOffsetY = 0.0);
      }
      return;
    }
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

  void _onVerticalDragCancel() {
    if (_dragOffsetY != 0) {
      setState(() => _dragOffsetY = 0.0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final photo = _currentPhoto;
    final bgOpacity = (1.0 - (_dragOffsetY / 320.0)).clamp(0.35, 1.0);
    final dragScale = (1.0 - (_dragOffsetY / 900.0)).clamp(0.84, 1.0);
    final lockOuterGestures = _isZoomed || _isVideoScrubbing || _pointerCount >= 2;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.black,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: Scaffold(
        resizeToAvoidBottomInset: false,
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
                : Listener(
                    behavior: HitTestBehavior.translucent,
                    onPointerDown: _onPointerDown,
                    onPointerUp: _onPointerUpOrCancel,
                    onPointerCancel: _onPointerUpOrCancel,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onTap: () =>
                              setState(() => _chromeVisible = !_chromeVisible),
                          onVerticalDragUpdate:
                              lockOuterGestures ? null : _onVerticalDragUpdate,
                          onVerticalDragEnd:
                              lockOuterGestures ? null : _onVerticalDragEnd,
                          onVerticalDragCancel:
                              lockOuterGestures ? null : _onVerticalDragCancel,
                          child: Transform.translate(
                            offset: Offset(0, _dragOffsetY),
                            child: Transform.scale(
                              scale: dragScale,
                              child: PageView.builder(
                                controller: _pageController,
                                physics: lockOuterGestures
                                    ? const NeverScrollableScrollPhysics()
                                    : const PageScrollPhysics(),
                                itemCount: _photos.length,
                                onPageChanged: (idx) {
                                  _chromeAutoHideTimer?.cancel();
                                  _teachAiAutoHideTimer?.cancel();
                                  setState(() {
                                    _currentIndex = idx;
                                    _isZoomed = false;
                                    _isVideoScrubbing = false;
                                    _isCurrentVideoPlaying = false;
                                    _chromeVisible = true;
                                    _dragOffsetY = 0.0;
                                    _teachAiPrompt = null;
                                  });
                                },
                                itemBuilder: (context, idx) {
                                  final item = _photos[idx];
                                  if (item.isVideo) {
                                    return _InlineVideoSlide(
                                      key: ValueKey(item.photoId),
                                      photo: item,
                                      durationLabel: AppFormatters.formatDurationMs(
                                        item.durationMs,
                                      ),
                                      isActive: idx == _currentIndex,
                                      chromeVisible: _chromeVisible,
                                      autoPlaySignal: idx == _currentIndex
                                          ? _videoAutoPlaySignal
                                          : 0,
                                      onToggleChrome: () {
                                        setState(
                                          () => _chromeVisible = !_chromeVisible,
                                        );
                                        if (_chromeVisible) {
                                          _scheduleAutoHideChromeForVideo();
                                        } else {
                                          _chromeAutoHideTimer?.cancel();
                                        }
                                      },
                                      onPlayingChanged: (playing) {
                                        if (idx != _currentIndex) return;
                                        if (_isCurrentVideoPlaying != playing) {
                                          setState(
                                            () => _isCurrentVideoPlaying =
                                                playing,
                                          );
                                        }
                                        if (playing) {
                                          _scheduleAutoHideChromeForVideo();
                                        } else {
                                          _chromeAutoHideTimer?.cancel();
                                        }
                                      },
                                      onScrubbingChanged: (scrubbing) {
                                        if (idx == _currentIndex &&
                                            _isVideoScrubbing != scrubbing) {
                                          setState(
                                            () => _isVideoScrubbing = scrubbing,
                                          );
                                          if (scrubbing) {
                                            _chromeAutoHideTimer?.cancel();
                                          } else {
                                            _scheduleAutoHideChromeForVideo();
                                          }
                                        }
                                      },
                                      onOpenExternalFallback:
                                          _openVideoExternally,
                                      onFrameCaptured:
                                          _handleVideoFrameCaptured,
                                    );
                                  }
                                  return _ZoomablePhotoSlide(
                                    key: ValueKey(item.photoId),
                                    photo: item,
                                    isGif: _isGifPhoto(item),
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
                                          _buildTopSubtitle(photo),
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
                                  AnimatedFloatingOverlay(
                                    visible: _reclassifying,
                                    slideBegin: const Offset(0.16, 0),
                                    scaleBegin: 0.90,
                                    scaleAlignment: Alignment.centerRight,
                                    child: Container(
                                      margin: const EdgeInsets.only(right: 4),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.white
                                            .withValues(alpha: 0.16),
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          SizedBox(
                                            width: 11,
                                            height: 11,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 1.8,
                                              color: Colors.white,
                                            ),
                                          ),
                                          SizedBox(width: 5),
                                          Text(
                                            '识别中…',
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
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
                      ),
                      // 现场纠偏顺手教 AI 非阻塞引导轻条（悬浮于底栏上方）
                      if (_teachAiPrompt != null &&
                          _teachAiPrompt!.photoId == photo.photoId)
                        AnimatedPositioned(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          left: 16,
                          right: 16,
                          bottom: _chromeVisible ? 98 : 24,
                          child: SafeArea(
                            top: false,
                            child: Center(
                              child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 520),
                                child: LiquidGlassSurface(
                                  borderRadius: BorderRadius.circular(20),
                                  blurSigma: 16,
                                  padding: const EdgeInsets.fromLTRB(
                                    14,
                                    10,
                                    8,
                                    10,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        _teachAiPrompt!.icon,
                                        size: 18,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          _teachAiPrompt!.message,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall
                                              ?.copyWith(
                                                fontWeight: FontWeight.w600,
                                              ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      FilledButton.tonal(
                                        style: FilledButton.styleFrom(
                                          minimumSize: const Size(0, 34),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                            vertical: 8,
                                          ),
                                          shape: const StadiumBorder(),
                                          tapTargetSize:
                                              MaterialTapTargetSize.shrinkWrap,
                                        ),
                                        onPressed: _teachingBusy
                                            ? null
                                            : _teachAiPrompt!.onAction,
                                        child: Text(
                                          _teachAiPrompt!.actionLabel,
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: '关闭提示',
                                        visualDensity: VisualDensity.compact,
                                        iconSize: 16,
                                        padding: const EdgeInsets.all(4),
                                        constraints: const BoxConstraints(
                                          minWidth: 28,
                                          minHeight: 28,
                                        ),
                                        onPressed: _dismissTeachAiPrompt,
                                        icon: const Icon(Icons.close_rounded),
                                      ),
                                    ],
                                  ),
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
                                  child: (photo.isVideo && _isCurrentVideoPlaying)
                                      ? Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 6,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(0xBA101522),
                                            borderRadius:
                                                BorderRadius.circular(28),
                                            border: Border.all(
                                              color: const Color(0x2EFFFFFF),
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.spaceAround,
                                            children: _buildBottomActions(
                                              photo,
                                              darkSurface: true,
                                            ),
                                          ),
                                        )
                                      : LiquidGlassSurface(
                                          borderRadius:
                                              BorderRadius.circular(28),
                                          blurSigma: 14,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 6,
                                          ),
                                          child: Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.spaceAround,
                                            children: _buildBottomActions(photo),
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
      ),
    );
  }

  String _buildTopSubtitle(PhotoWithClassification photo) {
    final parts = <String>[
      if (photo.isTrashed) '回收站',
      if (photo.isVideo)
        photo.durationMs > 0
            ? '视频 ${AppFormatters.formatDurationMs(photo.durationMs)}'
            : '视频'
      else if (_isGifPhoto(photo))
        'GIF 动图',
      AppFormatters.formatDateTimeMinute(photo.dateTaken ?? photo.dateModified),
      if (_photos.length > 1) '${_currentIndex + 1}/${_photos.length}',
    ];
    return parts.join(' · ');
  }

  List<Widget> _buildBottomActions(
    PhotoWithClassification photo, {
    bool darkSurface = false,
  }) {
    if (photo.isTrashed) {
      return [
        ViewerActionButton(
          icon: Icons.restore_from_trash_rounded,
          label: '恢复',
          onTap: _restoreCurrentFromTrash,
          darkSurface: darkSurface,
        ),
        ViewerActionButton(
          icon: Icons.info_outline_rounded,
          label: '详情',
          onTap: _showDetailsSheet,
          darkSurface: darkSurface,
        ),
        ViewerActionButton(
          icon: Icons.delete_forever_rounded,
          label: '彻底删除',
          onTap: _permanentlyDeleteCurrent,
          destructive: true,
          darkSurface: darkSurface,
        ),
      ];
    }

    if (photo.isVideo) {
      return [
        ViewerActionButton(
          icon: Icons.share_outlined,
          label: '分享',
          onTap: _shareCurrent,
          darkSurface: darkSurface,
        ),
        ViewerActionButton(
          icon: photo.isFavorite
              ? Icons.favorite_rounded
              : Icons.favorite_border_rounded,
          label: photo.isFavorite ? '已收藏' : '收藏',
          onTap: _toggleFavoriteCurrent,
          destructive: photo.isFavorite,
          darkSurface: darkSurface,
        ),
        ViewerActionButton(
          icon: Icons.drive_file_move_outline,
          label: _organizing ? '移动中' : '移至视频目录',
          onTap: _organizing ? null : _moveVideoToAppFolder,
          darkSurface: darkSurface,
        ),
        ViewerActionButton(
          icon: Icons.delete_outline_rounded,
          label: '删除',
          onTap: _moveCurrentToTrash,
          destructive: true,
          darkSurface: darkSurface,
        ),
        ViewerActionButton(
          icon: Icons.pending_outlined,
          label: '更多',
          selected: _moreMenuOpen,
          onTap: _showMoreMenu,
          darkSurface: darkSurface,
        ),
      ];
    }

    return [
      ViewerActionButton(
        icon: Icons.share_outlined,
        label: '分享',
        onTap: _shareCurrent,
        darkSurface: darkSurface,
      ),
      ViewerActionButton(
        icon: Icons.edit_outlined,
        label: '编辑',
        onTap: _organizing ? null : _editCurrentPhoto,
        darkSurface: darkSurface,
      ),
      ViewerActionButton(
        icon: photo.isFavorite
            ? Icons.favorite_rounded
            : Icons.favorite_border_rounded,
        label: photo.isFavorite ? '已收藏' : '收藏',
        onTap: _toggleFavoriteCurrent,
        destructive: photo.isFavorite,
        darkSurface: darkSurface,
      ),
      ViewerActionButton(
        icon: Icons.delete_outline_rounded,
        label: '删除',
        onTap: _moveCurrentToTrash,
        destructive: true,
        darkSurface: darkSurface,
      ),
      ViewerActionButton(
        icon: Icons.pending_outlined,
        label: '更多',
        selected: _moreMenuOpen,
        onTap: _showMoreMenu,
        darkSurface: darkSurface,
      ),
    ];
  }
}

class _InlineVideoSlide extends StatefulWidget {
  const _InlineVideoSlide({
    super.key,
    required this.photo,
    required this.durationLabel,
    required this.isActive,
    required this.chromeVisible,
    required this.autoPlaySignal,
    required this.onToggleChrome,
    required this.onPlayingChanged,
    required this.onScrubbingChanged,
    required this.onOpenExternalFallback,
    required this.onFrameCaptured,
  });

  final PhotoWithClassification photo;
  final String durationLabel;
  final bool isActive;
  final bool chromeVisible;
  final int autoPlaySignal;
  final VoidCallback onToggleChrome;
  final ValueChanged<bool> onPlayingChanged;
  final ValueChanged<bool> onScrubbingChanged;
  final VoidCallback onOpenExternalFallback;
  final ValueChanged<VideoFrameCaptureResult> onFrameCaptured;

  @override
  State<_InlineVideoSlide> createState() => _InlineVideoSlideState();
}

class _InlineVideoSlideState extends State<_InlineVideoSlide>
    with WidgetsBindingObserver {
  InlineVideoController? _controller;
  double? _scrubValueMs;
  bool _hasStarted = false;
  bool _capturingFrame = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didUpdateWidget(covariant _InlineVideoSlide oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive && !widget.isActive) {
      _releasePlayer();
    }
    if (oldWidget.chromeVisible != widget.chromeVisible) {
      _controller?.setProgressPollingEnabled(widget.chromeVisible);
    }
    if (widget.isActive && widget.autoPlaySignal != oldWidget.autoPlaySignal) {
      _startOrTogglePlay();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      _controller?.pause();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.dispose();
    _controller = null;
    super.dispose();
  }

  void _releasePlayer() {
    final ctrl = _controller;
    _controller = null;
    ctrl?.removeListener(_onControllerChanged);
    ctrl?.dispose();
    if (mounted) {
      setState(() {
        _hasStarted = false;
        _scrubValueMs = null;
      });
    }
  }

  void _onControllerChanged() {
    if (!mounted) return;
    widget.onPlayingChanged(_controller?.isPlaying ?? false);
    setState(() {});
  }

  Future<void> _startOrTogglePlay() async {
    final existing = _controller;
    if (existing != null && existing.isReady) {
      await existing.togglePlayPause();
      return;
    }
    if (existing != null && existing.isInitializing) {
      return;
    }
    _releasePlayer();
    final ctrl = InlineVideoController()
      ..setProgressPollingEnabled(widget.chromeVisible)
      ..addListener(_onControllerChanged);
    setState(() {
      _controller = ctrl;
      _hasStarted = true;
    });

    String? filePath;
    if (widget.photo.contentUri.trim().isNotEmpty &&
        !widget.photo.contentUri.trim().startsWith('content://')) {
      filePath = widget.photo.contentUri.trim();
    }
    final hasNumericMediaId =
        int.tryParse(widget.photo.mediaStoreId.trim()) != null;
    if (!hasNumericMediaId && (filePath == null || filePath.isEmpty)) {
      try {
        final asset = await AssetEntity.fromId(widget.photo.mediaStoreId);
        final file = await asset?.file;
        if (file != null && file.path.trim().isNotEmpty) {
          filePath = file.path.trim();
        }
      } catch (_) {}
    }
    if (!mounted || _controller != ctrl) return;

    final fallbackRatio = (widget.photo.width > 0 && widget.photo.height > 0)
        ? widget.photo.width / widget.photo.height
        : 16 / 9;
    await ctrl.initialize(
      mediaStoreId: widget.photo.mediaStoreId,
      filePath: filePath,
      fallbackAspectRatio: fallbackRatio,
      fallbackDurationMs: widget.photo.durationMs,
      autoPlay: true,
    );
  }

  Future<void> _captureCurrentFrame() async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.isReady || _capturingFrame) return;
    setState(() => _capturingFrame = true);
    try {
      final posMs = _scrubValueMs?.round() ?? ctrl.positionMs;
      final res = await ctrl.captureCurrentFrame(positionMs: posMs);
      if (!mounted) return;
      widget.onFrameCaptured(res);
    } finally {
      if (mounted) {
        setState(() => _capturingFrame = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = _controller;
    final isReady = ctrl != null && ctrl.isReady && ctrl.textureId != null;
    final isInitializing = ctrl != null && ctrl.isInitializing;
    final isPlaying = ctrl?.isPlaying ?? false;
    final isCompleted = ctrl?.isCompleted ?? false;
    final isMuted = ctrl?.isMuted ?? false;
    final errorMessage = ctrl?.errorMessage;
    final durationMs = (ctrl != null && ctrl.durationMs > 0)
        ? ctrl.durationMs
        : widget.photo.durationMs;
    final safeMaxMs = durationMs > 0 ? durationMs.toDouble() : 1.0;

    return Stack(
      fit: StackFit.expand,
      children: [
        // 画面主体：起播就绪后显示原生 Texture 视频帧，否则展示高清封面
        GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: isReady ? widget.onToggleChrome : null,
          child: Center(
            child: isReady
                ? AspectRatio(
                    aspectRatio: ctrl.aspectRatio > 0 ? ctrl.aspectRatio : 16 / 9,
                    child: RepaintBoundary(
                      child: ctrl.quarterTurns != 0
                          ? RotatedBox(
                              quarterTurns: ctrl.quarterTurns,
                              child: Texture(textureId: ctrl.textureId!),
                            )
                          : Texture(textureId: ctrl.textureId!),
                    ),
                  )
                : Hero(
                    tag: 'photo_${widget.photo.photoId}',
                    child: AssetThumbnail(
                      mediaStoreId: widget.photo.mediaStoreId,
                      size: 1080,
                      fit: BoxFit.contain,
                      fullResolution: false,
                    ),
                  ),
          ),
        ),

        // 居中播放 / 加载 / 重播 / 错误提示
        Center(
          child: AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 180),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.86, end: 1.0).animate(animation),
                child: child,
              ),
            ),
            child: (!_hasStarted ||
                    isInitializing ||
                    isCompleted ||
                    !isPlaying ||
                    errorMessage != null)
                ? (errorMessage != null
                    ? Container(
                        key: const ValueKey('vid_err'),
                        margin: const EdgeInsets.symmetric(horizontal: 28),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.18),
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              errorMessage,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12.5,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: _startOrTogglePlay,
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: Colors.white,
                                    side:
                                        const BorderSide(color: Colors.white54),
                                  ),
                                  icon: const Icon(Icons.refresh_rounded,
                                      size: 16),
                                  label: const Text('重试'),
                                ),
                                FilledButton.icon(
                                  onPressed: widget.onOpenExternalFallback,
                                  icon: const Icon(
                                    Icons.open_in_new_rounded,
                                    size: 16,
                                  ),
                                  label: const Text('外部打开'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      )
                    : (widget.chromeVisible ||
                            !_hasStarted ||
                            isInitializing ||
                            isCompleted)
                        ? Column(
                            key: ValueKey(
                              'vid_ctl_${_hasStarted}_${isInitializing}_${isCompleted}_$isPlaying',
                            ),
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Semantics(
                                button: true,
                                label: isCompleted
                                    ? '重播视频'
                                    : (isPlaying ? '暂停视频' : '播放视频'),
                                child: Material(
                                  type: MaterialType.transparency,
                                  child: InkWell(
                                    customBorder: const CircleBorder(),
                                    onTap: isInitializing
                                        ? null
                                        : _startOrTogglePlay,
                                    child: Container(
                                      padding: const EdgeInsets.all(18),
                                      decoration: BoxDecoration(
                                        color: const Color(0x9E101522),
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: const Color(0x38FFFFFF),
                                          width: 1.0,
                                        ),
                                      ),
                                      child: isInitializing
                                          ? const SizedBox(
                                              width: 34,
                                              height: 34,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2.6,
                                                color: Colors.white,
                                              ),
                                            )
                                          : Icon(
                                              isCompleted
                                                  ? Icons.replay_rounded
                                                  : (isPlaying
                                                      ? Icons.pause_rounded
                                                      : Icons
                                                          .play_arrow_rounded),
                                              size: 40,
                                              color: Colors.white,
                                            ),
                                    ),
                                  ),
                                ),
                              ),
                              if (!_hasStarted &&
                                  widget.photo.durationMs > 0) ...[
                                const SizedBox(height: 12),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.56),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color:
                                          Colors.white.withValues(alpha: 0.24),
                                      width: 0.8,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.videocam_rounded,
                                        size: 13,
                                        color: Colors.white,
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        widget.durationLabel,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          fontFeatures: [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          )
                        : const SizedBox.shrink(key: ValueKey('vid_hidden')))
                : const SizedBox.shrink(key: ValueKey('vid_playing')),
          ),
        ),

        // 内嵌播放控制条（悬浮于底部操作栏上方，随 chromeVisible 显隐）
        if (isReady)
          AnimatedPositioned(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            left: 16,
            right: 16,
            bottom: widget.chromeVisible ? 96 : -96,
            child: SafeArea(
              top: false,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xBA101522),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: const Color(0x2EFFFFFF),
                      ),
                    ),
                    child: ValueListenableBuilder<int>(
                      valueListenable: ctrl.positionMsNotifier,
                      builder: (context, livePosMs, _) {
                        final curPos = _scrubValueMs?.round() ?? livePosMs;
                        final curSlider =
                            curPos.toDouble().clamp(0.0, safeMaxMs);
                        return Row(
                          children: [
                            IconButton(
                              tooltip: isCompleted
                                  ? '重播'
                                  : (isPlaying ? '暂停' : '播放'),
                              visualDensity: VisualDensity.compact,
                              onPressed: _startOrTogglePlay,
                              icon: Icon(
                                isCompleted
                                    ? Icons.replay_rounded
                                    : (isPlaying
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded),
                                color: Colors.white,
                                size: 22,
                              ),
                            ),
                            Text(
                              AppFormatters.formatDurationMs(curPos),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                            Expanded(
                              child: SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  trackHeight: 2.5,
                                  thumbShape: const RoundSliderThumbShape(
                                    enabledThumbRadius: 6,
                                  ),
                                  overlayShape: const RoundSliderOverlayShape(
                                    overlayRadius: 12,
                                  ),
                                  activeTrackColor: Colors.white,
                                  inactiveTrackColor:
                                      Colors.white.withValues(alpha: 0.30),
                                  thumbColor: Colors.white,
                                ),
                                child: Slider(
                                  value: curSlider,
                                  min: 0.0,
                                  max: safeMaxMs,
                                  onChangeStart: (_) {
                                    widget.onScrubbingChanged(true);
                                  },
                                  onChanged: (v) {
                                    setState(() => _scrubValueMs = v);
                                  },
                                  onChangeEnd: (v) {
                                    widget.onScrubbingChanged(false);
                                    setState(() => _scrubValueMs = null);
                                    ctrl.seekTo(v.round());
                                  },
                                ),
                              ),
                            ),
                            Text(
                              AppFormatters.formatDurationMs(durationMs),
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.8),
                                fontSize: 11,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: '截帧存图',
                              visualDensity: VisualDensity.compact,
                              onPressed:
                                  _capturingFrame ? null : _captureCurrentFrame,
                              icon: _capturingFrame
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.photo_camera_outlined,
                                      color: Colors.white,
                                      size: 19,
                                    ),
                            ),
                            IconButton(
                              tooltip: isMuted ? '取消静音' : '静音',
                              visualDensity: VisualDensity.compact,
                              onPressed: ctrl.toggleMute,
                              icon: Icon(
                                isMuted
                                    ? Icons.volume_off_rounded
                                    : Icons.volume_up_rounded,
                                color: Colors.white,
                                size: 19,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _ZoomablePhotoSlide extends StatefulWidget {
  const _ZoomablePhotoSlide({
    super.key,
    required this.photo,
    required this.isGif,
    required this.onZoomChanged,
  });

  final PhotoWithClassification photo;
  final bool isGif;
  final ValueChanged<bool> onZoomChanged;

  @override
  State<_ZoomablePhotoSlide> createState() => _ZoomablePhotoSlideState();
}

class _ZoomablePhotoSlideState extends State<_ZoomablePhotoSlide> {
  final TransformationController _transformCtrl = TransformationController();
  TapDownDetails? _doubleTapDetails;
  bool _isZoomed = false;
  bool _isMultiTouch = false;
  bool _lastReportedZoomed = false;

  @override
  void initState() {
    super.initState();
    _transformCtrl.addListener(_onTransformChanged);
  }

  @override
  void dispose() {
    _transformCtrl.removeListener(_onTransformChanged);
    _transformCtrl.dispose();
    super.dispose();
  }

  void _onTransformChanged() {
    _syncZoomState();
  }

  void _syncZoomState({bool? multiTouch}) {
    final scale = _transformCtrl.value.getMaxScaleOnAxis();
    final nextMultiTouch = multiTouch ?? _isMultiTouch;
    final nextZoomed = scale > 1.02 || nextMultiTouch;
    if (_isZoomed != nextZoomed || _isMultiTouch != nextMultiTouch) {
      if (mounted) {
        setState(() {
          _isMultiTouch = nextMultiTouch;
          _isZoomed = nextZoomed;
        });
      } else {
        _isMultiTouch = nextMultiTouch;
        _isZoomed = nextZoomed;
      }
    }
    if (_lastReportedZoomed != nextZoomed) {
      _lastReportedZoomed = nextZoomed;
      widget.onZoomChanged(nextZoomed);
    }
  }

  void _onInteractionStart(ScaleStartDetails details) {
    _syncZoomState(multiTouch: details.pointerCount >= 2);
  }

  void _onInteractionUpdate(ScaleUpdateDetails details) {
    _syncZoomState(multiTouch: details.pointerCount >= 2);
  }

  void _onInteractionEnd(ScaleEndDetails details) {
    final scale = _transformCtrl.value.getMaxScaleOnAxis();
    final stillMultiTouch = details.pointerCount >= 2;
    if (!stillMultiTouch &&
        scale <= 1.02 &&
        _transformCtrl.value != Matrix4.identity()) {
      _isMultiTouch = false;
      _transformCtrl.value = Matrix4.identity();
      _syncZoomState(multiTouch: false);
      return;
    }
    _syncZoomState(multiTouch: stillMultiTouch);
  }

  void _handleDoubleTap() {
    final scale = _transformCtrl.value.getMaxScaleOnAxis();
    if (scale > 1.05) {
      _isMultiTouch = false;
      _transformCtrl.value = Matrix4.identity();
      _syncZoomState(multiTouch: false);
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
        scaleEnabled: true,
        panEnabled: _isZoomed,
        minScale: 1.0,
        maxScale: 5.0,
        clipBehavior: Clip.none,
        onInteractionStart: _onInteractionStart,
        onInteractionUpdate: _onInteractionUpdate,
        onInteractionEnd: _onInteractionEnd,
        child: Center(
          child: Hero(
            tag: 'photo_${widget.photo.photoId}',
            child: AssetThumbnail(
              mediaStoreId: widget.photo.mediaStoreId,
              size: 1440,
              fit: BoxFit.contain,
              fullResolution: true,
              isGif: widget.isGif,
              animateGif: widget.isGif,
            ),
          ),
        ),
      ),
    );
  }
}
