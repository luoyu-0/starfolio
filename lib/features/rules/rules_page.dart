import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../app/providers.dart';
import '../../core/constants/rule_template_packs.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/prompt_builder.dart';
import '../../data/models/domain_models.dart';
import '../../shared/widgets/app_toast.dart';
import '../../shared/widgets/liquid_glass.dart';
import '../../shared/widgets/section_card.dart';
import '../settings/character_glossary_sheet.dart';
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
    final settingsNotifier = ref.read(settingsProvider.notifier);
    final settings = ref.read(settingsProvider);
    final rules = await db.getAllCategories(includeSystem: false);
    if (!mounted) return;
    final newHash = PromptBuilder.computeRuleSetHash(
      rules,
      characterGlossary: ref.read(settingsProvider).characterGlossary,
    );

    if (newHash == settings.lastRuleSetHash) return;
    final hasClassified = await db.hasAnyClassifiedPhotos();
    if (!mounted) return;
    if (!hasClassified) {
      await settingsNotifier.update(settings.copyWith(lastRuleSetHash: newHash));
      return;
    }

    final scope = await showDialog<RuleRerunScope>(
      context: context,
      builder: (_) => const RuleRerunPromptDialog(),
    );

    await settingsNotifier.update(settings.copyWith(lastRuleSetHash: newHash));

    if (scope != null && scope != RuleRerunScope.newOnly) {
      final count = await db.applyRuleRerunScope(
        scope: scope,
        confidenceThreshold: settings.confidenceThreshold,
      );
      if (!mounted) return;
      ref.read(dataRevisionProvider.notifier).state++;
      showAppSnackBar(context, '已将 $count 张照片放回「待归类」，返回相册点击整理即可生效。');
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

  Future<void> _openTemplatePacksSheet() async {
    final existingRules = await ref
        .read(appDatabaseProvider)
        .getAllCategories(includeSystem: false);
    if (!mounted) return;
    final existingNames = existingRules
        .map((e) => e.name.trim().toLowerCase())
        .toSet();

    final selectedPack = await showModalBottomSheet<RuleTemplatePack>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      elevation: 0,
      builder: (_) => _RuleTemplatePacksSheet(existingNames: existingNames),
    );
    if (selectedPack == null || !mounted) return;
    await _importTemplatePack(selectedPack);
  }

  Future<void> _importTemplatePack(RuleTemplatePack pack) async {
    final db = ref.read(appDatabaseProvider);
    final existingRules = await db.getAllCategories(includeSystem: false);
    final existingNames = existingRules
        .map((e) => e.name.trim().toLowerCase())
        .toSet();

    var nextOrder = existingRules.length + 1;
    var added = 0;
    var skipped = 0;
    const uuid = Uuid();
    final now = DateTime.now();

    for (final item in pack.rules) {
      final norm = item.name.trim().toLowerCase();
      if (existingNames.contains(norm)) {
        skipped++;
        continue;
      }
      await db.upsertCategory(
        CategoryRuleModel(
          id: uuid.v4(),
          name: item.name,
          description: item.description,
          negativeHint: item.negativeHint,
          priority: nextOrder,
          targetFolder: item.defaultTargetFolder,
          colorValue: item.colorValue,
          enabled: true,
          isSystem: false,
          sortOrder: nextOrder,
          updatedAt: now,
        ),
      );
      existingNames.add(norm);
      nextOrder++;
      added++;
    }

    if (!mounted) return;
    if (added == 0) {
      showAppSnackBar(context, '「${pack.title}」中的分类规则均已存在，未重复添加');
      return;
    }

    _optimisticEnabled.clear();
    ref.read(dataRevisionProvider.notifier).state++;
    final summary = skipped > 0
        ? '已导入「${pack.title}」$added 条规则（跳过 $skipped 条同名规则）'
        : '已一键导入「${pack.title}」共 $added 条分类规则';
    showAppSnackBar(context, summary);
    await _handleRuleChangeCheck();
  }

  Future<void> _toggleEnabled(CategoryRuleModel rule, bool enabled) async {
    setState(() => _optimisticEnabled[rule.id] = enabled);
    try {
      final db = ref.read(appDatabaseProvider);
      await db.setCategoryEnabled(rule.id, enabled);
      if (!mounted) return;
      // 同步静默更新哈希与首页数据（skipLoadingOnReload 确保当前卡片零闪烁）。
      final settings = ref.read(settingsProvider);
      final rules = await db.getAllCategories(includeSystem: false);
      if (!mounted) return;
      final newHash = PromptBuilder.computeRuleSetHash(
        rules,
        characterGlossary: ref.read(settingsProvider).characterGlossary,
      );
      await ref
          .read(settingsProvider.notifier)
          .update(settings.copyWith(lastRuleSetHash: newHash));
      if (!mounted) return;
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
    if (!mounted) return;
    ref.read(dataRevisionProvider.notifier).state++;
    await _handleRuleChangeCheck();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final rulesAsync = ref.watch(customCategoriesProvider);
    final glossaryCount = ref.watch(
      settingsProvider.select((s) => s.characterGlossary.length),
    );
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
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: _QuickToolTile(
                    icon: Icons.auto_stories_outlined,
                    title: '常驻角色词典',
                    subtitle: glossaryCount > 0
                        ? '已收录 $glossaryCount 个角色'
                        : '记录角色与 OC 特征',
                    onTap: () => showCharacterGlossarySheet(context),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _QuickToolTile(
                    icon: Icons.auto_awesome_outlined,
                    title: '灵感规则包',
                    subtitle: '3 套模板按需导入',
                    onTap: _openTemplatePacksSheet,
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
                  return SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(16, 4, 16, bottomPad),
                    child: EmptyStateView(
                      icon: Icons.tune_rounded,
                      title: '还没有分类规则',
                      message:
                          '按照你的相册习惯创建分类，也可以从 3 套可选灵感规则包中一键导入，再按需增删修改。',
                      action: Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        alignment: WrapAlignment.center,
                        children: [
                          FilledButton.icon(
                            onPressed: () => _openEditor(),
                            icon: const Icon(Icons.add_rounded),
                            label: const Text('新建第一条分类'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _openTemplatePacksSheet,
                            icon: const Icon(Icons.auto_awesome_outlined),
                            label: const Text('导入灵感规则包'),
                          ),
                        ],
                      ),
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
                    if (!mounted) return;
                    ref.read(dataRevisionProvider.notifier).state++;
                    await _handleRuleChangeCheck();
                  },
                  itemBuilder: (context, index) {
                    if (index == rules.length) {
                      return Padding(
                        key: const ValueKey('__add_rule_btn__'),
                        padding: const EdgeInsets.only(top: 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: () => _openEditor(),
                                icon: const Icon(Icons.add_rounded),
                                label: const Text('新建分类规则'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            OutlinedButton.icon(
                              onPressed: _openTemplatePacksSheet,
                              icon: const Icon(
                                Icons.auto_awesome_outlined,
                                size: 18,
                              ),
                              label: const Text('导入模板'),
                            ),
                          ],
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

class _QuickToolTile extends StatelessWidget {
  const _QuickToolTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final g = StarfolioGlassTheme.of(context);
    final scheme = Theme.of(context).colorScheme;
    return GlassSurfaceCard(
      borderRadius: BorderRadius.circular(16),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: g.accentSoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 17, color: g.accent),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
              ],
            ),
          ),
          Icon(
            Icons.chevron_right_rounded,
            size: 18,
            color: scheme.onSurfaceVariant,
          ),
        ],
      ),
    );
  }
}

class _RuleTemplatePacksSheet extends StatelessWidget {
  const _RuleTemplatePacksSheet({required this.existingNames});

  final Set<String> existingNames;

  IconData _packIcon(String id) {
    switch (id) {
      case RuleTemplatePacks.dailyId:
        return Icons.wb_sunny_outlined;
      case RuleTemplatePacks.acgMemeId:
        return Icons.emoji_emotions_outlined;
      case RuleTemplatePacks.studyOfficeId:
        return Icons.school_outlined;
      default:
        return Icons.auto_awesome_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final g = StarfolioGlassTheme.of(context);
    final maxHeight = MediaQuery.sizeOf(context).height * 0.84;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight, maxWidth: 680),
          child: LiquidGlassSurface(
            borderRadius: BorderRadius.circular(28),
            blurSigma: 20,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    margin: const EdgeInsets.only(top: 10, bottom: 6),
                    decoration: BoxDecoration(
                      color: scheme.onSurfaceVariant.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 4, 12, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '可选灵感规则包',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            Text(
                              '仅在你主动点击后批量创建，同名规则自动跳过，导入后可任意编辑删除',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: '关闭',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                    itemCount: RuleTemplatePacks.all.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (ctx, index) {
                      final pack = RuleTemplatePacks.all[index];
                      final newCount = pack.rules
                          .where(
                            (r) => !existingNames
                                .contains(r.name.trim().toLowerCase()),
                          )
                          .length;
                      final existingCount = pack.rules.length - newCount;

                      return GlassSurfaceCard(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: g.accentSoft,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Icon(
                                    _packIcon(pack.id),
                                    size: 18,
                                    color: g.accent,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        pack.title,
                                        style: Theme.of(ctx)
                                            .textTheme
                                            .titleSmall
                                            ?.copyWith(
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                      Text(
                                        pack.audienceHint,
                                        style: Theme.of(ctx)
                                            .textTheme
                                            .labelSmall
                                            ?.copyWith(
                                              color: scheme.onSurfaceVariant,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              pack.subtitle,
                              style: Theme.of(ctx)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final item in pack.rules)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 9,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Color(item.colorValue)
                                          .withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Container(
                                          width: 7,
                                          height: 7,
                                          decoration: BoxDecoration(
                                            color: Color(item.colorValue),
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                        const SizedBox(width: 5),
                                        Text(
                                          item.name,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: scheme.onSurface,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    newCount == 0
                                        ? '该规则包所有分类均已存在'
                                        : (existingCount > 0
                                            ? '已存在 $existingCount 条，将新增 $newCount 条'
                                            : '点击后批量创建 ${pack.rules.length} 条自定义规则'),
                                    style: Theme.of(ctx)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                        ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                FilledButton(
                                  onPressed: newCount == 0
                                      ? null
                                      : () => Navigator.of(ctx).pop(pack),
                                  child: Text(
                                    newCount == 0 ? '已全部导入' : '一键导入',
                                  ),
                                ),
                              ],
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
        ),
      ),
    );
  }
}

/// 分类规则变更后的重跑策略弹窗：双色液态玻璃卡片风格，仅保留「仅对新图生效」与「全部重跑」。
class RuleRerunPromptDialog extends StatelessWidget {
  const RuleRerunPromptDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final g = StarfolioGlassTheme.of(context);

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: LiquidGlassSurface(
          borderRadius: BorderRadius.circular(28),
          blurSigma: 22,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(width: 40),
                    Expanded(
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: g.accentSoft,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: g.accent.withValues(
                                  alpha: g.isDark ? 0.42 : 0.24,
                                ),
                              ),
                            ),
                            child: Icon(
                              Icons.auto_awesome_rounded,
                              size: 24,
                              color: g.accent,
                            ),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 40,
                      height: 40,
                      child: IconButton(
                        tooltip: '关闭',
                        padding: EdgeInsets.zero,
                        onPressed: () => Navigator.of(context).pop(),
                        icon: Icon(
                          Icons.close_rounded,
                          size: 20,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  '分类规则已更新',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.2,
                      ),
                ),
                const SizedBox(height: 6),
                Text(
                  '手动确认过的分类结果会始终保留',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontSize: 13,
                        height: 1.4,
                        color: scheme.onSurfaceVariant,
                      ),
                ),
                const SizedBox(height: 18),
                _RuleRerunOptionCard(
                  icon: Icons.bolt_rounded,
                  title: '仅对新图生效',
                  badge: '推荐 · 省 Token',
                  subtitle: '保留已有分类结果，仅按新规则处理后续新图',
                  recommended: true,
                  onTap: () => Navigator.of(context).pop(RuleRerunScope.newOnly),
                ),
                const SizedBox(height: 10),
                _RuleRerunOptionCard(
                  icon: Icons.refresh_rounded,
                  title: '全部重跑',
                  subtitle: '按最新规则重新归类已识别的照片',
                  recommended: false,
                  onTap: () => Navigator.of(context)
                      .pop(RuleRerunScope.allExceptManual),
                ),
                const SizedBox(height: 8),
                Center(
                  child: TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: scheme.onSurfaceVariant,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 8,
                      ),
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('稍后再说'),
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

class _RuleRerunOptionCard extends StatelessWidget {
  const _RuleRerunOptionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.recommended,
    required this.onTap,
    this.badge,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String? badge;
  final bool recommended;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final g = StarfolioGlassTheme.of(context);
    final radius = BorderRadius.circular(18);

    final bgColor = recommended
        ? g.accent.withValues(alpha: g.isDark ? 0.18 : 0.10)
        : g.cardTint;
    final borderColor = recommended
        ? g.accent.withValues(alpha: g.isDark ? 0.52 : 0.34)
        : (g.isDark
            ? g.cardBorder
            : scheme.outlineVariant.withValues(alpha: 0.58));
    final iconBg = recommended ? g.accent : g.subtleFill;
    final iconColor = recommended ? Colors.white : scheme.onSurfaceVariant;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: radius,
        border: Border.all(
          color: borderColor,
          width: recommended ? 1.2 : 1.0,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: iconBg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, size: 20, color: iconColor),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            title,
                            style: Theme.of(context)
                                .textTheme
                                .titleSmall
                                ?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onSurface,
                                ),
                          ),
                          if (badge != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: g.accent.withValues(
                                  alpha: g.isDark ? 0.28 : 0.14,
                                ),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Text(
                                badge!,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: g.accent,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              fontSize: 12,
                              height: 1.35,
                              color: scheme.onSurfaceVariant,
                            ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: recommended ? g.accent : scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
