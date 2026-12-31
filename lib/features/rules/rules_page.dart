import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/utils/prompt_builder.dart';
import '../../data/models/domain_models.dart';
import '../../shared/widgets/liquid_glass.dart';
import '../../shared/widgets/section_card.dart';
import 'dry_run_page.dart';
import 'rule_editor_page.dart';

class RulesPage extends ConsumerStatefulWidget {
  const RulesPage({super.key});

  @override
  ConsumerState<RulesPage> createState() => _RulesPageState();
}

class _RulesPageState extends ConsumerState<RulesPage>
    with AutomaticKeepAliveClientMixin {
  /// 乐观开关状态：点击 Switch 立刻丝滑动画，避免整个列表重建闪白。
  final Map<String, bool> _optimisticEnabled = {};

  @override
  bool get wantKeepAlive => true;

  Future<void> _handleRuleChangeCheck() async {
    final db = ref.read(appDatabaseProvider);
    final settings = ref.read(settingsProvider);
    final rules = await db.getAllCategories(includeSystem: false);
    final newHash = PromptBuilder.computeRuleSetHash(
      rules,
      characterGlossary: ref.read(settingsProvider).characterGlossary,
    );

    if (newHash == settings.lastRuleSetHash) return;
    final hasClassified = await db.hasAnyClassifiedPhotos();
    if (!hasClassified || !mounted) {
      await ref
          .read(settingsProvider.notifier)
          .update(settings.copyWith(lastRuleSetHash: newHash));
      return;
    }

    final scope = await showDialog<RuleRerunScope>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('分类规则已更新'),
        content: const Text(
          '请选择如何处理之前已归类的照片（你手动确认过的结果会始终保留）：',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(RuleRerunScope.newOnly),
            child: const Text('仅对新图生效'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx)
                .pop(RuleRerunScope.uncategorizedAndLowConfidence),
            child: const Text('重跑待确认图'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(ctx).pop(RuleRerunScope.allExceptManual),
            child: const Text('全部重跑'),
          ),
        ],
      ),
    );

    await ref
        .read(settingsProvider.notifier)
        .update(settings.copyWith(lastRuleSetHash: newHash));

    if (scope != null && scope != RuleRerunScope.newOnly) {
      final count = await db.applyRuleRerunScope(
        scope: scope,
        confidenceThreshold: settings.confidenceThreshold,
      );
      ref.read(dataRevisionProvider.notifier).state++;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已将 $count 张照片放回「待归类」，返回相册点击整理即可生效。')),
      );
    }
  }

  Future<void> _openEditor([CategoryRuleModel? existing]) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => RuleEditorPage(existing: existing),
      ),
    );
    if (saved == true && mounted) {
      _optimisticEnabled.clear();
      ref.read(dataRevisionProvider.notifier).state++;
      await _handleRuleChangeCheck();
    }
  }

  Future<void> _toggleEnabled(CategoryRuleModel rule, bool enabled) async {
    setState(() => _optimisticEnabled[rule.id] = enabled);
    try {
      await ref.read(appDatabaseProvider).setCategoryEnabled(rule.id, enabled);
      // 同步静默更新哈希与首页数据（skipLoadingOnReload 确保当前卡片零闪烁）。
      final settings = ref.read(settingsProvider);
      final rules = await ref
          .read(appDatabaseProvider)
          .getAllCategories(includeSystem: false);
      final newHash = PromptBuilder.computeRuleSetHash(
      rules,
      characterGlossary: ref.read(settingsProvider).characterGlossary,
    );
      await ref
          .read(settingsProvider.notifier)
          .update(settings.copyWith(lastRuleSetHash: newHash));
      ref.read(dataRevisionProvider.notifier).state++;
    } catch (_) {
      if (mounted) {
        setState(() => _optimisticEnabled.remove(rule.id));
      }
    }
  }

  Future<void> _confirmDelete(CategoryRuleModel rule) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('删除分类“${rule.name}”？'),
        content: const Text('原归属此分类的照片不会被删除，而是自动移入「待归类」。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    _optimisticEnabled.remove(rule.id);
    await ref.read(appDatabaseProvider).deleteCustomCategory(rule.id);
    ref.read(dataRevisionProvider.notifier).state++;
    await _handleRuleChangeCheck();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final rulesAsync = ref.watch(customCategoriesProvider);
    final useBottomInset = MediaQuery.sizeOf(context).width < 720;
    final bottomSafe = MediaQuery.viewPaddingOf(context).bottom;
    final bottomPad =
        useBottomInset ? (116.0 + bottomSafe) : (32.0 + bottomSafe);

    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '分类规则',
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
                        '拖拽右侧把手调整优先级，越靠前越优先',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                      ),
                    ],
                  ),
                ),
                LiquidGlassSurface(
                  borderRadius: BorderRadius.circular(99),
                  blurSigma: 14,
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(99),
                      onTap: () => Navigator.of(context).push<void>(
                        MaterialPageRoute(builder: (_) => const DryRunPage()),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.science_outlined,
                              size: 16,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              '效果试测',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: Theme.of(context).colorScheme.primary,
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
          Expanded(
            child: rulesAsync.when(
              skipLoadingOnReload: true,
              skipLoadingOnRefresh: true,
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) => EmptyStateView(
                icon: Icons.error_outline,
                title: '规则读取失败',
                message: '$err',
              ),
              data: (rules) {
                if (rules.isEmpty) {
                  return EmptyStateView(
                    icon: Icons.tune_rounded,
                    title: '还没有分类规则',
                    message: '按照你的相册习惯创建分类，例如票据账单、宠物日常、旅行风景或特定角色。',
                    action: FilledButton.icon(
                      onPressed: () => _openEditor(),
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('新建第一条分类'),
                    ),
                  );
                }
                return ReorderableListView.builder(
                  padding: EdgeInsets.fromLTRB(16, 4, 16, bottomPad),
                  buildDefaultDragHandles: false,
                  proxyDecorator: (child, index, animation) {
                    return AnimatedBuilder(
                      animation: animation,
                      builder: (context, child) {
                        final t = Curves.easeOutCubic.transform(animation.value);
                        return Transform.scale(
                          scale: 1.0 + (0.02 * t),
                          child: Material(
                            type: MaterialType.transparency,
                            elevation: 0,
                            child: child,
                          ),
                        );
                      },
                      child: child,
                    );
                  },
                  itemCount: rules.length + 1,
                  onReorderItem: (oldIndex, newIndex) async {
                    if (oldIndex >= rules.length || newIndex >= rules.length) {
                      return;
                    }
                    final updated = List<CategoryRuleModel>.from(rules);
                    final moved = updated.removeAt(oldIndex);
                    updated.insert(newIndex, moved);
                    await ref
                        .read(appDatabaseProvider)
                        .reorderCustomCategories(
                          updated.map((e) => e.id).toList(growable: false),
                        );
                    ref.read(dataRevisionProvider.notifier).state++;
                    await _handleRuleChangeCheck();
                  },
                  itemBuilder: (context, index) {
                    if (index == rules.length) {
                      return Padding(
                        key: const ValueKey('__add_rule_btn__'),
                        padding: const EdgeInsets.only(top: 4),
                        child: FilledButton.icon(
                          onPressed: () => _openEditor(),
                          icon: const Icon(Icons.add_rounded),
                          label: const Text('新建分类规则'),
                        ),
                      );
                    }
                    final rule = rules[index];
                    final isEnabled =
                        _optimisticEnabled[rule.id] ?? rule.enabled;
                    final color = Color(rule.colorValue);
                    return Padding(
                      key: ValueKey(rule.id),
                      padding: const EdgeInsets.only(bottom: 10),
                      child: RepaintBoundary(
                        child: GlassSurfaceCard(
                          padding: const EdgeInsets.fromLTRB(12, 12, 6, 12),
                          onTap: () => _openEditor(rule),
                          child: Row(
                            children: [
                              Container(
                                width: 26,
                                height: 26,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: color.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  '${index + 1}',
                                  style: TextStyle(
                                    color: color,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            rule.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleSmall
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w600,
                                                ),
                                          ),
                                        ),
                                        if (rule.referenceImages.isNotEmpty) ...[
                                          const SizedBox(width: 6),
                                          Icon(
                                            Icons.collections_outlined,
                                            size: 14,
                                            color: Theme.of(context)
                                                .colorScheme
                                                .primary,
                                          ),
                                        ],
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      rule.description,
                                      maxLines: 2,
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
                              Switch(
                                value: isEnabled,
                                onChanged: (enabled) =>
                                    _toggleEnabled(rule, enabled),
                              ),
                              IconButton(
                                tooltip: '删除规则',
                                visualDensity: VisualDensity.compact,
                                onPressed: () => _confirmDelete(rule),
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 20,
                                ),
                              ),
                              ReorderableDragStartListener(
                                index: index,
                                child: const Padding(
                                  padding: EdgeInsets.all(6),
                                  child: Icon(Icons.drag_handle_rounded),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
