import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../data/models/domain_models.dart';
import '../constants/system_categories.dart';

/// AI 动态 Prompt 编排、规则哈希与 JSON 容错解析工具。
abstract final class PromptBuilder {
  static const int maxOcrSummaryRunes = 200;

  /// 计算当前启用自定义规则集的稳定哈希（SHA-256 前 16 位 hex）。
  static String computeRuleSetHash(List<CategoryRuleModel> rules) {
    final active = rules
        .where((r) => r.enabled && !r.isSystem)
        .toList(growable: false)
      ..sort((a, b) {
        final cmp = a.priority.compareTo(b.priority);
        return cmp != 0 ? cmp : a.id.compareTo(b.id);
      });

    final payload = active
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
        .toList(growable: false);

    final digest = sha256.convert(utf8.encode(jsonEncode(payload)));
    return digest.toString().substring(0, 16);
  }

  /// 生成固定前缀的 System Prompt，按 priority 升序拼入启用规则以最大化百炼上下文缓存命中。
  static String buildSystemPrompt(List<CategoryRuleModel> rules) {
    final active = rules
        .where((r) => r.enabled && !r.isSystem)
        .toList(growable: false)
      ..sort((a, b) {
        final cmp = a.priority.compareTo(b.priority);
        return cmp != 0 ? cmp : a.id.compareTo(b.id);
      });

    final buffer = StringBuffer()
      ..writeln('你是严谨的个人相册视觉分类与命名助手。')
      ..writeln('任务：根据图片内容、元数据和本地 OCR 文本摘要，从下方自定义分类规则中选择最匹配的唯一主分类，并产出简洁有意义的中文标题、归类依据与检索标签。')
      ..writeln()
      ..writeln('判定准则：')
      ..writeln('1. 仅允许返回下方列表中的 category_id；若均不匹配或画面难以判定，返回 "${SystemCategories.uncategorized}"。')
      ..writeln('2. 多标签冲突时，严格按照规则 priority（数字越小越优先）选择优先级最高的匹配项，并将次匹配填入 secondary_category_id（否则填 null）。')
      ..writeln('3. 务必遵守每条规则的 negative_hint（排除边界）。')
      ..writeln('4. suggested_name 为 4~14 字简洁有意义的中文标题，不含日期、序号或文件扩展名。')
      ..writeln('5. reason 用一句话客观说明归类依据。')
      ..writeln('6. tags 为 2~5 个简短中文检索关键词。')
      ..writeln('7. 严格输出单个 JSON 对象，禁止输出 Markdown 代码块或任何额外解释：')
      ..writeln('{"category_id":"string","confidence":0.92,"secondary_category_id":null,"suggested_name":"标题","reason":"依据","tags":["词1","词2","词3"]}')
      ..writeln()
      ..writeln('自定义分类规则（按 priority 升序）：');

    if (active.isEmpty) {
      buffer.writeln('（当前无启用的自定义规则，请一律返回 "${SystemCategories.uncategorized}"）');
    } else {
      for (final rule in active) {
        buffer.writeln(
          '- [priority=${rule.priority}] id="${rule.id}" | 名称="${rule.name}" | 判定标准="${rule.description}"'
          '${rule.negativeHint.trim().isNotEmpty ? ' | 排除边界="${rule.negativeHint.trim()}"' : ''}'
          '${rule.visualAnchorSummary.trim().isNotEmpty ? ' | 视觉锚点="${rule.visualAnchorSummary.trim()}"' : ''}',
        );
      }
    }

    return buffer.toString().trimRight();
  }

  /// 生成单图 User Prompt 文本（含元数据与最多 200 Unicode 字符的 OCR 摘要）。
  static String buildUserPromptText({
    required String sourceAlbum,
    required bool hasCameraExif,
    required double aspectRatio,
    required bool isGif,
    required String ocrText,
  }) {
    final normalizedOcr = ocrText
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final ocrSummary = _takeRunes(normalizedOcr, maxOcrSummaryRunes);
    final ratioText = aspectRatio.isFinite && aspectRatio > 0
        ? aspectRatio.toStringAsFixed(2)
        : 'unknown';

    final buffer = StringBuffer()
      ..writeln('请对这张图片进行分类与命名，辅助元数据如下：')
      ..writeln('- source_album: $sourceAlbum')
      ..writeln('- has_camera_exif: $hasCameraExif')
      ..writeln('- aspect_ratio: $ratioText')
      ..writeln('- is_gif: $isGif');

    if (ocrSummary.isNotEmpty) {
      buffer.writeln('- ocr_summary: $ocrSummary');
    } else {
      buffer.writeln('- ocr_summary: （无明显文字）');
    }

    buffer.write('请严格按 JSON 格式返回结果。');
    return buffer.toString();
  }

  /// 容错解析视觉模型返回的 JSON 结果。
  static ParsedAiClassification parseAiClassificationJson({
    required String rawContent,
    required Set<String> validEnabledCategoryIds,
    required double confidenceThreshold,
  }) {
    final jsonText = _extractJsonObject(rawContent);
    final decoded = jsonDecode(jsonText);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('模型返回的 JSON 根节点不是对象');
    }

    final rawCategoryId = (decoded['category_id'] as String?)?.trim() ?? '';
    final rawSecondary = (decoded['secondary_category_id'] as String?)?.trim();
    final rawConfidence = decoded['confidence'];
    final confidence = _parseConfidence(rawConfidence);

    final isValidPrimary = rawCategoryId.isNotEmpty &&
        rawCategoryId != SystemCategories.uncategorized &&
        validEnabledCategoryIds.contains(rawCategoryId);

    String finalCategoryId;
    String? finalSecondaryId = (rawSecondary != null &&
            rawSecondary.isNotEmpty &&
            validEnabledCategoryIds.contains(rawSecondary))
        ? rawSecondary
        : null;

    if (!isValidPrimary || confidence < confidenceThreshold) {
      finalCategoryId = SystemCategories.uncategorized;
      // 置信度不足但 ID 合法时保留原推荐为次选，便于审阅队列一键采纳。
      if (isValidPrimary) {
        finalSecondaryId = rawCategoryId;
      }
    } else {
      finalCategoryId = rawCategoryId;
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
