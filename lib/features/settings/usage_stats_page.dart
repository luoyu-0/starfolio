import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/utils/usage_chart_data.dart';
import '../../shared/widgets/liquid_glass.dart';

/// 克制的色盲友好统计图色板（参考 Okabe-Ito 衍生规范）。
abstract final class _ChartPalette {
  static const Color promptBlue = Color(0xFF2563EB);
  static const Color completionTeal = Color(0xFF0D9488);
  static const Color priceAmber = Color(0xFFD97706);
  static const Color secondaryPurple = Color(0xFF7C3AED);
  static const Color trackLight = Color(0xFFE2E8F0);
  static const Color trackDark = Color(0x2EFFFFFF);
}

/// Token 消耗总览与模型对比可视化页面（纯 Flutter `CustomPainter`，零新增依赖）。
class UsageStatsPage extends ConsumerWidget {
  const UsageStatsPage({super.key});

  Future<void> _confirmReset(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清零花费统计？'),
        content: const Text(
          '将清空设置中累计的总 Tokens、估算费用及分模型记录（不会删除已分类照片或历史数据库记录）。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确认清零'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      await ref.read(settingsProvider.notifier).resetUsageStats();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已清零累计花费统计')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final stats = ref.watch(libraryStatsProvider).valueOrNull;
    final dbUsage = ref.watch(dbModelUsageProvider).valueOrNull ?? const [];
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    final trackColor =
        isDark ? _ChartPalette.trackDark : _ChartPalette.trackLight;

    final totalPrompt = settings.totalPromptTokens;
    final totalCompletion = settings.totalCompletionTokens;
    final totalTokens = totalPrompt + totalCompletion;
    final promptShare =
        totalTokens > 0 ? (totalPrompt / totalTokens).clamp(0.0, 1.0) : 0.0;

    final usageBars = UsageChartBuilder.buildActualUsageBars(
      settingsStats: settings.modelUsageStats,
      dbStats: dbUsage,
    );
    final pricingBars = UsageChartBuilder.buildPricingComparisonBars(
      primaryModel: settings.primaryModel,
      secondaryModel: settings.secondaryModel,
    );

    return LiquidGlassBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('用量与模型对比'),
          actions: [
            IconButton(
              tooltip: '清零花费统计',
              onPressed: () => _confirmReset(context, ref),
              icon: const Icon(Icons.restart_alt_rounded),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      GlassSurfaceCard(
                        child: Semantics(
                          label:
                              '累计消耗 ${UsageChartBuilder.formatCompactNumber(totalTokens)} tokens，估算费用 ${settings.estimatedCostCny.toStringAsFixed(4)} 元',
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                '累计消耗总览',
                                style: Theme.of(context)
                                    .textTheme
                                    .titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: _KpiTile(
                                      label: '总 Tokens',
                                      value: UsageChartBuilder
                                          .formatCompactNumber(totalTokens),
                                      accent: _ChartPalette.promptBlue,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: _KpiTile(
                                      label: '累计估算费用',
                                      value:
                                          '¥${settings.estimatedCostCny.toStringAsFixed(4)}',
                                      accent: _ChartPalette.priceAmber,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              SizedBox(
                                height: 14,
                                child: CustomPaint(
                                  painter: _StackedRatioBarPainter(
                                    totalRatio: totalTokens > 0 ? 1.0 : 0.0,
                                    primaryShare: promptShare,
                                    primaryColor: _ChartPalette.promptBlue,
                                    secondaryColor:
                                        _ChartPalette.completionTeal,
                                    trackColor: trackColor,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 14,
                                runSpacing: 6,
                                children: [
                                  _LegendDot(
                                    color: _ChartPalette.promptBlue,
                                    text:
                                        '输入 (Prompt) ${UsageChartBuilder.formatCompactNumber(totalPrompt)}',
                                  ),
                                  _LegendDot(
                                    color: _ChartPalette.completionTeal,
                                    text:
                                        '输出 (Completion) ${UsageChartBuilder.formatCompactNumber(totalCompletion)}',
                                  ),
                                ],
                              ),
                              if (stats != null) ...[
                                const Divider(height: 22),
                                Wrap(
                                  spacing: 12,
                                  runSpacing: 4,
                                  children: [
                                    Text(
                                      '已索引 ${stats.totalPhotos} 张',
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall,
                                    ),
                                    Text(
                                      '已分类 ${stats.classifiedCount}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall,
                                    ),
                                    Text(
                                      '待归类 ${stats.pendingCount}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall,
                                    ),
                                    Text(
                                      '重复与相似 ${stats.duplicateCount}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall,
                                    ),
                                    Text(
                                      '隐私拦截 ${stats.sensitiveCount}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall,
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      GlassSurfaceCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              '各模型实际消耗对比',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '口径：按模型合并设置累计与数据库历史记录（取较大值防重计），蓝色为输入、青绿为输出',
                              style: Theme.of(context)
                                  .textTheme
                                  .labelSmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                            const SizedBox(height: 14),
                            if (usageBars.isEmpty)
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 18),
                                child: Text(
                                  '暂无分模型消耗记录，执行一次效果试测或分类后将自动绘制。',
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                        color: scheme.onSurfaceVariant,
                                      ),
                                ),
                              )
                            else
                              for (var i = 0; i < usageBars.length; i++) ...[
                                _ModelUsageBarRow(
                                  item: usageBars[i],
                                  trackColor: trackColor,
                                ),
                                if (i < usageBars.length - 1)
                                  const SizedBox(height: 12),
                              ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      GlassSurfaceCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              '预设模型千张成本对比',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '口径：按单图 650 输入 + 120 输出 Tokens 参考估算（不含缓存折扣与二次复判），单位：元 / 1,000 张',
                              style: Theme.of(context)
                                  .textTheme
                                  .labelSmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                            const SizedBox(height: 14),
                            for (var i = 0; i < pricingBars.length; i++) ...[
                              _PricingBarRow(
                                item: pricingBars[i],
                                trackColor: trackColor,
                              ),
                              if (i < pricingBars.length - 1)
                                const SizedBox(height: 12),
                            ],
                            const SizedBox(height: 12),
                            Text(
                              '注：实际扣费以阿里云百炼控制台账单为准。',
                              style: Theme.of(context)
                                  .textTheme
                                  .labelSmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ],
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
    );
  }
}

class _KpiTile extends StatelessWidget {
  const _KpiTile({
    required this.label,
    required this.value,
    required this.accent,
  });

  final String label;
  final String value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: accent,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
          ),
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.text});

  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 5),
        Text(
          text,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
        ),
      ],
    );
  }
}

class _ModelUsageBarRow extends StatelessWidget {
  const _ModelUsageBarRow({
    required this.item,
    required this.trackColor,
  });

  final ActualUsageBarItem item;
  final Color trackColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                item.model,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${UsageChartBuilder.formatCompactNumber(item.totalTokens)} · ${item.calls}次 · ¥${item.estimatedCostCny.toStringAsFixed(4)}',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        SizedBox(
          height: 12,
          child: CustomPaint(
            painter: _StackedRatioBarPainter(
              totalRatio: item.totalRatio,
              primaryShare: item.promptShare,
              primaryColor: _ChartPalette.promptBlue,
              secondaryColor: _ChartPalette.completionTeal,
              trackColor: trackColor,
            ),
          ),
        ),
      ],
    );
  }
}

class _PricingBarRow extends StatelessWidget {
  const _PricingBarRow({
    required this.item,
    required this.trackColor,
  });

  final PricingComparisonBarItem item;
  final Color trackColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final barColor = item.isPrimary
        ? _ChartPalette.promptBlue
        : (item.isSecondary
            ? _ChartPalette.secondaryPurple
            : _ChartPalette.priceAmber);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                item.model,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontWeight: (item.isPrimary || item.isSecondary)
                          ? FontWeight.w700
                          : FontWeight.w500,
                    ),
              ),
            ),
            if (item.isPrimary) ...[
              const SizedBox(width: 5),
              const _RoleBadge(
                label: '主力',
                color: _ChartPalette.promptBlue,
              ),
            ],
            if (item.isSecondary) ...[
              const SizedBox(width: 5),
              const _RoleBadge(
                label: '复判',
                color: _ChartPalette.secondaryPurple,
              ),
            ],
            const Spacer(),
            Text(
              '¥${item.costPer1kImagesCny.toStringAsFixed(2)}/千张',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        SizedBox(
          height: 11,
          child: CustomPaint(
            painter: _StackedRatioBarPainter(
              totalRatio: item.ratio,
              primaryShare: 1.0,
              primaryColor: barColor,
              secondaryColor: barColor,
              trackColor: trackColor,
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          '输入 ¥${item.inputPerMillionCny.toStringAsFixed(1)} · 输出 ¥${item.outputPerMillionCny.toStringAsFixed(1)}（元/百万Tokens）',
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontSize: 10,
                color: scheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
        ),
      ],
    );
  }
}

class _RoleBadge extends StatelessWidget {
  const _RoleBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

class _StackedRatioBarPainter extends CustomPainter {
  const _StackedRatioBarPainter({
    required this.totalRatio,
    required this.primaryShare,
    required this.primaryColor,
    required this.secondaryColor,
    required this.trackColor,
  });

  final double totalRatio;
  final double primaryShare;
  final Color primaryColor;
  final Color secondaryColor;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = Radius.circular(size.height / 2);
    final trackRect = RRect.fromRectAndRadius(
      Offset.zero & size,
      radius,
    );
    final trackPaint = Paint()..color = trackColor;
    canvas.drawRRect(trackRect, trackPaint);

    final clampedTotal = totalRatio.clamp(0.0, 1.0);
    if (clampedTotal <= 0) return;

    final filledWidth = (size.width * clampedTotal).clamp(size.height, size.width);
    final filledRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, filledWidth, size.height),
      radius,
    );

    canvas.save();
    canvas.clipRRect(filledRect);

    final clampedPrimary = primaryShare.clamp(0.0, 1.0);
    final primaryWidth = filledWidth * clampedPrimary;
    if (primaryWidth > 0) {
      canvas.drawRect(
        Rect.fromLTWH(0, 0, primaryWidth, size.height),
        Paint()..color = primaryColor,
      );
    }
    if (primaryWidth < filledWidth) {
      canvas.drawRect(
        Rect.fromLTWH(primaryWidth, 0, filledWidth - primaryWidth, size.height),
        Paint()..color = secondaryColor,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _StackedRatioBarPainter oldDelegate) {
    return oldDelegate.totalRatio != totalRatio ||
        oldDelegate.primaryShare != primaryShare ||
        oldDelegate.primaryColor != primaryColor ||
        oldDelegate.secondaryColor != secondaryColor ||
        oldDelegate.trackColor != trackColor;
  }
}
