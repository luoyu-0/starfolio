import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/constants/system_categories.dart';
import '../../core/utils/naming_formatter.dart';
import '../../data/models/domain_models.dart';
import '../../shared/widgets/asset_thumbnail.dart';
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
              '手动调整分类（将标记人工覆盖）',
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

  @override
  Widget build(BuildContext context) {
    final photo = _photo;
    final settings = ref.watch(settingsProvider);
    final isWide = MediaQuery.sizeOf(context).width >= 800;

    return Scaffold(
      appBar: AppBar(
        title: Text(photo?.displayTitle ?? '照片详情'),
        actions: [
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
                              padding: const EdgeInsets.fromLTRB(0, 16, 16, 24),
                              child: _buildMetaPanels(context, photo, settings.namingTemplate),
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
    );
  }

  Widget _buildPreviewCard(PhotoWithClassification photo) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InteractiveViewer(
        minScale: 1,
        maxScale: 4,
        child: AssetThumbnail(
          mediaStoreId: photo.mediaStoreId,
          size: 1024,
          fit: BoxFit.contain,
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
        SectionCard(
          title: '分类与智能命名',
          trailing: photo.isManualOverride
              ? Chip(
                  label: const Text('人工覆盖'),
                  visualDensity: VisualDensity.compact,
                )
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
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
                  if (photo.confidence != null)
                    Text(
                      '置信度 ${(photo.confidence! * 100).toStringAsFixed(0)}%',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  if (photo.privacyFlag)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.errorContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '隐私拦截：${photo.privacyHitReason}',
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.onErrorContainer,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              _InfoRow(label: '原始文件名', value: photo.displayName),
              const SizedBox(height: 6),
              _InfoRow(label: '虚拟标题', value: photo.displayTitle),
              const SizedBox(height: 6),
              _InfoRow(label: '重命名预览', value: renamedPreview),
              const SizedBox(height: 6),
              _InfoRow(label: '所在目录', value: photo.relativePath),
              if ((photo.reason ?? '').isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  '归类依据',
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
        SectionCard(
          title: '本地离线 OCR 文本',
          trailing: photo.ocrText.isNotEmpty
              ? IconButton(
                  tooltip: '复制 OCR 文本',
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: photo.ocrText));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('已复制 OCR 文本')),
                    );
                  },
                  icon: const Icon(Icons.copy_rounded, size: 18),
                )
              : null,
          child: SelectableText(
            photo.ocrText.isEmpty ? '（未检测到明显文字）' : photo.ocrText,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: photo.ocrText.isEmpty
                      ? Theme.of(context).colorScheme.onSurfaceVariant
                      : null,
                ),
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
          width: 84,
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
