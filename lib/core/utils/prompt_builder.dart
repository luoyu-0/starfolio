import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';

import '../../data/models/domain_models.dart';
import '../constants/system_categories.dart';

/// AI 动态 Prompt 编排、规则哈希与 JSON 容错解析工具。
abstract final class PromptBuilder {
  static const int maxOcrSummaryRunes = 200;
  static const int maxFileNameHintRunes = 40;
  static const int maxRefVerifyOcrCompactChars = 80;
  static const int maxReasonRunes = 600;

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
  static final RegExp _cjkOrKanaHangulPattern =
      RegExp(r'[\u4E00-\u9FFF\u3040-\u30FF\uAC00-\uD7AF]');
  static final RegExp _nonDecorativeKeywordPattern = RegExp(
    r'(?:https?://|www\.|invoice|order|total|price|receipt|error|exception|flutter|dart|￥|\$|€)',
    caseSensitive: false,
  );
  static final RegExp _animeOrCharacterCuePattern = RegExp(
    r'(?:二次元|动漫|插画|立绘|头像|表情|角色|人物|少女|女孩|少年|猫娘|龙娘|狐娘|兔娘|虚拟|主播|q版|二创|贺图|同人|形象|oc)',
    caseSensitive: false,
  );

  /// 判断一段 OCR 文本是否极可能为背景艺术字、标题装饰字或画师水印（低权重外文短串）。
  static bool isLikelyDecorativeOcr(String normalizedOcr) {
    final trimmed = normalizedOcr.trim();
    if (trimmed.isEmpty) return false;
    if (_cjkOrKanaHangulPattern.hasMatch(trimmed)) return false;
    if (_nonDecorativeKeywordPattern.hasMatch(trimmed)) return false;
    final compactLen = trimmed.replaceAll(RegExp(r'\s+'), '').runes.length;
    if (trimmed.startsWith('@') && compactLen <= 32) return true;
    final words =
        trimmed.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
    return words <= 3 && compactLen <= 28;
  }

  /// 计算常驻角色词典的定向拼贴参考图复判计划（最多返回 2 个最相关角色 ID）。
  /// 仅针对配有 1~4 张参考样图的角色，严控高密度文字图与无关风景/文档图不误触发。
  static ({bool shouldVerify, String reason, List<String> characterIds})
      planCharacterReferenceVerification({
    required ParsedAiClassification parsed,
    required List<CategoryRuleModel> enabledRules,
    required List<CharacterProfile> characterGlossary,
    required int ocrCompactLength,
    double maxVerifyConfidence =
        AppDefaults.defaultReferenceVerifySkipThreshold,
  }) {
    if (ocrCompactLength >= maxRefVerifyOcrCompactChars) {
      return (shouldVerify: false, reason: '', characterIds: const []);
    }
    final charsWithRefs = characterGlossary
        .where((c) => c.name.trim().isNotEmpty && c.referenceImages.isNotEmpty)
        .toList(growable: false);
    if (charsWithRefs.isEmpty) {
      return (shouldVerify: false, reason: '', characterIds: const []);
    }

    final activeRules = enabledRules
        .where((r) => r.enabled && !r.isSystem)
        .toList(growable: false);
    final ruleMap = {for (final r in activeRules) r.id: r};
    final selectedRule = ruleMap[parsed.categoryId];
    final combinedText = [
      parsed.suggestedName,
      parsed.reason,
      ...parsed.tags,
      if (selectedRule != null) selectedRule.name,
    ].join(' ');
    final lowerCombined = combinedText.toLowerCase();

    // 1. 首轮已提及某带样图角色名，但置信度低于上限或分类与该角色优先归属不一致 -> 核实。
    final mentionedIds = <String>[];
    for (final c in charsWithRefs) {
      final name = c.name.trim().toLowerCase();
      if (name.isEmpty || !lowerCombined.contains(name)) continue;
      final preferredId = c.preferredCategoryId.trim();
      final categoryMismatch = preferredId.isNotEmpty &&
          ruleMap.containsKey(preferredId) &&
          parsed.categoryId != preferredId;
      if (parsed.confidence < maxVerifyConfidence || categoryMismatch) {
        mentionedIds.add(c.id);
      }
    }
    if (mentionedIds.isNotEmpty) {
      return (
        shouldVerify: true,
        reason: 'character_mention_verify',
        characterIds: mentionedIds.take(2).toList(growable: false),
      );
    }

    // 2. 首轮未命名该角色，但落入待归类，或排在角色优先归属分类之后的低优先级通用大类。
    if (parsed.categoryId == SystemCategories.uncategorized) {
      return (
        shouldVerify: true,
        reason: 'uncategorized_character_recall',
        characterIds:
            charsWithRefs.take(2).map((c) => c.id).toList(growable: false),
      );
    }

    if (selectedRule != null) {
      final higherPriorityChars = <CharacterProfile>[];
      for (final c in charsWithRefs) {
        final preferredRule = ruleMap[c.preferredCategoryId.trim()];
        if (preferredRule != null &&
            preferredRule.priority < selectedRule.priority) {
          higherPriorityChars.add(c);
        }
      }
      if (higherPriorityChars.isNotEmpty) {
        return (
          shouldVerify: true,
          reason: 'higher_priority_character_recall',
          characterIds: higherPriorityChars
              .take(2)
              .map((c) => c.id)
              .toList(growable: false),
        );
      }
    }

    // 3. 置信度低于上限且具备角色/二次元视觉线索 -> 定向召回最多 2 个候选角色。
    if (parsed.confidence < maxVerifyConfidence &&
        _animeOrCharacterCuePattern.hasMatch(combinedText)) {
      final prioritized = List<CharacterProfile>.from(charsWithRefs)
        ..sort((a, b) {
          final aMatch = a.preferredCategoryId.trim() == parsed.categoryId ? 0 : 1;
          final bMatch = b.preferredCategoryId.trim() == parsed.categoryId ? 0 : 1;
          return aMatch.compareTo(bMatch);
        });
      return (
        shouldVerify: true,
        reason: 'character_low_conf_recall',
        characterIds:
            prioritized.take(2).map((c) => c.id).toList(growable: false),
      );
    }

    return (shouldVerify: false, reason: '', characterIds: const []);
  }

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
  /// 1. 防漏网（`higher_priority_ref_recall`）：非高密度文字图落入排在带参考样图规则之后的通用大类时，
  ///    无论首轮对该大类自报多高置信度（如「二次元图片」95%），均强制拉前序参考样图类对比找回；
  /// 2. 次选召回（`secondary_ref_recall`）：次候选分类配有参考样图时强制触发复核；
  /// 3. 防误闯（`strict_ref_hit`）：首轮主选命中参考样图分类时，若低于省流上限 `maxVerifyConfidence`（或上限为 1.00）触发复核；
  /// 4. 待归类召回（`uncategorized_ref_recall`）：非高密度文字图落入待归类时携带前序参考样图类复核。
  static ({bool shouldVerify, String reason, List<String> candidateIds})
      planReferenceVerification({
    required ParsedAiClassification parsed,
    required List<CategoryRuleModel> enabledRules,
    required int ocrCompactLength,
    double maxVerifyConfidence =
        AppDefaults.defaultReferenceVerifySkipThreshold,
  }) {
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

    // 1. 次选命中参考样图分类：存在明确跨类竞争，始终触发复核。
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

    // 2. 防误闯：首轮主选命中参考样图分类（受 maxVerifyConfidence 省流上限调节）。
    if (refIdSet.contains(parsed.categoryId)) {
      if (maxVerifyConfidence < 1.0 &&
          parsed.confidence >= maxVerifyConfidence) {
        return (
          shouldVerify: false,
          reason: 'confidence_above_verify_cap',
          candidateIds: const [],
        );
      }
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

    // 3. 防漏网跨类找回：非高密度文字图且落入待归类或更低优先级通用大类（不受大类自报高分截断）。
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
                'flexible_traits': c.flexibleTraits.trim(),
                'reference_image_count': c.referenceImages.length,
                'preferred_category_id': c.preferredCategoryId.trim(),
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
      ..writeln('4. 反向排除思维链：若准备归入优先级较靠后的通用大类（如二次元图片），必须在 reason 中先逐项核对并说明为何不命中优先级更靠前的特化规则与词典角色，再给出校准后的 confidence。')
      ..writeln('5. confidence 必须表示“排除其他所有启用规则后，唯一归属当前类的排他置信度”（严禁习惯性一律输出 0.95/0.98/1.00）：')
      ..writeln('   - 0.90~0.98：仅限核心特征完全匹配唯一规则、且与其余所有规则零重叠零歧义；')
      ..writeln('   - 0.72~0.88：较匹配，但存在换装/不同画风/多主体/主体裁切或轻微跨类相似；')
      ..writeln('   - 0.50~0.71：存在明显跨类重叠（例如与前置特化角色类画风一致但未百分百确认）、边界模糊，必须设置 has_rule_overlap=true 并填写 secondary_category_id 与 runner_up_confidence；')
      ..writeln('   - 0.00~0.49：难以判定，返回 "${SystemCategories.uncategorized}"。')
      ..writeln('6. suggested_name 为 4~14 字简洁有意义的中文标题，不含日期、序号或文件扩展名。遇动漫、游戏、虚拟主播等角色时，优先结合显著身份特征（发色、瞳色、光环、发饰、标志配饰）与可靠线索识别具体角色名与作品简称，或采用规则/词典中指定的专属角色称呼；无法确信时客观描述外貌与动作，严禁臆造不存在的角色名或张冠李戴。')
      ..writeln('7. 反装饰字劫持原则：对二次元/动漫/插画角色图，画面中孤立的陌生英文/拉丁艺术字、背景排版词或画师水印（如单行英文大字）极可能是装饰字，严禁仅因出现此类陌生外文就否定词典或视觉角色特征；角色判定以核心视觉特征为第一依据，仅当 OCR 明确命中已知角色名或作品名时才作佐证。')
      ..writeln('8. tags 为 2~5 个简短中文检索关键词（如有确信角色名或作品名请一并纳入）。')
      ..writeln('9. 严格输出单个 JSON 对象，reason 字段放在 confidence 之前，禁止输出 Markdown 代码块或任何额外解释：')
      ..writeln('{"category_id":"r1","reason":"一句话说明归类依据与潜在歧义","confidence":0.78,"has_rule_overlap":false,"runner_up_confidence":0.12,"secondary_category_id":null,"suggested_name":"标题","tags":["词1","词2","词3"]}')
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
      final activeById = {for (final r in active) r.id: r};
      buffer
        ..writeln()
        ..writeln('常驻角色参考词典（分层容错命名与优先归类）：')
        ..writeln('- 判定是否匹配词典角色时，优先对比【核心强骨架】中的永久或半永久身份特征（发色/发型/瞳色/耳型/角/光环/标志性轮廓）；严禁仅因表情（笑脸/哭泣/生气等）、瞬时姿势、服装、背景或画风相似就套用无关角色。')
        ..writeln('- 二创与多形态容错：只要同时命中某角色的【核心强骨架】组合特征，即使遇到少女/Q版画风简化、换装，或【允许浮动】中提到的细节变化（如瞳色冷暖偏移、小发饰省略），仍应优先认出该角色（可适度将 confidence 调低至 0.72~0.85 而非保守拒判）。若条目指定了「优先归属分类」，命中该角色时请直接优先归入对应分类；若作品为空或为「未知」，标题只写角色名，不要带「未知」字样。');
      for (final c in validCharacters) {
        final work = c.work.trim();
        final traits = c.traits.trim();
        final flexible = c.flexibleTraits.trim();
        final showWork = work.isNotEmpty && work != '未知';
        final boundRule = activeById[c.preferredCategoryId.trim()];
        final boundShortId = boundRule != null
            ? (aliasMap.idToAlias[boundRule.id] ?? boundRule.id)
            : '';
        buffer.writeln(
          '- 角色="${c.name.trim()}"'
          '${showWork ? ' | 作品="$work"' : ''}'
          '${boundRule != null ? ' | 优先归属分类="$boundShortId（${boundRule.name}）"' : ''}'
          '${traits.isNotEmpty ? ' | 核心强骨架="$traits"' : ''}'
          '${flexible.isNotEmpty ? ' | 允许浮动="$flexible"' : ''}'
          '${c.referenceImages.isNotEmpty ? ' | 含角色样图=是' : ''}',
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
      if (isLikelyDecorativeOcr(ocrSummary)) {
        buffer.writeln(
          '- ocr_decorative_hint (低权重，极可能是背景艺术字/标题装饰字或画师水印，角色归属判定请忽略此字、以核心视觉特征为准): $ocrSummary',
        );
      } else {
        buffer.writeln('- ocr_summary: $ocrSummary');
      }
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
    final rawConfidence = _parseConfidence(decoded['confidence']);
    final hasRuleOverlap = decoded['has_rule_overlap'] == true ||
        decoded['has_rule_overlap']?.toString().toLowerCase() == 'true';
    final runnerUpConfidence = decoded.containsKey('runner_up_confidence')
        ? _parseConfidence(decoded['runner_up_confidence'])
        : 0.0;

    final isValidPrimary = resolvedCategoryId != null &&
        resolvedCategoryId != SystemCategories.uncategorized &&
        validEnabledCategoryIds.contains(resolvedCategoryId);

    String finalCategoryId;
    String? finalSecondaryId = (resolvedSecondaryId != null &&
            resolvedSecondaryId != SystemCategories.uncategorized &&
            validEnabledCategoryIds.contains(resolvedSecondaryId))
        ? resolvedSecondaryId
        : null;

    // 确定性排他置信度校准：打破大模型习惯性虚高（95%/98%/100%），
    // 同时保护按 priority 正常胜出的特化分类不被父子包含大类误杀回「待归类」。
    var confidence = rawConfidence;
    final hasDistinctSecondary =
        finalSecondaryId != null && finalSecondaryId != resolvedCategoryId;
    CategoryRuleModel? primaryRule;
    CategoryRuleModel? secondaryRule;
    if (enabledRules != null && isValidPrimary) {
      for (final r in enabledRules) {
        if (r.id == resolvedCategoryId) primaryRule = r;
        if (hasDistinctSecondary && r.id == finalSecondaryId) {
          secondaryRule = r;
        }
      }
    }
    final isPriorityDominant = isValidPrimary &&
        hasDistinctSecondary &&
        primaryRule != null &&
        secondaryRule != null &&
        primaryRule.priority < secondaryRule.priority;

    if (isPriorityDominant) {
      // 主选优先级更高（如 AI形象 胜过 二次元图片），属规则包含裁决而非歧义误判。
      if (hasRuleOverlap && confidence > 0.92) {
        confidence = 0.92;
      }
    } else {
      if (runnerUpConfidence > 0.05) {
        final rawCap = (1.0 - 0.55 * runnerUpConfidence).clamp(0.45, 0.96);
        // 防误杀底线：模型明确认为主选达标且胜过次选时，不因校准跌破阈值踢回「待归类」。
        final competitionCap = (rawConfidence >= confidenceThreshold &&
                rawConfidence >= runnerUpConfidence)
            ? math.max(rawCap, math.max(confidenceThreshold, 0.68))
            : rawCap;
        if (confidence > competitionCap) {
          confidence = competitionCap;
        }
      }
      if (hasRuleOverlap || hasDistinctSecondary) {
        final overlapCap = rawConfidence >= confidenceThreshold
            ? math.max(confidenceThreshold, 0.78)
            : 0.78;
        if (confidence > overlapCap) {
          confidence = overlapCap;
        }
      }
    }
    confidence = double.parse(confidence.toStringAsFixed(2));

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
      maxReasonRunes,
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
