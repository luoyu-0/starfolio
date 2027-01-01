import '../../data/models/domain_models.dart';
import '../../data/repositories/settings_repository.dart';
import '../constants/system_categories.dart';

/// 图表展示指标视角（Tokens 或 估算费用）。
enum UsageMetric { tokens, cost }

/// 模型环形图统计维度（总消耗 / 仅输入 / 仅输出）。
enum ModelShareDimension { total, prompt, completion }

/// 实际模型用量对比数据项。
class ActualUsageBarItem {
  const ActualUsageBarItem({
    required this.model,
    required this.calls,
    required this.promptTokens,
    required this.completionTokens,
    required this.estimatedCostCny,
    required this.totalRatio,
    required this.promptShare,
    this.costRatio = 0.0,
    this.promptCostCny = 0.0,
    this.completionCostCny = 0.0,
  });

  final String model;
  final int calls;
  final int promptTokens;
  final int completionTokens;
  final double estimatedCostCny;

  /// 相对最大模型总 Token 的比例 `[0, 1]`。
  final double totalRatio;

  /// 相对最大模型费用的比例 `[0, 1]`。
  final double costRatio;

  /// Prompt 占该模型总 Token 的比例 `[0, 1]`。
  final double promptShare;

  /// 按模型单价拆分后的输入费用估算。
  final double promptCostCny;

  /// 按模型单价拆分后的输出费用估算。
  final double completionCostCny;

  int get totalTokens => promptTokens + completionTokens;

  double get promptCostShare {
    final total = promptCostCny + completionCostCny;
    if (total <= 0) return promptShare;
    return (promptCostCny / total).clamp(0.0, 1.0);
  }
}

/// 预设模型千张成本对比数据项。
class PricingComparisonBarItem {
  const PricingComparisonBarItem({
    required this.model,
    required this.inputPerMillionCny,
    required this.outputPerMillionCny,
    required this.costPer1kImagesCny,
    required this.ratio,
    required this.isPrimary,
    required this.isSecondary,
  });

  final String model;
  final double inputPerMillionCny;
  final double outputPerMillionCny;
  final double costPer1kImagesCny;
  final double ratio;
  final bool isPrimary;
  final bool isSecondary;
}

/// 环形图切片数据项。
class DonutSliceItem {
  const DonutSliceItem({
    required this.id,
    required this.label,
    required this.value,
    required this.share,
    required this.formattedValue,
    required this.detailText,
    required this.colorValue,
  });

  final String id;
  final String label;
  final double value;
  final double share;
  final String formattedValue;
  final String detailText;
  final int colorValue;
}

/// 每日消耗折线图数据点。
class DailyTrendPoint {
  const DailyTrendPoint({
    required this.dateKey,
    required this.shortLabel,
    required this.calls,
    required this.promptTokens,
    required this.completionTokens,
    required this.estimatedCostCny,
  });

  final String dateKey;
  final String shortLabel;
  final int calls;
  final int promptTokens;
  final int completionTokens;
  final double estimatedCostCny;

  int get totalTokens => promptTokens + completionTokens;

  double valueFor(UsageMetric metric) =>
      metric == UsageMetric.cost ? estimatedCostCny : totalTokens.toDouble();
}

/// 图表数据纯函数变换层（与 UI 解耦，便于单元测试）。
abstract final class UsageChartBuilder {
  /// 色盲友好多分类色板（Okabe-Ito 衍生 + 星匣视觉体系）。
  static const List<int> seriesPalette = [
    0xFF2563EB, // 星匣靛蓝
    0xFF0D9488, // 青绿
    0xFF7C3AED, // 紫罗兰
    0xFFD97706, // 琥珀
    0xFFDB2777, // 玫红
    0xFF0284C7, // 天空蓝
    0xFF16A34A, // 翠绿
  ];

  /// 大数紧凑格式化（如 `1.2K`、`3.5M`）。
  static String formatCompactNumber(int value) {
    if (value >= 1000000) {
      return '${(value / 1000000.0).toStringAsFixed(2)}M';
    }
    if (value >= 1000) {
      return '${(value / 1000.0).toStringAsFixed(1)}K';
    }
    return '$value';
  }

  /// 紧凑金额格式化（用于柱顶/折线刻度/切片标签）。
  static String formatCompactCny(double cny) {
    if (cny <= 0) return '¥0';
    if (cny >= 10) return '¥${cny.toStringAsFixed(1)}';
    if (cny >= 0.1) return '¥${cny.toStringAsFixed(2)}';
    if (cny >= 0.001) return '¥${cny.toStringAsFixed(3)}';
    return '¥${cny.toStringAsFixed(4)}';
  }

  /// 精简模型短名用于柱状图 X 轴标签，避免长 ID 在窄屏互相挤压。
  static String shortModelLabel(String model) {
    final trimmed = model.trim();
    if (trimmed.isEmpty) return '-';
    var short = trimmed;
    if (short.toLowerCase().startsWith('qwen')) {
      short = short.substring(4);
      if (short.startsWith('-')) short = short.substring(1);
    }
    // 去掉末尾日期快照（如 -2026-02-23）
    short = short.replaceFirst(RegExp(r'-\d{4}-\d{2}-\d{2}$'), '');
    if (short.length > 10) {
      return '${short.substring(0, 9)}…';
    }
    return short;
  }

  /// 合并设置页累计与数据库历史统计（同模型取较大值，防重复累加并兼容旧数据）。
  static List<ActualUsageBarItem> buildActualUsageBars({
    required Map<String, ModelUsageStat> settingsStats,
    required List<ModelUsageStat> dbStats,
  }) {
    final merged = <String, ModelUsageStat>{};
    for (final stat in settingsStats.values) {
      if (stat.totalTokens <= 0) continue;
      merged[stat.model] = stat;
    }
    for (final stat in dbStats) {
      if (stat.totalTokens <= 0) continue;
      final existing = merged[stat.model];
      if (existing == null || stat.totalTokens > existing.totalTokens) {
        merged[stat.model] = stat;
      }
    }
    if (merged.isEmpty) return const [];

    final sorted = merged.values.toList(growable: false)
      ..sort((a, b) {
        final cmp = b.totalTokens.compareTo(a.totalTokens);
        return cmp != 0 ? cmp : a.model.compareTo(b.model);
      });
    final maxTotal = sorted.first.totalTokens;
    final safeMax = maxTotal > 0 ? maxTotal : 1;

    var maxCost = 0.0;
    for (final s in sorted) {
      if (s.estimatedCostCny > maxCost) maxCost = s.estimatedCostCny;
    }
    final safeMaxCost = maxCost > 0 ? maxCost : 1.0;

    return sorted.map((s) {
      final total = s.totalTokens;
      final pricing = AppDefaults.pricingForModel(s.model);
      final rawPromptCost =
          (s.promptTokens / 1000000.0) * pricing.inputPerMillionCny;
      final rawCompletionCost =
          (s.completionTokens / 1000000.0) * pricing.outputPerMillionCny;
      final rawSum = rawPromptCost + rawCompletionCost;
      final promptCost = rawSum > 0 && s.estimatedCostCny > 0
          ? s.estimatedCostCny * (rawPromptCost / rawSum)
          : rawPromptCost;
      final completionCost = rawSum > 0 && s.estimatedCostCny > 0
          ? s.estimatedCostCny * (rawCompletionCost / rawSum)
          : rawCompletionCost;

      return ActualUsageBarItem(
        model: s.model,
        calls: s.calls,
        promptTokens: s.promptTokens,
        completionTokens: s.completionTokens,
        estimatedCostCny: s.estimatedCostCny,
        totalRatio: (total / safeMax).clamp(0.0, 1.0),
        costRatio: (s.estimatedCostCny / safeMaxCost).clamp(0.0, 1.0),
        promptShare: total > 0 ? (s.promptTokens / total).clamp(0.0, 1.0) : 0.0,
        promptCostCny: promptCost,
        completionCostCny: completionCost,
      );
    }).toList(growable: false);
  }

  /// 计算总输入 / 输出环形图切片（支持 Tokens 与 费用 双视角）。
  static List<DonutSliceItem> buildTotalIoDonutSlices({
    required List<ActualUsageBarItem> modelBars,
    required int totalPromptTokens,
    required int totalCompletionTokens,
    required double totalEstimatedCostCny,
    required UsageMetric metric,
  }) {
    if (metric == UsageMetric.tokens) {
      final total = totalPromptTokens + totalCompletionTokens;
      if (total <= 0) return const [];
      return [
        DonutSliceItem(
          id: 'prompt',
          label: '输入 (Prompt)',
          value: totalPromptTokens.toDouble(),
          share: totalPromptTokens / total,
          formattedValue: formatCompactNumber(totalPromptTokens),
          detailText: '${formatCompactNumber(totalPromptTokens)} Tokens',
          colorValue: seriesPalette[0],
        ),
        DonutSliceItem(
          id: 'completion',
          label: '输出 (Completion)',
          value: totalCompletionTokens.toDouble(),
          share: totalCompletionTokens / total,
          formattedValue: formatCompactNumber(totalCompletionTokens),
          detailText: '${formatCompactNumber(totalCompletionTokens)} Tokens',
          colorValue: seriesPalette[1],
        ),
      ];
    }

    double promptCost = 0.0;
    double completionCost = 0.0;
    for (final bar in modelBars) {
      promptCost += bar.promptCostCny;
      completionCost += bar.completionCostCny;
    }
    var costSum = promptCost + completionCost;
    if (costSum <= 0 && totalEstimatedCostCny > 0) {
      final fallbackPricing =
          AppDefaults.pricingForModel(AppDefaults.defaultPrimaryModel);
      final rawP =
          (totalPromptTokens / 1000000.0) * fallbackPricing.inputPerMillionCny;
      final rawC = (totalCompletionTokens / 1000000.0) *
          fallbackPricing.outputPerMillionCny;
      final rawTotal = rawP + rawC;
      if (rawTotal > 0) {
        promptCost = totalEstimatedCostCny * (rawP / rawTotal);
        completionCost = totalEstimatedCostCny * (rawC / rawTotal);
        costSum = promptCost + completionCost;
      }
    }
    if (costSum <= 0) return const [];

    return [
      DonutSliceItem(
        id: 'prompt',
        label: '输入费用',
        value: promptCost,
        share: promptCost / costSum,
        formattedValue: '¥${promptCost.toStringAsFixed(4)}',
        detailText:
            '¥${promptCost.toStringAsFixed(4)} · ${formatCompactNumber(totalPromptTokens)}',
        colorValue: seriesPalette[0],
      ),
      DonutSliceItem(
        id: 'completion',
        label: '输出费用',
        value: completionCost,
        share: completionCost / costSum,
        formattedValue: '¥${completionCost.toStringAsFixed(4)}',
        detailText:
            '¥${completionCost.toStringAsFixed(4)} · ${formatCompactNumber(totalCompletionTokens)}',
        colorValue: seriesPalette[1],
      ),
    ];
  }

  /// 计算各模型消耗占比环形图切片（支持 Tokens / 费用 × 总计 / 仅输入 / 仅输出）。
  static List<DonutSliceItem> buildModelShareDonutSlices({
    required List<ActualUsageBarItem> modelBars,
    required UsageMetric metric,
    required ModelShareDimension dimension,
  }) {
    if (modelBars.isEmpty) return const [];

    final entries = <({
      ActualUsageBarItem bar,
      double value,
      String formatted,
      String detail,
    })>[];

    for (final bar in modelBars) {
      late final double val;
      late final String formatted;
      late final String detail;
      if (metric == UsageMetric.cost) {
        val = switch (dimension) {
          ModelShareDimension.total => bar.estimatedCostCny,
          ModelShareDimension.prompt => bar.promptCostCny,
          ModelShareDimension.completion => bar.completionCostCny,
        };
        formatted = '¥${val.toStringAsFixed(4)}';
        detail = '¥${val.toStringAsFixed(4)} · ${bar.calls}次';
      } else {
        final tok = switch (dimension) {
          ModelShareDimension.total => bar.totalTokens,
          ModelShareDimension.prompt => bar.promptTokens,
          ModelShareDimension.completion => bar.completionTokens,
        };
        val = tok.toDouble();
        formatted = formatCompactNumber(tok);
        detail = '${formatCompactNumber(tok)} · ${bar.calls}次';
      }
      if (val > 0) {
        entries.add((
          bar: bar,
          value: val,
          formatted: formatted,
          detail: detail,
        ));
      }
    }
    if (entries.isEmpty) return const [];

    entries.sort((a, b) => b.value.compareTo(a.value));
    final sum = entries.fold<double>(0.0, (acc, e) => acc + e.value);
    if (sum <= 0) return const [];

    return [
      for (var i = 0; i < entries.length; i++)
        DonutSliceItem(
          id: entries[i].bar.model,
          label: entries[i].bar.model,
          value: entries[i].value,
          share: entries[i].value / sum,
          formattedValue: entries[i].formatted,
          detailText: entries[i].detail,
          colorValue: seriesPalette[i % seriesPalette.length],
        ),
    ];
  }

  /// 计算各业务渠道消耗占比环形图切片（兼容升级前仅记录总量的历史数据）。
  static List<DonutSliceItem> buildChannelShareDonutSlices({
    required Map<String, ChannelUsageStat> channelStats,
    required List<ActualUsageBarItem> modelBars,
    required UsageMetric metric,
  }) {
    final merged = <String, ChannelUsageStat>{};
    for (final stat in channelStats.values) {
      if (stat.totalTokens <= 0 && stat.estimatedCostCny <= 0) continue;
      merged[stat.channel] = stat;
    }

    // 若升级前已有历史分类消耗但尚未开启分渠道记录，将历史差额归入「历史分类累计」防止页面空白。
    final modelTotalTokens =
        modelBars.fold<int>(0, (acc, e) => acc + e.totalTokens);
    final modelTotalPrompt =
        modelBars.fold<int>(0, (acc, e) => acc + e.promptTokens);
    final modelTotalCompletion =
        modelBars.fold<int>(0, (acc, e) => acc + e.completionTokens);
    final modelTotalCost =
        modelBars.fold<double>(0.0, (acc, e) => acc + e.estimatedCostCny);
    final modelTotalCalls = modelBars.fold<int>(0, (acc, e) => acc + e.calls);

    final channelTotalTokens =
        merged.values.fold<int>(0, (acc, e) => acc + e.totalTokens);
    final channelTotalPrompt =
        merged.values.fold<int>(0, (acc, e) => acc + e.promptTokens);
    final channelTotalCompletion =
        merged.values.fold<int>(0, (acc, e) => acc + e.completionTokens);
    final channelTotalCost =
        merged.values.fold<double>(0.0, (acc, e) => acc + e.estimatedCostCny);
    final channelTotalCalls =
        merged.values.fold<int>(0, (acc, e) => acc + e.calls);

    final missingTokens = modelTotalTokens - channelTotalTokens;
    final missingCost = modelTotalCost - channelTotalCost;
    if (missingTokens > 50 || missingCost > 0.0001) {
      final histPrompt =
          (modelTotalPrompt - channelTotalPrompt).clamp(0, modelTotalPrompt);
      final histCompletion = (modelTotalCompletion - channelTotalCompletion)
          .clamp(0, modelTotalCompletion);
      final histCalls = (modelTotalCalls - channelTotalCalls)
          .clamp(1, modelTotalCalls > 0 ? modelTotalCalls : 1);
      merged[UsageChannel.historical] = ChannelUsageStat(
        channel: UsageChannel.historical,
        calls: histCalls,
        promptTokens: histPrompt,
        completionTokens: histCompletion,
        estimatedCostCny: missingCost > 0 ? missingCost : 0.0,
      );
    }

    if (merged.isEmpty) return const [];

    final list = merged.values.toList(growable: false)
      ..sort((a, b) {
        final va = metric == UsageMetric.cost
            ? a.estimatedCostCny
            : a.totalTokens.toDouble();
        final vb = metric == UsageMetric.cost
            ? b.estimatedCostCny
            : b.totalTokens.toDouble();
        return vb.compareTo(va);
      });

    final sum = list.fold<double>(
      0.0,
      (acc, e) =>
          acc +
          (metric == UsageMetric.cost
              ? e.estimatedCostCny
              : e.totalTokens.toDouble()),
    );
    if (sum <= 0) return const [];

    const channelColorMap = <String, int>{
      UsageChannel.primary: 0xFF2563EB,
      UsageChannel.verify: 0xFF7C3AED,
      UsageChannel.characterExtract: 0xFF0D9488,
      UsageChannel.dryRun: 0xFFD97706,
      UsageChannel.anchorExtract: 0xFFDB2777,
      UsageChannel.background: 0xFF0284C7,
      UsageChannel.historical: 0xFF64748B,
    };

    return [
      for (var i = 0; i < list.length; i++)
        () {
          final item = list[i];
          final value = metric == UsageMetric.cost
              ? item.estimatedCostCny
              : item.totalTokens.toDouble();
          return DonutSliceItem(
            id: item.channel,
            label: UsageChannel.label(item.channel),
            value: value,
            share: value / sum,
            formattedValue: metric == UsageMetric.cost
                ? '¥${item.estimatedCostCny.toStringAsFixed(4)}'
                : formatCompactNumber(item.totalTokens),
            detailText: metric == UsageMetric.cost
                ? '¥${item.estimatedCostCny.toStringAsFixed(4)} · ${item.calls}次'
                : '${formatCompactNumber(item.totalTokens)} · ${item.calls}次',
            colorValue: channelColorMap[item.channel] ??
                seriesPalette[i % seriesPalette.length],
          );
        }(),
    ];
  }

  /// 合并设置与数据库按日消耗，补齐连续 `days` 天序列供折线图绘制。
  static List<DailyTrendPoint> buildDailyTrendPoints({
    required Map<String, DailyUsageStat> settingsDaily,
    required List<DailyUsageStat> dbDaily,
    int days = 7,
    DateTime? now,
  }) {
    final safeDays = days.clamp(2, 90);
    final merged = <String, DailyUsageStat>{};
    for (final stat in settingsDaily.values) {
      if (stat.totalTokens <= 0 && stat.estimatedCostCny <= 0) continue;
      merged[stat.dateKey] = stat;
    }
    for (final stat in dbDaily) {
      if (stat.totalTokens <= 0 && stat.estimatedCostCny <= 0) continue;
      final existing = merged[stat.dateKey];
      if (existing == null || stat.totalTokens > existing.totalTokens) {
        merged[stat.dateKey] = stat;
      }
    }

    final anchor = (now ?? DateTime.now()).toLocal();
    final today = DateTime(anchor.year, anchor.month, anchor.day);
    final points = <DailyTrendPoint>[];
    for (var offset = safeDays - 1; offset >= 0; offset--) {
      final day = today.subtract(Duration(days: offset));
      final key = AppSettings.formatDateKey(day);
      final stat = merged[key];
      points.add(
        DailyTrendPoint(
          dateKey: key,
          shortLabel: '${day.month}/${day.day}',
          calls: stat?.calls ?? 0,
          promptTokens: stat?.promptTokens ?? 0,
          completionTokens: stat?.completionTokens ?? 0,
          estimatedCostCny: stat?.estimatedCostCny ?? 0.0,
        ),
      );
    }
    return points;
  }

  /// 计算百炼预设模型每 1,000 张图片（按默认单图估算 Token 口径）费用对比，升序排列。
  static List<PricingComparisonBarItem> buildPricingComparisonBars({
    required String primaryModel,
    required String secondaryModel,
  }) {
    final items = AppDefaults.presetModelIds.map((modelId) {
      final pricing = AppDefaults.pricingForModel(modelId);
      final costPer1k = AppSettings.estimateBatchCostCny(1000, model: modelId);
      return (
        model: modelId,
        pricing: pricing,
        costPer1k: costPer1k,
      );
    }).toList(growable: false)
      ..sort((a, b) => a.costPer1k.compareTo(b.costPer1k));

    final maxCost = items.isNotEmpty ? items.last.costPer1k : 1.0;
    final safeMax = maxCost > 0 ? maxCost : 1.0;

    return items.map((e) {
      return PricingComparisonBarItem(
        model: e.model,
        inputPerMillionCny: e.pricing.inputPerMillionCny,
        outputPerMillionCny: e.pricing.outputPerMillionCny,
        costPer1kImagesCny: e.costPer1k,
        ratio: (e.costPer1k / safeMax).clamp(0.0, 1.0),
        isPrimary: e.model == primaryModel.trim(),
        isSecondary: e.model == secondaryModel.trim(),
      );
    }).toList(growable: false);
  }
}
