import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/constants/system_categories.dart';
import '../../core/utils/naming_formatter.dart';
import '../../data/models/domain_models.dart';
import '../../data/services/native_file_ops_service.dart';
import '../../shared/widgets/asset_thumbnail.dart';
import '../../shared/widgets/liquid_glass.dart';
import '../../shared/widgets/section_card.dart';

class PhotoDetailPage extends ConsumerStatefulWidget {
  const PhotoDetailPage({super.key, required this.photoId});

  final String photoId;

  @override
  ConsumerState<PhotoDetailPage> createState() => _PhotoDetailPageState();
}

class _PhotoDetailPageState extends ConsumerState<PhotoDetailPage> {
  PhotoWithClassification? _photo;
  bool _loading = true;
  bool _organizing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final detail =
        await ref.read(appDatabaseProvider).getPhotoDetail(widget.photoId);
    if (!mounted) return;
    setState(() {
      _photo = detail;
      _loading = false;
    });
  }

  Future<void> _changeCategory() async {
    final photo = _photo;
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
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已归入「${picked.name}」')),
    );
  }

  /// 补齐 Side Question 缝隙：单张照片详情页直接支持物理整理（含权限与相机保护）。
  Future<void> _physicalOrganizeSingle() async {
    final photo = _photo;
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
      await _load();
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

  @override
  Widget build(BuildContext context) {
    final photo = _photo;
    final settings = ref.watch(settingsProvider);
    final isWide = MediaQuery.sizeOf(context).width >= 800;

    return LiquidGlassBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Text(photo?.displayTitle ?? '照片详情'),
          actions: [
            if (photo != null)
              TextButton(
                onPressed: _organizing ? null : _physicalOrganizeSingle,
                child: Text(_organizing ? '整理中…' : '物理整理'),
              ),
            if (photo != null)
              TextButton.icon(
                onPressed: _changeCategory,
                icon: const Icon(Icons.drive_file_move_outline, size: 18),
                label: const Text('改分类'),
              ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : photo == null
                  ? const EmptyStateView(
                      icon: Icons.broken_image_outlined,
                      title: '照片记录不存在',
                      message: '可能已被系统相册移除。',
                    )
                  : isWide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              flex: 5,
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: _buildPreviewCard(photo),
                              ),
                            ),
                            Expanded(
                              flex: 5,
                              child: SingleChildScrollView(
                                padding:
                                    const EdgeInsets.fromLTRB(0, 16, 16, 24),
                                child: _buildMetaPanels(
                                  context,
                                  photo,
                                  settings.namingTemplate,
                                ),
                              ),
                            ),
                          ],
                        )
                      : SingleChildScrollView(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxHeight:
                                      MediaQuery.sizeOf(context).height * 0.42,
                                ),
                                child: _buildPreviewCard(photo),
                              ),
                              const SizedBox(height: 16),
                              _buildMetaPanels(
                                context,
                                photo,
                                settings.namingTemplate,
                              ),
                            ],
                          ),
                        ),
        ),
      ),
    );
  }

  Widget _buildPreviewCard(PhotoWithClassification photo) {
    return GlassSurfaceCard(
      padding: EdgeInsets.zero,
      borderRadius: BorderRadius.circular(24),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: InteractiveViewer(
          minScale: 1,
          maxScale: 4,
          child: AssetThumbnail(
            mediaStoreId: photo.mediaStoreId,
            size: 1024,
            fit: BoxFit.contain,
          ),
        ),
      ),
    );
  }

  Widget _buildMetaPanels(
    BuildContext context,
    PhotoWithClassification photo,
    String template,
  ) {
    final renamedPreview = NamingFormatter.formatFileName(
      template: template,
      categoryName: photo.categoryName ?? SystemCategories.uncategorizedName,
      suggestedTitle: photo.suggestedName ?? photo.displayName,
      originalFileName: photo.displayName,
      dateTaken: photo.dateTaken,
      dateModified: photo.dateModified,
    );
    final catColor = Color(
      photo.categoryColorValue ?? SystemCategories.uncategorizedColor,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GlassSurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '分类与命名',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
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
              const SizedBox(height: 12),
              _InfoRow(label: '原文件名', value: photo.displayName),
              const SizedBox(height: 6),
              _InfoRow(label: '智能标题', value: photo.displayTitle),
              const SizedBox(height: 6),
              _InfoRow(label: '命名预览', value: renamedPreview),
              const SizedBox(height: 6),
              _InfoRow(label: '所在相册', value: photo.relativePath),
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
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final tag in photo.tags)
                      Chip(
                        label: Text(tag),
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        GlassSurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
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
      ],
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
