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
import '../../core/utils/media_path_guard.dart';
import '../../core/utils/naming_formatter.dart';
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

/// 原生级全屏沉浸式媒体浏览器（支持照片、GIF 动图、视频与回收站）：
/// - 支持整相簿左右滑切图、双击/双指缩放、下拉跟手关闭、上滑打开详情抽屉；
/// - 动图原字节多帧流畅播放，视频支持应用内原生播放器直接播放（进度条/暂停/静音/重播 + 外部打开兜底）；
/// - 底部悬浮液态玻璃操作栏按媒体类型与回收站状态自适应：
///   - 照片：分享、改分类、物理整理、详情、删除（移入回收站）+ 顶栏/详情重命名；
///   - 视频：分享、重命名、移至视频目录、详情、删除（移入回收站）；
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
  _TeachAiPrompt? _teachAiPrompt;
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

  static String _formatDuration(int durationMs) {
    if (durationMs <= 0) return '00:00';
    final totalSeconds = (durationMs / 1000).round();
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    final mm = minutes.toString().padLeft(2, '0');
    final ss = seconds.toString().padLeft(2, '0');
    if (hours > 0) return '$hours:$mm:$ss';
    return '$mm:$ss';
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
    ref.read(dataRevisionProvider.notifier).state++;
    if (!mounted) return;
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
    if (goGrant == true) {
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
    ref.read(dataRevisionProvider.notifier).state++;
    await _refreshCurrentPhoto();
    if (!mounted) return;

    final updatedPhoto = _currentPhoto ?? photo;
    if (!picked.isSystem && !SystemCategories.isSystemId(picked.id)) {
      _showTeachAiPrompt(
        _TeachAiPrompt(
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

  void _showTeachAiPrompt(_TeachAiPrompt prompt) {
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
      ref.read(dataRevisionProvider.notifier).state++;
      if (!mounted) return;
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
      builder: (ctx) => _EditAiTitleDialog(initialTitle: initialTitle),
    );
    final trimmed = edited?.trim() ?? '';
    if (trimmed.isEmpty || trimmed == initialTitle || !mounted) return;

    await ref.read(appDatabaseProvider).manualOverrideCategory(
          photoIds: [photo.photoId],
          categoryId: photo.categoryId ?? SystemCategories.uncategorized,
          suggestedName: trimmed,
        );
    ref.read(dataRevisionProvider.notifier).state++;
    await _refreshCurrentPhoto();
    _refreshDetailsSheet?.call();
    if (!mounted) return;

    final updatedPhoto = _currentPhoto ?? photo;
    _showTeachAiPrompt(
      _TeachAiPrompt(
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
      builder: (_) => _MoveTargetFolderSheet(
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

  List<_FolderCandidate> _buildFolderCandidates({
    required List<AlbumFolderInfo> albums,
    required List<CategoryRuleModel> categories,
  }) {
    final byPath = <String, _FolderCandidate>{};

    for (final album in albums) {
      final rel = PhysicalOrganizerService.sanitizeTargetRelativeFolder(
        album.relativePath.isNotEmpty ? album.relativePath : album.name,
      );
      if (rel.isEmpty || MediaPathGuard.isAppOrCacheResourcePath(rel, rel)) {
        continue;
      }
      final key = rel.toLowerCase();
      byPath[key] = _FolderCandidate(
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
        () => _FolderCandidate(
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
      byPath[defaultRel.toLowerCase()] = const _FolderCandidate(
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
      builder: (ctx) => _RenameMediaDialog(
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
          reason: '重命名原文件需要开启“所有文件访问权限”。操作全程记录账本，可随时一键撤销。',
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
        showAppSnackBar(context, '已重命名为「$updatedName」');
      } else {
        showAppSnackBar(context, summary.errors.isNotEmpty ? summary.errors.first : '重命名失败');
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
      ref.read(dataRevisionProvider.notifier).state++;
      if (!mounted) return;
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
      ref.read(dataRevisionProvider.notifier).state++;
      if (!mounted) return;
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
      final picked = await showModalBottomSheet<_FolderOpenerPickResult>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) => _FolderOpenerPickerSheet(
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
          return _PhotoMetaSheet(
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
                _MoreMenuTile(
                  icon: Icons.info_outline_rounded,
                  label: '详情',
                  onTap: () => pick(_showDetailsSheet),
                ),
                _MoreMenuTile(
                  icon: Icons.drive_file_rename_outline_rounded,
                  label: '重命名',
                  enabled: !_organizing,
                  onTap: () => pick(_renameCurrent),
                ),
                _MoreMenuTile(
                  icon: Icons.drive_file_move_outline,
                  label: '移至视频目录',
                  enabled: !_organizing,
                  onTap: () => pick(_moveVideoToAppFolder),
                ),
                if (hasPath)
                  _MoreMenuTile(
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
              _MoreMenuTile(
                icon: Icons.info_outline_rounded,
                label: '详情',
                onTap: () => pick(_showDetailsSheet),
              ),
              _MoreMenuTile(
                icon: Icons.label_outline_rounded,
                label: '改分类',
                onTap: () => pick(_changeCategory),
              ),
              _MoreMenuTile(
                icon: Icons.title_rounded,
                label: '编辑智能标题',
                onTap: () => pick(_editSuggestedTitle),
              ),
              _MoreMenuTile(
                icon: Icons.auto_awesome_outlined,
                label: _reclassifying ? '识别中…' : '重新 AI 分类',
                enabled: !_reclassifying,
                loading: _reclassifying,
                onTap: () => pick(_requeueForAi),
              ),
              _MoreMenuTile(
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
              _MoreMenuTile(
                icon: Icons.drive_file_rename_outline_rounded,
                label: '重命名',
                enabled: !_organizing,
                onTap: () => pick(_renameCurrent),
              ),
              _MoreMenuTile(
                icon: Icons.drive_file_move_outline,
                label: '物理移动到',
                enabled: !_organizing,
                onTap: () => pick(_physicalMoveToFolderCurrent),
              ),
              if (hasPath)
                _MoreMenuTile(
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
                                      durationLabel: _formatDuration(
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
                                    12,
                                    8,
                                    6,
                                    8,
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
                                          visualDensity: VisualDensity.compact,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 6,
                                          ),
                                          minimumSize: Size.zero,
                                          tapTargetSize:
                                              MaterialTapTargetSize.shrinkWrap,
                                        ),
                                        onPressed: _teachingBusy
                                            ? null
                                            : _teachAiPrompt!.onAction,
                                        child: Text(
                                          _teachAiPrompt!.actionLabel,
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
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
            ? '视频 ${_formatDuration(photo.durationMs)}'
            : '视频'
      else if (_isGifPhoto(photo))
        'GIF 动图',
      _formatDateTime(photo.dateTaken ?? photo.dateModified),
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
        _ViewerActionButton(
          icon: Icons.restore_from_trash_rounded,
          label: '恢复',
          onTap: _restoreCurrentFromTrash,
          darkSurface: darkSurface,
        ),
        _ViewerActionButton(
          icon: Icons.info_outline_rounded,
          label: '详情',
          onTap: _showDetailsSheet,
          darkSurface: darkSurface,
        ),
        _ViewerActionButton(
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
        _ViewerActionButton(
          icon: Icons.share_outlined,
          label: '分享',
          onTap: _shareCurrent,
          darkSurface: darkSurface,
        ),
        _ViewerActionButton(
          icon: photo.isFavorite
              ? Icons.favorite_rounded
              : Icons.favorite_border_rounded,
          label: photo.isFavorite ? '已收藏' : '收藏',
          onTap: _toggleFavoriteCurrent,
          destructive: photo.isFavorite,
          darkSurface: darkSurface,
        ),
        _ViewerActionButton(
          icon: Icons.drive_file_move_outline,
          label: _organizing ? '移动中' : '移至视频目录',
          onTap: _organizing ? null : _moveVideoToAppFolder,
          darkSurface: darkSurface,
        ),
        _ViewerActionButton(
          icon: Icons.delete_outline_rounded,
          label: '删除',
          onTap: _moveCurrentToTrash,
          destructive: true,
          darkSurface: darkSurface,
        ),
        _ViewerActionButton(
          icon: Icons.pending_outlined,
          label: '更多',
          selected: _moreMenuOpen,
          onTap: _showMoreMenu,
          darkSurface: darkSurface,
        ),
      ];
    }

    return [
      _ViewerActionButton(
        icon: Icons.share_outlined,
        label: '分享',
        onTap: _shareCurrent,
        darkSurface: darkSurface,
      ),
      _ViewerActionButton(
        icon: Icons.edit_outlined,
        label: '编辑',
        onTap: _organizing ? null : _editCurrentPhoto,
        darkSurface: darkSurface,
      ),
      _ViewerActionButton(
        icon: photo.isFavorite
            ? Icons.favorite_rounded
            : Icons.favorite_border_rounded,
        label: photo.isFavorite ? '已收藏' : '收藏',
        onTap: _toggleFavoriteCurrent,
        destructive: photo.isFavorite,
        darkSurface: darkSurface,
      ),
      _ViewerActionButton(
        icon: Icons.delete_outline_rounded,
        label: '删除',
        onTap: _moveCurrentToTrash,
        destructive: true,
        darkSurface: darkSurface,
      ),
      _ViewerActionButton(
        icon: Icons.pending_outlined,
        label: '更多',
        selected: _moreMenuOpen,
        onTap: _showMoreMenu,
        darkSurface: darkSurface,
      ),
    ];
  }

  static String _formatDateTime(DateTime dt) {
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '${dt.year}-$m-$d $hh:$mm';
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
                              _PhotoDetailPageState._formatDuration(curPos),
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
                              _PhotoDetailPageState._formatDuration(durationMs),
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

class _ViewerActionButton extends StatelessWidget {
  const _ViewerActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.destructive = false,
    this.selected = false,
    this.darkSurface = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool destructive;
  final bool selected;
  final bool darkSurface;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = darkSurface
        ? (destructive ? const Color(0xFFFF6B6B) : Colors.white)
        : (destructive ? scheme.error : scheme.onSurface);
    final isDark = darkSurface || Theme.of(context).brightness == Brightness.dark;
    final selectedBg = isDark
        ? Colors.white.withValues(alpha: 0.16)
        : Colors.black.withValues(alpha: 0.08);
    return Expanded(
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: selected ? selectedBg : Colors.transparent,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 20,
                  color: onTap == null ? fg.withValues(alpha: 0.45) : fg,
                ),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: onTap == null ? fg.withValues(alpha: 0.45) : fg,
                    ),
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
    this.reclassifyFeedback,
    this.reclassifyOk,
    required this.onPlayVideo,
    required this.onOpenFolder,
    required this.onChooseFolderOpener,
    this.onEditSuggestedTitle,
  });

  final PhotoWithClassification photo;
  final String namingTemplate;
  final String? reclassifyFeedback;
  final bool? reclassifyOk;
  final VoidCallback onPlayVideo;
  final VoidCallback onOpenFolder;
  final VoidCallback onChooseFolderOpener;
  final VoidCallback? onEditSuggestedTitle;

  @override
  Widget build(BuildContext context) {
    final isVideo = photo.isVideo;
    final isTrashed = photo.isTrashed;
    final trimmedPrivacyReason = photo.privacyHitReason.trim();
    final showPrivacyReason = trimmedPrivacyReason.isNotEmpty ||
        photo.status == PhotoStatus.excluded ||
        photo.status == PhotoStatus.sensitive;
    final privacyReasonText = trimmedPrivacyReason.isNotEmpty
        ? trimmedPrivacyReason
        : '命中系统路径或排除相册规则';
    final renamedPreview = isVideo
        ? photo.displayName
        : NamingFormatter.formatFileName(
            template: namingTemplate,
            categoryName:
                photo.categoryName ?? SystemCategories.uncategorizedName,
            suggestedTitle: photo.suggestedName ?? photo.displayName,
            originalFileName: photo.displayName,
            dateTaken: photo.dateTaken,
            dateModified: photo.dateModified,
          );
    final catColor = Color(
      isVideo
          ? SystemCategories.videosColor
          : (photo.categoryColorValue ?? SystemCategories.uncategorizedColor),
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
                    isVideo ? '视频详情' : '照片详情与 AI 信息',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
                if (isTrashed)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(SystemCategories.trashColor)
                          .withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: const Text(
                      '回收站',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Color(SystemCategories.trashColor),
                      ),
                    ),
                  )
                else if (!isVideo && photo.isManualOverride)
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
            if (isVideo) ...[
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
                      SystemCategories.videosName,
                      style: TextStyle(
                        color: catColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (photo.durationMs > 0)
                    Text(
                      '时长 ${_PhotoDetailPageState._formatDuration(photo.durationMs)}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ),
              if (!isTrashed) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                  ),
                  onPressed: onPlayVideo,
                  icon: const Icon(Icons.play_arrow_rounded, size: 17),
                  label: const Text(
                    '播放视频',
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ] else ...[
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
            ],
            if (reclassifyFeedback != null &&
                reclassifyFeedback!.trim().isNotEmpty) ...[
              const SizedBox(height: 10),
              Builder(
                builder: (context) {
                  final scheme = Theme.of(context).colorScheme;
                  final isOk = reclassifyOk ?? true;
                  final accent = isOk ? scheme.primary : scheme.error;
                  final isDark =
                      Theme.of(context).brightness == Brightness.dark;
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: isDark ? 0.16 : 0.08),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: accent.withValues(alpha: isDark ? 0.34 : 0.22),
                        width: 0.8,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          isOk
                              ? Icons.check_circle_outline_rounded
                              : Icons.info_outline_rounded,
                          size: 15,
                          color: accent,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            reclassifyFeedback!.trim(),
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(
                                  color: scheme.onSurface.withValues(
                                    alpha: 0.88,
                                  ),
                                ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
            if (showPrivacyReason) ...[
              const SizedBox(height: 12),
              Builder(
                builder: (context) {
                  final scheme = Theme.of(context).colorScheme;
                  final isDark =
                      Theme.of(context).brightness == Brightness.dark;
                  final isSensitive =
                      photo.status == PhotoStatus.sensitive ||
                          photo.privacyFlag;
                  final accent = Color(
                    isSensitive
                        ? SystemCategories.duplicatesColor
                        : SystemCategories.excludedColor,
                  );
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: isDark ? 0.16 : 0.09),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: accent.withValues(alpha: isDark ? 0.34 : 0.24),
                        width: 0.9,
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Icon(
                            isSensitive
                                ? Icons.privacy_tip_outlined
                                : Icons.visibility_off_outlined,
                            size: 17,
                            color: accent,
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '隐私/排除原因',
                                style: Theme.of(context)
                                    .textTheme
                                    .labelMedium
                                    ?.copyWith(
                                      color: accent,
                                      fontWeight: FontWeight.w700,
                                    ),
                              ),
                              const SizedBox(height: 3),
                              SelectableText(
                                privacyReasonText,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                      color: scheme.onSurface.withValues(
                                        alpha: 0.88,
                                      ),
                                      height: 1.35,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
            const SizedBox(height: 14),
            _InfoRow(
              label: isVideo ? '文件名' : '原文件名',
              value: photo.displayName,
            ),
            if (!isVideo) ...[
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: _InfoRow(label: '智能标题', value: photo.displayTitle),
                  ),
                  if (onEditSuggestedTitle != null)
                    IconButton(
                      tooltip: '编辑智能标题',
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 30,
                        minHeight: 30,
                      ),
                      padding: EdgeInsets.zero,
                      onPressed: onEditSuggestedTitle,
                      icon: Icon(
                        Icons.edit_outlined,
                        size: 16,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              _InfoRow(label: '命名预览', value: renamedPreview),
            ] else ...[
              const SizedBox(height: 6),
              _InfoRow(
                label: '视频时长',
                value: photo.durationMs > 0
                    ? _PhotoDetailPageState._formatDuration(photo.durationMs)
                    : '未知',
              ),
              const SizedBox(height: 6),
              _InfoRow(
                label: '媒体类型',
                value: photo.mimeType.isEmpty ? 'video/*' : photo.mimeType,
              ),
            ],
            const SizedBox(height: 6),
            _InfoRow(
              label: '尺寸大小',
              value:
                  '${photo.width > 0 ? '${photo.width}×${photo.height}' : '未知'} · $sizeText',
            ),
            if (isTrashed && photo.deletedAt != null) ...[
              const SizedBox(height: 6),
              _InfoRow(
                label: '删除时间',
                value: _PhotoDetailPageState._formatDateTime(photo.deletedAt!),
              ),
            ],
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
                          onLongPress: onChooseFolderOpener,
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
            if (!isVideo && (photo.reason ?? '').isNotEmpty) ...[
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
            if (!isVideo && photo.tags.isNotEmpty) ...[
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
            if (!isVideo) ...[
              const Divider(height: 24),
              _CollapsibleOcrSection(ocrText: photo.ocrText),
            ],
          ],
        ),
      ),
    );
  }
}

/// 图片离线识别 OCR 文本区：按段落/行拆分为清晰卡片，支持 `SelectableText` 自由划词与单段/全文一键复制。
class _CollapsibleOcrSection extends StatefulWidget {
  const _CollapsibleOcrSection({required this.ocrText});

  final String ocrText;

  static List<String> splitSegments(String raw) {
    final normalized = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n').trim();
    if (normalized.isEmpty) return const [];

    // 优先按空行分段；若全文没有空行且存在多行，则按非空行拆分，便于账单/聊天/笔记逐条复制。
    final paragraphs = normalized
        .split(RegExp(r'\n\s*\n+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
    if (paragraphs.length > 1) return paragraphs;

    final lines = normalized
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
    return lines.isNotEmpty ? lines : paragraphs;
  }

  @override
  State<_CollapsibleOcrSection> createState() => _CollapsibleOcrSectionState();
}

class _CollapsibleOcrSectionState extends State<_CollapsibleOcrSection> {
  bool _expanded = true;

  @override
  Widget build(BuildContext context) {
    final segments = _CollapsibleOcrSection.splitSegments(widget.ocrText);
    final hasText = segments.isNotEmpty;
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final runeCount = widget.ocrText.trim().runes.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: hasText
                    ? () => setState(() => _expanded = !_expanded)
                    : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          '图片文字（离线识别）',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context)
                              .textTheme
                              .titleSmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      if (hasText) ...[
                        const SizedBox(width: 6),
                        Text(
                          _expanded ? '收起' : '展开',
                          style:
                              Theme.of(context).textTheme.labelSmall?.copyWith(
                                    color: scheme.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                        ),
                        Icon(
                          _expanded
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          size: 18,
                          color: scheme.primary,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            if (hasText)
              TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: widget.ocrText));
                  showAppSnackBar(context, '已复制全部文字');
                },
                icon: const Icon(Icons.copy_all_rounded, size: 16),
                label: const Text(
                  '复制全部',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        if (!hasText)
          SelectableText(
            '（未识别到明显文字）',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
          )
        else
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            alignment: Alignment.topCenter,
            child: _expanded
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (segments.length > 1)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            '共 ${segments.length} 段 · $runeCount 字，可长按自由划词或点右侧复制单段',
                            style:
                                Theme.of(context).textTheme.labelSmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                          ),
                        ),
                      for (var i = 0; i < segments.length; i++) ...[
                        if (i > 0) const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.fromLTRB(12, 9, 6, 9),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHighest.withValues(
                              alpha: isDark ? 0.42 : 0.58,
                            ),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: scheme.outlineVariant.withValues(
                                alpha: isDark ? 0.42 : 0.55,
                              ),
                              width: 0.8,
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: SelectableText(
                                  segments[i],
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodyMedium
                                      ?.copyWith(height: 1.42),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Tooltip(
                                message: '复制此段',
                                child: IconButton(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.all(6),
                                  constraints: const BoxConstraints(
                                    minWidth: 32,
                                    minHeight: 32,
                                  ),
                                  onPressed: () {
                                    Clipboard.setData(
                                      ClipboardData(text: segments[i]),
                                    );
                                    showAppSnackBar(context, '已复制此段文字');
                                  },
                                  icon: Icon(
                                    Icons.content_copy_rounded,
                                    size: 16,
                                    color: scheme.primary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  )
                : InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => setState(() => _expanded = true),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text(
                        '已收起 · 共 ${segments.length} 段 $runeCount 字，点击展开',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                      ),
                    ),
                  ),
          ),
      ],
    );
  }
}

class _TeachAiPrompt {
  _TeachAiPrompt({
    required this.photoId,
    required this.icon,
    required this.message,
    required this.actionLabel,
    required this.onAction,
  }) : id = DateTime.now().microsecondsSinceEpoch;

  final int id;
  final String photoId;
  final IconData icon;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;
}

class _EditAiTitleDialog extends StatefulWidget {
  const _EditAiTitleDialog({required this.initialTitle});

  final String initialTitle;

  @override
  State<_EditAiTitleDialog> createState() => _EditAiTitleDialogState();
}

class _EditAiTitleDialogState extends State<_EditAiTitleDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialTitle);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _controller.text.trim();
    if (trimmed.isEmpty) return;
    Navigator.of(context).pop(trimmed);
  }

  @override
  Widget build(BuildContext context) {
    final canSubmit = _controller.text.trim().isNotEmpty;
    return AlertDialog(
      title: const Text('编辑智能标题'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '修改后的标题会同步更新本地搜索索引，并保留为人工确认结果。',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            autofocus: true,
            maxLength: 60,
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(
              labelText: '智能标题',
              hintText: '输入更准确的角色名、场景或主题',
              border: OutlineInputBorder(),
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
          onPressed: canSubmit ? _submit : null,
          child: const Text('保存'),
        ),
      ],
    );
  }
}

class _RenameMediaDialog extends StatefulWidget {
  const _RenameMediaDialog({
    required this.initialStem,
    required this.preservedExtension,
    required this.isVideo,
  });

  final String initialStem;
  final String preservedExtension;
  final bool isVideo;

  @override
  State<_RenameMediaDialog> createState() => _RenameMediaDialogState();
}

class _RenameMediaDialogState extends State<_RenameMediaDialog> {
  late final TextEditingController _controller;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialStem);
    _controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.initialStem.length,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final raw = _controller.text.trim();
    final sanitized = NamingFormatter.sanitizeSegment(raw, fallback: '');
    if (raw.isEmpty || sanitized.isEmpty) {
      setState(() => _errorText = '请输入包含有效字符的文件名');
      return;
    }
    Navigator.of(context).pop(raw);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasExt = widget.preservedExtension.isNotEmpty;

    return AlertDialog(
      title: Text(widget.isVideo ? '重命名视频' : '重命名照片'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    autofocus: true,
                    textInputAction: TextInputAction.done,
                    onChanged: (_) {
                      if (_errorText != null) {
                        setState(() => _errorText = null);
                      }
                    },
                    onSubmitted: (_) => _submit(),
                    decoration: InputDecoration(
                      labelText: '新文件名',
                      hintText: '输入文件名（不含扩展名）',
                      errorText: _errorText,
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                if (hasExt) ...[
                  const SizedBox(width: 8),
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        widget.preservedExtension,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            Text(
              hasExt
                  ? '将自动保留原扩展名 ${widget.preservedExtension}，重命名记录可随时在整理账本中撤销。'
                  : '重命名记录将写入整理账本，可随时一键撤销。',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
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
          child: const Text('确认重命名'),
        ),
      ],
    );
  }
}

class _FolderOpenerPickResult {
  const _FolderOpenerPickResult({
    required this.option,
    required this.setAsDefault,
  });

  final FolderOpenerOption option;
  final bool setAsDefault;
}

class _FolderOpenerPickerSheet extends StatefulWidget {
  const _FolderOpenerPickerSheet({
    required this.folderPath,
    required this.options,
    required this.currentDefaultId,
    required this.onCopyPath,
    required this.onClearDefault,
  });

  final String folderPath;
  final List<FolderOpenerOption> options;
  final String currentDefaultId;
  final VoidCallback onCopyPath;
  final Future<void> Function() onClearDefault;

  @override
  State<_FolderOpenerPickerSheet> createState() =>
      _FolderOpenerPickerSheetState();
}

class _FolderOpenerPickerSheetState extends State<_FolderOpenerPickerSheet> {
  late bool _setAsDefault;
  late String _activeDefaultId;

  @override
  void initState() {
    super.initState();
    _activeDefaultId = widget.currentDefaultId.trim();
    _setAsDefault = false;
  }

  Widget _buildAppIcon(BuildContext context, FolderOpenerOption opt) {
    final scheme = Theme.of(context).colorScheme;
    final isMt = opt.isMtManager;
    final isSystem = opt.isSystemChooser;
    final bytes = opt.iconBytes;

    if (bytes != null && bytes.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(11),
        child: Image.memory(
          bytes,
          width: 40,
          height: 40,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => _buildFallbackIcon(scheme, isMt, isSystem),
        ),
      );
    }
    return _buildFallbackIcon(scheme, isMt, isSystem);
  }

  Widget _buildFallbackIcon(ColorScheme scheme, bool isMt, bool isSystem) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: isMt
            ? scheme.primary.withValues(alpha: 0.16)
            : scheme.surfaceContainerHighest.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Icon(
        isMt
            ? Icons.my_location_rounded
            : (isSystem ? Icons.apps_rounded : Icons.folder_open_rounded),
        size: 20,
        color: isMt ? scheme.primary : scheme.onSurfaceVariant,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final items = widget.options.isEmpty
        ? const [FolderOpenerOption.systemChooserFallback]
        : widget.options;
    final hasDefault = _activeDefaultId.isNotEmpty;

    return SafeArea(
      child: Center(
        heightFactor: 1.0,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 540,
              maxHeight: MediaQuery.sizeOf(context).height * 0.76,
            ),
            child: LiquidGlassSurface(
              borderRadius: BorderRadius.circular(28),
              blurSigma: 16,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: scheme.onSurfaceVariant.withValues(alpha: 0.32),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '选择应用定位文件位置',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              widget.folderPath,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: '复制路径',
                        onPressed: widget.onCopyPath,
                        icon: const Icon(Icons.copy_rounded, size: 19),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (ctx, index) {
                        final opt = items[index];
                        final isMt = opt.isMtManager;
                        final isDefault =
                            hasDefault && opt.id == _activeDefaultId;
                        final subtitleText = opt.subtitle.trim().isNotEmpty
                            ? opt.subtitle.trim()
                            : (isMt
                                ? '官方适配 · 直达高亮定位'
                                : opt.packageName.trim());

                        return Material(
                          type: MaterialType.transparency,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: () => Navigator.of(ctx).pop(
                              _FolderOpenerPickResult(
                                option: opt,
                                setAsDefault: _setAsDefault,
                              ),
                            ),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: (isDefault || isMt)
                                    ? scheme.primary.withValues(
                                        alpha: isDefault ? 0.14 : 0.09,
                                      )
                                    : scheme.surface.withValues(alpha: 0.36),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: (isDefault || isMt)
                                      ? scheme.primary.withValues(
                                          alpha: isDefault ? 0.45 : 0.28,
                                        )
                                      : scheme.outlineVariant
                                          .withValues(alpha: 0.45),
                                  width: isDefault ? 1.1 : 0.9,
                                ),
                              ),
                              child: Row(
                                children: [
                                  _buildAppIcon(context, opt),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Flexible(
                                              child: Text(
                                                opt.label,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .bodyMedium
                                                    ?.copyWith(
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                              ),
                                            ),
                                            if (isDefault) ...[
                                              const SizedBox(width: 6),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 6,
                                                  vertical: 1.5,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: scheme.primary,
                                                  borderRadius:
                                                      BorderRadius.circular(99),
                                                ),
                                                child: Text(
                                                  '当前默认',
                                                  style: TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w700,
                                                    color: scheme.onPrimary,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                        if (subtitleText.isNotEmpty) ...[
                                          const SizedBox(height: 3),
                                          if (isMt)
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 7,
                                                vertical: 1.5,
                                              ),
                                              decoration: BoxDecoration(
                                                color: scheme.primary
                                                    .withValues(alpha: 0.14),
                                                borderRadius:
                                                    BorderRadius.circular(99),
                                              ),
                                              child: Text(
                                                subtitleText,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: scheme.primary,
                                                ),
                                              ),
                                            )
                                          else
                                            Text(
                                              subtitleText,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodySmall
                                                  ?.copyWith(
                                                    color:
                                                        scheme.onSurfaceVariant,
                                                  ),
                                            ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Icon(
                                    Icons.chevron_right_rounded,
                                    size: 20,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.surface.withValues(alpha: 0.34),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: scheme.outlineVariant.withValues(alpha: 0.42),
                        width: 0.8,
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () =>
                                setState(() => _setAsDefault = !_setAsDefault),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: Checkbox(
                                      value: _setAsDefault,
                                      visualDensity: VisualDensity.compact,
                                      materialTapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                      onChanged: (v) => setState(
                                        () => _setAsDefault = v == true,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '设为默认，下次直接打开',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (hasDefault)
                          TextButton(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                            ),
                            onPressed: () async {
                              await widget.onClearDefault();
                              if (!mounted) return;
                              setState(() => _activeDefaultId = '');
                            },
                            child: const Text(
                              '改为每次询问',
                              style: TextStyle(fontSize: 12),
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

class _MoreMenuTile extends StatelessWidget {
  const _MoreMenuTile({
    required this.icon,
    required this.label,
    this.subtitle,
    required this.onTap,
    this.onLongPress,
    this.enabled = true,
    this.loading = false,
  });

  final IconData icon;
  final String label;
  final String? subtitle;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool enabled;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = enabled
        ? scheme.onSurface
        : scheme.onSurface.withValues(alpha: 0.42);
    return InkWell(
      onTap: enabled ? onTap : null,
      onLongPress: enabled ? onLongPress : null,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 46),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          child: Row(
            children: [
              if (loading)
                SizedBox(
                  width: 20,
                  height: 20,
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: scheme.primary,
                    ),
                  ),
                )
              else
                Icon(icon, size: 20, color: fg),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w500,
                        color: fg,
                      ),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty) ...[
                      const SizedBox(height: 1),
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FolderCandidate {
  const _FolderCandidate({
    required this.name,
    required this.relativePath,
    required this.assetCount,
    required this.sampleMediaStoreId,
    required this.isCategoryPreset,
  });

  final String name;
  final String relativePath;
  final int assetCount;
  final String sampleMediaStoreId;
  final bool isCategoryPreset;
}

class _MoveTargetFolderSheet extends StatefulWidget {
  const _MoveTargetFolderSheet({
    required this.candidates,
    required this.currentRelativeFolderLower,
  });

  final List<_FolderCandidate> candidates;
  final String currentRelativeFolderLower;

  @override
  State<_MoveTargetFolderSheet> createState() => _MoveTargetFolderSheetState();
}

class _MoveTargetFolderSheetState extends State<_MoveTargetFolderSheet> {
  Future<void> _createNewFolder() async {
    final created = await showDialog<String>(
      context: context,
      builder: (_) => const _NewFolderDialog(),
    );
    if (created == null || created.trim().isEmpty || !mounted) return;
    Navigator.of(context).pop(created.trim());
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.72;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '物理移动到文件夹',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _createNewFolder,
                    icon: const Icon(Icons.create_new_folder_outlined, size: 18),
                    label: const Text('新建文件夹'),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                itemCount: widget.candidates.length,
                itemBuilder: (ctx, index) {
                  final item = widget.candidates[index];
                  final isCurrent = item.relativePath.toLowerCase() ==
                      widget.currentRelativeFolderLower;
                  return ListTile(
                    enabled: !isCurrent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: SizedBox(
                        width: 44,
                        height: 44,
                        child: item.sampleMediaStoreId.trim().isNotEmpty
                            ? AssetThumbnail(
                                mediaStoreId: item.sampleMediaStoreId,
                                size: 120,
                                fit: BoxFit.cover,
                              )
                            : DecoratedBox(
                                decoration: BoxDecoration(
                                  color: scheme.primaryContainer
                                      .withValues(alpha: 0.65),
                                ),
                                child: Icon(
                                  Icons.folder_outlined,
                                  color: scheme.primary,
                                  size: 22,
                                ),
                              ),
                      ),
                    ),
                    title: Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      item.relativePath,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
                    trailing: isCurrent
                        ? Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              '当前所在',
                              style: Theme.of(ctx).textTheme.labelSmall,
                            ),
                          )
                        : Text(
                            item.assetCount > 0
                                ? '${item.assetCount} 张'
                                : (item.isCategoryPreset ? '分类目录' : ''),
                            style: Theme.of(ctx).textTheme.labelSmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                          ),
                    onTap: isCurrent
                        ? null
                        : () => Navigator.of(ctx).pop(item.relativePath),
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

class _NewFolderDialog extends StatefulWidget {
  const _NewFolderDialog();

  @override
  State<_NewFolderDialog> createState() => _NewFolderDialogState();
}

class _NewFolderDialogState extends State<_NewFolderDialog> {
  final _ctrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final raw = _ctrl.text.trim();
    if (raw.isEmpty) {
      setState(() => _error = '请输入文件夹名称或相对路径');
      return;
    }
    final sanitized = PhysicalOrganizerService.sanitizeTargetRelativeFolder(
      raw.contains('/') || raw.contains('\\') ? raw : 'Pictures/$raw',
    );
    if (sanitized.isEmpty ||
        MediaPathGuard.isAppOrCacheResourcePath(sanitized, sanitized)) {
      setState(() => _error = '路径无效或不允许使用应用缓存目录');
      return;
    }
    Navigator.of(context).pop(sanitized);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('新建目标文件夹'),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        decoration: InputDecoration(
          labelText: '文件夹名称或相对路径',
          hintText: '例如：收藏壁纸 或 Pictures/壁纸',
          helperText: '仅输入名称时默认创建于 Pictures/ 下',
          errorText: _error,
        ),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('移动至此'),
        ),
      ],
    );
  }
}
