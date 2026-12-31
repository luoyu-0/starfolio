import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/constants/system_categories.dart';
import '../../data/models/domain_models.dart';
import '../../shared/widgets/asset_thumbnail.dart';
import '../../shared/widgets/liquid_glass.dart';
import '../../shared/widgets/section_card.dart';

enum _InboxFilter { all, pending, sensitive }

class InboxPage extends ConsumerStatefulWidget {
  const InboxPage({
    super.key,
    required this.onNavigateTab,
  });

  final ValueChanged<int> onNavigateTab;

  @override
  ConsumerState<InboxPage> createState() => _InboxPageState();
}

class _InboxPageState extends ConsumerState<InboxPage>
    with AutomaticKeepAliveClientMixin {
  _InboxFilter _filter = _InboxFilter.all;
  final TextEditingController _titleController = TextEditingController();
  String? _editingPhotoId;

  @override
  bool get wantKeepAlive => true;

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
    final prevCatId = photo.categoryId ?? SystemCategories.uncategorized;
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
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('已归入「$categoryName」'),
          action: SnackBarAction(
            label: '撤销',
            onPressed: () async {
              await ref.read(appDatabaseProvider).saveClassificationResult(
                    photoId: photo.photoId,
                    categoryId: prevCatId,
                    confidence: photo.confidence ?? 0.0,
                    secondaryCategoryId: photo.secondaryCategoryId,
                    suggestedName: photo.suggestedName ?? '',
                    reason: photo.reason ?? '',
                    tags: photo.tags,
                    ruleSetHash: '',
                    modelName: photo.modelName ?? '',
                    isManualOverride: false,
                  );
              ref.read(dataRevisionProvider.notifier).state++;
            },
          ),
        ),
      );
  }

  Future<void> _pickOtherCategory(
    PhotoWithClassification photo,
    List<CategoryRuleModel> allCategories,
  ) async {
    final candidates = allCategories
        .where((c) => c.id != SystemCategories.duplicates)
        .toList();
    final picked = await showModalBottomSheet<CategoryRuleModel>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Text(
              '归入哪个分类？',
              style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: 8),
            for (final cat in candidates)
              ListTile(
                leading: CircleAvatar(
                  radius: 12,
                  backgroundColor: Color(cat.colorValue),
                ),
                title: Text(cat.name),
                subtitle: cat.isSystem ? const Text('系统相簿') : null,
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
    super.build(context);
    ref.watch(dataRevisionProvider);
    final threshold = ref.watch(
      settingsProvider.select((s) => s.confidenceThreshold),
    );
    final allCats = ref.watch(allCategoriesWithSystemProvider).valueOrNull ??
        const <CategoryRuleModel>[];
    final sensitiveOnly = _filter == _InboxFilter.sensitive
        ? true
        : _filter == _InboxFilter.pending
            ? false
            : null;
    final useBottomInset = MediaQuery.sizeOf(context).width < 720;
    final baseBottomPad = useBottomInset ? 102.0 : 28.0;

    return SafeArea(
      bottom: false,
      child: FutureBuilder<List<PhotoWithClassification>>(
        future: ref.read(appDatabaseProvider).getInboxPhotos(
              confidenceThreshold: threshold,
              sensitiveOnly: sensitiveOnly,
            ),
        builder: (context, snapshot) {
          final items = snapshot.data ?? const [];
          return CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '待审队列',
                        style: Theme.of(context)
                            .textTheme
                            .headlineSmall
                            ?.copyWith(
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.4,
                            ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        items.isNotEmpty
                            ? '还剩 ${items.length} 张待你确认'
                            : '当前筛选下没有待确认照片',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          _FilterChipPill(
                            label: '全部',
                            selected: _filter == _InboxFilter.all,
                            onTap: () =>
                                setState(() => _filter = _InboxFilter.all),
                          ),
                          _FilterChipPill(
                            label: '待确认',
                            selected: _filter == _InboxFilter.pending,
                            onTap: () =>
                                setState(() => _filter = _InboxFilter.pending),
                          ),
                          _FilterChipPill(
                            label: '隐私保护',
                            selected: _filter == _InboxFilter.sensitive,
                            onTap: () => setState(
                                () => _filter = _InboxFilter.sensitive),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              if (snapshot.connectionState == ConnectionState.waiting &&
                  !snapshot.hasData)
                const SliverFillRemaining(
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (snapshot.hasError)
                SliverFillRemaining(
                  child: EmptyStateView(
                    icon: Icons.error_outline,
                    title: '加载失败',
                    message: '${snapshot.error}',
                    action: FilledButton(
                      onPressed: () =>
                          ref.read(dataRevisionProvider.notifier).state++,
                      child: const Text('重试'),
                    ),
                  ),
                )
              else if (items.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyStateView(
                    icon: Icons.verified_outlined,
                    title: '全部整理完成',
                    message: '未归类、把握度较低或触发本地隐私保护的照片会汇总在这里。',
                    action: OutlinedButton(
                      onPressed: () => widget.onNavigateTab(0),
                      child: const Text('返回相册'),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  sliver: SliverToBoxAdapter(
                    child: _buildReviewCard(context, items.first, allCats),
                  ),
                ),
              SliverToBoxAdapter(
                child: KeyboardInsetSpacer(extra: baseBottomPad),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildReviewCard(
    BuildContext context,
    PhotoWithClassification current,
    List<CategoryRuleModel> allCats,
  ) {
    if (_editingPhotoId != current.photoId) {
      _editingPhotoId = current.photoId;
      _titleController.text = current.suggestedName ?? '';
    }
    final catMap = {for (final c in allCats) c.id: c};
    final suggestedCat = catMap[current.secondaryCategoryId ?? ''] ??
        (current.categoryId != SystemCategories.uncategorized
            ? catMap[current.categoryId ?? '']
            : null);
    final customCats = allCats.where((c) => !c.isSystem).toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 680;
        final preview = _buildPreview(context, current, isWide);
        final dock = _buildGlassDock(
          context,
          current,
          suggestedCat,
          customCats,
          allCats,
        );
        if (isWide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 5, child: preview),
              const SizedBox(width: 16),
              Expanded(flex: 6, child: dock),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            preview,
            Transform.translate(
              offset: const Offset(0, -22),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: dock,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildPreview(
    BuildContext context,
    PhotoWithClassification photo,
    bool isWide,
  ) {
    final maxH = isWide
        ? (MediaQuery.sizeOf(context).height * 0.58).clamp(200.0, 460.0)
        : (MediaQuery.sizeOf(context).height * 0.36).clamp(180.0, 320.0);
    return GlassSurfaceCard(
      padding: EdgeInsets.zero,
      borderRadius: BorderRadius.circular(26),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(26),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxH, minHeight: 160),
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              AssetThumbnail(
                mediaStoreId: photo.mediaStoreId,
                size: 720,
                fit: BoxFit.contain,
              ),
              Positioned(
                top: 12,
                left: 12,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: photo.privacyFlag
                        ? Colors.red.shade700.withValues(alpha: 0.88)
                        : Colors.black.withValues(alpha: 0.58),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    photo.privacyFlag
                        ? '隐私保护 · 未上传'
                        : (photo.confidence != null && photo.confidence! > 0
                            ? 'AI 把握度 ${(photo.confidence! * 100).toStringAsFixed(0)}%'
                            : '待归类'),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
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

  Widget _buildGlassDock(
    BuildContext context,
    PhotoWithClassification photo,
    CategoryRuleModel? suggestedCat,
    List<CategoryRuleModel> customCats,
    List<CategoryRuleModel> allCats,
  ) {
    return LiquidGlassSurface(
      borderRadius: BorderRadius.circular(26),
      padding: const EdgeInsets.all(16),
      blurSigma: 14,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if ((photo.reason ?? '').isNotEmpty) ...[
            Text(
              photo.reason!,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    height: 1.45,
                  ),
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _titleController,
            decoration: const InputDecoration(
              labelText: '标题（可选）',
              hintText: '写一个便于检索的简短标题',
              isDense: true,
            ),
          ),
          const SizedBox(height: 12),
          if (suggestedCat != null && !suggestedCat.isSystem)
            FilledButton.icon(
              onPressed: () => _confirmCategory(
                photo: photo,
                categoryId: suggestedCat.id,
                categoryName: suggestedCat.name,
              ),
              icon: const Icon(Icons.check_rounded, size: 18),
              label: Text('归入「${suggestedCat.name}」'),
            )
          else
            FilledButton.icon(
              onPressed: () => _pickOtherCategory(photo, allCats),
              icon: const Icon(Icons.folder_open_outlined, size: 18),
              label: const Text('选择归属分类'),
            ),
          if (customCats.isNotEmpty) ...[
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final cat in customCats.take(6)) ...[
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(cat.name),
                      onPressed: () => _confirmCategory(
                        photo: photo,
                        categoryId: cat.id,
                        categoryName: cat.name,
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    label: const Text('隐私与排除'),
                    onPressed: () => _confirmCategory(
                      photo: photo,
                      categoryId: SystemCategories.excluded,
                      categoryName: SystemCategories.excludedName,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _FilterChipPill extends StatelessWidget {
  const _FilterChipPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(99),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: selected
                ? scheme.primary
                : scheme.surface.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(99),
            border: Border.all(
              color: selected ? scheme.primary : scheme.outline,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: selected ? scheme.onPrimary : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}
