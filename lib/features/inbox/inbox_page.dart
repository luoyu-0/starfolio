import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/constants/system_categories.dart';
import '../../data/models/domain_models.dart';
import '../../shared/widgets/asset_thumbnail.dart';
import '../../shared/widgets/section_card.dart';

enum _InboxFilter { all, uncategorized, sensitive }

class InboxPage extends ConsumerStatefulWidget {
  const InboxPage({
    super.key,
    required this.onNavigateTab,
  });

  final ValueChanged<int> onNavigateTab;

  @override
  ConsumerState<InboxPage> createState() => _InboxPageState();
}

class _InboxPageState extends ConsumerState<InboxPage> {
  _InboxFilter _filter = _InboxFilter.all;
  final TextEditingController _titleController = TextEditingController();
  String? _editingPhotoId;

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  Future<void> _confirmCategory({
    required PhotoWithClassification photo,
    required String categoryId,
    required String categoryName,
  }) async {
    final title = _editingPhotoId == photo.photoId
        ? _titleController.text.trim()
        : photo.suggestedName?.trim();
    await ref.read(appDatabaseProvider).manualOverrideCategory(
          photoIds: [photo.photoId],
          categoryId: categoryId,
          suggestedName: title?.isNotEmpty == true ? title : null,
        );
    _editingPhotoId = null;
    ref.read(dataRevisionProvider.notifier).state++;
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已归入「$categoryName」（已标记人工覆盖）')),
    );
  }

  Future<void> _pickOtherCategory(
    PhotoWithClassification photo,
    List<CategoryRuleModel> allCategories,
  ) async {
    final picked = await showModalBottomSheet<CategoryRuleModel>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Text(
              '选择归属分类',
              style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 8),
            for (final cat in allCategories)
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
    await _confirmCategory(
      photo: photo,
      categoryId: picked.id,
      categoryName: picked.name,
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(dataRevisionProvider);
    final threshold = ref.watch(
      settingsProvider.select((s) => s.confidenceThreshold),
    );
    final allCategoriesAsync = ref.watch(allCategoriesWithSystemProvider);
    final sensitiveOnly = _filter == _InboxFilter.sensitive
        ? true
        : _filter == _InboxFilter.uncategorized
            ? false
            : null;

    return Scaffold(
      appBar: AppBar(
        title: const Text('审阅队列'),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: SizedBox(
                width: double.infinity,
                child: SegmentedButton<_InboxFilter>(
                  segments: const [
                    ButtonSegment(
                      value: _InboxFilter.all,
                      label: Text('全部待审'),
                    ),
                    ButtonSegment(
                      value: _InboxFilter.uncategorized,
                      label: Text('未分类/低置信'),
                    ),
                    ButtonSegment(
                      value: _InboxFilter.sensitive,
                      label: Text('隐私拦截'),
                    ),
                  ],
                  selected: {_filter},
                  onSelectionChanged: (next) {
                    setState(() => _filter = next.first);
                  },
                ),
              ),
            ),
            Expanded(
              child: FutureBuilder<List<PhotoWithClassification>>(
                future: ref.read(appDatabaseProvider).getInboxPhotos(
                      confidenceThreshold: threshold,
                      sensitiveOnly: sensitiveOnly,
                    ),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting &&
                      !snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError) {
                    return EmptyStateView(
                      icon: Icons.error_outline,
                      title: '队列读取失败',
                      message: '${snapshot.error}',
                      action: FilledButton(
                        onPressed: () =>
                            ref.read(dataRevisionProvider.notifier).state++,
                        child: const Text('重试'),
                      ),
                    );
                  }
                  final items = snapshot.data ?? const [];
                  if (items.isEmpty) {
                    return EmptyStateView(
                      icon: Icons.verified_outlined,
                      title: '待审队列已清空',
                      message: '未分类、低置信度或本地隐私拦截的照片会出现在这里等待确认。',
                      action: OutlinedButton(
                        onPressed: () => widget.onNavigateTab(0),
                        child: const Text('返回分类相册'),
                      ),
                    );
                  }

                  final current = items.first;
                  if (_editingPhotoId != current.photoId) {
                    _editingPhotoId = current.photoId;
                    _titleController.text = current.suggestedName ?? '';
                  }
                  final allCats = allCategoriesAsync.valueOrNull ?? const [];
                  final catMap = {for (final c in allCats) c.id: c};
                  final recommendedCat =
                      catMap[current.secondaryCategoryId ?? ''];
                  final primaryCat = catMap[current.categoryId ?? ''];

                  return SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      16,
                      0,
                      16,
                      24 + MediaQuery.viewInsetsOf(context).bottom,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '剩余 ${items.length} 张待确认 · 处理结果将锁定为人工覆盖',
                          style:
                              Theme.of(context).textTheme.labelMedium?.copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                        ),
                        const SizedBox(height: 10),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final isWide = constraints.maxWidth >= 680;
                            final media = _buildMediaPreview(context, current, isWide);
                            final actions = _buildActionPanel(
                              context,
                              current,
                              primaryCat,
                              recommendedCat,
                              allCats,
                            );
                            if (isWide) {
                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(flex: 5, child: media),
                                  const SizedBox(width: 16),
                                  Expanded(flex: 6, child: actions),
                                ],
                              );
                            }
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                media,
                                const SizedBox(height: 12),
                                actions,
                              ],
                            );
                          },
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

  Widget _buildMediaPreview(
    BuildContext context,
    PhotoWithClassification photo,
    bool isWide,
  ) {
    final maxHeight = isWide
        ? (MediaQuery.sizeOf(context).height * 0.56).clamp(180.0, 460.0)
        : (MediaQuery.sizeOf(context).height * 0.34).clamp(160.0, 320.0);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight, minHeight: 150),
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            AssetThumbnail(
              mediaStoreId: photo.mediaStoreId,
              size: 720,
              fit: BoxFit.contain,
            ),
            Positioned(
              top: 10,
              left: 10,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: photo.privacyFlag
                      ? Colors.red.shade700.withValues(alpha: 0.9)
                      : Colors.amber.shade800.withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  photo.privacyFlag
                      ? '隐私拦截 · 未上传云端'
                      : '置信度 ${((photo.confidence ?? 0) * 100).toStringAsFixed(0)}%',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionPanel(
    BuildContext context,
    PhotoWithClassification photo,
    CategoryRuleModel? primaryCat,
    CategoryRuleModel? recommendedCat,
    List<CategoryRuleModel> allCats,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final customCats = allCats.where((c) => !c.isSystem).toList();

    return SectionCard(
      title: photo.privacyFlag ? '本地敏感 · 待人工确认' : '请确认分类与标题',
      subtitle: photo.displayName,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if ((photo.reason ?? '').isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: photo.privacyFlag
                    ? scheme.errorContainer.withValues(alpha: 0.5)
                    : scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                photo.reason!,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _titleController,
            decoration: const InputDecoration(
              labelText: '建议标题（虚拟名称）',
              hintText: '4~14 字简洁标题',
            ),
          ),
          const SizedBox(height: 12),
          if (recommendedCat != null && !recommendedCat.isSystem) ...[
            FilledButton.icon(
              onPressed: () => _confirmCategory(
                photo: photo,
                categoryId: recommendedCat.id,
                categoryName: recommendedCat.name,
              ),
              icon: const Icon(Icons.check_rounded, size: 18),
              label: Text('采纳 AI 推荐：${recommendedCat.name}'),
            ),
            const SizedBox(height: 8),
          ] else if (primaryCat != null && !primaryCat.isSystem) ...[
            FilledButton.icon(
              onPressed: () => _confirmCategory(
                photo: photo,
                categoryId: primaryCat.id,
                categoryName: primaryCat.name,
              ),
              icon: const Icon(Icons.check_rounded, size: 18),
              label: Text('确认归入：${primaryCat.name}'),
            ),
            const SizedBox(height: 8),
          ],
          if (customCats.isNotEmpty)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final cat in customCats.take(6))
                  ActionChip(
                    avatar: CircleAvatar(
                      radius: 6,
                      backgroundColor: Color(cat.colorValue),
                    ),
                    label: Text(cat.name),
                    onPressed: () => _confirmCategory(
                      photo: photo,
                      categoryId: cat.id,
                      categoryName: cat.name,
                    ),
                  ),
              ],
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _pickOtherCategory(photo, allCats),
                  icon: const Icon(Icons.folder_open_outlined, size: 18),
                  label: const Text('其他分类'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _confirmCategory(
                    photo: photo,
                    categoryId: SystemCategories.excluded,
                    categoryName: SystemCategories.excludedName,
                  ),
                  icon: const Icon(Icons.visibility_off_outlined, size: 18),
                  label: const Text('标为排除'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
