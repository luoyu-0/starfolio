import 'dart:math' as math;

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
  static const Color gridLight = Color(0x1F0F172A);
  static const Color gridDark = Color(0x26FFFFFF);
}

enum _UsageSection {
  overview,
  dailyTrend,
  actualModelBars,
  modelShareDonut,
  channelShareDonut,
  pricingBars,
}

/// Token 消耗总览与模型对比可视化页面（纯 Flutter `CustomPainter`，零新增依赖）。
class UsageStatsPage extends ConsumerStatefulWidget {
  const UsageStatsPage({super.key});

  @override
  ConsumerState<UsageStatsPage> createState() => _UsageStatsPageState();
}

class _UsageStatsPageState extends ConsumerState<UsageStatsPage> {
  final Map<_UsageSection, bool> _expanded = {
    _UsageSection.overview: true,
    _UsageSection.dailyTrend: true,
    _UsageSection.actualModelBars: true,
    _UsageSection.modelShareDonut: false,
    _UsageSection.channelShareDonut: false,
    _UsageSection.pricingBars: false,
  };

  UsageMetric _overviewMetric = UsageMetric.tokens;
  UsageMetric _dailyMetric = UsageMetric.cost;
  int _dailyRangeDays = 7;
  int? _selectedDailyIndex;

  UsageMetric _actualBarMetric = UsageMetric.tokens;
  int? _selectedActualBarIndex;

  UsageMetric _modelDonutMetric = UsageMetric.tokens;
  ModelShareDimension _modelDonutDimension = ModelShareDimension.total;
  int? _selectedModelSliceIndex;

  UsageMetric _channelDonutMetric = UsageMetric.cost;
  int? _selectedChannelSliceIndex;

  int? _selectedPricingBarIndex;
  int? _selectedIoSliceIndex;

  bool get _allExpanded => _expanded.values.every((v) => v);

  void _toggleAllSections() {
    final target = !_allExpanded;
    setState(() {
      for (final key in _UsageSection.values) {
        _expanded[key] = target;
      }
    });
  }

  void _toggleSection(_UsageSection section) {
    setState(() {
      _expanded[section] = !(_expanded[section] ?? true);
    });
  }

  void _refreshStats() {
    ref.invalidate(libraryStatsProvider);
    ref.invalidate(dbModelUsageProvider);
    ref.invalidate(dbDailyUsageProvider);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已刷新最新统计')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final stats = ref.watch(libraryStatsProvider).valueOrNull;
    final dbUsage = ref.watch(dbModelUsageProvider).valueOrNull ?? const [];
    final dbDaily = ref.watch(dbDailyUsageProvider).valueOrNull ?? const [];
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    final trackColor =
        isDark ? _ChartPalette.trackDark : _ChartPalette.trackLight;
    final gridColor = isDark ? _ChartPalette.gridDark : _ChartPalette.gridLight;

    final totalPrompt = settings.totalPromptTokens;
    final totalCompletion = settings.totalCompletionTokens;
    final totalTokens = totalPrompt + totalCompletion;

    final usageBars = UsageChartBuilder.buildActualUsageBars(
      settingsStats: settings.modelUsageStats,
      dbStats: dbUsage,
    );
    final ioSlices = UsageChartBuilder.buildTotalIoDonutSlices(
      modelBars: usageBars,
      totalPromptTokens: totalPrompt,
      totalCompletionTokens: totalCompletion,
      totalEstimatedCostCny: settings.estimatedCostCny,
      metric: _overviewMetric,
    );
    final modelSlices = UsageChartBuilder.buildModelShareDonutSlices(
      modelBars: usageBars,
      metric: _modelDonutMetric,
      dimension: _modelDonutDimension,
    );
    final channelSlices = UsageChartBuilder.buildChannelShareDonutSlices(
      channelStats: settings.channelUsageStats,
      modelBars: usageBars,
      metric: _channelDonutMetric,
    );
    final dailyPoints = UsageChartBuilder.buildDailyTrendPoints(
      settingsDaily: settings.dailyUsageStats,
      dbDaily: dbDaily,
      days: _dailyRangeDays,
    );
    final pricingBars = UsageChartBuilder.buildPricingComparisonBars(
      primaryModel: settings.primaryModel,
      secondaryModel: settings.secondaryModel,
    );

    final dailyRangeTotalCost = dailyPoints.fold<double>(
      0.0,
      (acc, e) => acc + e.estimatedCostCny,
    );
    final dailyRangeTotalTokens = dailyPoints.fold<int>(
      0,
      (acc, e) => acc + e.totalTokens,
    );

    return LiquidGlassBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('用量与模型对比'),
          actions: [
            IconButton(
              tooltip: _allExpanded ? '全部收起' : '全部展开',
              onPressed: _toggleAllSections,
              icon: Icon(
                _allExpanded
                    ? Icons.unfold_less_rounded
                    : Icons.unfold_more_rounded,
              ),
            ),
            IconButton(
              tooltip: '刷新统计',
              onPressed: _refreshStats,
              icon: const Icon(Icons.refresh_rounded),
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
                      // 1. 累计消耗总览 + 总输入/输出环形图
                      _CollapsibleChartCard(
                        title: '累计消耗总览',
                        icon: Icons.donut_large_rounded,
                        summary:
                            '${UsageChartBuilder.formatCompactNumber(totalTokens)} · ¥${settings.estimatedCostCny.toStringAsFixed(4)}',
                        expanded: _expanded[_UsageSection.overview] ?? true,
                        onToggle: () => _toggleSection(_UsageSection.overview),
                        child: Semantics(
                          label:
                              '累计消耗 ${UsageChartBuilder.formatCompactNumber(totalTokens)} tokens，估算费用 ${settings.estimatedCostCny.toStringAsFixed(4)} 元',
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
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
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '总输入 / 输出占比',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelMedium
                                          ?.copyWith(
                                              fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  _CompactMetricToggle(
                                    metric: _overviewMetric,
                                    onChanged: (m) => setState(() {
                                      _overviewMetric = m;
                                      _selectedIoSliceIndex = null;
                                    }),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              _DonutChartWithLegend(
                                slices: ioSlices,
                                selectedIndex: _selectedIoSliceIndex,
                                onSelect: (idx) => setState(
                                  () => _selectedIoSliceIndex = idx,
                                ),
                                centerTitle: _overviewMetric == UsageMetric.cost
                                    ? '估算费用'
                                    : '总 Tokens',
                                centerValue: _overviewMetric == UsageMetric.cost
                                    ? UsageChartBuilder.formatCompactCny(
                                        settings.estimatedCostCny,
                                      )
                                    : UsageChartBuilder.formatCompactNumber(
                                        totalTokens,
                                      ),
                                emptyText: '暂无输入输出消耗记录',
                                trackColor: trackColor,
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
                      const SizedBox(height: 12),

                      // 2. 每日消耗趋势（折线图）
                      _CollapsibleChartCard(
                        title: '每日消耗趋势',
                        icon: Icons.show_chart_rounded,
                        summary:
                            '近$_dailyRangeDays天 ${UsageChartBuilder.formatCompactCny(dailyRangeTotalCost)} · ${UsageChartBuilder.formatCompactNumber(dailyRangeTotalTokens)}',
                        expanded: _expanded[_UsageSection.dailyTrend] ?? true,
                        onToggle: () =>
                            _toggleSection(_UsageSection.dailyTrend),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                _RangeChipBar(
                                  selectedDays: _dailyRangeDays,
                                  onChanged: (d) => setState(() {
                                    _dailyRangeDays = d;
                                    _selectedDailyIndex = null;
                                  }),
                                ),
                                _CompactMetricToggle(
                                  metric: _dailyMetric,
                                  onChanged: (m) =>
                                      setState(() => _dailyMetric = m),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            _DailyTrendLineChart(
                              points: dailyPoints,
                              metric: _dailyMetric,
                              selectedIndex: _selectedDailyIndex,
                              onSelect: (idx) => setState(
                                () => _selectedDailyIndex = idx,
                              ),
                              lineColor: _dailyMetric == UsageMetric.cost
                                  ? _ChartPalette.priceAmber
                                  : _ChartPalette.promptBlue,
                              gridColor: gridColor,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // 3. 各模型实际消耗对比（竖向柱状图）
                      _CollapsibleChartCard(
                        title: '各模型实际消耗对比',
                        icon: Icons.bar_chart_rounded,
                        summary: usageBars.isEmpty
                            ? '暂无记录'
                            : '${usageBars.length} 个模型',
                        expanded:
                            _expanded[_UsageSection.actualModelBars] ?? true,
                        onToggle: () =>
                            _toggleSection(_UsageSection.actualModelBars),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '按模型合并累计与历史记录，点击柱体查看明细',
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                        ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                _CompactMetricToggle(
                                  metric: _actualBarMetric,
                                  onChanged: (m) => setState(() {
                                    _actualBarMetric = m;
                                    _selectedActualBarIndex = null;
                                  }),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            if (usageBars.isEmpty)
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 20),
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
                            else ...[
                              _VerticalColumnChart(
                                items: [
                                  for (final item in usageBars)
                                    _VerticalBarDatum(
                                      id: item.model,
                                      shortLabel:
                                          UsageChartBuilder.shortModelLabel(
                                        item.model,
                                      ),
                                      topValueText:
                                          _actualBarMetric == UsageMetric.cost
                                              ? UsageChartBuilder
                                                  .formatCompactCny(
                                                  item.estimatedCostCny,
                                                )
                                              : UsageChartBuilder
                                                  .formatCompactNumber(
                                                  item.totalTokens,
                                                ),
                                      ratio:
                                          _actualBarMetric == UsageMetric.cost
                                              ? item.costRatio
                                              : item.totalRatio,
                                      primaryShare:
                                          _actualBarMetric == UsageMetric.cost
                                              ? item.promptCostShare
                                              : item.promptShare,
                                      primaryColor: _ChartPalette.promptBlue,
                                      secondaryColor:
                                          _ChartPalette.completionTeal,
                                      badge: item.model ==
                                              settings.primaryModel.trim()
                                          ? '主力'
                                          : (item.model ==
                                                  settings.secondaryModel.trim()
                                              ? '复判'
                                              : null),
                                    ),
                                ],
                                selectedIndex: _selectedActualBarIndex,
                                onSelect: (idx) => setState(
                                  () => _selectedActualBarIndex = idx,
                                ),
                                trackColor: trackColor,
                                gridColor: gridColor,
                              ),
                              const SizedBox(height: 8),
                              const Wrap(
                                spacing: 14,
                                runSpacing: 4,
                                children: [
                                  _LegendDot(
                                    color: _ChartPalette.promptBlue,
                                    text: '输入 (Prompt)',
                                  ),
                                  _LegendDot(
                                    color: _ChartPalette.completionTeal,
                                    text: '输出 (Completion)',
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              _ActualModelDetailBox(
                                item: usageBars[(_selectedActualBarIndex ?? 0)
                                    .clamp(0, usageBars.length - 1)],
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // 4. 各模型输入/输出消耗占比（环形图）
                      _CollapsibleChartCard(
                        title: '各模型输入/输出占比',
                        icon: Icons.pie_chart_outline_rounded,
                        summary: modelSlices.isEmpty
                            ? '暂无记录'
                            : '${modelSlices.first.label} ${(modelSlices.first.share * 100).toStringAsFixed(0)}%',
                        expanded:
                            _expanded[_UsageSection.modelShareDonut] ?? false,
                        onToggle: () =>
                            _toggleSection(_UsageSection.modelShareDonut),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                _DimensionChipBar(
                                  dimension: _modelDonutDimension,
                                  onChanged: (d) => setState(() {
                                    _modelDonutDimension = d;
                                    _selectedModelSliceIndex = null;
                                  }),
                                ),
                                _CompactMetricToggle(
                                  metric: _modelDonutMetric,
                                  onChanged: (m) => setState(() {
                                    _modelDonutMetric = m;
                                    _selectedModelSliceIndex = null;
                                  }),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            _DonutChartWithLegend(
                              slices: modelSlices,
                              selectedIndex: _selectedModelSliceIndex,
                              onSelect: (idx) => setState(
                                () => _selectedModelSliceIndex = idx,
                              ),
                              centerTitle: switch (_modelDonutDimension) {
                                ModelShareDimension.total =>
                                  _modelDonutMetric == UsageMetric.cost
                                      ? '总费用'
                                      : '总 Tokens',
                                ModelShareDimension.prompt =>
                                  _modelDonutMetric == UsageMetric.cost
                                      ? '输入费用'
                                      : '输入总量',
                                ModelShareDimension.completion =>
                                  _modelDonutMetric == UsageMetric.cost
                                      ? '输出费用'
                                      : '输出总量',
                              },
                              centerValue: modelSlices.isEmpty
                                  ? '-'
                                  : (_modelDonutMetric == UsageMetric.cost
                                      ? UsageChartBuilder.formatCompactCny(
                                          modelSlices.fold<double>(
                                            0.0,
                                            (a, b) => a + b.value,
                                          ),
                                        )
                                      : UsageChartBuilder.formatCompactNumber(
                                          modelSlices
                                              .fold<double>(
                                                0.0,
                                                (a, b) => a + b.value,
                                              )
                                              .round(),
                                        )),
                              emptyText: '暂无分模型消耗数据',
                              trackColor: trackColor,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // 5. 各渠道消耗占比（环形图：初判、复判、试测、角色词典提取、视觉锚点提炼）
                      _CollapsibleChartCard(
                        title: '各渠道消耗占比',
                        icon: Icons.hub_outlined,
                        summary: channelSlices.isEmpty
                            ? '暂无记录'
                            : '${channelSlices.first.label} ${(channelSlices.first.share * 100).toStringAsFixed(0)}%',
                        expanded:
                            _expanded[_UsageSection.channelShareDonut] ?? false,
                        onToggle: () =>
                            _toggleSection(_UsageSection.channelShareDonut),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '自动初判、样图复判、效果试测、角色词典提取与锚点提炼',
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                        ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                _CompactMetricToggle(
                                  metric: _channelDonutMetric,
                                  onChanged: (m) => setState(() {
                                    _channelDonutMetric = m;
                                    _selectedChannelSliceIndex = null;
                                  }),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            _DonutChartWithLegend(
                              slices: channelSlices,
                              selectedIndex: _selectedChannelSliceIndex,
                              onSelect: (idx) => setState(
                                () => _selectedChannelSliceIndex = idx,
                              ),
                              centerTitle:
                                  _channelDonutMetric == UsageMetric.cost
                                      ? '渠道费用'
                                      : '渠道总量',
                              centerValue: channelSlices.isEmpty
                                  ? '-'
                                  : (_channelDonutMetric == UsageMetric.cost
                                      ? UsageChartBuilder.formatCompactCny(
                                          channelSlices.fold<double>(
                                            0.0,
                                            (a, b) => a + b.value,
                                          ),
                                        )
                                      : UsageChartBuilder.formatCompactNumber(
                                          channelSlices
                                              .fold<double>(
                                                0.0,
                                                (a, b) => a + b.value,
                                              )
                                              .round(),
                                        )),
                              emptyText: '暂无分渠道消耗数据，分类或提取角色后将自动归因。',
                              trackColor: trackColor,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // 6. 预设模型千张成本对比（竖向柱状图）
                      _CollapsibleChartCard(
                        title: '预设模型千张成本对比',
                        icon: Icons.compare_arrows_rounded,
                        summary:
                            '¥${pricingBars.first.costPer1kImagesCny.toStringAsFixed(2)} ~ ¥${pricingBars.last.costPer1kImagesCny.toStringAsFixed(2)}',
                        expanded: _expanded[_UsageSection.pricingBars] ?? false,
                        onToggle: () =>
                            _toggleSection(_UsageSection.pricingBars),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              '按单图 650 输入 + 120 输出 Tokens 参考估算（不含缓存折扣与二次复判），单位：元 / 1,000 张',
                              style: Theme.of(context)
                                  .textTheme
                                  .labelSmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                            const SizedBox(height: 12),
                            _VerticalColumnChart(
                              items: [
                                for (final item in pricingBars)
                                  _VerticalBarDatum(
                                    id: item.model,
                                    shortLabel:
                                        UsageChartBuilder.shortModelLabel(
                                      item.model,
                                    ),
                                    topValueText:
                                        '¥${item.costPer1kImagesCny.toStringAsFixed(2)}',
                                    ratio: item.ratio,
                                    primaryShare: 1.0,
                                    primaryColor: item.isPrimary
                                        ? _ChartPalette.promptBlue
                                        : (item.isSecondary
                                            ? _ChartPalette.secondaryPurple
                                            : _ChartPalette.priceAmber),
                                    secondaryColor: item.isPrimary
                                        ? _ChartPalette.promptBlue
                                        : (item.isSecondary
                                            ? _ChartPalette.secondaryPurple
                                            : _ChartPalette.priceAmber),
                                    badge: item.isPrimary
                                        ? '主力'
                                        : (item.isSecondary ? '复判' : null),
                                  ),
                              ],
                              selectedIndex: _selectedPricingBarIndex,
                              onSelect: (idx) => setState(
                                () => _selectedPricingBarIndex = idx,
                              ),
                              trackColor: trackColor,
                              gridColor: gridColor,
                            ),
                            const SizedBox(height: 10),
                            _PricingDetailBox(
                              item: pricingBars[(_selectedPricingBarIndex ?? 0)
                                  .clamp(0, pricingBars.length - 1)],
                            ),
                            const SizedBox(height: 8),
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

/// 可折叠的液态玻璃统计卡片。
class _CollapsibleChartCard extends StatelessWidget {
  const _CollapsibleChartCard({
    required this.title,
    required this.icon,
    required this.summary,
    required this.expanded,
    required this.onToggle,
    required this.child,
  });

  final String title;
  final IconData icon;
  final String summary;
  final bool expanded;
  final VoidCallback onToggle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GlassSurfaceCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Icon(icon, size: 18, color: scheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ),
                  if (!expanded && summary.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.primary.withValues(alpha: 0.09),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          summary,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: scheme.primary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: 4),
                  AnimatedRotation(
                    turns: expanded ? 0.5 : 0.0,
                    duration: const Duration(milliseconds: 200),
                    child: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 20,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
          AnimatedCrossFade(
            firstChild: const SizedBox.shrink(),
            secondChild: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: child,
            ),
            crossFadeState:
                expanded ? CrossFadeState.showSecond : CrossFadeState.showFirst,
            duration: const Duration(milliseconds: 220),
            sizeCurve: Curves.easeOutCubic,
          ),
        ],
      ),
    );
  }
}

class _CompactMetricToggle extends StatelessWidget {
  const _CompactMetricToggle({
    required this.metric,
    required this.onChanged,
  });

  final UsageMetric metric;
  final ValueChanged<UsageMetric> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _PillTab(
            label: 'Tokens',
            selected: metric == UsageMetric.tokens,
            onTap: () => onChanged(UsageMetric.tokens),
          ),
          _PillTab(
            label: '费用',
            selected: metric == UsageMetric.cost,
            onTap: () => onChanged(UsageMetric.cost),
          ),
        ],
      ),
    );
  }
}

class _RangeChipBar extends StatelessWidget {
  const _RangeChipBar({
    required this.selectedDays,
    required this.onChanged,
  });

  final int selectedDays;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final d in const [7, 14, 30])
            _PillTab(
              label: '$d天',
              selected: selectedDays == d,
              onTap: () => onChanged(d),
            ),
        ],
      ),
    );
  }
}

class _DimensionChipBar extends StatelessWidget {
  const _DimensionChipBar({
    required this.dimension,
    required this.onChanged,
  });

  final ModelShareDimension dimension;
  final ValueChanged<ModelShareDimension> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _PillTab(
            label: '全部',
            selected: dimension == ModelShareDimension.total,
            onTap: () => onChanged(ModelShareDimension.total),
          ),
          _PillTab(
            label: '输入',
            selected: dimension == ModelShareDimension.prompt,
            onTap: () => onChanged(ModelShareDimension.prompt),
          ),
          _PillTab(
            label: '输出',
            selected: dimension == ModelShareDimension.completion,
            onTap: () => onChanged(ModelShareDimension.completion),
          ),
        ],
      ),
    );
  }
}

class _PillTab extends StatelessWidget {
  const _PillTab({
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
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? scheme.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: selected ? scheme.onPrimary : scheme.onSurfaceVariant,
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

/// 环形图 + 可交互图例列表。
class _DonutChartWithLegend extends StatelessWidget {
  const _DonutChartWithLegend({
    required this.slices,
    required this.selectedIndex,
    required this.onSelect,
    required this.centerTitle,
    required this.centerValue,
    required this.emptyText,
    required this.trackColor,
  });

  final List<DonutSliceItem> slices;
  final int? selectedIndex;
  final ValueChanged<int?> onSelect;
  final String centerTitle;
  final String centerValue;
  final String emptyText;
  final Color trackColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (slices.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Text(
          emptyText,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
        ),
      );
    }

    final validIndex =
        (selectedIndex != null && selectedIndex! < slices.length)
            ? selectedIndex
            : null;
    final activeSlice = validIndex != null ? slices[validIndex] : null;
    final displayTitle = activeSlice != null ? activeSlice.label : centerTitle;
    final displayValue = activeSlice != null
        ? '${(activeSlice.share * 100).toStringAsFixed(1)}%'
        : centerValue;
    final displaySub = activeSlice?.formattedValue;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        GestureDetector(
          onTapUp: (details) {
            final idx = _hitTestDonut(
              details.localPosition,
              const Size(132, 132),
              slices,
            );
            onSelect(idx == validIndex ? null : idx);
          },
          child: SizedBox(
            width: 132,
            height: 132,
            child: Stack(
              alignment: Alignment.center,
              children: [
                CustomPaint(
                  size: const Size(132, 132),
                  painter: _DonutChartPainter(
                    slices: slices,
                    selectedIndex: validIndex,
                    trackColor: trackColor,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 10,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        displayValue,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                      ),
                      if (displaySub != null) ...[
                        Text(
                          displaySub,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 9.5,
                            color: scheme.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < slices.length; i++)
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => onSelect(i == validIndex ? null : i),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: i == validIndex
                          ? Color(slices[i].colorValue).withValues(alpha: 0.12)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: Color(slices[i].colorValue),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                slices[i].label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context)
                                    .textTheme
                                    .labelSmall
                                    ?.copyWith(
                                      fontWeight: i == validIndex
                                          ? FontWeight.w700
                                          : FontWeight.w600,
                                    ),
                              ),
                              Text(
                                slices[i].detailText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10,
                                  color: scheme.onSurfaceVariant,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '${(slices[i].share * 100).toStringAsFixed(1)}%',
                          style: Theme.of(context)
                              .textTheme
                              .labelSmall
                              ?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: Color(slices[i].colorValue),
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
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
      ],
    );
  }

  static int? _hitTestDonut(
    Offset pos,
    Size size,
    List<DonutSliceItem> slices,
  ) {
    final center = Offset(size.width / 2, size.height / 2);
    final delta = pos - center;
    final dist = delta.distance;
    final outerR = size.shortestSide / 2;
    final innerR = outerR * 0.52;
    if (dist < innerR * 0.8 || dist > outerR) return null;

    var angle = math.atan2(delta.dy, delta.dx) + math.pi / 2;
    if (angle < 0) angle += math.pi * 2;

    var acc = 0.0;
    for (var i = 0; i < slices.length; i++) {
      final sweep = slices[i].share * math.pi * 2;
      if (angle >= acc && angle <= acc + sweep) {
        return i;
      }
      acc += sweep;
    }
    return slices.length - 1;
  }
}

class _DonutChartPainter extends CustomPainter {
  const _DonutChartPainter({
    required this.slices,
    required this.selectedIndex,
    required this.trackColor,
  });

  final List<DonutSliceItem> slices;
  final int? selectedIndex;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final baseStroke = size.shortestSide * 0.165;
    final baseRadius = size.shortestSide / 2 - baseStroke / 2 - 4;

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = baseStroke;
    canvas.drawCircle(center, baseRadius, trackPaint);

    if (slices.isEmpty) return;

    final gap = slices.length > 1 ? 0.032 : 0.0;
    var startAngle = -math.pi / 2;
    for (var i = 0; i < slices.length; i++) {
      final slice = slices[i];
      final rawSweep = (slice.share.clamp(0.0, 1.0)) * math.pi * 2;
      if (rawSweep <= 0.001) continue;
      final effectiveGap = math.min(gap, rawSweep * 0.25);
      final sweep = math.max(0.015, rawSweep - effectiveGap);
      final isSelected = selectedIndex == i;
      final stroke = isSelected ? baseStroke + 4.0 : baseStroke;
      final radius = isSelected ? baseRadius + 1.5 : baseRadius;

      final paint = Paint()
        ..color = Color(slice.colorValue)
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.butt;

      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle + effectiveGap / 2,
        sweep,
        false,
        paint,
      );
      startAngle += rawSweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutChartPainter oldDelegate) {
    return oldDelegate.slices != slices ||
        oldDelegate.selectedIndex != selectedIndex ||
        oldDelegate.trackColor != trackColor;
  }
}

class _VerticalBarDatum {
  const _VerticalBarDatum({
    required this.id,
    required this.shortLabel,
    required this.topValueText,
    required this.ratio,
    required this.primaryShare,
    required this.primaryColor,
    required this.secondaryColor,
    this.badge,
  });

  final String id;
  final String shortLabel;
  final String topValueText;
  final double ratio;
  final double primaryShare;
  final Color primaryColor;
  final Color secondaryColor;
  final String? badge;
}

/// 竖向柱状图组件（支持堆叠双色与点击选中）。
class _VerticalColumnChart extends StatelessWidget {
  const _VerticalColumnChart({
    required this.items,
    required this.selectedIndex,
    required this.onSelect,
    required this.trackColor,
    required this.gridColor,
  });

  final List<_VerticalBarDatum> items;
  final int? selectedIndex;
  final ValueChanged<int> onSelect;
  final Color trackColor;
  final Color gridColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final activeIdx =
        (selectedIndex ?? 0).clamp(0, math.max(0, items.length - 1));
    const barAreaHeight = 124.0;

    Widget buildColumnItem(int index, _VerticalBarDatum item) {
      final isSelected = index == activeIdx;
      return InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => onSelect(index),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          decoration: BoxDecoration(
            color: isSelected
                ? scheme.primary.withValues(alpha: 0.08)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                item.topValueText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                  color: isSelected ? scheme.primary : scheme.onSurface,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(
                width: 28,
                height: barAreaHeight,
                child: CustomPaint(
                  painter: _SingleVerticalBarPainter(
                    ratio: item.ratio,
                    primaryShare: item.primaryShare,
                    primaryColor: item.primaryColor,
                    secondaryColor: item.secondaryColor,
                    trackColor: trackColor,
                    highlighted: isSelected,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                item.shortLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color:
                      isSelected ? scheme.onSurface : scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 2),
              SizedBox(
                height: 15,
                child: item.badge != null
                    ? _RoleBadge(
                        label: item.badge!,
                        color: item.badge == '主力'
                            ? _ChartPalette.promptBlue
                            : _ChartPalette.secondaryPurple,
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      );
    }

    final barRow = items.length <= 5
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < items.length; i++)
                Expanded(child: buildColumnItem(i, items[i])),
            ],
          )
        : SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < items.length; i++)
                  SizedBox(width: 68, child: buildColumnItem(i, items[i])),
              ],
            ),
          );

    return Stack(
      children: [
        Positioned.fill(
          top: 24,
          bottom: 44,
          child: IgnorePointer(
            child: CustomPaint(
              painter: _HorizontalGridLinesPainter(gridColor: gridColor),
            ),
          ),
        ),
        barRow,
      ],
    );
  }
}

class _HorizontalGridLinesPainter extends CustomPainter {
  const _HorizontalGridLinesPainter({required this.gridColor});

  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = gridColor
      ..strokeWidth = 0.8;
    for (final frac in const [0.0, 0.5, 1.0]) {
      final y = size.height * frac;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _HorizontalGridLinesPainter oldDelegate) =>
      oldDelegate.gridColor != gridColor;
}

class _SingleVerticalBarPainter extends CustomPainter {
  const _SingleVerticalBarPainter({
    required this.ratio,
    required this.primaryShare,
    required this.primaryColor,
    required this.secondaryColor,
    required this.trackColor,
    required this.highlighted,
  });

  final double ratio;
  final double primaryShare;
  final Color primaryColor;
  final Color secondaryColor;
  final Color trackColor;
  final bool highlighted;

  @override
  void paint(Canvas canvas, Size size) {
    const r = Radius.circular(8);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, r),
      Paint()..color = trackColor,
    );

    final clampedRatio = ratio.clamp(0.0, 1.0);
    if (clampedRatio <= 0) return;

    final filledH = (size.height * clampedRatio).clamp(10.0, size.height);
    final top = size.height - filledH;
    final filledRRect = RRect.fromRectAndCorners(
      Rect.fromLTWH(0, top, size.width, filledH),
      topLeft: r,
      topRight: r,
      bottomLeft: r,
      bottomRight: r,
    );

    canvas.save();
    canvas.clipRRect(filledRRect);
    final clampedPrimary = primaryShare.clamp(0.0, 1.0);
    final primaryH = filledH * clampedPrimary;
    final secondaryH = filledH - primaryH;

    // 底部为输入（主色），顶部为输出（副色），直观体现堆叠构成。
    if (primaryH > 0) {
      canvas.drawRect(
        Rect.fromLTWH(0, size.height - primaryH, size.width, primaryH),
        Paint()..color = primaryColor,
      );
    }
    if (secondaryH > 0) {
      canvas.drawRect(
        Rect.fromLTWH(0, top, size.width, secondaryH),
        Paint()..color = secondaryColor,
      );
    }
    canvas.restore();

    if (highlighted) {
      canvas.drawRRect(
        filledRRect,
        Paint()
          ..color = primaryColor.withValues(alpha: 0.45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SingleVerticalBarPainter oldDelegate) {
    return oldDelegate.ratio != ratio ||
        oldDelegate.primaryShare != primaryShare ||
        oldDelegate.primaryColor != primaryColor ||
        oldDelegate.secondaryColor != secondaryColor ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.highlighted != highlighted;
  }
}

class _ActualModelDetailBox extends StatelessWidget {
  const _ActualModelDetailBox({required this.item});

  final ActualUsageBarItem item;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  item.model,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
              Text(
                '${item.calls} 次 · ¥${item.estimatedCostCny.toStringAsFixed(4)}',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: _ChartPalette.priceAmber,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            '输入 ${UsageChartBuilder.formatCompactNumber(item.promptTokens)} (¥${item.promptCostCny.toStringAsFixed(4)}) · '
            '输出 ${UsageChartBuilder.formatCompactNumber(item.completionTokens)} (¥${item.completionCostCny.toStringAsFixed(4)})',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
          ),
        ],
      ),
    );
  }
}

class _PricingDetailBox extends StatelessWidget {
  const _PricingDetailBox({required this.item});

  final PricingComparisonBarItem item;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.model,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 2),
                Text(
                  '输入 ¥${item.inputPerMillionCny.toStringAsFixed(1)} · 输出 ¥${item.outputPerMillionCny.toStringAsFixed(1)}（元/百万Tokens）',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '¥${item.costPer1kImagesCny.toStringAsFixed(2)}/千张',
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: _ChartPalette.priceAmber,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
          ),
        ],
      ),
    );
  }
}

/// 每日消耗折线面积图（支持点击/拖动查看每日明细）。
class _DailyTrendLineChart extends StatelessWidget {
  const _DailyTrendLineChart({
    required this.points,
    required this.metric,
    required this.selectedIndex,
    required this.onSelect,
    required this.lineColor,
    required this.gridColor,
  });

  final List<DailyTrendPoint> points;
  final UsageMetric metric;
  final int? selectedIndex;
  final ValueChanged<int> onSelect;
  final Color lineColor;
  final Color gridColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (points.isEmpty) {
      return const SizedBox.shrink();
    }

    var maxVal = 0.0;
    var defaultIdx = points.length - 1;
    for (var i = 0; i < points.length; i++) {
      final v = points[i].valueFor(metric);
      if (v > maxVal) {
        maxVal = v;
        defaultIdx = i;
      }
    }
    final activeIdx =
        (selectedIndex ?? defaultIdx).clamp(0, points.length - 1);
    final activePoint = points[activeIdx];
    final hasAnyData = maxVal > 0;
    final yMax = hasAnyData ? maxVal * 1.15 : 1.0;

    String formatTick(double v) {
      if (!hasAnyData) return '0';
      return metric == UsageMetric.cost
          ? UsageChartBuilder.formatCompactCny(v)
          : UsageChartBuilder.formatCompactNumber(v.round());
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            const leftAxisWidth = 44.0;
            const chartHeight = 140.0;
            final plotWidth =
                math.max(80.0, constraints.maxWidth - leftAxisWidth);

            // 按实际可用宽度动态决定 X 轴刻度密度，避免窄屏/大字号重叠溢出。
            final labelIndices = <int>{0, points.length - 1};
            final maxLabels = plotWidth < 360 ? 4 : 7;
            if (points.length <= maxLabels) {
              for (var i = 0; i < points.length; i++) {
                labelIndices.add(i);
              }
            } else {
              final step = ((points.length - 1) / (maxLabels - 1))
                  .round()
                  .clamp(2, 10);
              for (var i = step; i < points.length - 1; i += step) {
                labelIndices.add(i);
              }
            }

            void pickAtLocalX(double localX) {
              final dx = (localX - leftAxisWidth).clamp(0.0, plotWidth);
              if (points.length <= 1) {
                onSelect(0);
                return;
              }
              final idx =
                  ((dx / plotWidth) * (points.length - 1)).round().clamp(
                        0,
                        points.length - 1,
                      );
              onSelect(idx);
            }

            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => pickAtLocalX(d.localPosition.dx),
              onHorizontalDragUpdate: (d) => pickAtLocalX(d.localPosition.dx),
              child: Column(
                children: [
                  SizedBox(
                    height: chartHeight,
                    child: Row(
                      children: [
                        SizedBox(
                          width: leftAxisWidth,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: Text(
                                  formatTick(yMax),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    color: scheme.onSurfaceVariant,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: Text(
                                  formatTick(yMax / 2),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    color: scheme.onSurfaceVariant,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: Text(
                                  '0',
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: CustomPaint(
                            size: Size(plotWidth, chartHeight),
                            painter: _LineTrendPainter(
                              values: [
                                for (final p in points) p.valueFor(metric),
                              ],
                              yMax: yMax,
                              selectedIndex: activeIdx,
                              lineColor: lineColor,
                              gridColor: gridColor,
                              showPoints: points.length <= 14,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Padding(
                    padding: const EdgeInsets.only(left: leftAxisWidth),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        for (final idx in (labelIndices.toList()..sort()))
                          Flexible(
                            child: Text(
                              points[idx].shortLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: idx == activeIdx
                                    ? FontWeight.w700
                                    : FontWeight.w400,
                                color: idx == activeIdx
                                    ? lineColor
                                    : scheme.onSurfaceVariant,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest.withValues(alpha: 0.42),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${activePoint.dateKey} · ${activePoint.calls} 次调用',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      activePoint.totalTokens > 0
                          ? '输入 ${UsageChartBuilder.formatCompactNumber(activePoint.promptTokens)} · 输出 ${UsageChartBuilder.formatCompactNumber(activePoint.completionTokens)}'
                          : '当日暂无 AI 调用消耗',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '¥${activePoint.estimatedCostCny.toStringAsFixed(4)}',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: lineColor,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LineTrendPainter extends CustomPainter {
  const _LineTrendPainter({
    required this.values,
    required this.yMax,
    required this.selectedIndex,
    required this.lineColor,
    required this.gridColor,
    required this.showPoints,
  });

  final List<double> values;
  final double yMax;
  final int selectedIndex;
  final Color lineColor;
  final Color gridColor;
  final bool showPoints;

  @override
  void paint(Canvas canvas, Size size) {
    const topPad = 8.0;
    const bottomPad = 6.0;
    final usableH = math.max(1.0, size.height - topPad - bottomPad);

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 0.8;
    for (final frac in const [0.0, 0.5, 1.0]) {
      final y = topPad + usableH * frac;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    if (values.isEmpty) return;

    final safeMax = yMax > 0 ? yMax : 1.0;
    final offsets = <Offset>[];
    for (var i = 0; i < values.length; i++) {
      final x = values.length == 1
          ? size.width / 2
          : (size.width * i) / (values.length - 1);
      final normalized = (values[i] / safeMax).clamp(0.0, 1.0);
      final y = topPad + usableH * (1.0 - normalized);
      offsets.add(Offset(x, y));
    }

    // 渐变面积填充
    final areaPath = Path()..moveTo(offsets.first.dx, topPad + usableH);
    for (final p in offsets) {
      areaPath.lineTo(p.dx, p.dy);
    }
    areaPath
      ..lineTo(offsets.last.dx, topPad + usableH)
      ..close();

    final areaPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          lineColor.withValues(alpha: 0.28),
          lineColor.withValues(alpha: 0.02),
        ],
      ).createShader(Rect.fromLTWH(0, topPad, size.width, usableH));
    canvas.drawPath(areaPath, areaPaint);

    // 折线主路径
    final linePath = Path()..moveTo(offsets.first.dx, offsets.first.dy);
    for (var i = 1; i < offsets.length; i++) {
      linePath.lineTo(offsets[i].dx, offsets[i].dy);
    }
    canvas.drawPath(
      linePath,
      Paint()
        ..color = lineColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // 选中指示线
    final sel = offsets[selectedIndex.clamp(0, offsets.length - 1)];
    canvas.drawLine(
      Offset(sel.dx, topPad),
      Offset(sel.dx, topPad + usableH),
      Paint()
        ..color = lineColor.withValues(alpha: 0.35)
        ..strokeWidth = 1.2,
    );

    // 数据圆点
    if (showPoints) {
      final dotFill = Paint()..color = lineColor;
      final dotStroke = Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5;
      for (var i = 0; i < offsets.length; i++) {
        if (i == selectedIndex) continue;
        canvas.drawCircle(offsets[i], 3.0, dotFill);
        canvas.drawCircle(offsets[i], 3.0, dotStroke);
      }
    }

    // 选中高亮大圆点
    canvas.drawCircle(
      sel,
      7.5,
      Paint()..color = lineColor.withValues(alpha: 0.22),
    );
    canvas.drawCircle(sel, 4.5, Paint()..color = lineColor);
    canvas.drawCircle(
      sel,
      4.5,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8,
    );
  }

  @override
  bool shouldRepaint(covariant _LineTrendPainter oldDelegate) {
    return oldDelegate.values != values ||
        oldDelegate.yMax != yMax ||
        oldDelegate.selectedIndex != selectedIndex ||
        oldDelegate.lineColor != lineColor ||
        oldDelegate.gridColor != gridColor ||
        oldDelegate.showPoints != showPoints;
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
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
