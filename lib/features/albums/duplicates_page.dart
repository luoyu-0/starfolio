import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../app/providers.dart';
import '../../data/models/domain_models.dart';
import '../../shared/widgets/asset_thumbnail.dart';
import '../../shared/widgets/liquid_glass.dart';
import '../../shared/widgets/photo_selection_badge.dart';
import '../../shared/widgets/section_card.dart';
import '../pipeline/classification_pipeline.dart';


import '../../shared/widgets/app_toast.dart';
/// 重复与相似图虚拟相册：展示完全相同与感知极其接近的照片分组，由用户自主决定删除或忽略。
class DuplicatesPage extends ConsumerStatefulWidget {
  const DuplicatesPage({super.key});

  @override
  ConsumerState<DuplicatesPage> createState() => _DuplicatesPageState();
}

class _DuplicatesPageState extends ConsumerState<DuplicatesPage> {
  final Map<String, Set<String>> _selectedToDelete = {};
  bool _rescanning = false;
  bool _incrementalScanning = false;
  bool _deleting = false;

  void _ensureDefaultSelection(List<DuplicateGroup> groups) {
    for (final group in groups) {
      if (_selectedToDelete.containsKey(group.groupId)) continue;
      final keepId = group.recommendedKeepPhotoId;
      _selectedToDelete[group.groupId] = group.photos
          .where((p) => p.photoId != keepId)
          .map((p) => p.photoId)
          .toSet();
    }
  }

  int get _totalSelectedCount => _selectedToDelete.values
      .fold<int>(0, (sum, set) => sum + set.length);

  int _totalSelectedBytes(List<DuplicateGroup> groups) {
    var total = 0;
    for (final group in groups) {
      final picked = _selectedToDelete[group.groupId] ?? const <String>{};
      for (final photo in group.photos) {
        if (picked.contains(photo.photoId)) {
          total += photo.fileSize;
        }
      }
    }
    return total;
  }

  static String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 KB';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  /// 将组内「建议保留」照片固定排在最左侧，其余保持原相对顺序。
  static List<PhotoWithClassification> orderGroupPhotosForDisplay(
    DuplicateGroup group,
  ) {
    final keepId = group.recommendedKeepPhotoId;
    final ordered = List<PhotoWithClassification>.from(group.photos);
    final keepIdx = ordered.indexWhere((p) => p.photoId == keepId);
    if (keepIdx > 0) {
      final keepPhoto = ordered.removeAt(keepIdx);
      ordered.insert(0, keepPhoto);
    }
    return ordered;
  }

  Future<void> _openCompare(DuplicateGroup group, int initialIndex) async {
    final orderedPhotos = orderGroupPhotosForDisplay(group);
    final orderedGroup = DuplicateGroup(
      groupId: group.groupId,
      kind: group.kind,
      photos: orderedPhotos,
      similarityPercent: group.similarityPercent,
    );
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _DuplicateComparePage(
          group: orderedGroup,
          initialIndex: initialIndex,
          selectedDeleteIds:
              _selectedToDelete.putIfAbsent(group.groupId, () => <String>{}),
          onToggle: (photoId) {
            setState(() {
              final set = _selectedToDelete.putIfAbsent(
                group.groupId,
                () => <String>{},
              );
              if (set.contains(photoId)) {
                set.remove(photoId);
              } else {
                set.add(photoId);
              }
            });
          },
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _runIncrementalScan() async {
    if (_incrementalScanning || _rescanning) return;
    setState(() => _incrementalScanning = true);
    try {
      final result = await ref
          .read(classificationPipelineProvider.notifier)
          .incrementalScanMissingDuplicates();
      _selectedToDelete.clear();
      if (!mounted) return;
      showAppSnackBar(
        context,
        result.duplicatePhotoCount > 0
            ? '已完成 ${result.computedCount} 张新图检测，当前共发现 ${result.duplicatePhotoCount} 张重复/相似照片'
            : '已完成 ${result.computedCount} 张新图检测，暂未发现重复或相似照片',
      );
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(context, '快速检测失败：$e');
    } finally {
      if (mounted) setState(() => _incrementalScanning = false);
    }
  }

  Future<void> _rescan() async {
    if (_rescanning || _incrementalScanning) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('全局重算重复与相似？'),
        content: const Text(
          '将重新比对相册内所有照片的文件指纹与画面相似度，同时恢复此前点击「忽略此组」的重复分组以便重新核对。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('全局重算'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _rescanning = true);
    try {
      final count = await ref
          .read(classificationPipelineProvider.notifier)
          .rescanDuplicates();
      _selectedToDelete.clear();
      if (!mounted) return;
      showAppSnackBar(context, count > 0
                ? '全局重算完成（已恢复已忽略分组），共发现 $count 张重复/相似照片'
                : '全局重算完成（已恢复已忽略分组），未发现重复或相似照片');
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(context, '全局重算失败：$e');
    } finally {
      if (mounted) setState(() => _rescanning = false);
    }
  }

  Future<void> _deleteSelected(List<DuplicateGroup> groups) async {
    final idsToDelete = <String>[];
    final mediaIdsToDelete = <String>[];
    for (final group in groups) {
      final picked = _selectedToDelete[group.groupId] ?? const {};
      for (final photo in group.photos) {
        if (picked.contains(photo.photoId)) {
          idsToDelete.add(photo.photoId);
          mediaIdsToDelete.add(photo.mediaStoreId);
        }
      }
    }
    if (idsToDelete.isEmpty) return;

    final mode = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('移入回收站（${idsToDelete.length} 张）？'),
        content: const Text(
          '默认将选中的重复副本移入「回收站」，并保留每组未勾选的照片。你可随时撤销或恢复，也可在「回收站」彻底清空以释放空间。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.of(ctx).pop('permanent'),
            child: const Text('彻底删除'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop('trash'),
            child: const Text('移入回收站'),
          ),
        ],
      ),
    );
    if (mode == null || !mounted) return;

    setState(() => _deleting = true);
    try {
      final db = ref.read(appDatabaseProvider);
      final revNotifier = ref.read(dataRevisionProvider.notifier);

      if (mode == 'trash') {
        await db.movePhotosToTrash(idsToDelete);
        _selectedToDelete.clear();
        revNotifier.state++;
        if (!mounted) return;
        final messenger = ScaffoldMessenger.of(context);
        showAppSnackBarWithMessenger(messenger, '已移入回收站（${idsToDelete.length} 张），可在回收站彻底清空', action: SnackBarAction(
              label: '撤销',
              onPressed: () async {
                await db.restorePhotosFromTrash(idsToDelete);
                revNotifier.state++;
              },
            ));
        return;
      }

      final deletedMediaIds =
          await PhotoManager.editor.deleteWithIds(mediaIdsToDelete);
      if (deletedMediaIds.isEmpty) {
        if (mounted) {
          showAppSnackBar(context, '未删除任何照片（可能已取消系统授权）');
        }
        return;
      }
      final deletedPhotoIds = <String>[];
      for (final group in groups) {
        for (final photo in group.photos) {
          if (deletedMediaIds.contains(photo.mediaStoreId)) {
            deletedPhotoIds.add(photo.photoId);
          }
        }
      }
      await db.permanentlyDeletePhotos(deletedPhotoIds);
      await ref.read(classificationPipelineProvider.notifier).rescanDuplicates();
      _selectedToDelete.clear();
      if (!mounted) return;
      showAppSnackBar(context, '已彻底删除 ${deletedPhotoIds.length} 张重复照片');
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(context, '操作失败：$e');
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  Future<void> _ignoreGroup(String groupId) async {
    await ref.read(appDatabaseProvider).ignoreDuplicateGroup(groupId);
    _selectedToDelete.remove(groupId);
    ref.read(dataRevisionProvider.notifier).state++;
  }

  Widget _buildMissingHashBanner(BuildContext context, int missingCount) {
    final scheme = Theme.of(context).colorScheme;
    const accent = Color(0xFFD97706);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: GlassSurfaceCard(
        borderRadius: BorderRadius.circular(16),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.radar_rounded,
                size: 18,
                color: accent,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '有 $missingCount 张新图尚未参与相似度检测',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.tonal(
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              ),
              onPressed: (_incrementalScanning || _rescanning)
                  ? null
                  : _runIncrementalScan,
              child: _incrementalScanning
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('快速检测'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final groupsAsync = ref.watch(duplicateGroupsProvider);
    final missingHashCount =
        ref.watch(missingPerceptualHashCountProvider).valueOrNull ?? 0;

    return LiquidGlassBackground(
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('重复与相似'),
          actions: [
            Tooltip(
              message: '重新扫描全库重复与相似照片，并恢复此前忽略的分组',
              child: TextButton.icon(
                onPressed:
                    (_rescanning || _incrementalScanning) ? null : _rescan,
                icon: _rescanning
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('全局重算'),
              ),
            ),
            const SizedBox(width: 6),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              if (missingHashCount > 0)
                _buildMissingHashBanner(context, missingHashCount),
              Expanded(
                child: groupsAsync.when(
            skipLoadingOnReload: true,
            skipLoadingOnRefresh: true,
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (err, _) => EmptyStateView(
              icon: Icons.error_outline,
              title: '去重相册加载失败',
              message: '$err',
            ),
            data: (groups) {
              if (groups.isEmpty) {
                return const EmptyStateView(
                  icon: Icons.verified_outlined,
                  title: '暂未发现重复或相似照片',
                  message: '每次扫描新图时都会自动对比文件指纹与画面相似度；如需全量重新比对并恢复此前忽略的分组，可点击右上角「全局重算」。',
                );
              }
              _ensureDefaultSelection(groups);
              final selectedTotal = _totalSelectedCount;
              final reclaimBytes = _totalSelectedBytes(groups);
              return Stack(
                children: [
                  ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 108),
                    itemCount: groups.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final group = groups[index];
                      final keepId = group.recommendedKeepPhotoId;
                      final picked = _selectedToDelete[group.groupId] ??
                          const <String>{};
                      return _DuplicateGroupCard(
                        group: group,
                        recommendedKeepId: keepId,
                        selectedDeleteIds: picked,
                        onCompare: (idx) => _openCompare(group, idx),
                        onTogglePhoto: (photoId) {
                          setState(() {
                            final set = _selectedToDelete.putIfAbsent(
                              group.groupId,
                              () => <String>{},
                            );
                            if (set.contains(photoId)) {
                              set.remove(photoId);
                            } else {
                              set.add(photoId);
                            }
                          });
                        },
                        onIgnore: () => _ignoreGroup(group.groupId),
                      );
                    },
                  ),
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: 16,
                    child: LiquidGlassSurface(
                      borderRadius: BorderRadius.circular(22),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              selectedTotal > 0
                                  ? '已选 $selectedTotal 张 · 预计释放 ${_formatBytes(reclaimBytes)}'
                                  : '点选你想删除的照片副本',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(fontWeight: FontWeight.w600),
                            ),
                          ),
                          FilledButton.icon(
                            onPressed: (selectedTotal == 0 || _deleting)
                                ? null
                                : () => _deleteSelected(groups),
                            icon: const Icon(Icons.delete_outline_rounded,
                                size: 18),
                            label: Text(_deleting ? '处理中…' : '移入回收站'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DuplicateGroupCard extends StatelessWidget {
  const _DuplicateGroupCard({
    required this.group,
    required this.recommendedKeepId,
    required this.selectedDeleteIds,
    required this.onCompare,
    required this.onTogglePhoto,
    required this.onIgnore,
  });

  final DuplicateGroup group;
  final String recommendedKeepId;
  final Set<String> selectedDeleteIds;
  final ValueChanged<int> onCompare;
  final ValueChanged<String> onTogglePhoto;
  final VoidCallback onIgnore;

  @override
  Widget build(BuildContext context) {
    final orderedPhotos = _DuplicatesPageState.orderGroupPhotosForDisplay(group);
    final scheme = Theme.of(context).colorScheme;
    final badgeColor = group.isExact ? scheme.error : const Color(0xFFD97706);
    final label = group.isExact
        ? '完全相同'
        : '极其接近${group.similarityPercent != null ? ' · 相似度 ${group.similarityPercent}%' : ''}';

    return GlassSurfaceCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: badgeColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: badgeColor,
                        ),
                      ),
                    ),
                    if (group.hasScreenshotOrText)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.tertiaryContainer,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          '含截图/文字 · 请核对',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: scheme.onTertiaryContainer,
                          ),
                        ),
                      ),
                    Text(
                      '${group.photos.length} 张',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                ),
                onPressed: onIgnore,
                child: const Text('忽略此组'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 148,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: orderedPhotos.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final photo = orderedPhotos[index];
                final isMarkedDelete = selectedDeleteIds.contains(photo.photoId);
                final isKeepHint = photo.photoId == recommendedKeepId;
                return GestureDetector(
                  onTap: () => onTogglePhoto(photo.photoId),
                  onLongPress: () => onCompare(index),
                  child: SizedBox(
                    width: 116,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: isMarkedDelete
                                    ? scheme.error
                                    : scheme.outline,
                                width: isMarkedDelete ? 2 : 1,
                              ),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  AssetThumbnail(
                                    mediaStoreId: photo.mediaStoreId,
                                    size: 240,
                                    isGif: photo.mimeType
                                            .toLowerCase()
                                            .contains('gif') ||
                                        photo.displayName
                                            .toLowerCase()
                                            .endsWith('.gif'),
                                  ),
                                  Positioned(
                                    top: 6,
                                    right: 6,
                                    child: PhotoSelectionBadge(
                                      selected: isMarkedDelete,
                                      selectedColor: scheme.error,
                                      selectedIcon: Icons.delete_outline_rounded,
                                    ),
                                  ),
                                  if (isKeepHint)
                                    Positioned(
                                      left: 6,
                                      bottom: 6,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.black
                                              .withValues(alpha: 0.62),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: const Text(
                                          '建议保留',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 10,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${_formatSize(photo.fileSize)} · ${_albumLabel(photo.relativePath)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  String _formatSize(int bytes) {
    if (bytes <= 0) return '未知大小';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  String _albumLabel(String relativePath) {
    final cleaned =
        relativePath.replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '');
    if (cleaned.isEmpty) return '未知';
    final segs = cleaned.split('/').where((s) => s.isNotEmpty).toList();
    return segs.isEmpty ? '未知' : segs.last;
  }
}

class _DuplicateComparePage extends StatefulWidget {
  const _DuplicateComparePage({
    required this.group,
    required this.initialIndex,
    required this.selectedDeleteIds,
    required this.onToggle,
  });

  final DuplicateGroup group;
  final int initialIndex;
  final Set<String> selectedDeleteIds;
  final ValueChanged<String> onToggle;

  @override
  State<_DuplicateComparePage> createState() => _DuplicateComparePageState();
}

class _DuplicateComparePageState extends State<_DuplicateComparePage> {
  late final PageController _pageController =
      PageController(initialPage: widget.initialIndex);
  late int _currentIndex = widget.initialIndex;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  String _formatSize(int bytes) {
    if (bytes <= 0) return '未知';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final photo = widget.group.photos[_currentIndex];
    final isMarkedDelete = widget.selectedDeleteIds.contains(photo.photoId);
    final isKeepHint = photo.photoId == widget.group.recommendedKeepPhotoId;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          PageView.builder(
            controller: _pageController,
            itemCount: widget.group.photos.length,
            onPageChanged: (idx) => setState(() => _currentIndex = idx),
            itemBuilder: (context, idx) {
              final item = widget.group.photos[idx];
              final isGif = item.mimeType.toLowerCase().contains('gif') ||
                  item.displayName.toLowerCase().endsWith('.gif');
              return InteractiveViewer(
                minScale: 1.0,
                maxScale: 5.0,
                child: Center(
                  child: AssetThumbnail(
                    mediaStoreId: item.mediaStoreId,
                    size: 1440,
                    fit: BoxFit.contain,
                    fullResolution: true,
                    isGif: isGif,
                    animateGif: isGif,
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
                padding: const EdgeInsets.fromLTRB(6, 4, 16, 8),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(
                        Icons.close_rounded,
                        color: Colors.white,
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '清晰度对比 (${_currentIndex + 1}/${widget.group.photos.length})',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            '${photo.width > 0 ? '${photo.width}×${photo.height}' : '未知分辨率'} · ${_formatSize(photo.fileSize)}'
                            '${isKeepHint ? ' · 建议保留' : ''}',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.8),
                              fontSize: 12,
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
          Positioned(
            left: 16,
            right: 16,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor:
                            isMarkedDelete ? scheme.error : const Color(0xFF169963),
                      ),
                      onPressed: () {
                        widget.onToggle(photo.photoId);
                        setState(() {});
                      },
                      icon: Icon(
                        isMarkedDelete
                            ? Icons.delete_outline_rounded
                            : Icons.check_circle_outline_rounded,
                        size: 18,
                      ),
                      label: Text(
                        isMarkedDelete ? '已标记删除（点此保留）' : '已保留（点此删除）',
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
