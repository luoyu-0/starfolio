import 'package:flutter_test/flutter_test.dart';
import 'package:starfolio/core/constants/system_categories.dart';
import 'package:starfolio/core/utils/usage_chart_data.dart';
import 'package:starfolio/data/models/domain_models.dart';

void main() {
  group('UsageChartBuilder', () {
    test('formats compact numbers and currency consistently', () {
      expect(UsageChartBuilder.formatCompactNumber(0), '0');
      expect(UsageChartBuilder.formatCompactNumber(950), '950');
      expect(UsageChartBuilder.formatCompactNumber(1250), '1.3K');
      expect(UsageChartBuilder.formatCompactNumber(1500000), '1.50M');

      expect(UsageChartBuilder.formatCompactCny(0), '¥0');
      expect(UsageChartBuilder.formatCompactCny(12.34), '¥12.3');
      expect(UsageChartBuilder.formatCompactCny(0.376), '¥0.38');
      expect(UsageChartBuilder.formatCompactCny(0.0078), '¥0.008');
      expect(UsageChartBuilder.formatCompactCny(0.0004), '¥0.0004');
    });

    test('shortens model labels cleanly', () {
      expect(UsageChartBuilder.shortModelLabel('qwen3.5-flash'), '3.5-flash');
      expect(UsageChartBuilder.shortModelLabel('qwen3-vl-plus'), '3-vl-plus');
      expect(
        UsageChartBuilder.shortModelLabel('qwen3.5-flash-2026-02-23'),
        '3.5-flash',
      );
      expect(UsageChartBuilder.shortModelLabel('qwen4-max'), '4-max');
    });

    test('returns empty list when both sources are empty or zero', () {
      final result = UsageChartBuilder.buildActualUsageBars(
        settingsStats: const {
          'qwen3.8-flash': ModelUsageStat(
            model: 'qwen3.8-flash',
            calls: 0,
            promptTokens: 0,
            completionTokens: 0,
            estimatedCostCny: 0,
          ),
        },
        dbStats: const [],
      );
      expect(result, isEmpty);
    });

    test('merges settings and db stats taking larger total per model sorted desc',
        () {
      final bars = UsageChartBuilder.buildActualUsageBars(
        settingsStats: const {
          'qwen3.8-flash': ModelUsageStat(
            model: 'qwen3.8-flash',
            calls: 10,
            promptTokens: 8000,
            completionTokens: 2000,
            estimatedCostCny: 0.0118,
          ),
          'qwen3.5-flash': ModelUsageStat(
            model: 'qwen3.5-flash',
            calls: 2,
            promptTokens: 1000,
            completionTokens: 200,
            estimatedCostCny: 0.0006,
          ),
        },
        dbStats: const [
          ModelUsageStat(
            model: 'qwen3.5-flash',
            calls: 20,
            promptTokens: 18000,
            completionTokens: 2000,
            estimatedCostCny: 0.0076,
          ),
        ],
      );

      expect(bars.length, 2);
      expect(bars.first.model, 'qwen3.5-flash');
      expect(bars.first.totalTokens, 20000);
      expect(bars.first.totalRatio, closeTo(1.0, 1e-6));
      expect(bars.first.promptShare, closeTo(0.9, 1e-6));
      expect(bars.last.model, 'qwen3.8-flash');
      expect(bars.last.totalRatio, closeTo(0.5, 1e-6));
      expect(bars.last.costRatio, closeTo(1.0, 1e-6));
      expect(bars.first.promptCostCny + bars.first.completionCostCny,
          closeTo(0.0076, 1e-6));
    });

    test('builds total I/O and model share donut slices for tokens and cost',
        () {
      final bars = UsageChartBuilder.buildActualUsageBars(
        settingsStats: const {
          'qwen3.5-flash': ModelUsageStat(
            model: 'qwen3.5-flash',
            calls: 10,
            promptTokens: 10000,
            completionTokens: 2000,
            estimatedCostCny: 0.006,
          ),
          'qwen3.8-flash': ModelUsageStat(
            model: 'qwen3.8-flash',
            calls: 5,
            promptTokens: 5000,
            completionTokens: 1000,
            estimatedCostCny: 0.0067,
          ),
        },
        dbStats: const [],
      );

      final ioTok = UsageChartBuilder.buildTotalIoDonutSlices(
        modelBars: bars,
        totalPromptTokens: 15000,
        totalCompletionTokens: 3000,
        totalEstimatedCostCny: 0.0127,
        metric: UsageMetric.tokens,
      );
      expect(ioTok.length, 2);
      expect(ioTok.first.share, closeTo(15000 / 18000, 1e-6));
      expect(ioTok.last.share, closeTo(3000 / 18000, 1e-6));

      final ioCost = UsageChartBuilder.buildTotalIoDonutSlices(
        modelBars: bars,
        totalPromptTokens: 15000,
        totalCompletionTokens: 3000,
        totalEstimatedCostCny: 0.0127,
        metric: UsageMetric.cost,
      );
      expect(ioCost.length, 2);
      expect(ioCost.first.share + ioCost.last.share, closeTo(1.0, 1e-6));

      final modelPromptTok = UsageChartBuilder.buildModelShareDonutSlices(
        modelBars: bars,
        metric: UsageMetric.tokens,
        dimension: ModelShareDimension.prompt,
      );
      expect(modelPromptTok.first.id, 'qwen3.5-flash');
      expect(modelPromptTok.first.share, closeTo(10000 / 15000, 1e-6));

      final modelTotalCost = UsageChartBuilder.buildModelShareDonutSlices(
        modelBars: bars,
        metric: UsageMetric.cost,
        dimension: ModelShareDimension.total,
      );
      expect(modelTotalCost.first.id, 'qwen3.8-flash');
      expect(
        modelTotalCost.first.share + modelTotalCost.last.share,
        closeTo(1.0, 1e-6),
      );
    });

    test('builds channel share donut slices with historical backfill', () {
      final bars = UsageChartBuilder.buildActualUsageBars(
        settingsStats: const {
          'qwen3.5-flash': ModelUsageStat(
            model: 'qwen3.5-flash',
            calls: 20,
            promptTokens: 10000,
            completionTokens: 2000,
            estimatedCostCny: 0.006,
          ),
        },
        dbStats: const [],
      );

      final slices = UsageChartBuilder.buildChannelShareDonutSlices(
        channelStats: const {
          UsageChannel.primary: ChannelUsageStat(
            channel: UsageChannel.primary,
            calls: 4,
            promptTokens: 2000,
            completionTokens: 400,
            estimatedCostCny: 0.0012,
          ),
          UsageChannel.characterExtract: ChannelUsageStat(
            channel: UsageChannel.characterExtract,
            calls: 1,
            promptTokens: 1000,
            completionTokens: 200,
            estimatedCostCny: 0.0006,
          ),
        },
        modelBars: bars,
        metric: UsageMetric.cost,
      );

      expect(slices.any((s) => s.id == UsageChannel.primary), isTrue);
      expect(slices.any((s) => s.id == UsageChannel.characterExtract), isTrue);
      expect(slices.any((s) => s.id == UsageChannel.historical), isTrue);
      final totalShare = slices.fold<double>(0.0, (a, b) => a + b.share);
      expect(totalShare, closeTo(1.0, 1e-6));
    });

    test('builds contiguous daily trend points filling missing days with zero',
        () {
      final anchor = DateTime(2027, 1, 1);
      final points = UsageChartBuilder.buildDailyTrendPoints(
        settingsDaily: const {
          '2026-12-30': DailyUsageStat(
            dateKey: '2026-12-30',
            calls: 3,
            promptTokens: 3000,
            completionTokens: 300,
            estimatedCostCny: 0.0012,
          ),
          '2027-01-01': DailyUsageStat(
            dateKey: '2027-01-01',
            calls: 5,
            promptTokens: 5000,
            completionTokens: 500,
            estimatedCostCny: 0.0020,
          ),
        },
        dbDaily: const [
          DailyUsageStat(
            dateKey: '2026-12-30',
            calls: 8,
            promptTokens: 8000,
            completionTokens: 800,
            estimatedCostCny: 0.0032,
          ),
        ],
        days: 7,
        now: anchor,
      );

      expect(points.length, 7);
      expect(points.first.dateKey, '2026-12-26');
      expect(points.last.dateKey, '2027-01-01');
      final dec30 = points.firstWhere((p) => p.dateKey == '2026-12-30');
      expect(dec30.totalTokens, 8800);
      final dec31 = points.firstWhere((p) => p.dateKey == '2026-12-31');
      expect(dec31.totalTokens, 0);
      expect(dec31.estimatedCostCny, 0.0);
    });

    test('builds pricing comparison bars for all presets sorted ascending', () {
      final bars = UsageChartBuilder.buildPricingComparisonBars(
        primaryModel: 'qwen3.8-flash',
        secondaryModel: 'qwen3.7-plus',
      );
      expect(bars.length, AppDefaults.presetModelIds.length);
      expect(bars.first.model, 'qwen3.5-flash');
      expect(bars.last.model, 'qwen4-max');
      expect(bars.last.ratio, closeTo(1.0, 1e-6));
      expect(bars.any((b) => b.isPrimary && b.model == 'qwen3.8-flash'), isTrue);
      expect(
        bars.any((b) => b.isSecondary && b.model == 'qwen3.7-plus'),
        isTrue,
      );
    });
  });
}
