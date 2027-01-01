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

    test('system prompt calibrates confidence with reason before confidence',
        () {
      final withRef = [
        rules.last.copyWith(referenceImages: const ['/tmp/ref1.jpg']),
        rules.first,
      ];
      final prompt = PromptBuilder.buildSystemPrompt(withRef);
      expect(prompt, contains('严禁习惯性一律输出 0.95'));
      expect(prompt, contains('角色名'));
      expect(prompt, contains('含参考样图=是'));
      final schemaIdx = prompt.indexOf('"reason":"一句话说明归类依据与潜在歧义"');
      final confIdx = prompt.indexOf('"confidence":0.78');
      expect(schemaIdx, greaterThan(0));
      expect(confIdx, greaterThan(schemaIdx));
    });

    test('extractMeaningfulFileNameHint filters noise names and keeps clues',
        () {
      expect(PromptBuilder.extractMeaningfulFileNameHint('IMG_20261231_123456.jpg'), '');
      expect(PromptBuilder.extractMeaningfulFileNameHint('Screenshot_2026-12-31.png'), '');
      expect(PromptBuilder.extractMeaningfulFileNameHint('mmexport1798716671106.jpg'), '');
      expect(PromptBuilder.extractMeaningfulFileNameHint('550e8400-e29b-41d4-a716-446655440000.png'), '');
      expect(PromptBuilder.extractMeaningfulFileNameHint('1234567890.jpg'), '');
      expect(PromptBuilder.extractMeaningfulFileNameHint('QQ图片20261231.jpg'), '');
      expect(PromptBuilder.extractMeaningfulFileNameHint('bili_poster-1798709715865.png'), '');
      expect(PromptBuilder.extractMeaningfulFileNameHint('xhs_123456.jpg'), '');
      expect(PromptBuilder.extractMeaningfulFileNameHint('weibo_987654.png'), '');
      expect(PromptBuilder.extractMeaningfulFileNameHint('bili_日奈壁纸.png'), 'bili_日奈壁纸');
      expect(PromptBuilder.extractMeaningfulFileNameHint('ba_hina_camera.png'), 'ba_hina_camera');
      expect(PromptBuilder.extractMeaningfulFileNameHint('绝区零_千夏_哭泣.jpg'), '绝区零_千夏_哭泣');
      final prompt = PromptBuilder.buildUserPromptText(
        sourceAlbum: 'Download',
        hasCameraExif: false,
        aspectRatio: 1.0,
        isGif: false,
        ocrText: '',
        fileName: '绝区零_千夏_哭泣.jpg',
      );
      expect(prompt, contains('file_name_hint: 绝区零_千夏_哭泣'));
    });

    test('planReferenceVerification covers strict hit, recall, and OCR skip',
        () {
      final refRule = CategoryRuleModel(
        id: 'ai-avatar',
        name: 'AI形象',
        description: '专属猫娘形象',
        priority: 1,
        referenceImages: const ['/tmp/gemini_cat.jpg'],
        colorValue: 0xFF7C3AED,
        sortOrder: 1,
        updatedAt: DateTime(2026, 12, 31),
      );
      final animeRule = CategoryRuleModel(
        id: 'anime',
        name: '二次元图片',
        description: '动漫与游戏插画',
        priority: 2,
        colorValue: 0xFF3B5BFF,
        sortOrder: 2,
        updatedAt: DateTime(2026, 12, 31),
      );
      final allRules = [refRule, animeRule];

      // 防误闯：默认上限 0.90 下，命中带样图分类且 0.95 跳过复判
      final strictSkipped = PromptBuilder.planReferenceVerification(
        parsed: const ParsedAiClassification(
          categoryId: 'ai-avatar',
          confidence: 0.95,
          suggestedName: '久留美',
          reason: '二次元少女',
          tags: [],
        ),
        enabledRules: allRules,
        ocrCompactLength: 10,
      );
      expect(strictSkipped.shouldVerify, isFalse);
      expect(strictSkipped.reason, 'confidence_above_verify_cap');

      // 防误闯：设为强制全核验（maxVerifyConfidence: 1.0）时，哪怕 0.95 也强制复核
      final strict = PromptBuilder.planReferenceVerification(
        parsed: const ParsedAiClassification(
          categoryId: 'ai-avatar',
          confidence: 0.95,
          suggestedName: '久留美',
          reason: '二次元少女',
          tags: [],
        ),
        enabledRules: allRules,
        ocrCompactLength: 10,
        maxVerifyConfidence: 1.0,
      );
      expect(strict.shouldVerify, isTrue);
      expect(strict.reason, 'strict_ref_hit');
      expect(strict.candidateIds, ['ai-avatar']);

      // 防漏网：低优先级通用大类且 OCR 较少，即使自报 0.98 仍强制召回前序参考样图类
      final recall = PromptBuilder.planReferenceVerification(
        parsed: const ParsedAiClassification(
          categoryId: 'anime',
          confidence: 0.98,
          suggestedName: '古风紫发猫耳娘',
          reason: '古风插画',
          tags: [],
        ),
        enabledRules: allRules,
        ocrCompactLength: 0,
      );
      expect(recall.shouldVerify, isTrue);
      expect(recall.reason, 'higher_priority_ref_recall');
      expect(recall.candidateIds, ['ai-avatar']);

      // 高密度文字图跳过防漏网复核
      final denseSkip = PromptBuilder.planReferenceVerification(
        parsed: const ParsedAiClassification(
          categoryId: 'anime',
          confidence: 0.82,
          suggestedName: '长图文字',
          reason: '含大量文字',
          tags: [],
        ),
        enabledRules: allRules,
        ocrCompactLength: 120,
      );
      expect(denseSkip.shouldVerify, isFalse);

      // 无参考样图时不触发
      final noRef = PromptBuilder.planReferenceVerification(
        parsed: const ParsedAiClassification(
          categoryId: 'anime',
          confidence: 0.6,
          suggestedName: '插画',
          reason: '一般',
          tags: [],
        ),
        enabledRules: [animeRule],
        ocrCompactLength: 0,
      );
      expect(noRef.shouldVerify, isFalse);

      // 次选命中参考样图分类时触发 secondary_ref_recall
      final secondaryRecall = PromptBuilder.planReferenceVerification(
        parsed: const ParsedAiClassification(
          categoryId: 'anime',
          secondaryCategoryId: 'ai-avatar',
          confidence: 0.72,
          suggestedName: '猫耳角色',
          reason: '跨类相似',
          tags: [],
        ),
        enabledRules: allRules,
        ocrCompactLength: 120,
      );
      expect(secondaryRecall.shouldVerify, isTrue);
      expect(secondaryRecall.reason, 'secondary_ref_recall');
      expect(secondaryRecall.candidateIds, ['ai-avatar']);
    });

    test('buildSystemPrompt emits short IDs and parser resolves alias/priority/name/UUID',
        () {
      final prompt = PromptBuilder.buildSystemPrompt(rules);
      // rules 中 cat-a(priority=1), cat-b(priority=2)
      expect(prompt, contains('id="r1"'));
      expect(prompt, contains('id="r2"'));
      expect(prompt, isNot(contains('id="cat-a"')));

      final validIds = {'cat-a', 'cat-b'};

      final byAlias = PromptBuilder.parseAiClassificationJson(
        rawContent: '{"category_id":"r2","reason":"票据","confidence":0.9,"secondary_category_id":"r1"}',
        validEnabledCategoryIds: validIds,
        confidenceThreshold: 0.65,
        enabledRules: rules,
      );
      expect(byAlias.categoryId, 'cat-b');
      expect(byAlias.secondaryCategoryId, 'cat-a');

      final byPriorityNum = PromptBuilder.parseAiClassificationJson(
        rawContent: '{"category_id":"2","reason":"票据","confidence":0.9}',
        validEnabledCategoryIds: validIds,
        confidenceThreshold: 0.65,
        enabledRules: rules,
      );
      expect(byPriorityNum.categoryId, 'cat-b');

      final byName = PromptBuilder.parseAiClassificationJson(
        rawContent: '{"category_id":"账单票据","reason":"票据","confidence":0.9}',
        validEnabledCategoryIds: validIds,
        confidenceThreshold: 0.65,
        enabledRules: rules,
      );
      expect(byName.categoryId, 'cat-b');

      final byUuid = PromptBuilder.parseAiClassificationJson(
        rawContent: '{"category_id":"cat-b","reason":"票据","confidence":0.9}',
        validEnabledCategoryIds: validIds,
        confidenceThreshold: 0.65,
        enabledRules: rules,
      );
      expect(byUuid.categoryId, 'cat-b');
    });

    test('planReferenceVerification respects maxVerifyConfidence cap', () {
      final refRule = CategoryRuleModel(
        id: 'ai-avatar',
        name: 'AI形象',
        description: '专属猫娘形象',
        priority: 1,
        referenceImages: const ['/tmp/gemini_cat.jpg'],
        colorValue: 0xFF7C3AED,
        sortOrder: 1,
        updatedAt: DateTime(2026, 12, 31),
      );
      const highConf = ParsedAiClassification(
        categoryId: 'ai-avatar',
        confidence: 0.92,
        suggestedName: 'Gemini猫娘',
        reason: '特征完全一致',
        tags: [],
      );

      // 默认上限 0.90：0.92 跳过复判
      final skipped = PromptBuilder.planReferenceVerification(
        parsed: highConf,
        enabledRules: [refRule],
        ocrCompactLength: 0,
      );
      expect(skipped.shouldVerify, isFalse);
      expect(skipped.reason, 'confidence_above_verify_cap');

      // 调低到 0.95：0.92 触发复判
      final triggered = PromptBuilder.planReferenceVerification(
        parsed: highConf,
        enabledRules: [refRule],
        ocrCompactLength: 0,
        maxVerifyConfidence: 0.95,
      );
      expect(triggered.shouldVerify, isTrue);
      expect(triggered.reason, 'strict_ref_hit');

      // 设为 1.00：强制全核验
      final forced = PromptBuilder.planReferenceVerification(
        parsed: const ParsedAiClassification(
          categoryId: 'ai-avatar',
          confidence: 1.0,
          suggestedName: 'Gemini猫娘',
          reason: '满分',
          tags: [],
        ),
        enabledRules: [refRule],
        ocrCompactLength: 0,
        maxVerifyConfidence: 1.0,
      );
      expect(forced.shouldVerify, isTrue);
    });

    test('buildSystemPrompt injects characterGlossary with low clothing weight',
        () {
      final glossary = [
        CharacterProfile(
          id: 'ch-1',
          name: '空崎日奈',
          work: '蔚蓝档案',
          traits: '白发紫瞳、黑色小角、光环',
          updatedAt: DateTime(2026, 12, 31),
        ),
        CharacterProfile(
          id: 'ch-2',
          name: '神秘OC',
          work: '未知',
          traits: '蓝紫渐变长发、异色瞳',
          updatedAt: DateTime(2026, 12, 31),
        ),
      ];
      final hWithout = PromptBuilder.computeRuleSetHash(rules);
      final hWith = PromptBuilder.computeRuleSetHash(
        rules,
        characterGlossary: glossary,
      );
      expect(hWith, isNot(hWithout));

      final prompt = PromptBuilder.buildSystemPrompt(
        rules,
        characterGlossary: glossary,
      );
      expect(prompt, contains('常驻角色参考词典'));
      expect(prompt, contains('二创与多形态容错'));
      expect(prompt, contains('反装饰字劫持原则'));
      expect(prompt, contains('角色="空崎日奈" | 作品="蔚蓝档案" | 核心强骨架="白发紫瞳、黑色小角、光环"'));
      expect(prompt, contains('角色="神秘OC" | 核心强骨架="蓝紫渐变长发、异色瞳"'));
      expect(prompt, isNot(contains('作品="未知"')));

      // 优先归属分类绑定会影响 ruleSetHash 并在 System Prompt 输出
      final boundGlossary = [
        CharacterProfile(
          id: 'ch-3',
          name: 'Gemini猫娘',
          work: '未知',
          traits: '蓝紫渐变长发、异色瞳、猫耳',
          preferredCategoryId: 'cat-a',
          updatedAt: DateTime(2027, 1, 1),
        ),
      ];
      final hBound = PromptBuilder.computeRuleSetHash(
        rules,
        characterGlossary: boundGlossary,
      );
      expect(hBound, isNot(hWith));
      final boundPrompt = PromptBuilder.buildSystemPrompt(
        rules,
        characterGlossary: boundGlossary,
      );
      expect(boundPrompt, contains('优先归属分类="r1（宠物日常）"'));
    });

    test('parseAiClassificationJson applies exclusive confidence calibration',
        () {
      const overlapRaw = '''
{
  "category_id": "cat-a",
  "reason": "与前置规则画风相近",
  "confidence": 0.96,
  "has_rule_overlap": true,
  "runner_up_confidence": 0.55,
  "secondary_category_id": "cat-b",
  "suggested_name": "重叠测试图",
  "tags": ["测试"]
}
''';
      final parsedOverlap = PromptBuilder.parseAiClassificationJson(
        rawContent: overlapRaw,
        validEnabledCategoryIds: {'cat-a', 'cat-b'},
        confidenceThreshold: 0.65,
      );
      expect(parsedOverlap.confidence, closeTo(0.70, 0.01));

      const secondaryOnlyRaw = '''
{
  "category_id": "cat-a",
  "reason": "存在次选",
  "confidence": 0.98,
  "secondary_category_id": "cat-b",
  "suggested_name": "次选测试图",
  "tags": ["测试"]
}
''';
      final parsedSecondary = PromptBuilder.parseAiClassificationJson(
        rawContent: secondaryOnlyRaw,
        validEnabledCategoryIds: {'cat-a', 'cat-b'},
        confidenceThreshold: 0.65,
      );
      expect(parsedSecondary.confidence, lessThanOrEqualTo(0.78));

      // 主选为高优先级特化类（priority=1）、次选为低优先级通用大类（priority=2）：
      // 不应被排他校准公式（1 - 0.55 * 0.85 = 0.53）误杀回待归类。
      final aiRule = CategoryRuleModel(
        id: 'ai-avatar',
        name: 'AI形象',
        description: 'AI 拟人化角色',
        priority: 1,
        colorValue: 0xFF7C3AED,
        sortOrder: 1,
        updatedAt: DateTime(2027, 1, 2),
      );
      final animeRule = CategoryRuleModel(
        id: 'anime',
        name: '二次元图片',
        description: '动漫插画',
        priority: 2,
        colorValue: 0xFF3B5BFF,
        sortOrder: 2,
        updatedAt: DateTime(2027, 1, 2),
      );
      const priorityWinRaw = '''
{
  "category_id": "ai-avatar",
  "reason": "命中GPT龙娘核心强骨架，排除装饰字AURELIS",
  "confidence": 0.90,
  "has_rule_overlap": true,
  "runner_up_confidence": 0.85,
  "secondary_category_id": "anime",
  "suggested_name": "GPT龙娘",
  "tags": ["GPT龙娘", "AI形象"]
}
''';
      final parsedPriorityWin = PromptBuilder.parseAiClassificationJson(
        rawContent: priorityWinRaw,
        validEnabledCategoryIds: {'ai-avatar', 'anime'},
        confidenceThreshold: 0.65,
        enabledRules: [aiRule, animeRule],
      );
      expect(parsedPriorityWin.categoryId, 'ai-avatar');
      expect(parsedPriorityWin.confidence, greaterThanOrEqualTo(0.85));

      // 反向场景：主选低优先级大类、次选高优先级特化类 -> 温和压低至 0.68~0.78 供复判，不误杀回待归类。
      const reverseOverlapRaw = '''
{
  "category_id": "anime",
  "reason": "二次元画风但疑似AI角色",
  "confidence": 0.95,
  "has_rule_overlap": true,
  "runner_up_confidence": 0.85,
  "secondary_category_id": "ai-avatar",
  "suggested_name": "龙角少女",
  "tags": ["二次元"]
}
''';
      final parsedReverse = PromptBuilder.parseAiClassificationJson(
        rawContent: reverseOverlapRaw,
        validEnabledCategoryIds: {'ai-avatar', 'anime'},
        confidenceThreshold: 0.65,
        enabledRules: [aiRule, animeRule],
      );
      expect(parsedReverse.categoryId, 'anime');
      expect(parsedReverse.confidence, closeTo(0.68, 0.01));
    });

    test('parseAiClassificationJson preserves detailed reason up to maxReasonRunes',
        () {
      final detailedReason =
          '画面为二次元风格插画，角色名为AURELIS。经与参考样图逐项核对：1.发色瞳色不符；2.标志特征不符；3.角形差异。${'补充对比说明' * 35}';
      expect(detailedReason.runes.length, greaterThan(160));
      expect(detailedReason.runes.length, lessThan(PromptBuilder.maxReasonRunes));

      final parsedDetailed = PromptBuilder.parseAiClassificationJson(
        rawContent:
            '{"category_id":"cat-a","reason":"$detailedReason","confidence":0.8,"suggested_name":"测试","tags":["测试"]}',
        validEnabledCategoryIds: {'cat-a', 'cat-b'},
        confidenceThreshold: 0.65,
      );
      expect(parsedDetailed.reason, detailedReason);

      final overlyLongReason = '长' * (PromptBuilder.maxReasonRunes + 80);
      final parsedTruncated = PromptBuilder.parseAiClassificationJson(
        rawContent:
            '{"category_id":"cat-a","reason":"$overlyLongReason","confidence":0.8,"suggested_name":"测试","tags":["测试"]}',
        validEnabledCategoryIds: {'cat-a', 'cat-b'},
        confidenceThreshold: 0.65,
      );
      expect(
        parsedTruncated.reason.runes.length,
        PromptBuilder.maxReasonRunes,
      );
    });

    test('isLikelyDecorativeOcr downgrades short Latin text and keeps real OCR',
        () {
      expect(PromptBuilder.isLikelyDecorativeOcr('Aurelis'), isTrue);
      expect(PromptBuilder.isLikelyDecorativeOcr('ART BY KAMI'), isTrue);
      expect(PromptBuilder.isLikelyDecorativeOcr('@pixiv_artist'), isTrue);
      expect(PromptBuilder.isLikelyDecorativeOcr('久留美祝你新年快乐'), isFalse);
      expect(PromptBuilder.isLikelyDecorativeOcr('Total \$19.90 Invoice'), isFalse);
      expect(
        PromptBuilder.isLikelyDecorativeOcr('https://example.com/path'),
        isFalse,
      );
      expect(PromptBuilder.isLikelyDecorativeOcr(''), isFalse);

      final decorativePrompt = PromptBuilder.buildUserPromptText(
        sourceAlbum: '二次元',
        hasCameraExif: false,
        aspectRatio: 0.75,
        isGif: false,
        ocrText: 'Aurelis',
      );
      expect(decorativePrompt, contains('ocr_decorative_hint'));
      expect(decorativePrompt, contains('Aurelis'));
      expect(decorativePrompt, isNot(contains('- ocr_summary: Aurelis')));

      final chinesePrompt = PromptBuilder.buildUserPromptText(
        sourceAlbum: '截图',
        hasCameraExif: false,
        aspectRatio: 0.5,
        isGif: false,
        ocrText: '付款成功 18.00 元',
      );
      expect(chinesePrompt, contains('- ocr_summary: 付款成功 18.00 元'));
      expect(chinesePrompt, isNot(contains('ocr_decorative_hint')));
    });

    test(
        'character flexibleTraits and referenceImages affect hash and trigger targeted verification',
        () {
      final baseChar = CharacterProfile(
        id: 'ch-dragon',
        name: 'GPT龙娘',
        work: '二创',
        traits: '银白长发、向内弯白色龙角、尖耳',
        updatedAt: DateTime(2027, 1, 2),
      );
      final enhancedChar = baseChar.copyWith(
        flexibleTraits: '含少女/Q版/换装变体，瞳色可随画风偏蓝紫',
        referenceImages: const ['/local/dragon_1.jpg', '/local/dragon_2.jpg'],
      );
      final hBase = PromptBuilder.computeRuleSetHash(
        rules,
        characterGlossary: [baseChar],
      );
      final hEnhanced = PromptBuilder.computeRuleSetHash(
        rules,
        characterGlossary: [enhancedChar],
      );
      expect(hEnhanced, isNot(hBase));

      final prompt = PromptBuilder.buildSystemPrompt(
        rules,
        characterGlossary: [enhancedChar],
      );
      expect(prompt, contains('允许浮动="含少女/Q版/换装变体，瞳色可随画风偏蓝紫"'));
      expect(prompt, contains('含角色样图=是'));

      // 优先归属分类之后落入低优先级大类 -> 定向召回该角色样图
      final aiRule = CategoryRuleModel(
        id: 'ai-avatar',
        name: 'AI形象',
        description: 'AI 拟人角色',
        priority: 1,
        colorValue: 0xFF7C3AED,
        sortOrder: 1,
        updatedAt: DateTime(2027, 1, 2),
      );
      final animeRule = CategoryRuleModel(
        id: 'anime',
        name: '二次元图片',
        description: '动漫插画',
        priority: 2,
        colorValue: 0xFF3B5BFF,
        sortOrder: 2,
        updatedAt: DateTime(2027, 1, 2),
      );
      final boundChar = enhancedChar.copyWith(preferredCategoryId: 'ai-avatar');
      final recall = PromptBuilder.planCharacterReferenceVerification(
        parsed: const ParsedAiClassification(
          categoryId: 'anime',
          confidence: 0.88,
          suggestedName: '银发龙角少女',
          reason: '二次元插画',
          tags: ['龙角'],
        ),
        enabledRules: [aiRule, animeRule],
        characterGlossary: [boundChar],
        ocrCompactLength: 7,
      );
      expect(recall.shouldVerify, isTrue);
      expect(recall.reason, 'higher_priority_character_recall');
      expect(recall.characterIds, ['ch-dragon']);

      // 高密度文字图不触发角色拼贴复判
      final skippedDense = PromptBuilder.planCharacterReferenceVerification(
        parsed: const ParsedAiClassification(
          categoryId: 'anime',
          confidence: 0.7,
          suggestedName: '长图',
          reason: '二次元文字图',
          tags: [],
        ),
        enabledRules: [aiRule, animeRule],
        characterGlossary: [boundChar],
        ocrCompactLength: 100,
      );
      expect(skippedDense.shouldVerify, isFalse);

      // 首轮提及角色名但分类与优先归属不一致 -> 触发核实
      final mentionMismatch = PromptBuilder.planCharacterReferenceVerification(
        parsed: const ParsedAiClassification(
          categoryId: 'anime',
          confidence: 0.95,
          suggestedName: 'GPT龙娘新春图',
          reason: '像GPT龙娘',
          tags: ['GPT龙娘'],
        ),
        enabledRules: [aiRule, animeRule],
        characterGlossary: [boundChar],
        ocrCompactLength: 5,
      );
      expect(mentionMismatch.shouldVerify, isTrue);
      expect(mentionMismatch.reason, 'character_mention_verify');
      expect(mentionMismatch.characterIds, ['ch-dragon']);
    });
  });
}
