import 'package:flutter_test/flutter_test.dart';
import 'package:starfolio/core/constants/system_categories.dart';
import 'package:starfolio/core/utils/prompt_builder.dart';
import 'package:starfolio/data/models/domain_models.dart';

void main() {
  final rules = [
    CategoryRuleModel(
      id: 'cat-b',
      name: '账单票据',
      description: '包含发票、收据、支付截图',
      negativeHint: '不含商品广告图',
      priority: 2,
      colorValue: 0xFF4F46E5,
      sortOrder: 2,
      updatedAt: DateTime(2026, 12, 30),
    ),
    CategoryRuleModel(
      id: 'cat-a',
      name: '宠物日常',
      description: '猫猫狗狗等宠物照片',
      visualAnchorSummary: '橘白花纹短毛猫',
      priority: 1,
      colorValue: 0xFF7C3AED,
      sortOrder: 1,
      updatedAt: DateTime(2026, 12, 30),
    ),
  ];

  group('PromptBuilder', () {
    test('system prompt orders enabled rules by priority ascending', () {
      final prompt = PromptBuilder.buildSystemPrompt(rules);
      final idxPet = prompt.indexOf('宠物日常');
      final idxBill = prompt.indexOf('账单票据');
      expect(idxPet, greaterThan(0));
      expect(idxBill, greaterThan(idxPet));
      expect(prompt, contains('橘白花纹短毛猫'));
      expect(prompt, contains('不含商品广告图'));
    });

    test('ruleSetHash is stable regardless of input ordering', () {
      final h1 = PromptBuilder.computeRuleSetHash(rules);
      final h2 = PromptBuilder.computeRuleSetHash(rules.reversed.toList());
      expect(h1, h2);
    });

    test('parses fenced JSON and routes low confidence to uncategorized', () {
      const raw = '''
```json
{
  "category_id": "cat-a",
  "confidence": 0.58,
  "secondary_category_id": null,
  "suggested_name": "沙发上睡觉的橘猫",
  "reason": "画面模糊但疑似猫咪",
  "tags": ["猫咪", "居家"]
}
```
''';
      final parsed = PromptBuilder.parseAiClassificationJson(
        rawContent: raw,
        validEnabledCategoryIds: {'cat-a', 'cat-b'},
        confidenceThreshold: 0.65,
      );
      expect(parsed.categoryId, SystemCategories.uncategorized);
      expect(parsed.secondaryCategoryId, 'cat-a');
      expect(parsed.suggestedName, '沙发上睡觉的橘猫');
      expect(parsed.tags, ['猫咪', '居家']);
    });

    test('truncates ocr summary to 200 runes in user prompt', () {
      final longOcr = '测' * 260;
      final prompt = PromptBuilder.buildUserPromptText(
        sourceAlbum: 'Screenshots',
        hasCameraExif: false,
        aspectRatio: 0.5,
        isGif: false,
        ocrText: longOcr,
      );
      expect(prompt, contains('测' * 200));
      expect(prompt, isNot(contains('测' * 201)));
    });
  });
}
