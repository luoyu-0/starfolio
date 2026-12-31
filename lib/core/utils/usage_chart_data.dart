import '../../data/models/domain_models.dart';
import '../../data/repositories/settings_repository.dart';
import '../constants/system_categories.dart';

/// 实际模型用量条形图数据项。
class ActualUsageBarItem {
  const ActualUsageBarItem({
    required this.model,
    required this.calls,
    required this.promptTokens,
    required this.completionTokens,
    required this.estimatedCostCny,
    required this.totalRatio,
    required this.promptShare,
  });

  final String model;
  final int calls;
  final int promptTokens;
  final int completionTokens;
  final double estimatedCostCny;

  /// 相对最大模型总 Token 的比例 `[0, 1]`。
  final double totalRatio;

  /// Prompt 占该模型总 Token 的比例 `[0, 1]`。
  final double promptShare;

  int get totalTokens => promptTokens + completionTokens;
}

/// 预设模型千张成本对比条形图数据项。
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

/// 图表数据纯函数变换层（与 UI 解耦，便于单元测试）。
abstract final class UsageChartBuilder {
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

    return sorted.map((s) {
      final total = s.totalTokens;
      return ActualUsageBarItem(
        model: s.model,
        calls: s.calls,
        promptTokens: s.promptTokens,
        completionTokens: s.completionTokens,
        estimatedCostCny: s.estimatedCostCny,
        totalRatio: (total / safeMax).clamp(0.0, 1.0),
        promptShare: total > 0 ? (s.promptTokens / total).clamp(0.0, 1.0) : 0.0,
      );
    }).toList(growable: false);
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
