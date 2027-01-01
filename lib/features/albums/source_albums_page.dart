import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/constants/system_categories.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/domain_models.dart';
import '../../shared/widgets/asset_thumbnail.dart';
import '../../shared/widgets/liquid_glass.dart';
import '../../shared/widgets/section_card.dart';
import 'category_photos_page.dart';

enum _SourceAlbumSort {
  countDesc,
  latestDesc,
  sizeDesc,
}

/// 本机来源相册页：按手机原始文件夹（Camera / Screenshots / WeiXin / QQ / RedNote / Download 等）聚合浏览。
class SourceAlbumsPage extends ConsumerStatefulWidget {
  const SourceAlbumsPage({super.key});

  @override
  ConsumerState<SourceAlbumsPage> createState() => _SourceAlbumsPageState();
}

class _SourceAlbumsPageState extends ConsumerState<SourceAlbumsPage> {
  _SourceAlbumSort _sort = _SourceAlbumSort.countDesc;

  static String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 MB';
    if (bytes >= 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
    }
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }

  List<SourceAlbumSummary> _sortAlbums(List<SourceAlbumSummary> raw) {
    final list = List<SourceAlbumSummary>.from(raw);
    list.sort((a, b) {
      switch (_sort) {
        case _SourceAlbumSort.countDesc:
          final cmp = b.photoCount.compareTo(a.photoCount);
          if (cmp != 0) return cmp;
          final tA = a.latestModifiedAt?.millisecondsSinceEpoch ?? 0;
          final tB = b.latestModifiedAt?.millisecondsSinceEpoch ?? 0;
          if (tA != tB) return tB.compareTo(tA);
          return a.relativePath.compareTo(b.relativePath);
        case _SourceAlbumSort.latestDesc:
          final tA = a.latestModifiedAt?.millisecondsSinceEpoch ?? 0;
          final tB = b.latestModifiedAt?.millisecondsSinceEpoch ?? 0;
          if (tA != tB) return tB.compareTo(tA);
          final cmp = b.photoCount.compareTo(a.photoCount);
          return cmp != 0 ? cmp : a.relativePath.compareTo(b.relativePath);
        case _SourceAlbumSort.sizeDesc:
          final cmp = b.totalBytes.compareTo(a.totalBytes);
          if (cmp != 0) return cmp;
          return b.photoCount.compareTo(a.photoCount);
      }
    });
    return list;
  }

  Future<void> _openSourceAlbum(SourceAlbumSummary album) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => CategoryPhotosPage(
          categoryId: SystemCategories.allPhotos,
          categoryName: album.displayName,
          categoryColor: Theme.of(context).colorScheme.primary,
          isSystem: true,
          sourceAlbumPath: album.relativePath,
          sourceAlbumTitle: album.displayName,
        ),
      ),
    );
    if (!mounted) return;
    ref.read(dataRevisionProvider.notifier).state++;
  }

  @override
  Widget build(BuildContext context) {
    final albumsAsync = ref.watch(sourceAlbumSummariesProvider);
    final width = MediaQuery.sizeOf(context).width;
    final bottomSafe = MediaQuery.viewPaddingOf(context).bottom;
    final crossAxisCount = width >= 900
        ? 3
        : width >= 600
            ? 2
            : 1;

    return LiquidGlassBackground(
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('本机相册'),
        ),
        body: SafeArea(
          top: false,
          bottom: false,
          child: RefreshIndicator(
            onRefresh: () async {
              ref.read(dataRevisionProvider.notifier).state++;
            },
            child: albumsAsync.when(
              skipLoadingOnReload: true,
              skipLoadingOnRefresh: true,
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) => EmptyStateView(
                icon: Icons.error_outline,
                title: '本机相册加载失败',
                message: '$err',
                action: FilledButton(
                  onPressed: () =>
                      ref.read(dataRevisionProvider.notifier).state++,
                  child: const Text('重试'),
                ),
              ),
              data: (rawAlbums) {
                if (rawAlbums.isEmpty) {
                  return const EmptyStateView(
                    icon: Icons.folder_open_outlined,
                    title: '暂无本机文件夹',
                    message: '请先在首页点击「扫描」索引设备相册中的本地文件夹。',
                  );
                }
                final albums = _sortAlbums(rawAlbums);
                final totalCount =
                    albums.fold<int>(0, (sum, item) => sum + item.photoCount);
                final totalBytes =
                    albums.fold<int>(0, (sum, item) => sum + item.totalBytes);

                return CustomScrollView(
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                      sliver: SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  '共 ${albums.length} 个文件夹 · $totalCount 项 · ${_formatBytes(totalBytes)}',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                ),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    CompactGlassPill(
                                      label: '按张数',
                                      selected:
                                          _sort == _SourceAlbumSort.countDesc,
                                      onTap: () => setState(
                                        () => _sort = _SourceAlbumSort.countDesc,
                                      ),
                                    ),
                                    CompactGlassPill(
                                      label: '按最新',
                                      selected:
                                          _sort == _SourceAlbumSort.latestDesc,
                                      onTap: () => setState(
                                        () =>
                                            _sort = _SourceAlbumSort.latestDesc,
                                      ),
                                    ),
                                    CompactGlassPill(
                                      label: '按大小',
                                      selected:
                                          _sort == _SourceAlbumSort.sizeDesc,
                                      onTap: () => setState(
                                        () => _sort = _SourceAlbumSort.sizeDesc,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      sliver: crossAxisCount == 1
                          ? SliverList.separated(
                              itemCount: albums.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 10),
                              itemBuilder: (context, index) =>
                                  _SourceAlbumTile(
                                album: albums[index],
                                sizeLabel:
                                    _formatBytes(albums[index].totalBytes),
                                onTap: () => _openSourceAlbum(albums[index]),
                              ),
                            )
                          : SliverGrid.builder(
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: crossAxisCount,
                                crossAxisSpacing: 10,
                                mainAxisSpacing: 10,
                                mainAxisExtent: 92,
                              ),
                              itemCount: albums.length,
                              itemBuilder: (context, index) =>
                                  _SourceAlbumTile(
                                album: albums[index],
                                sizeLabel:
                                    _formatBytes(albums[index].totalBytes),
                                onTap: () => _openSourceAlbum(albums[index]),
                              ),
                            ),
                    ),
                    SliverToBoxAdapter(
                      child: SizedBox(height: 24 + bottomSafe),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _SourceAlbumTile extends StatelessWidget {
  const _SourceAlbumTile({
    required this.album,
    required this.sizeLabel,
    required this.onTap,
  });

  final SourceAlbumSummary album;
  final String sizeLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final g = StarfolioGlassTheme.of(context);
    final coverId = album.coverMediaStoreId;

    return GlassSurfaceCard(
      padding: const EdgeInsets.all(10),
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: 64,
              height: 64,
              child: (coverId != null && coverId.isNotEmpty)
                  ? AssetThumbnail(
                      mediaStoreId: coverId,
                      size: 180,
                    )
                  : DecoratedBox(
                      decoration: BoxDecoration(
                        color: g.accent.withValues(alpha: 0.14),
                      ),
                      child: Icon(
                        Icons.folder_outlined,
                        size: 28,
                        color: g.accent,
                      ),
                    ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  album.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 3),
                Text(
                  album.relativePath,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${album.photoCount} 项 · $sizeLabel',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: g.accent,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Icon(
            Icons.chevron_right_rounded,
            size: 20,
            color: scheme.onSurfaceVariant.withValues(alpha: 0.72),
          ),
        ],
      ),
    );
  }
}
