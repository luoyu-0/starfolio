import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/constants/system_categories.dart';
import '../../data/models/domain_models.dart';
import '../../shared/widgets/liquid_glass.dart';
import '../../shared/widgets/section_card.dart';

/// 物理移动/重命名事务账本与一键撤销页面（Milestone 2）。
class MoveLedgerPage extends ConsumerStatefulWidget {
  const MoveLedgerPage({super.key});

  @override
  ConsumerState<MoveLedgerPage> createState() => _MoveLedgerPageState();
}

class _MoveLedgerPageState extends ConsumerState<MoveLedgerPage> {
  bool _reverting = false;

  Future<void> _revert(List<MoveLedgerItem> items) async {
    final active = items.where((e) => !e.isReverted).toList();
    if (active.isEmpty) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('撤销 ${active.length} 项物理整理？'),
        content: const Text('将按原路径、原文件名与原时间戳逐一还原，不会覆盖已有同名文件。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确认撤销'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _reverting = true);
    try {
      final res =
          await ref.read(physicalOrganizerServiceProvider).revertItems(active);
      ref.read(dataRevisionProvider.notifier).state++;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '已还原 ${res.reverted} 项'
            '${res.failed > 0 ? ' · 失败 ${res.failed} 项' : ''}',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _reverting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ledgerAsync = ref.watch(moveLedgerProvider);
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: LiquidGlassBackground(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(title: const Text('整理记录与撤销')),
          body: SafeArea(
            top: false,
            child: ledgerAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) => EmptyStateView(
                icon: Icons.error_outline,
                title: '账本加载失败',
                message: '$err',
              ),
              data: (items) {
                if (items.isEmpty) {
                  return const EmptyStateView(
                    icon: Icons.history_rounded,
                    title: '暂无物理整理记录',
                    message: '执行过物理移动或重命名后，每一步都会记录在这里，随时支持按批或单张原路撤销。',
                  );
                }
                final grouped = <String, List<MoveLedgerItem>>{};
                for (final item in items) {
                  grouped.putIfAbsent(item.batchId, () => []).add(item);
                }
                final batches = grouped.entries.toList();

                return ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: batches.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final batchItems = batches[index].value;
                    final hasActive = batchItems.any((e) => !e.isReverted);
                    final firstTime = batchItems.first.movedAt;
                    final timeText =
                        '${firstTime.year}-${firstTime.month.toString().padLeft(2, '0')}-${firstTime.day.toString().padLeft(2, '0')} '
                        '${firstTime.hour.toString().padLeft(2, '0')}:${firstTime.minute.toString().padLeft(2, '0')}';

                    return GlassSurfaceCard(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '$timeText · ${batchItems.length} 项',
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleSmall
                                      ?.copyWith(fontWeight: FontWeight.w600),
                                ),
                              ),
                              if (hasActive)
                                TextButton.icon(
                                  onPressed: _reverting
                                      ? null
                                      : () => _revert(batchItems),
                                  icon: const Icon(Icons.undo_rounded, size: 16),
                                  label: const Text('撤销整批'),
                                )
                              else
                                Text(
                                  '已撤销',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                          const Divider(height: 16),
                          for (final item in batchItems) ...[
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        PhysicalActionType.label(
                                          item.actionType,
                                        ),
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelSmall
                                            ?.copyWith(
                                              color: scheme.primary,
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                      Text(
                                        '原：${item.srcPath}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall,
                                      ),
                                      Text(
                                        '新：${item.dstPath}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(
                                              color: scheme.onSurfaceVariant,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (!item.isReverted)
                                  TextButton(
                                    onPressed: _reverting
                                        ? null
                                        : () => _revert([item]),
                                    child: const Text('撤销'),
                                  )
                                else
                                  Padding(
                                    padding: const EdgeInsets.only(top: 8),
                                    child: Text(
                                      '已还原',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            if (item != batchItems.last)
                              const Divider(height: 14),
                          ],
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
