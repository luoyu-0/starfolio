import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../data/models/domain_models.dart';
import '../constants/system_categories.dart';

/// AI 动态 Prompt 编排、规则哈希与 JSON 容错解析工具。
abstract final class PromptBuilder {
  static const int maxOcrSummaryRunes = 200;
  static const int maxFileNameHintRunes = 40;
  static const int maxRefVerifyOcrCompactChars = 80;

  static final RegExp _noiseFileNamePattern = RegExp(
    r'^(?:img|pxl|vid|dcim|dsc|mvimg|screenshot|screenshots|mmexport|wx_camera|micromsg|photo|save|image|pic)(?:[_-].*|\d.*)?$'
    r'|^(?:bili_poster|bilibili|xhs|rednote|weibo|tieba|douyin|tiktok|twitter|pixiv|download|export|cache|temp|tmp|cropped|edited)[_-]?\d[\d_-]*$'
    r'|^qq图片.*$'
    r'|^[\d_\-\s]+$',
    caseSensitive: false,
  );
  static final RegExp _hexOnlyPattern = RegExp(r'^[0-9a-f]+$', caseSensitive: false);
  static final RegExp _stripSeparatorPattern = RegExp(r'[\s_\-]+');
  static final RegExp _meaningfulCharPattern = RegExp(r'[\p{L}\p{N}]', unicode: true);

  /// 为启用的自定义规则分配稳定短码（`r1`, `r2`, ...），避免模型抄错 36 位 UUID。
  static ({Map<String, String> idToAlias, Map<String, String> aliasToId})
      buildRuleAliasMap(List<CategoryRuleModel> rules) {
    final active = rules
        .where((r) => r.enabled && !r.isSystem)
        .toList(growable: false)
      ..sort((a, b) {
        final cmp = a.priority.compareTo(b.priority);
        return cmp != 0 ? cmp : a.id.compareTo(b.id);
      });
    final idToAlias = <String, String>{};
    final aliasToId = <String, String>{};
    for (var i = 0; i < active.length; i++) {
      final alias = 'r${i + 1}';
      idToAlias[active[i].id] = alias;
      aliasToId[alias] = active[i].id;
    }
    return (idToAlias: idToAlias, aliasToId: aliasToId);
  }

  /// 从原始文件名提取有意义的角色/主题线索，过滤相机流水号、截图名、微信/QQ 缓存与 UUID。
  static String extractMeaningfulFileNameHint(String displayName) {
    var base = displayName.trim();
    if (base.isEmpty) return '';
    // 移除末尾扩展名
    final dotIdx = base.lastIndexOf('.');
    if (dotIdx > 0 && dotIdx >= base.length - 8) {
      base = base.substring(0, dotIdx).trim();
    }
    if (base.isEmpty) return '';
    if (_noiseFileNamePattern.hasMatch(base)) return '';

    final compact = base.replaceAll(_stripSeparatorPattern, '');
    if (compact.length >= 8 && _hexOnlyPattern.hasMatch(compact)) {
      return '';
    }
    final meaningfulCount = _meaningfulCharPattern.allMatches(base).length;
    if (meaningfulCount < 2) return '';

    return _takeRunes(base.replaceAll(RegExp(r'\s+'), ' '), maxFileNameHintRunes);
  }

  /// 计算双向参考样图二次复判计划：
  /// 0. 省流上限：若首轮已确定归类且 `confidence >= maxVerifyConfidence`（`< 1.0`），跳过复判；
  /// 1. 防误闯：首轮命中配有参考样图的分类时，在上限以内强制复核；
  /// 2. 次选召回：次候选分类配有参考样图时触发复核；
  /// 3. 防漏网：非高密度文字图落入「待归类」或优先级更低的通用大类时，带上前序参考样图类对比找回。
  static ({bool shouldVerify, String reason, List<String> candidateIds})
      planReferenceVerification({
    required ParsedAiClassification parsed,
    required List<CategoryRuleModel> enabledRules,
    required int ocrCompactLength,
    double maxVerifyConfidence =
        AppDefaults.defaultReferenceVerifySkipThreshold,
  }) {
    if (maxVerifyConfidence < 1.0 &&
        parsed.categoryId != SystemCategories.uncategorized &&
        parsed.confidence >= maxVerifyConfidence) {
      return (
        shouldVerify: false,
        reason: 'confidence_above_verify_cap',
        candidateIds: const [],
      );
    }

    final activeRules = enabledRules
        .where((r) => r.enabled && !r.isSystem)
        .toList(growable: false)
      ..sort((a, b) {
        final cmp = a.priority.compareTo(b.priority);
        return cmp != 0 ? cmp : a.id.compareTo(b.id);
      });
    final refRules = activeRules
        .where((r) => r.referenceImages.isNotEmpty)
        .toList(growable: false);
    if (refRules.isEmpty) {
      return (shouldVerify: false, reason: '', candidateIds: const []);
    }

    final refIdSet = {for (final r in refRules) r.id};
    final ruleMap = {for (final r in activeRules) r.id: r};

    // 1. 防误闯：首轮主选命中参考样图分类，无视自报高置信度强制核验。
    if (refIdSet.contains(parsed.categoryId)) {
      final candidates = <String>[
        parsed.categoryId,
        if (parsed.secondaryCategoryId != null &&
            parsed.secondaryCategoryId != parsed.categoryId &&
            refIdSet.contains(parsed.secondaryCategoryId))
          parsed.secondaryCategoryId!,
      ];
      return (
        shouldVerify: true,
        reason: 'strict_ref_hit',
        candidateIds: candidates.take(2).toList(growable: false),
      );
    }

    // 2. 次选命中参考样图分类。
    if (parsed.secondaryCategoryId != null &&
        refIdSet.contains(parsed.secondaryCategoryId)) {
      final candidates = <String>[
        parsed.secondaryCategoryId!,
        if (refIdSet.contains(parsed.categoryId)) parsed.categoryId,
      ];
      return (
        shouldVerify: true,
        reason: 'secondary_ref_recall',
        candidateIds: candidates.take(2).toList(growable: false),
      );
    }

    // 3. 防漏网跨类找回：非高密度文字图且落入待归类或更低优先级通用大类。
    if (ocrCompactLength < maxRefVerifyOcrCompactChars) {
      if (parsed.categoryId == SystemCategories.uncategorized) {
        return (
          shouldVerify: true,
          reason: 'uncategorized_ref_recall',
          candidateIds: refRules.take(2).map((r) => r.id).toList(growable: false),
        );
      }
      final selectedRule = ruleMap[parsed.categoryId];
      if (selectedRule != null) {
        final higherPriorityRefs = refRules
            .where((r) => r.priority < selectedRule.priority)
            .toList(growable: false);
        if (higherPriorityRefs.isNotEmpty) {
          return (
            shouldVerify: true,
            reason: 'higher_priority_ref_recall',
            candidateIds: higherPriorityRefs
                .take(2)
                .map((r) => r.id)
                .toList(growable: false),
          );
        }
      }
    }

    return (shouldVerify: false, reason: '', candidateIds: const []);
  }

  /// 计算当前启用自定义规则集与常驻角色词典的稳定哈希（SHA-256 前 16 位 hex）。
  static String computeRuleSetHash(
    List<CategoryRuleModel> rules, {
    List<CharacterProfile> characterGlossary = const [],
  }) {
    final active = rules
        .where((r) => r.enabled && !r.isSystem)
        .toList(growable: false)
      ..sort((a, b) {
        final cmp = a.priority.compareTo(b.priority);
        return cmp != 0 ? cmp : a.id.compareTo(b.id);
      });

    final payload = <String, dynamic>{
      'rules': active
          .map(
            (r) => {
              'id': r.id,
              'name': r.name.trim(),
              'description': r.description.trim(),
              'negative_hint': r.negativeHint.trim(),
              'visual_anchor_summary': r.visualAnchorSummary.trim(),
              'priority': r.priority,
            },
          )
          .toList(growable: false),
      if (characterGlossary.isNotEmpty)
        'characters': characterGlossary
            .map(
              (c) => {
                'name': c.name.trim(),
                'work': c.work.trim(),
                'traits': c.traits.trim(),
              },
            )
            .toList(growable: false),
    };

    final digest = sha256.convert(utf8.encode(jsonEncode(payload)));
    return digest.toString().substring(0, 16);
  }

  /// 生成固定前缀的 System Prompt，按 priority 升序拼入启用规则与常驻角色词典以最大化百炼上下文缓存命中。
  static String buildSystemPrompt(
    List<CategoryRuleModel> rules, {
    List<CharacterProfile> characterGlossary = const [],
  }) {
    final active = rules
        .where((r) => r.enabled && !r.isSystem)
        .toList(growable: false)
      ..sort((a, b) {
        final cmp = a.priority.compareTo(b.priority);
        return cmp != 0 ? cmp : a.id.compareTo(b.id);
      });
    final aliasMap = buildRuleAliasMap(active);

    final buffer = StringBuffer()
      ..writeln('你是严谨的个人相册视觉分类与命名助手。')
      ..writeln('任务：根据图片内容、元数据和本地 OCR 文本摘要，从下方自定义分类规则中选择最匹配的唯一主分类，并产出简洁有意义的中文标题、归类依据与检索标签。')
      ..writeln()
      ..writeln('判定准则：')
      ..writeln('1. 仅允许返回下方列表中的短 category_id（如 r1、r2）；若均不匹配或画面难以判定，返回 "${SystemCategories.uncategorized}"。')
      ..writeln('2. 多标签冲突时，严格按照规则 priority（数字越小越优先）选择优先级最高的匹配项，并将次匹配填入 secondary_category_id（否则填 null）。')
      ..writeln('3. 务必遵守每条规则的 negative_hint（排除边界）。')
      ..writeln('4. 请先在 reason 中客观分析核心视觉特征与潜在跨类歧义，再给出校准后的 confidence。')
      ..writeln('5. confidence 分级标尺（严禁习惯性一律输出 0.95）：')
      ..writeln('   - 0.90~1.00：画面特征与唯一规则完全吻合且无任何跨类/角色混淆歧义；')
      ..writeln('   - 0.70~0.89：较匹配，但存在换装/不同画风/主体不完整或轻微跨类歧义；')
      ..writeln('   - 0.50~0.69：边界模糊或跨类重叠，必须填写 secondary_category_id；')
      ..writeln('   - 0.00~0.49：难以判定，返回 "${SystemCategories.uncategorized}"。')
      ..writeln('6. suggested_name 为 4~14 字简洁有意义的中文标题，不含日期、序号或文件扩展名。遇动漫、游戏、虚拟主播等角色时，优先结合显著身份特征（发色、瞳色、光环、发饰、标志配饰）与 OCR/文件名线索识别具体角色名与作品简称，或采用规则中指定的专属角色称呼；无法确信时客观描述外貌与动作，严禁臆造不存在的角色名或张冠李戴。')
      ..writeln('7. tags 为 2~5 个简短中文检索关键词（如有确信角色名或作品名请一并纳入）。')
      ..writeln('8. 严格输出单个 JSON 对象，reason 字段放在 confidence 之前，禁止输出 Markdown 代码块或任何额外解释：')
      ..writeln('{"category_id":"r1","reason":"一句话说明归类依据与潜在歧义","confidence":0.78,"secondary_category_id":null,"suggested_name":"标题","tags":["词1","词2","词3"]}')
      ..writeln()
      ..writeln('自定义分类规则（按 priority 升序）：');

    if (active.isEmpty) {
      buffer.writeln('（当前无启用的自定义规则，请一律返回 "${SystemCategories.uncategorized}"）');
    } else {
      for (final rule in active) {
        final shortId = aliasMap.idToAlias[rule.id] ?? rule.id;
        buffer.writeln(
          '- [priority=${rule.priority}] id="$shortId" | 名称="${rule.name}" | 判定标准="${rule.description}"'
          '${rule.negativeHint.trim().isNotEmpty ? ' | 排除边界="${rule.negativeHint.trim()}"' : ''}'
          '${rule.visualAnchorSummary.trim().isNotEmpty ? ' | 视觉锚点="${rule.visualAnchorSummary.trim()}"' : ''}'
          '${rule.referenceImages.isNotEmpty ? ' | 含参考样图=是（跨换装/背景仍以核心身份特征为准，非同一主体勿强归此类）' : ''}',
        );
      }
    }

    final validCharacters = characterGlossary
        .where((c) => c.name.trim().isNotEmpty)
        .toList(growable: false);
    if (validCharacters.isNotEmpty) {
      buffer
        ..writeln()
        ..writeln('常驻角色参考词典（命名辅助）：')
        ..writeln('- 判定是否匹配词典角色时，仅对比发色/发型/瞳色（含异色瞳）/耳型/角/光环/标志发饰/面部印记等永久或半永久核心身份特征；严禁因表情（笑脸/哭泣/生气等）、瞬时姿势、服装、背景或画风相似就套用词典角色。')
        ..writeln('- 仅当核心特征高度吻合时优先使用对应角色名命名与打标，严禁牵强套用；若作品为空或为「未知」，标题只写角色名，不要带「未知」字样。');
      for (final c in validCharacters) {
        final work = c.work.trim();
        final traits = c.traits.trim();
        final showWork = work.isNotEmpty && work != '未知';
        buffer.writeln(
          '- 角色="${c.name.trim()}"'
          '${showWork ? ' | 作品="$work"' : ''}'
          '${traits.isNotEmpty ? ' | 核心外貌="$traits"' : ''}',
        );
      }
    }

    return buffer.toString().trimRight();
  }

  /// 生成单图 User Prompt 文本（含元数据、有效文件名线索与最多 200 Unicode 字符的 OCR 摘要）。
  static String buildUserPromptText({
    required String sourceAlbum,
    required bool hasCameraExif,
    required double aspectRatio,
    required bool isGif,
    required String ocrText,
    String fileName = '',
  }) {
    final normalizedOcr = ocrText
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final ocrSummary = _takeRunes(normalizedOcr, maxOcrSummaryRunes);
    final fileNameHint = extractMeaningfulFileNameHint(fileName);
    final ratioText = aspectRatio.isFinite && aspectRatio > 0
        ? aspectRatio.toStringAsFixed(2)
        : 'unknown';

    final buffer = StringBuffer()
      ..writeln('请对这张图片进行分类与命名，辅助元数据如下：')
      ..writeln('- source_album: $sourceAlbum')
      ..writeln('- has_camera_exif: $hasCameraExif')
      ..writeln('- aspect_ratio: $ratioText')
      ..writeln('- is_gif: $isGif');

    if (fileNameHint.isNotEmpty) {
      buffer.writeln('- file_name_hint: $fileNameHint');
    }

    if (ocrSummary.isNotEmpty) {
      buffer.writeln('- ocr_summary: $ocrSummary');
    } else {
      buffer.writeln('- ocr_summary: （无明显文字）');
    }

    buffer.write('请严格按 JSON 格式返回结果。');
    return buffer.toString();
  }

  /// 容错解析视觉模型返回的 JSON 结果（支持 UUID、短码 `r1`、纯数字 priority 及规则名称回译）。
  static ParsedAiClassification parseAiClassificationJson({
    required String rawContent,
    required Set<String> validEnabledCategoryIds,
    required double confidenceThreshold,
    List<CategoryRuleModel>? enabledRules,
  }) {
    final jsonText = _extractJsonObject(rawContent);
    final decoded = jsonDecode(jsonText);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('模型返回的 JSON 根节点不是对象');
    }

    final resolvedCategoryId = _resolveCategoryId(
      decoded['category_id']?.toString(),
      validEnabledCategoryIds: validEnabledCategoryIds,
      enabledRules: enabledRules,
    );
    final resolvedSecondaryId = _resolveCategoryId(
      decoded['secondary_category_id']?.toString(),
      validEnabledCategoryIds: validEnabledCategoryIds,
      enabledRules: enabledRules,
    );
    final confidence = _parseConfidence(decoded['confidence']);

    final isValidPrimary = resolvedCategoryId != null &&
        resolvedCategoryId != SystemCategories.uncategorized &&
        validEnabledCategoryIds.contains(resolvedCategoryId);

    String finalCategoryId;
    String? finalSecondaryId = (resolvedSecondaryId != null &&
            resolvedSecondaryId != SystemCategories.uncategorized &&
            validEnabledCategoryIds.contains(resolvedSecondaryId))
        ? resolvedSecondaryId
        : null;

    if (!isValidPrimary || confidence < confidenceThreshold) {
      finalCategoryId = SystemCategories.uncategorized;
      // 置信度不足但 ID 合法时保留原推荐为次选，便于照片详情页参考。
      if (isValidPrimary) {
        finalSecondaryId = resolvedCategoryId;
      }
    } else {
      finalCategoryId = resolvedCategoryId;
      if (finalSecondaryId == finalCategoryId) {
        finalSecondaryId = null;
      }
    }

    final rawTitle = (decoded['suggested_name'] as String?)?.trim() ?? '';
    final suggestedName = _takeRunes(
      rawTitle.replaceAll(RegExp(r'[\r\n]+'), ' '),
      24,
    ).trim();

    final rawReason = (decoded['reason'] as String?)?.trim() ?? '';
    final reason = _takeRunes(
      rawReason.replaceAll(RegExp(r'[\r\n]+'), ' '),
      160,
    ).trim();

    final tags = <String>[];
    final rawTags = decoded['tags'];
    if (rawTags is List) {
      for (final item in rawTags) {
        if (item == null) continue;
        final tag = _takeRunes(item.toString().trim(), 20);
        if (tag.isNotEmpty && !tags.contains(tag)) {
          tags.add(tag);
          if (tags.length >= 8) break;
        }
      }
    }

    return ParsedAiClassification(
      categoryId: finalCategoryId,
      confidence: confidence,
      secondaryCategoryId: finalSecondaryId,
      suggestedName: suggestedName.isEmpty ? '未命名照片' : suggestedName,
      reason: reason.isEmpty ? '模型未提供具体依据' : reason,
      tags: tags,
    );
  }

  static String? _resolveCategoryId(
    String? raw, {
    required Set<String> validEnabledCategoryIds,
    List<CategoryRuleModel>? enabledRules,
  }) {
    final token = raw?.trim() ?? '';
    if (token.isEmpty || token.toLowerCase() == 'null') return null;
    if (token == SystemCategories.uncategorized) {
      return SystemCategories.uncategorized;
    }
    // 1. 精确匹配真实 ID
    if (validEnabledCategoryIds.contains(token)) return token;
    if (enabledRules == null || enabledRules.isEmpty) return null;

    final aliasMap = buildRuleAliasMap(enabledRules);
    final lowerToken = token.toLowerCase();

    // 2. 匹配短码 r1 / r2 ...
    final byAlias = aliasMap.aliasToId[lowerToken];
    if (byAlias != null && validEnabledCategoryIds.contains(byAlias)) {
      return byAlias;
    }

    // 3. 兜底匹配纯数字（优先匹配 priority，其次匹配 r<N>）
    if (RegExp(r'^\d+$').hasMatch(token)) {
      final numVal = int.tryParse(token);
      if (numVal != null) {
        for (final r in enabledRules) {
          if (r.enabled &&
              !r.isSystem &&
              r.priority == numVal &&
              validEnabledCategoryIds.contains(r.id)) {
            return r.id;
          }
        }
        final byNumAlias = aliasMap.aliasToId['r$numVal'];
        if (byNumAlias != null && validEnabledCategoryIds.contains(byNumAlias)) {
          return byNumAlias;
        }
      }
    }

    // 4. 兜底匹配规则精确中文名称
    for (final r in enabledRules) {
      if (r.enabled &&
          !r.isSystem &&
          r.name.trim() == token &&
          validEnabledCategoryIds.contains(r.id)) {
        return r.id;
      }
    }
    return null;
  }

  static String _extractJsonObject(String raw) {
    var trimmed = raw.trim();
    if (trimmed.startsWith('```')) {
      trimmed = trimmed
          .replaceFirst(RegExp(r'^```(?:json)?\s*', caseSensitive: false), '')
          .replaceFirst(RegExp(r'\s*```$'), '')
          .trim();
    }
    final start = trimmed.indexOf('{');
    final end = trimmed.lastIndexOf('}');
    if (start == -1 || end == -1 || end <= start) {
      throw const FormatException('未在模型响应中找到有效 JSON 对象');
    }
    return trimmed.substring(start, end + 1);
  }

  static double _parseConfidence(Object? raw) {
    if (raw is num && raw.isFinite) {
      return raw.toDouble().clamp(0.0, 1.0);
    }
    if (raw is String) {
      final parsed = double.tryParse(raw.trim());
      if (parsed != null && parsed.isFinite) {
        return parsed.clamp(0.0, 1.0);
      }
    }
    return 0.0;
  }

  static String _takeRunes(String input, int maxRunes) {
    if (maxRunes <= 0 || input.isEmpty) return '';
    final runes = input.runes;
    if (runes.length <= maxRunes) return input;
    return String.fromCharCodes(runes.take(maxRunes));
  }
}
