import 'dart:async';
import 'dart:ui' show FontFeature, ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/constants/system_categories.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/search_hit_highlighter.dart';
import '../../core/utils/search_query_parser.dart';
import '../../data/models/domain_models.dart';
import '../../data/repositories/settings_repository.dart';
import '../../shared/widgets/asset_thumbnail.dart';
import '../../shared/widgets/liquid_glass.dart';
import '../../shared/widgets/motion_widgets.dart';
import '../../shared/widgets/section_card.dart';
import '../pipeline/classification_pipeline.dart';
import '../rules/rule_editor_page.dart';
import 'category_photos_page.dart';
import 'duplicates_page.dart';
import 'photo_detail_page.dart';
import 'privacy_lock_gate.dart';
import 'source_albums_page.dart';
import '../../shared/widgets/app_toast.dart';

class AlbumsPage extends ConsumerStatefulWidget {
  const AlbumsPage({
    super.key,
    required this.onNavigateTab,
  });

  /// 超过该待归类张数时，点击 AI 整理先弹出费用与张数确认卡；<= 该值直接执行不打扰。
  static const int batchCostConfirmThreshold = 30;

  /// 大批量确认卡默认快捷分批张数上限。
  static const int quickBatchLimit = 50;

  /// 按 `AppSettings.estimateBatchCostCny` 计算参考费用区间（覆盖不同图片尺寸与 OCR 长度波动）。
  static ({double minCny, double maxCny}) estimateBatchCostRangeCny(
    int imageCount, {
    required String model,
  }) {
    if (imageCount <= 0) return (minCny: 0.0, maxCny: 0.0);
    final base = AppSettings.estimateBatchCostCny(imageCount, model: model);
    return (minCny: base * 0.85, maxCny: base * 1.35);
  }

  final ValueChanged<int> onNavigateTab;

  @override
  ConsumerState<AlbumsPage> createState() => _AlbumsPageState();
}

class _AlbumsPageState extends ConsumerState<AlbumsPage>
    with
        AutomaticKeepAliveClientMixin,
        SingleTickerProviderStateMixin,
        WidgetsBindingObserver {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  late final AnimationController _dropdownController;
  late final CurvedAnimation _dropdownAnim;
  late final Animation<Offset> _dropdownSlideAnim;
  Timer? _debounce;
  int _searchSeq = 0;
  String _query = '';
  bool _searching = false;
  bool _searchFocused = false;
  double _peakKeyboardInset = 0.0;
  List<PhotoWithClassification> _searchHits = const [];
  String? _quickDim; // 'week' | 'month' | 'ocr' | 'screenshot' | 'gif' | 'portrait' | 'landscape'

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _dropdownController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
      reverseDuration: const Duration(milliseconds: 160),
    );
    _dropdownAnim = CurvedAnimation(
      parent: _dropdownController,
      curve: const Cubic(0.16, 1.0, 0.3, 1.0),
      reverseCurve: Curves.easeInCubic,
    );
    _dropdownSlideAnim = Tween<Offset>(
      begin: const Offset(0, -0.05),
      end: Offset.zero,
    ).animate(_dropdownAnim);
    _searchFocus.addListener(_handleSearchFocus);
  }

  /// 零重建监听系统键盘高度：一旦开始收回立即首帧收起搜索框与下拉区，消除延迟与掉帧。
  @override
  void didChangeMetrics() {
    if (!mounted) return;
    final view = WidgetsBinding.instance.platformDispatcher.views.firstOrNull;
    if (view == null) return;
    final inset = view.viewInsets.bottom / view.devicePixelRatio;
    if (inset > _peakKeyboardInset) {
      _peakKeyboardInset = inset;
    } else if (_peakKeyboardInset > 0 &&
        (inset == 0 || inset < _peakKeyboardInset - 16)) {
      if (_searchFocus.hasFocus) {
        _searchFocus.unfocus();
      }
      if (inset == 0) {
        _peakKeyboardInset = 0.0;
      }
    }
    if (inset == 0 && _peakKeyboardInset != 0) {
      _peakKeyboardInset = 0.0;
    }
  }

  void _handleSearchFocus() {
    if (_searchFocused != _searchFocus.hasFocus) {
      final focused = _searchFocus.hasFocus;
      setState(() => _searchFocused = focused);
      if (mounted && MediaQuery.disableAnimationsOf(context)) {
        _dropdownController.value = focused ? 1.0 : 0.0;
      } else if (focused) {
        _dropdownController.forward();
      } else {
        _dropdownController.reverse();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _debounce?.cancel();
    _searchFocus.removeListener(_handleSearchFocus);
    _searchFocus.dispose();
    _dropdownAnim.dispose();
    _dropdownController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  PhotoSearchFilter _buildActiveFilter(String rawText) {
    var filter = SearchQueryParser.parse(rawText);
    final now = DateTime.now();
    switch (_quickDim) {
      case 'week':
        final start = DateTime(now.year, now.month, now.day)
            .subtract(const Duration(days: 6));
        final end = DateTime(now.year, now.month, now.day, 23, 59, 59, 999);
        filter = filter.copyWith(
          startTimeMs: start.millisecondsSinceEpoch,
          endTimeMs: end.millisecondsSinceEpoch,
        );
        break;
      case 'month':
        final start = DateTime(now.year, now.month, 1);
        final end = DateTime(now.year, now.month + 1, 0, 23, 59, 59, 999);
        filter = filter.copyWith(
          startTimeMs: start.millisecondsSinceEpoch,
          endTimeMs: end.millisecondsSinceEpoch,
        );
        break;
      case 'ocr':
        filter = filter.copyWith(hasOcrOnly: true);
        break;
      case 'screenshot':
        filter = filter.copyWith(mediaKind: 'screenshot');
        break;
      case 'gif':
        filter = filter.copyWith(mediaKind: 'gif');
        break;
      case 'portrait':
        filter = filter.copyWith(orientation: 'portrait');
        break;
      case 'landscape':
        filter = filter.copyWith(orientation: 'landscape');
        break;
    }
    return filter;
  }

  bool get _isSearchMode => _query.isNotEmpty || _quickDim != null;

  void _onSearchChanged(String value, {bool saveHistory = false}) {
    _debounce?.cancel();
    final trimmed = value.trim();
    final filter = _buildActiveFilter(trimmed);
    if (!filter.hasAnyCriteria) {
      _searchSeq++;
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
    if (saveHistory && trimmed.isNotEmpty) {
      ref.read(settingsProvider.notifier).addSearchHistory(trimmed);
    }
    final seq = ++_searchSeq;
    _debounce = Timer(const Duration(milliseconds: 220), () async {
      final hits =
          await ref.read(appDatabaseProvider).searchPhotosAdvanced(filter);
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _searchHits = hits;
        _searching = false;
      });
    });
  }

  Future<void> _openAllPhotos() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => const CategoryPhotosPage(
          categoryId: SystemCategories.allPhotos,
          categoryName: SystemCategories.allPhotosName,
          categoryColor: Color(SystemCategories.uncategorizedColor),
          isSystem: true,
        ),
      ),
    );
    if (!mounted) return;
    ref.read(dataRevisionProvider.notifier).state++;
  }

  Future<void> _openSourceAlbums() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => const SourceAlbumsPage()),
    );
    if (!mounted) return;
    ref.read(dataRevisionProvider.notifier).state++;
  }

  Future<void> _handleAiOrganizeTap() async {
    final pipeline = ref.read(classificationPipelineProvider);
    if (pipeline.isBusy) return;

    final settings = ref.read(settingsProvider);
    final db = ref.read(appDatabaseProvider);
    final notifier = ref.read(classificationPipelineProvider.notifier);

    if (!settings.hasApiKey) {
      await notifier.startOrResumeClassification();
      return;
    }

    final enabledRules = await db.getEnabledCustomCategories();
    if (!mounted) return;
    if (enabledRules.isEmpty) {
      await notifier.startOrResumeClassification();
      return;
    }

    final pendingCount = await db.countPendingPhotos();
    if (!mounted) return;
    if (pendingCount <= AlbumsPage.batchCostConfirmThreshold) {
      await notifier.startOrResumeClassification();
      return;
    }

    final choice = await _showBatchCostConfirmDialog(
      pendingCount: pendingCount,
      primaryModel: settings.primaryModel,
    );
    if (choice == null || !mounted) return;
    if (choice == 'batch_50') {
      await notifier.startOrResumeClassification(
        maxPhotos: AlbumsPage.quickBatchLimit,
      );
    } else if (choice == 'all') {
      await notifier.startOrResumeClassification();
    }
  }

  Future<String?> _showBatchCostConfirmDialog({
    required int pendingCount,
    required String primaryModel,
  }) async {
    final g = StarfolioGlassTheme.of(context);
    final allRange = AlbumsPage.estimateBatchCostRangeCny(
      pendingCount,
      model: primaryModel,
    );
    final batchCount = pendingCount < AlbumsPage.quickBatchLimit
        ? pendingCount
        : AlbumsPage.quickBatchLimit;
    final batchRange = AlbumsPage.estimateBatchCostRangeCny(
      batchCount,
      model: primaryModel,
    );

    String fmtRange(({double minCny, double maxCny}) r) =>
        '¥${r.minCny.toStringAsFixed(3)} ~ ¥${r.maxCny.toStringAsFixed(3)}';

    return showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭 AI 整理确认',
      barrierColor: Colors.black.withValues(alpha: g.isDark ? 0.44 : 0.22),
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (dialogCtx, _, _) {
        final scheme = Theme.of(dialogCtx).colorScheme;
        final dg = StarfolioGlassTheme.of(dialogCtx);
        return Stack(
          fit: StackFit.expand,
          children: [
            BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
              child: const SizedBox.expand(),
            ),
            SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 16,
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 380),
                    child: Material(
                      type: MaterialType.transparency,
                      child: LiquidGlassSurface(
                        borderRadius: BorderRadius.circular(24),
                        blurSigma: 0,
                        enableBlur: false,
                        padding: const EdgeInsets.all(20),
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    width: 36,
                                    height: 36,
                                    decoration: BoxDecoration(
                                      color: dg.accent.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(11),
                                    ),
                                    child: Icon(
                                      Icons.auto_awesome_rounded,
                                      size: 20,
                                      color: dg.accent,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      '大批量 AI 整理确认',
                                      style: Theme.of(dialogCtx)
                                          .textTheme
                                          .titleMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: dg.subtleFill,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _CostInfoRow(
                                      label: '待整理照片',
                                      value: '$pendingCount 张',
                                      highlight: true,
                                    ),
                                    const SizedBox(height: 6),
                                    _CostInfoRow(
                                      label: '当前主力模型',
                                      value: primaryModel,
                                    ),
                                    const SizedBox(height: 6),
                                    _CostInfoRow(
                                      label: '全部参考费用',
                                      value: fmtRange(allRange),
                                      highlight: true,
                                    ),
                                    const SizedBox(height: 6),
                                    _CostInfoRow(
                                      label: '最新 ${AlbumsPage.quickBatchLimit} 张参考',
                                      value: fmtRange(batchRange),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '参考区间按当前模型公开单价估算，实际费用以平台账单为准；整理中可随时暂停。',
                                style: Theme.of(dialogCtx)
                                    .textTheme
                                    .labelSmall
                                    ?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                      height: 1.35,
                                    ),
                              ),
                              const SizedBox(height: 16),
                              FilledButton.icon(
                                onPressed: () =>
                                    Navigator.of(dialogCtx).pop('batch_50'),
                                icon: const Icon(
                                  Icons.bolt_rounded,
                                  size: 18,
                                ),
                                label: const Text('先整理最新 50 张'),
                              ),
                              const SizedBox(height: 8),
                              OutlinedButton(
                                onPressed: () =>
                                    Navigator.of(dialogCtx).pop('all'),
                                child: Text('全部整理（$pendingCount 张）'),
                              ),
                              const SizedBox(height: 4),
                              TextButton(
                                onPressed: () => Navigator.of(dialogCtx).pop(),
                                child: const Text('取消'),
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
        );
      },
      transitionBuilder: (_, anim, _, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: anim,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  Future<void> _openFavorites() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => const CategoryPhotosPage(
          categoryId: SystemCategories.favorites,
          categoryName: SystemCategories.favoritesName,
          categoryColor: Color(SystemCategories.favoritesColor),
          isSystem: true,
        ),
      ),
    );
    if (!mounted) return;
    ref.read(dataRevisionProvider.notifier).state++;
  }

  Future<void> _openTrash() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => const CategoryPhotosPage(
          categoryId: SystemCategories.trash,
          categoryName: SystemCategories.trashName,
          categoryColor: Color(SystemCategories.trashColor),
          isSystem: true,
        ),
      ),
    );
    if (!mounted) return;
    ref.read(dataRevisionProvider.notifier).state++;
  }

  Future<void> _openVideos() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => const CategoryPhotosPage(
          categoryId: SystemCategories.videos,
          categoryName: SystemCategories.videosName,
          categoryColor: Color(SystemCategories.videosColor),
          isSystem: true,
        ),
      ),
    );
    if (!mounted) return;
    ref.read(dataRevisionProvider.notifier).state++;
  }

  Future<void> _showAlbumContextMenu(CategorySummary summary) async {
    HapticFeedback.mediumImpact();
    final g = StarfolioGlassTheme.of(context);
    final action = await showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭相簿菜单',
      barrierColor: Colors.black.withValues(alpha: g.isDark ? 0.38 : 0.18),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (dialogCtx, _, _) {
        final scheme = Theme.of(dialogCtx).colorScheme;
        final cat = summary.category;
        final coverId = summary.coverMediaStoreId;
        final catColor = Color(cat.colorValue);
        return Stack(
          fit: StackFit.expand,
          children: [
            BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
              child: const SizedBox.expand(),
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.of(dialogCtx).pop(),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 28),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 320),
                    child: GestureDetector(
                      onTap: () {},
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          LiquidGlassSurface(
                            borderRadius: BorderRadius.circular(20),
                            blurSigma: 0,
                            enableBlur: false,
                            padding: const EdgeInsets.all(10),
                            child: Row(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: SizedBox(
                                    width: 52,
                                    height: 52,
                                    child: (coverId != null &&
                                            coverId.isNotEmpty)
                                        ? AssetThumbnail(
                                            mediaStoreId: coverId,
                                            size: 160,
                                          )
                                        : DecoratedBox(
                                            decoration: BoxDecoration(
                                              color: catColor.withValues(
                                                alpha: 0.22,
                                              ),
                                            ),
                                            child: Icon(
                                              Icons.folder_special_outlined,
                                              color: catColor,
                                            ),
                                          ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        cat.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(dialogCtx)
                                            .textTheme
                                            .titleSmall
                                            ?.copyWith(
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                      const SizedBox(height: 2),
                                      Row(
                                        children: [
                                          Icon(
                                            Icons.photo_outlined,
                                            size: 13,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            '${summary.photoCount} 张${cat.enabled ? '' : ' · 已停用'}',
                                            style: Theme.of(dialogCtx)
                                                .textTheme
                                                .labelSmall
                                                ?.copyWith(
                                                  color:
                                                      scheme.onSurfaceVariant,
                                                ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          LiquidGlassSurface(
                            borderRadius: BorderRadius.circular(24),
                            blurSigma: 0,
                            enableBlur: false,
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _ContextMenuItem(
                                  icon: cat.pinned
                                      ? Icons.push_pin_outlined
                                      : Icons.push_pin_rounded,
                                  label: cat.pinned ? '取消置顶' : '置顶相册',
                                  onTap: () =>
                                      Navigator.of(dialogCtx).pop('pin'),
                                ),
                                _ContextMenuItem(
                                  icon: Icons.edit_outlined,
                                  label: '编辑规则',
                                  onTap: () =>
                                      Navigator.of(dialogCtx).pop('edit'),
                                ),
                                _ContextMenuItem(
                                  icon: Icons.image_outlined,
                                  label: '更换封面',
                                  onTap: () =>
                                      Navigator.of(dialogCtx).pop('cover'),
                                ),
                                _ContextMenuItem(
                                  icon: cat.enabled
                                      ? Icons.visibility_off_outlined
                                      : Icons.visibility_outlined,
                                  label: cat.enabled ? '停用分类' : '启用分类',
                                  onTap: () =>
                                      Navigator.of(dialogCtx).pop('toggle'),
                                ),
                                _ContextMenuItem(
                                  icon: Icons.delete_outline_rounded,
                                  label: '删除分类',
                                  destructive: true,
                                  onTap: () =>
                                      Navigator.of(dialogCtx).pop('delete'),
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
            ),
          ],
        );
      },
      transitionBuilder: (_, anim, _, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutBack);
        return FadeTransition(
          opacity: anim,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.90, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );

    if (action == null || !mounted) return;
    switch (action) {
      case 'pin':
        await _togglePinFromCard(summary);
        break;
      case 'edit':
        final changed = await Navigator.of(context).push<bool>(
          MaterialPageRoute(
            builder: (_) => RuleEditorPage(existing: summary.category),
          ),
        );
        if (changed == true && mounted) {
          ref.read(dataRevisionProvider.notifier).state++;
        }
        break;
      case 'cover':
        await _pickAlbumCoverFromCard(summary);
        break;
      case 'toggle':
        await ref.read(appDatabaseProvider).upsertCategory(
              summary.category.copyWith(
                enabled: !summary.category.enabled,
                updatedAt: DateTime.now(),
              ),
            );
        ref.read(dataRevisionProvider.notifier).state++;
        if (!mounted) return;
        showAppSnackBar(context, summary.category.enabled
                  ? '已停用「${summary.category.name}」'
                  : '已启用「${summary.category.name}」');
        break;
      case 'delete':
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text('删除「${summary.category.name}」？'),
            content: const Text('删除分类规则后，原相册内的照片不会被删掉，将安全退回「待归类」。'),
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
        if (confirmed == true && mounted) {
          await ref
              .read(appDatabaseProvider)
              .deleteCustomCategory(summary.category.id);
          ref.read(dataRevisionProvider.notifier).state++;
          if (!mounted) return;
          showAppSnackBar(context, '已删除分类「${summary.category.name}」');
        }
        break;
    }
  }

  Future<void> _pickAlbumCoverFromCard(CategorySummary summary) async {
    final photos = await ref
        .read(appDatabaseProvider)
        .getPhotosByCategory(summary.category.id);
    if (!mounted) return;
    if (photos.isEmpty) {
      showAppSnackBar(context, '当前相册暂无照片可设为封面');
      return;
    }
    final picked = await showModalBottomSheet<PhotoWithClassification>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(ctx).height * 0.62,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '选择「${summary.category.name}」封面图',
                    style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
              ),
              Expanded(
                child: GridView.builder(
                  padding: const EdgeInsets.all(8),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    crossAxisSpacing: 4,
                    mainAxisSpacing: 4,
                  ),
                  itemCount: photos.length,
                  itemBuilder: (_, idx) {
                    final item = photos[idx];
                    return InkWell(
                      onTap: () => Navigator.of(ctx).pop(item),
                      child: AssetThumbnail(
                        mediaStoreId: item.mediaStoreId,
                        size: 200,
                        borderRadius: BorderRadius.circular(8),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    await ref
        .read(appDatabaseProvider)
        .setCategoryCover(summary.category.id, picked.mediaStoreId);
    ref.read(dataRevisionProvider.notifier).state++;
    if (!mounted) return;
    showAppSnackBar(context, '已更新相册封面');
  }

  Future<void> _togglePinFromCard(CategorySummary summary) async {
    final next = !summary.category.pinned;
    await ref
        .read(appDatabaseProvider)
        .setCategoryPinned(summary.category.id, next);
    ref.read(dataRevisionProvider.notifier).state++;
    if (!mounted) return;
    showAppSnackBar(context, next ? '已置顶「${summary.category.name}」' : '已取消置顶');
  }

  Future<void> _openCategory(CategorySummary summary) async {
    if (summary.category.id == SystemCategories.duplicates) {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (_) => const DuplicatesPage()),
      );
    } else if (summary.category.id == SystemCategories.excluded) {
      final unlocked = await PrivacyLockHelper.guardOpenExcludedAlbum(
        context,
        ref,
        () => Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => CategoryPhotosPage(
              categoryId: summary.category.id,
              categoryName: summary.category.name,
              categoryColor: Color(summary.category.colorValue),
              isSystem: summary.category.isSystem,
            ),
          ),
        ),
      );
      if (!unlocked) return;
    } else {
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
    }
    if (!mounted) return;
    ref.read(dataRevisionProvider.notifier).state++;
  }

  Future<void> _openPhotoDetail(
    List<PhotoWithClassification> list,
    int index,
  ) async {
    final photo = list[index];
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => PhotoDetailPage(
          photoId: photo.photoId,
          initialPhotos: list,
          initialIndex: index,
        ),
      ),
    );
    if (!mounted) return;
    ref.read(dataRevisionProvider.notifier).state++;
    if (_isSearchMode) _onSearchChanged(_query);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final summariesAsync = ref.watch(categorySummariesProvider);
    final stats = ref.watch(libraryStatsProvider).valueOrNull;
    final hasApiKey = ref.watch(settingsProvider.select((s) => s.hasApiKey));
    final developerModeEnabled =
        ref.watch(settingsProvider.select((s) => s.developerModeEnabled));
    final previewFirstLaunch =
        developerModeEnabled && ref.watch(previewFirstLaunchProvider);
    final pipeline = ref.watch(classificationPipelineProvider);
    final g = StarfolioGlassTheme.of(context);
    final useBottomInset = MediaQuery.sizeOf(context).width < 720;
    final bottomPadding = useBottomInset
        ? 112.0 + MediaQuery.viewPaddingOf(context).bottom
        : 32.0;

    // 扫描阶段不显示中部状态横幅，仅保留右上角动作胶囊的处理动画。
    final showBanner = pipeline.phase == PipelinePhase.running ||
        pipeline.phase == PipelinePhase.paused ||
        pipeline.phase == PipelinePhase.error ||
        (pipeline.phase == PipelinePhase.completed &&
            pipeline.statusMessage.isNotEmpty);

    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: () async {
          ref.read(dataRevisionProvider.notifier).state++;
        },
        child: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                AppDefaults.appName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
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
                                !previewFirstLaunch &&
                                        stats != null &&
                                        stats.totalPhotos > 0
                                    ? '已索引 ${stats.totalPhotos} 张 · 待归类 ${stats.pendingCount} 张'
                                    : '本地索引相册，原文件默认零改动',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        _buildHeaderActionCapsule(context, pipeline, g),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _buildSearchCapsule(context),
                    AnimatedBuilder(
                      animation: _dropdownController,
                      builder: (context, child) {
                        if (_dropdownController.isDismissed &&
                            !_searchFocused) {
                          return const SizedBox.shrink();
                        }
                        return SizeTransition(
                          sizeFactor: _dropdownAnim,
                          alignment: Alignment.topCenter,
                          child: FadeTransition(
                            opacity: _dropdownAnim,
                            child: SlideTransition(
                              position: _dropdownSlideAnim,
                              child: Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: child,
                              ),
                            ),
                          ),
                        );
                      },
                      child: _buildSearchDropdown(context),
                    ),
                    if (!_searchFocused && _isSearchMode) ...[
                      const SizedBox(height: 10),
                      _buildSearchDimensionChips(context),
                    ],
                    AnimatedExpandableSection(
                      expanded: showBanner,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: _PipelineBanner(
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
                          onOpenSettings: () => widget.onNavigateTab(2),
                          onOpenRules: () => widget.onNavigateTab(1),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_isSearchMode)
              _buildSearchResults(context)
            else
              summariesAsync.when(
                skipLoadingOnReload: true,
                skipLoadingOnRefresh: true,
                data: (summaries) => _buildHomeContent(
                  context,
                  summaries,
                  totalPhotos: stats?.totalPhotos ?? 0,
                  favoriteCount: stats?.favoriteCount ?? 0,
                  trashCount: stats?.trashCount ?? 0,
                  videoCount: stats?.videoCount ?? 0,
                  hasApiKey: hasApiKey,
                  hasPending: (stats?.pendingCount ?? 0) > 0,
                  previewFirstLaunch: previewFirstLaunch,
                ),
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
            SliverToBoxAdapter(child: SizedBox(height: bottomPadding)),
          ],
        ),
      ),
    );
  }

  Widget _buildHeaderActionCapsule(
    BuildContext context,
    PipelineState pipeline,
    StarfolioGlassTheme g,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final isScanning = pipeline.phase == PipelinePhase.scanning;
    final isRunningAi = pipeline.phase == PipelinePhase.running;
    final scanFg = isScanning
        ? g.accent
        : scheme.onSurface.withValues(alpha: pipeline.isBusy ? 0.38 : 0.88);
    final aiFg = g.accent.withValues(alpha: pipeline.isBusy && !isRunningAi ? 0.42 : 1.0);

    return LiquidGlassSurface(
      borderRadius: BorderRadius.circular(99),
      blurSigma: 14,
      child: IntrinsicHeight(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Tooltip(
              message: '重新扫描（仅索引未扫描的新图与视频，不触发 AI 分类）',
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  borderRadius: const BorderRadius.horizontal(
                    left: Radius.circular(99),
                  ),
                  onTap: pipeline.isBusy
                      ? null
                      : () => ref
                          .read(classificationPipelineProvider.notifier)
                          .scanOnly(),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(11, 9, 9, 9),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (isScanning)
                          SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: g.accent,
                            ),
                          )
                        else
                          Icon(
                            Icons.refresh_rounded,
                            size: 15,
                            color: scanFg,
                          ),
                        const SizedBox(width: 4),
                        Text(
                          isScanning ? '处理中' : '扫描',
                          maxLines: 1,
                          softWrap: false,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: scanFg,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            VerticalDivider(
              width: 1,
              thickness: 1,
              indent: 8,
              endIndent: 8,
              color: g.cardBorder,
            ),
            Tooltip(
              message: '直接对「待归类」中的照片执行 AI 智能分类',
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  borderRadius: const BorderRadius.horizontal(
                    right: Radius.circular(99),
                  ),
                  onTap: pipeline.isBusy ? null : _handleAiOrganizeTap,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 9, 12, 9),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (isRunningAi)
                          SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: g.accent,
                            ),
                          )
                        else
                          Icon(
                            Icons.auto_awesome_rounded,
                            size: 15,
                            color: aiFg,
                          ),
                        const SizedBox(width: 4),
                        Text(
                          isRunningAi ? '处理中' : 'AI整理',
                          maxLines: 1,
                          softWrap: false,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: aiFg,
                          ),
                        ),
                      ],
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

  Widget _buildSearchCapsule(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (!_searchFocus.hasFocus) {
          _searchFocus.requestFocus();
        }
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: LiquidGlassSurface(
          borderRadius: BorderRadius.circular(99),
          blurSigma: 14,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: SizedBox(
            height: 46,
            child: Row(
              children: [
                Icon(
                  Icons.search_rounded,
                  size: 19,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    focusNode: _searchFocus,
                    onChanged: _onSearchChanged,
                    onSubmitted: (v) => _onSearchChanged(v, saveHistory: true),
                    textInputAction: TextInputAction.search,
                    decoration: const InputDecoration(
                      hintText: '搜标题、文字、标签或时间',
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      contentPadding: EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
                AnimatedSwitcher(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 150),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(
                      scale: Tween<double>(begin: 0.72, end: 1.0)
                          .animate(animation),
                      child: child,
                    ),
                  ),
                  child: _isSearchMode
                      ? IconButton(
                          key: const ValueKey('search_clear_btn'),
                          tooltip: '清空搜索',
                          visualDensity: VisualDensity.compact,
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _quickDim = null);
                            _onSearchChanged('');
                          },
                          icon: const Icon(Icons.close_rounded, size: 18),
                        )
                      : const SizedBox.shrink(
                          key: ValueKey('search_clear_empty'),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSearchDimensionChips(
    BuildContext context, {
    bool wrap = false,
  }) {
    const dims = <(String, String)>[
      ('week', '近7天'),
      ('month', '本月'),
      ('ocr', '含文字'),
      ('screenshot', '截图'),
      ('gif', 'GIF'),
      ('portrait', '竖屏'),
      ('landscape', '横屏'),
    ];
    final chips = [
      for (final (key, label) in dims)
        CompactGlassPill(
          label: label,
          selected: _quickDim == key,
          onTap: () {
            setState(() => _quickDim = _quickDim == key ? null : key);
            _onSearchChanged(_searchController.text);
          },
        ),
    ];
    if (wrap) {
      return Wrap(
        spacing: 6,
        runSpacing: 6,
        children: chips,
      );
    }
    // 拦截横向滚动通知，防止冒泡至外层 CustomScrollView 触发 onDrag 收起键盘。
    return NotificationListener<ScrollNotification>(
      onNotification: (_) => true,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final chip in chips) ...[
              chip,
              const SizedBox(width: 6),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSearchDropdown(BuildContext context) {
    final history = ref.watch(settingsProvider.select((s) => s.searchHistory));
    final scheme = Theme.of(context).colorScheme;
    return GlassSurfaceCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSearchDimensionChips(context, wrap: true),
          const SizedBox(height: 7),
          Text(
            '支持组合搜索，如「上周 发票」「截图 猫」',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  fontSize: 11,
                  color: scheme.onSurfaceVariant,
                ),
          ),
          if (history.isNotEmpty) ...[
            const Divider(height: 16),
            Row(
              children: [
                Text(
                  '最近搜索',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const Spacer(),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                  ),
                  onPressed: () =>
                      ref.read(settingsProvider.notifier).clearSearchHistory(),
                  child: const Text(
                    '清空',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final term in history)
                  CompactGlassPill(
                    label: term,
                    selected: false,
                    onTap: () {
                      _searchController.text = term;
                      _onSearchChanged(term, saveHistory: true);
                    },
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSearchResults(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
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
          message: '没有与“$_query”匹配的标题、标签或文字内容。',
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
          final catColor = Color(
            item.categoryColorValue ?? SystemCategories.uncategorizedColor,
          );
          return GlassSurfaceCard(
            padding: const EdgeInsets.all(10),
            onTap: () => _openPhotoDetail(_searchHits, index),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 72,
                  height: 72,
                  child: AssetThumbnail(
                    mediaStoreId: item.mediaStoreId,
                    size: 200,
                    isGif: item.mimeType.toLowerCase().contains('gif') ||
                        item.displayName.toLowerCase().endsWith('.gif'),
                    borderRadius: BorderRadius.circular(12),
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
                            ?.copyWith(fontWeight: FontWeight.w600),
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
                              color: catColor.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              item.categoryName ??
                                  SystemCategories.uncategorizedName,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: catColor,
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
                      if (SearchHitHighlighter.analyze(
                        query: _searchController.text,
                        photo: item,
                      ).hasHit) ...[
                        const SizedBox(height: 5),
                        SearchHitReasonBadge(
                          query: _searchController.text,
                          photo: item,
                          compact: true,
                        ),
                      ],
                      if (item.ocrText.contains(_query) ||
                          (item.reason ?? '').isNotEmpty) ...[
                        const SizedBox(height: 5),
                        Text(
                          item.ocrText.contains(_query)
                              ? '文字：${item.ocrText.replaceAll('\n', ' ')}'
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
          );
        },
      ),
    );
  }

  Future<void> _pickExcludedAlbumsFromOnboarding() async {
    final albums = await ref.read(mediaScanServiceProvider).fetchAlbums();
    if (!mounted) return;
    if (albums.isEmpty) {
      showAppSnackBar(context, '未读取到相册目录，请先授权相册读取权限');
      return;
    }
    final current = ref.read(settingsProvider);
    final selected = Set<String>.from(current.excludedAlbums);

    final updated = await showDialog<Set<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('排除无需整理的文件夹'),
          content: SizedBox(
            width: 360,
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final album in albums)
                  CheckboxListTile(
                    value: selected.contains(album.name),
                    title: Text(album.name),
                    subtitle: Text('${album.assetCount} 张'),
                    onChanged: (checked) {
                      setDialogState(() {
                        if (checked == true) {
                          selected.add(album.name);
                        } else {
                          selected.remove(album.name);
                        }
                      });
                    },
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(selected),
              child: const Text('完成'),
            ),
          ],
        ),
      ),
    );
    if (updated == null || !mounted) return;
    await ref
        .read(settingsProvider.notifier)
        .update(current.copyWith(excludedAlbums: updated.toList()));
  }

  Widget _buildHomeContent(
    BuildContext context,
    List<CategorySummary> summaries, {
    required int totalPhotos,
    required int favoriteCount,
    required int trashCount,
    required int videoCount,
    required bool hasApiKey,
    required bool hasPending,
    bool previewFirstLaunch = false,
  }) {
    final customList = summaries.where((s) => !s.category.isSystem).toList();
    final systemMap = <String, CategorySummary>{
      for (final s in summaries.where((s) => s.category.isSystem))
        s.category.id: s,
    };
    final uncategorizedSummary = systemMap[SystemCategories.uncategorized];
    final duplicatesSummary = systemMap[SystemCategories.duplicates];
    final excludedSummary = systemMap[SystemCategories.excluded];

    final width = MediaQuery.sizeOf(context).width;
    final crossAxisCount = width >= 900
        ? 5
        : width >= 600
            ? 4
            : 3;
    final excludedAlbumCount = ref.watch(settingsProvider).excludedAlbums.length;
    final sourceAlbumCount =
        ref.watch(sourceAlbumSummariesProvider).valueOrNull?.length ?? 0;
    final scheme = Theme.of(context).colorScheme;
    final g = StarfolioGlassTheme.of(context);

    // 首次使用预览仅做纯界面视图投影，绝不删除或改动用户的真实 API Key、分类规则或相册索引。
    final displayHasApiKey = previewFirstLaunch ? false : hasApiKey;
    final displayCustomList =
        previewFirstLaunch ? const <CategorySummary>[] : customList;
    final displayHasPending = previewFirstLaunch ? false : hasPending;
    final displayExcludedCount = previewFirstLaunch ? 0 : excludedAlbumCount;
    final showOnboarding =
        previewFirstLaunch || !displayHasApiKey || displayCustomList.isEmpty;

    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      sliver: SliverList(
        delegate: SliverChildListDelegate([
          if (previewFirstLaunch) ...[
            Material(
              key: const ValueKey('first_launch_preview_banner'),
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () {
                  ref.read(previewFirstLaunchProvider.notifier).state = false;
                  showAppSnackBar(context, '已退出首次使用预览');
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: g.accentSoft,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: g.accent.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.visibility_outlined,
                        size: 17,
                        color: g.accent,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '当前处于首次使用预览 · 点此退出',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: g.accent,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ),
                      Icon(Icons.close_rounded, size: 16, color: g.accent),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          if (showOnboarding) ...[
            _OnboardingCard(
              hasApiKey: displayHasApiKey,
              hasRules: displayCustomList.isNotEmpty,
              hasPending: displayHasPending,
              excludedAlbumCount: displayExcludedCount,
              onConnectAi: () => widget.onNavigateTab(2),
              onCreateRule: () => widget.onNavigateTab(1),
              onConfigureExcludedAlbums: _pickExcludedAlbumsFromOnboarding,
              onScan: () => ref
                  .read(classificationPipelineProvider.notifier)
                  .scanOnly(),
            ),
            const SizedBox(height: 14),
          ],
          Row(
            children: [
              Expanded(
                child: Text(
                  '我的分类',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ),
              Text(
                '${displayCustomList.length} 个相簿',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (displayCustomList.isEmpty)
            GlassSurfaceCard(
              child: Text(
                '创建你的第一个分类规则后，新扫描的照片会先进入下方「待归类」，系统再从「待归类」自动归入这里。',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
              ),
            )
          else
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: crossAxisCount,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
                childAspectRatio: 0.88,
              ),
              itemCount: displayCustomList.length,
              itemBuilder: (context, index) => _GalleryCategoryCard(
                summary: displayCustomList[index],
                onTap: () => _openCategory(displayCustomList[index]),
                onLongPress: () => _showAlbumContextMenu(displayCustomList[index]),
              ),
            ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: Text(
                  '其他相簿',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ),
              Text(
                '系统保护',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // 通栏横排卡片：全部照片
          _AllPhotosCard(
            title: SystemCategories.allPhotosName,
            count: totalPhotos,
            color: scheme.primary,
            icon: Icons.photo_library_outlined,
            onTap: _openAllPhotos,
          ),
          const SizedBox(height: 10),
          // 第 1 行：我的收藏 | 视频
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _SystemAlbumCard(
                    title: SystemCategories.favoritesName,
                    count: favoriteCount,
                    color: const Color(SystemCategories.favoritesColor),
                    icon: Icons.favorite_rounded,
                    onTap: _openFavorites,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _SystemAlbumCard(
                    title: SystemCategories.videosName,
                    count: videoCount,
                    color: const Color(SystemCategories.videosColor),
                    icon: Icons.videocam_outlined,
                    onTap: _openVideos,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          // 第 2 行：待归类 | 重复与相似
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _SystemAlbumCard(
                    title: uncategorizedSummary?.category.name ??
                        SystemCategories.uncategorizedName,
                    count: uncategorizedSummary?.photoCount ?? 0,
                    color: Color(
                      uncategorizedSummary?.category.colorValue ??
                          SystemCategories.uncategorizedColor,
                    ),
                    icon: Icons.inbox_outlined,
                    onTap: uncategorizedSummary != null
                        ? () => _openCategory(uncategorizedSummary)
                        : () => Navigator.of(context).push<void>(
                              MaterialPageRoute(
                                builder: (_) => const CategoryPhotosPage(
                                  categoryId: SystemCategories.uncategorized,
                                  categoryName:
                                      SystemCategories.uncategorizedName,
                                  categoryColor: Color(
                                    SystemCategories.uncategorizedColor,
                                  ),
                                  isSystem: true,
                                ),
                              ),
                            ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _SystemAlbumCard(
                    title: duplicatesSummary?.category.name ??
                        SystemCategories.duplicatesName,
                    count: duplicatesSummary?.photoCount ?? 0,
                    color: Color(
                      duplicatesSummary?.category.colorValue ??
                          SystemCategories.duplicatesColor,
                    ),
                    icon: Icons.filter_none_rounded,
                    onTap: duplicatesSummary != null
                        ? () => _openCategory(duplicatesSummary)
                        : () => Navigator.of(context).push<void>(
                              MaterialPageRoute(
                                builder: (_) => const DuplicatesPage(),
                              ),
                            ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          // 第 3 行：隐私与排除 | 回收站
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _SystemAlbumCard(
                    title: excludedSummary?.category.name ??
                        SystemCategories.excludedName,
                    count: excludedSummary?.photoCount ?? 0,
                    color: Color(
                      excludedSummary?.category.colorValue ??
                          SystemCategories.excludedColor,
                    ),
                    icon: Icons.shield_outlined,
                    onTap: excludedSummary != null
                        ? () => _openCategory(excludedSummary)
                        : () => PrivacyLockHelper.guardOpenExcludedAlbum(
                              context,
                              ref,
                              () async {
                                await Navigator.of(context).push<void>(
                                  MaterialPageRoute(
                                    builder: (_) => const CategoryPhotosPage(
                                      categoryId: SystemCategories.excluded,
                                      categoryName:
                                          SystemCategories.excludedName,
                                      categoryColor:
                                          Color(SystemCategories.excludedColor),
                                      isSystem: true,
                                    ),
                                  ),
                                );
                                if (!mounted) return;
                                ref.read(dataRevisionProvider.notifier).state++;
                              },
                            ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _SystemAlbumCard(
                    title: SystemCategories.trashName,
                    count: trashCount,
                    color: const Color(SystemCategories.trashColor),
                    icon: Icons.delete_outline_rounded,
                    onTap: _openTrash,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          // 通栏横排卡片：本机相册（按手机来源文件夹浏览）
          _AllPhotosCard(
            title: '本机相册',
            subtitle: '按手机原始文件夹浏览',
            count: sourceAlbumCount,
            countSuffix: ' 个',
            color: const Color(0xFF0D9488),
            icon: Icons.folder_copy_outlined,
            onTap: _openSourceAlbums,
          ),
        ]),
      ),
    );
  }
}

class _OnboardingCard extends StatelessWidget {
  const _OnboardingCard({
    required this.hasApiKey,
    required this.hasRules,
    required this.hasPending,
    required this.excludedAlbumCount,
    required this.onConnectAi,
    required this.onCreateRule,
    required this.onConfigureExcludedAlbums,
    required this.onScan,
  });

  final bool hasApiKey;
  final bool hasRules;
  final bool hasPending;
  final int excludedAlbumCount;
  final VoidCallback onConnectAi;
  final VoidCallback onCreateRule;
  final VoidCallback onConfigureExcludedAlbums;
  final VoidCallback onScan;

  @override
  Widget build(BuildContext context) {
    final g = StarfolioGlassTheme.of(context);
    return GlassSurfaceCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '开始你的智能相册',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 2),
          Text(
            '只需 3 步完成准备，另可按需排除无需整理的文件夹',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 10),
          _StepRow(
            index: 1,
            done: hasApiKey,
            label: '连接 AI 服务（填入 API Key）',
            ctaLabel: hasApiKey ? '已连接' : '去连接',
            accent: g.accent,
            fill: g.subtleFill,
            onTap: onConnectAi,
          ),
          const SizedBox(height: 6),
          _StepRow(
            index: 2,
            done: hasRules,
            label: '新建你想用的分类',
            ctaLabel: hasRules ? '已创建' : '去创建',
            accent: g.accent,
            fill: g.subtleFill,
            onTap: onCreateRule,
          ),
          const SizedBox(height: 6),
          _StepRow(
            index: 3,
            done: excludedAlbumCount > 0,
            label: '排除无需整理的文件夹（可选）',
            ctaLabel: excludedAlbumCount > 0 ? '已选 $excludedAlbumCount 个' : '去选择',
            accent: g.accent,
            fill: g.subtleFill,
            onTap: onConfigureExcludedAlbums,
          ),
          const SizedBox(height: 6),
          _StepRow(
            index: 4,
            done: hasPending,
            label: '扫描相册（仅本地索引，不消耗 AI）',
            ctaLabel: '开始扫描',
            accent: g.accent,
            fill: g.subtleFill,
            onTap: onScan,
          ),
        ],
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.index,
    required this.done,
    required this.label,
    required this.ctaLabel,
    required this.accent,
    required this.fill,
    required this.onTap,
  });

  final int index;
  final bool done;
  final String label;
  final String ctaLabel;
  final Color accent;
  final Color fill;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final badgeColor = done ? const Color(0xFF169963) : accent;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Container(
                width: 20,
                height: 20,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                ),
                child: done
                    ? Icon(Icons.check_rounded, size: 13, color: badgeColor)
                    : Text(
                        '$index',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: badgeColor,
                        ),
                      ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                ),
              ),
              Text(
                ctaLabel,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: badgeColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ContextMenuItem extends StatelessWidget {
  const _ContextMenuItem({
    required this.icon,
    required this.label,
    required this.onTap,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final fg = destructive
        ? Theme.of(context).colorScheme.error
        : Theme.of(context).colorScheme.onSurface;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          child: Row(
            children: [
              Icon(icon, size: 19, color: fg),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: fg,
                      ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GalleryCategoryCard extends StatelessWidget {
  const _GalleryCategoryCard({
    required this.summary,
    required this.onTap,
    this.onLongPress,
  });

  final CategorySummary summary;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final g = StarfolioGlassTheme.of(context);
    final color = Color(summary.category.colorValue);
    final coverId = summary.coverMediaStoreId;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: g.cardBorder, width: 1),
        boxShadow: [
          BoxShadow(
            color: g.glassShadowColor.withValues(alpha: g.isDark ? 0.28 : 0.08),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            onLongPress: onLongPress,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (coverId != null && coverId.isNotEmpty)
                  AssetThumbnail(mediaStoreId: coverId, size: 300)
                else
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          color.withValues(alpha: g.isDark ? 0.36 : 0.22),
                          color.withValues(alpha: g.isDark ? 0.14 : 0.08),
                        ],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                    ),
                    child: Icon(
                      Icons.folder_special_outlined,
                      size: 30,
                      color: color.withValues(alpha: 0.85),
                    ),
                  ),
                if (summary.category.pinned)
                  Positioned(
                    top: 6,
                    right: 6,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.56),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.push_pin_rounded,
                        size: 11,
                        color: Colors.white,
                      ),
                    ),
                  ),
                if (!summary.category.enabled)
                  Positioned(
                    top: 6,
                    left: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.56),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: const Text(
                        '已暂停',
                        style: TextStyle(color: Colors.white, fontSize: 9.5),
                      ),
                    ),
                  ),
                Positioned(
                  left: 6,
                  right: 6,
                  bottom: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: g.frostedCaptionBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: Colors.white.withValues(
                          alpha: g.isDark ? 0.18 : 0.6,
                        ),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            summary.category.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: g.frostedCaptionInk,
                            ),
                          ),
                        ),
                        const SizedBox(width: 3),
                        Text(
                          '${summary.photoCount}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: g.frostedCaptionMuted,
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
    );
  }
}

class _AllPhotosCard extends StatelessWidget {
  const _AllPhotosCard({
    required this.title,
    this.subtitle,
    required this.count,
    this.countSuffix = '',
    required this.color,
    required this.icon,
    required this.onTap,
  });

  final String title;
  final String? subtitle;
  final int count;
  final String countSuffix;
  final Color color;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GlassSurfaceCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, size: 19, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 1),
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '$count$countSuffix',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
          ),
          const SizedBox(width: 4),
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

class _CostInfoRow extends StatelessWidget {
  const _CostInfoRow({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  final String label;
  final String value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontWeight: highlight ? FontWeight.w700 : FontWeight.w600,
                  color: highlight ? scheme.primary : scheme.onSurface,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
          ),
        ),
      ],
    );
  }
}

class _SystemAlbumCard extends StatelessWidget {
  const _SystemAlbumCard({
    required this.title,
    required this.count,
    required this.color,
    required this.icon,
    required this.onTap,
  });

  final String title;
  final int count;
  final Color color;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GlassSurfaceCard(
      padding: const EdgeInsets.all(13),
      onTap: onTap,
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
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, size: 18, color: color),
              ),
              const Spacer(),
              Text(
                '$count',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
          ),
        ],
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
    final g = StarfolioGlassTheme.of(context);
    final scheme = Theme.of(context).colorScheme;

    switch (state.phase) {
      case PipelinePhase.running:
      case PipelinePhase.paused:
        return _buildProgressBanner(context, g, scheme);
      case PipelinePhase.error:
        return _buildErrorBanner(context, scheme);
      case PipelinePhase.completed:
      case PipelinePhase.idle:
      case PipelinePhase.scanning:
      case PipelinePhase.readyToConfirm:
        return _buildCompletedBanner(context, g);
    }
  }

  Widget _buildCompletedBanner(
    BuildContext context,
    StarfolioGlassTheme g,
  ) {
    final okColor = g.isDark ? const Color(0xFF34D399) : const Color(0xFF169963);
    return GlassSurfaceCard(
      borderRadius: BorderRadius.circular(16),
      padding: const EdgeInsets.fromLTRB(13, 9, 9, 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(
            Icons.check_circle_outline_rounded,
            size: 17,
            color: okColor,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              state.statusMessage,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                  ),
            ),
          ),
          const SizedBox(width: 6),
          _BannerCloseButton(onTap: onDismiss),
        ],
      ),
    );
  }

  Widget _buildProgressBanner(
    BuildContext context,
    StarfolioGlassTheme g,
    ColorScheme scheme,
  ) {
    final isPaused = state.phase == PipelinePhase.paused;
    final headline = isPaused ? '整理已暂停' : '正在整理照片';
    final metrics = <String>[
      if (state.reusedCount > 0) '复用 ${state.reusedCount}',
      if (state.verifiedCount > 0) '复判 ${state.verifiedCount}',
      if (state.sensitiveCount > 0) '拦截 ${state.sensitiveCount}',
      if (state.sessionEstimatedCostCny > 0)
        '约 ¥${state.sessionEstimatedCostCny.toStringAsFixed(4)}',
    ];

    return GlassSurfaceCard(
      borderRadius: BorderRadius.circular(16),
      padding: const EdgeInsets.fromLTRB(13, 10, 10, 11),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Icon(
                isPaused
                    ? Icons.pause_circle_outline_rounded
                    : Icons.auto_awesome_rounded,
                size: 17,
                color: isPaused ? scheme.onSurfaceVariant : g.accent,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        headline,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ),
                    if (state.totalPending > 0) ...[
                      const SizedBox(width: 6),
                      Text(
                        '${state.processedCount}/${state.totalPending}',
                        maxLines: 1,
                        softWrap: false,
                        style:
                            Theme.of(context).textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: isPaused
                                      ? scheme.onSurfaceVariant
                                      : g.accent,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (isPaused) ...[
                _BannerActionButton(
                  icon: Icons.play_arrow_rounded,
                  label: '继续',
                  filled: true,
                  onTap: onStartOrResume,
                ),
                const SizedBox(width: 4),
                _BannerCloseButton(onTap: onDismiss),
              ] else
                _BannerActionButton(
                  icon: Icons.pause_rounded,
                  label: '暂停',
                  onTap: onPause,
                ),
            ],
          ),
          if (state.totalPending > 0 || !isPaused) ...[
            const SizedBox(height: 9),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: state.totalPending > 0 ? state.progress : null,
                minHeight: 5,
                backgroundColor: g.subtleFill,
                color: isPaused
                    ? scheme.onSurfaceVariant.withValues(alpha: 0.55)
                    : g.accent,
              ),
            ),
          ],
          if (metrics.isNotEmpty) ...[
            const SizedBox(height: 7),
            Text(
              metrics.join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildErrorBanner(
    BuildContext context,
    ColorScheme scheme,
  ) {
    final msg = state.statusMessage.trim().isNotEmpty
        ? state.statusMessage.trim()
        : '处理出现异常，请稍后重试';
    final needsApiKey = msg.contains('API Key');
    final needsRules =
        !needsApiKey && (msg.contains('规则') || msg.contains('分类'));

    return GlassSurfaceCard(
      borderRadius: BorderRadius.circular(16),
      padding: const EdgeInsets.fromLTRB(13, 9, 9, 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(
            Icons.warning_amber_rounded,
            size: 17,
            color: scheme.error,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              msg,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                  ),
            ),
          ),
          if (needsApiKey) ...[
            const SizedBox(width: 8),
            _BannerActionButton(
              label: '去连接',
              onTap: onOpenSettings,
            ),
          ] else if (needsRules) ...[
            const SizedBox(width: 8),
            _BannerActionButton(
              label: '去新建',
              onTap: onOpenRules,
            ),
          ],
          const SizedBox(width: 4),
          _BannerCloseButton(onTap: onDismiss),
        ],
      ),
    );
  }
}

class _BannerActionButton extends StatelessWidget {
  const _BannerActionButton({
    required this.label,
    required this.onTap,
    this.icon,
    this.filled = false,
  });

  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final g = StarfolioGlassTheme.of(context);
    final bgColor = filled
        ? g.accent
        : (g.isDark
            ? Colors.white.withValues(alpha: 0.08)
            : g.accent.withValues(alpha: 0.10));
    final fgColor = filled ? Colors.white : g.accent;
    final borderColor = filled
        ? Colors.transparent
        : (g.isDark
            ? Colors.white.withValues(alpha: 0.14)
            : g.accent.withValues(alpha: 0.22));

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(99),
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: icon != null ? 10 : 11,
            vertical: 5,
          ),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: borderColor, width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 14, color: fgColor),
                const SizedBox(width: 3),
              ],
              Text(
                label,
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.15,
                  fontWeight: FontWeight.w600,
                  color: fgColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BannerCloseButton extends StatelessWidget {
  const _BannerCloseButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: '关闭',
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: Icon(
              Icons.close_rounded,
              size: 17,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}
