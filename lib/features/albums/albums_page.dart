import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/constants/system_categories.dart';
import '../../data/models/domain_models.dart';
import '../../shared/widgets/asset_thumbnail.dart';
import '../../shared/widgets/section_card.dart';
import '../pipeline/classification_pipeline.dart';
import 'category_photos_page.dart';
import 'photo_detail_page.dart';

class AlbumsPage extends ConsumerStatefulWidget {
  const AlbumsPage({
    super.key,
    required this.onNavigateTab,
  });

  final ValueChanged<int> onNavigateTab;

  @override
  ConsumerState<AlbumsPage> createState() => _AlbumsPageState();
}

class _AlbumsPageState extends ConsumerState<AlbumsPage> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _debounce;
  String _query = '';
  bool _searching = false;
  List<PhotoWithClassification> _searchHits = const [];

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _query = '';
        _searching = false;
        _searchHits = const [];
      });
      return;
    }
    setState(() {
      _query = trimmed;
      _searching = true;
    });
    _debounce = Timer(const Duration(milliseconds: 220), () async {
      final hits = await ref.read(appDatabaseProvider).searchPhotos(trimmed);
      if (!mounted || _query != trimmed) return;
      setState(() {
        _searchHits = hits;
        _searching = false;
      });
    });
  }

  Future<void> _openCategory(CategorySummary summary) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => CategoryPhotosPage(
          categoryId: summary.category.id,
          categoryName: summary.category.name,
          categoryColor: Color(summary.category.colorValue),
          isSystem: summary.category.isSystem,
        ),
      ),
    );
    if (!mounted) return;
    ref.read(dataRevisionProvider.notifier).state++;
  }

  Future<void> _openPhotoDetail(PhotoWithClassification photo) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => PhotoDetailPage(photoId: photo.photoId),
      ),
    );
    if (!mounted) return;
    ref.read(dataRevisionProvider.notifier).state++;
    if (_query.isNotEmpty) {
      _onSearchChanged(_query);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final summariesAsync = ref.watch(categorySummariesProvider);
    final statsAsync = ref.watch(libraryStatsProvider);
    final pipeline = ref.watch(classificationPipelineProvider);
    final stats = statsAsync.valueOrNull;

    return Scaffold(
      appBar: AppBar(
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(AppDefaults.appName),
          ],
        ),
        actions: [
          if ((stats?.inboxCount ?? 0) > 0)
            TextButton.icon(
              onPressed: () => widget.onNavigateTab(1),
              icon: const Icon(Icons.fact_check_outlined, size: 18),
              label: Text('待确认 ${stats!.inboxCount}'),
            ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.icon(
              onPressed: pipeline.isBusy
                  ? null
                  : () => ref
                      .read(classificationPipelineProvider.notifier)
                      .scanAndPrepare(),
              icon: pipeline.phase == PipelinePhase.scanning
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.document_scanner_outlined, size: 18),
              label: Text(pipeline.isBusy ? '处理中' : '扫描新图'),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          onRefresh: () async {
            ref.read(dataRevisionProvider.notifier).state++;
          },
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildSearchBar(scheme),
                      if (pipeline.phase != PipelinePhase.idle) ...[
                        const SizedBox(height: 12),
                        _PipelineBanner(
                          state: pipeline,
                          onStartOrResume: () => ref
                              .read(classificationPipelineProvider.notifier)
                              .startOrResumeClassification(),
                          onPause: () => ref
                              .read(classificationPipelineProvider.notifier)
                              .pause(),
                          onDismiss: () => ref
                              .read(classificationPipelineProvider.notifier)
                              .dismissBanner(),
                          onOpenSettings: () => widget.onNavigateTab(3),
                          onOpenRules: () => widget.onNavigateTab(2),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (_query.isNotEmpty)
                _buildSearchResults(scheme)
              else
                summariesAsync.when(
                  data: (summaries) => _buildCategoryGrid(context, summaries, stats),
                  loading: () => const SliverFillRemaining(
                    child: Center(child: CircularProgressIndicator()),
                  ),
                  error: (err, _) => SliverFillRemaining(
                    child: EmptyStateView(
                      icon: Icons.error_outline,
                      title: '索引读取失败',
                      message: '$err',
                      action: FilledButton(
                        onPressed: () =>
                            ref.read(dataRevisionProvider.notifier).state++,
                        child: const Text('重试'),
                      ),
                    ),
                  ),
                ),
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSearchBar(ColorScheme scheme) {
    return TextField(
      controller: _searchController,
      onChanged: _onSearchChanged,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: '搜 OCR 文字、AI 标题、标签或理由（支持中文任意短词）',
        prefixIcon: const Icon(Icons.search_rounded),
        suffixIcon: _query.isNotEmpty
            ? IconButton(
                tooltip: '清空搜索',
                onPressed: () {
                  _searchController.clear();
                  _onSearchChanged('');
                },
                icon: const Icon(Icons.close_rounded),
              )
            : null,
      ),
    );
  }

  Widget _buildSearchResults(ColorScheme scheme) {
    if (_searching) {
      return const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }
    if (_searchHits.isEmpty) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: EmptyStateView(
          icon: Icons.search_off_rounded,
          title: '未找到匹配照片',
          message: '没有与“$_query”匹配的标题、标签、理由或 OCR 文本。',
        ),
      );
    }
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      sliver: SliverList.separated(
        itemCount: _searchHits.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          final item = _searchHits[index];
          return Card(
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => _openPhotoDetail(item),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 72,
                      height: 72,
                      child: AssetThumbnail(
                        mediaStoreId: item.mediaStoreId,
                        size: 200,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.displayTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context)
                                .textTheme
                                .titleSmall
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: Color(
                                    item.categoryColorValue ??
                                        SystemCategories.uncategorizedColor,
                                  ).withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  item.categoryName ??
                                      SystemCategories.uncategorizedName,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: Color(
                                      item.categoryColorValue ??
                                          SystemCategories.uncategorizedColor,
                                    ),
                                  ),
                                ),
                              ),
                              for (final tag in item.tags.take(3))
                                Text(
                                  '#$tag',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                          if ((item.reason ?? '').isNotEmpty ||
                              item.ocrText.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              item.ocrText.contains(_query)
                                  ? 'OCR：${item.ocrText.replaceAll('\n', ' ')}'
                                  : (item.reason ?? ''),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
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
        },
      ),
    );
  }

  Widget _buildCategoryGrid(
    BuildContext context,
    List<CategorySummary> summaries,
    LibraryStats? stats,
  ) {
    final customList = summaries.where((s) => !s.category.isSystem).toList();
    final systemList = summaries.where((s) => s.category.isSystem).toList();
    final width = MediaQuery.sizeOf(context).width;
    final crossAxisCount = width >= 1100
        ? 4
        : width >= 720
            ? 3
            : 2;

    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      sliver: SliverList(
        delegate: SliverChildListDelegate([
          if (stats != null && stats.totalPhotos > 0) ...[
            _StatsStrip(stats: stats),
            const SizedBox(height: 16),
          ],
          Row(
            children: [
              Expanded(
                child: Text(
                  '我的分类',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
              TextButton.icon(
                onPressed: () => widget.onNavigateTab(2),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('管理规则'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (customList.isEmpty)
            SectionCard(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final wideCard = constraints.maxWidth >= 560;
                  final copy = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '尚未创建自定义分类',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '星匣相册不包含任何硬编码分类。你可以按习惯创建「账单凭证」「宠物日常」「角色二创」等规则，再点击顶部「扫描新图」体验自动分类与中文全文搜图。',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                      ),
                    ],
                  );
                  final actionBtn = FilledButton.icon(
                    onPressed: () => widget.onNavigateTab(2),
                    icon: const Icon(Icons.tune_rounded, size: 18),
                    label: const Text('去创建分类规则'),
                  );
                  if (wideCard) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: Theme.of(context)
                                .colorScheme
                                .primaryContainer,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Icon(
                            Icons.auto_awesome_outlined,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(child: copy),
                        const SizedBox(width: 16),
                        actionBtn,
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      copy,
                      const SizedBox(height: 12),
                      actionBtn,
                    ],
                  );
                },
              ),
            )
          else
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: crossAxisCount,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: 0.92,
              ),
              itemCount: customList.length,
              itemBuilder: (context, index) => _CategoryCard(
                summary: customList[index],
                onTap: () => _openCategory(customList[index]),
              ),
            ),
          const SizedBox(height: 20),
          Text(
            '系统兜底区',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (var i = 0; i < systemList.length; i++) ...[
                if (i > 0) const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: 126,
                    child: _SystemCategoryTile(
                      summary: systemList[i],
                      onTap: () => _openCategory(systemList[i]),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Text(
            '当前为虚拟分类视图：仅建立本地 SQLite 索引，未改动磁盘原文件与文件名。',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
            textAlign: TextAlign.center,
          ),
        ]),
      ),
    );
  }
}

class _StatsStrip extends StatelessWidget {
  const _StatsStrip({required this.stats});

  final LibraryStats stats;

  @override
  Widget build(BuildContext context) {
    final items = [
      ('已索引', '${stats.totalPhotos}'),
      ('已分类', '${stats.classifiedCount}'),
      ('待处理', '${stats.pendingCount}'),
      ('待审阅', '${stats.inboxCount}'),
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        child: Row(
          children: [
            for (final (label, value) in items)
              Expanded(
                child: Column(
                  children: [
                    Text(
                      value,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      label,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({
    required this.summary,
    required this.onTap,
  });

  final CategorySummary summary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = Color(summary.category.colorValue);
    final coverId = summary.coverMediaStoreId;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (coverId != null && coverId.isNotEmpty)
                    AssetThumbnail(mediaStoreId: coverId, size: 360)
                  else
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            color.withValues(alpha: 0.16),
                            color.withValues(alpha: 0.06),
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                      ),
                      child: Icon(
                        Icons.folder_special_outlined,
                        size: 36,
                        color: color.withValues(alpha: 0.8),
                      ),
                    ),
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.56),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        '${summary.photoCount} 张',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  if (!summary.category.enabled)
                    Positioned(
                      top: 8,
                      left: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.56),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text(
                          '已停用',
                          style: TextStyle(color: Colors.white, fontSize: 10),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      summary.category.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SystemCategoryTile extends StatelessWidget {
  const _SystemCategoryTile({
    required this.summary,
    required this.onTap,
  });

  final CategorySummary summary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isExcluded = summary.category.id == SystemCategories.excluded;
    final color = Color(summary.category.colorValue);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      isExcluded
                          ? Icons.shield_outlined
                          : Icons.inbox_outlined,
                      size: 18,
                      color: color,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '${summary.photoCount}',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    summary.category.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  Text(
                    isExcluded ? '含隐私拦截与排除目录' : '低置信度与未匹配',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PipelineBanner extends StatelessWidget {
  const _PipelineBanner({
    required this.state,
    required this.onStartOrResume,
    required this.onPause,
    required this.onDismiss,
    required this.onOpenSettings,
    required this.onOpenRules,
  });

  final PipelineState state;
  final VoidCallback onStartOrResume;
  final VoidCallback onPause;
  final VoidCallback onDismiss;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenRules;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isError = state.phase == PipelinePhase.error ||
        state.phase == PipelinePhase.budgetExceeded;
    final accent = isError ? scheme.error : scheme.primary;

    return Card(
      color: accent.withValues(alpha: 0.08),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: accent.withValues(alpha: 0.25)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  isError
                      ? Icons.warning_amber_rounded
                      : Icons.auto_awesome_rounded,
                  size: 18,
                  color: accent,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    state.statusMessage,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ),
                if (!state.isBusy)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: onDismiss,
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
              ],
            ),
            if (state.phase == PipelinePhase.running ||
                state.phase == PipelinePhase.paused) ...[
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: state.progress,
                  minHeight: 6,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '进度 ${state.processedCount}/${state.totalPending}'
                ' · 复用 ${state.reusedCount}'
                ' · 拦截 ${state.sensitiveCount}'
                ' · 本次约 ¥${state.sessionEstimatedCostCny.toStringAsFixed(4)}'
                '${state.currentFileName.isNotEmpty ? ' · ${state.currentFileName}' : ''}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (state.phase == PipelinePhase.readyToConfirm)
                  FilledButton.icon(
                    onPressed: onStartOrResume,
                    icon: const Icon(Icons.play_arrow_rounded, size: 18),
                    label: Text('开始分类（${state.totalPending} 张）'),
                  ),
                if (state.phase == PipelinePhase.running)
                  OutlinedButton.icon(
                    onPressed: onPause,
                    icon: const Icon(Icons.pause_rounded, size: 18),
                    label: const Text('暂停'),
                  ),
                if (state.phase == PipelinePhase.paused ||
                    state.phase == PipelinePhase.budgetExceeded)
                  FilledButton.icon(
                    onPressed: onStartOrResume,
                    icon: const Icon(Icons.play_arrow_rounded, size: 18),
                    label: const Text('继续断点续跑'),
                  ),
                if (state.phase == PipelinePhase.error &&
                    state.statusMessage.contains('API Key'))
                  OutlinedButton(
                    onPressed: onOpenSettings,
                    child: const Text('去设置 API Key'),
                  ),
                if (state.phase == PipelinePhase.error &&
                    state.statusMessage.contains('规则'))
                  OutlinedButton(
                    onPressed: onOpenRules,
                    child: const Text('去新建规则'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
