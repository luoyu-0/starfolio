import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/utils/prompt_builder.dart';
import '../../data/models/domain_models.dart';
import '../../shared/widgets/section_card.dart';
import 'dry_run_page.dart';
import 'rule_editor_page.dart';

class RulesPage extends ConsumerStatefulWidget {
  const RulesPage({super.key});

  @override
  ConsumerState<RulesPage> createState() => _RulesPageState();
}

class _RulesPageState extends ConsumerState<RulesPage> {
  Future<void> _handleRuleChangeCheck() async {
    final db = ref.read(appDatabaseProvider);
    final settings = ref.read(settingsProvider);
    final rules = await db.getAllCategories(includeSystem: false);
    final newHash = PromptBuilder.computeRuleSetHash(rules);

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
          '规则变更已生成新的规则集版本。请选择如何处理已分类的照片（人工覆盖结果将始终保留）：',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(RuleRerunScope.newOnly),
            child: const Text('仅对新图生效'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx)
                .pop(RuleRerunScope.uncategorizedAndLowConfidence),
            child: const Text('重跑未分类/低置信'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(ctx).pop(RuleRerunScope.allExceptManual),
            child: const Text('全量重跑'),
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
        SnackBar(content: Text('已将 $count 张照片加入待重跑队列，返回相册页点击扫描或继续即可执行。')),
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
      ref.read(dataRevisionProvider.notifier).state++;
      await _handleRuleChangeCheck();
    }
  }

  Future<void> _confirmDelete(CategoryRuleModel rule) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('删除分类“${rule.name}”？'),
        content: const Text('原归属此分类的照片不会被删除，而是自动移入「未分类」兜底类。'),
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
    await ref.read(appDatabaseProvider).deleteCustomCategory(rule.id);
    ref.read(dataRevisionProvider.notifier).state++;
    await _handleRuleChangeCheck();
  }

  @override
  Widget build(BuildContext context) {
    final rulesAsync = ref.watch(customCategoriesProvider);
    final hashAsync = ref.watch(currentRuleSetHashProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('分类规则'),
        actions: [
          TextButton.icon(
            onPressed: () {
              Navigator.of(context).push<void>(
                MaterialPageRoute(builder: (_) => const DryRunPage()),
              );
            },
            icon: const Icon(Icons.science_outlined, size: 18),
            label: const Text('Dry-Run'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditor(),
        icon: const Icon(Icons.add_rounded),
        label: const Text('新建规则'),
      ),
      body: SafeArea(
        top: false,
        child: rulesAsync.when(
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
                title: '还没有自定义分类规则',
                message: '添加你的第一个分类（例如账单票据、表情包、猫猫日常、旅行风景）。拖拽列表可调整冲突优先级，数字越小越优先。',
                action: FilledButton.icon(
                  onPressed: () => _openEditor(),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('新建第一条规则'),
                ),
              );
            }
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '拖拽右侧把手调整优先级（越靠前越优先）',
                          style:
                              Theme.of(context).textTheme.labelSmall?.copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                        ),
                      ),
                      if (hashAsync.valueOrNull != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color:
                                Theme.of(context).colorScheme.surfaceContainer,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            'Hash ${hashAsync.valueOrNull!.substring(0, 8)}',
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: ReorderableListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                    buildDefaultDragHandles: false,
                    itemCount: rules.length,
                    onReorderItem: (oldIndex, newIndex) async {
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
                      final rule = rules[index];
                      return Padding(
                        key: ValueKey(rule.id),
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Card(
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () => _openEditor(rule),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
                              child: Row(
                                children: [
                                  Container(
                                    width: 28,
                                    height: 28,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: Color(rule.colorValue)
                                          .withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      '${index + 1}',
                                      style: TextStyle(
                                        color: Color(rule.colorValue),
                                        fontWeight: FontWeight.w800,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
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
                                                rule.name,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .titleSmall
                                                    ?.copyWith(
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                              ),
                                            ),
                                            if (rule
                                                .referenceImages.isNotEmpty) ...[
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
                                        const SizedBox(height: 3),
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
                                    value: rule.enabled,
                                    onChanged: (enabled) async {
                                      await ref
                                          .read(appDatabaseProvider)
                                          .setCategoryEnabled(rule.id, enabled);
                                      ref
                                          .read(dataRevisionProvider.notifier)
                                          .state++;
                                      await _handleRuleChangeCheck();
                                    },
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
                        ),
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
