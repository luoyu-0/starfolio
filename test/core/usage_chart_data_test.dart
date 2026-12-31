import 'package:flutter_test/flutter_test.dart';
import 'package:starfolio/core/constants/system_categories.dart';
import 'package:starfolio/core/utils/usage_chart_data.dart';
import 'package:starfolio/data/models/domain_models.dart';

void main() {
  group('UsageChartBuilder', () {
    test('formats compact numbers consistently', () {
      expect(UsageChartBuilder.formatCompactNumber(0), '0');
      expect(UsageChartBuilder.formatCompactNumber(950), '950');
      expect(UsageChartBuilder.formatCompactNumber(1250), '1.3K');
      expect(UsageChartBuilder.formatCompactNumber(1500000), '1.50M');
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
