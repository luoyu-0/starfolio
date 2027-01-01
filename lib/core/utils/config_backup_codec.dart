import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:uuid/uuid.dart';

import '../../data/models/domain_models.dart';
import '../../data/repositories/settings_repository.dart';
import '../constants/system_categories.dart';

/// 配置备份编解码与恢复校验异常。
class ConfigBackupException implements Exception {
  const ConfigBackupException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 备份导入模式。
enum BackupImportMode {
  /// 合并：遇到同名规则或同名角色时保留本机现有项并跳过备份项。
  mergeKeepExisting,

  /// 合并：遇到同名规则或同名角色时使用备份内容覆盖本机现有项。
  mergeOverwriteSameName,

  /// 覆盖恢复：清空现有非系统自定义规则与角色词典，完全按备份内容恢复（始终保留本机 API Key）。
  replaceAll,
}

/// 备份中的单条非系统分类规则（不携带设备专属本地绝对路径，仅保留参考样图文件名提醒）。
class BackupRuleItem {
  const BackupRuleItem({
    required this.id,
    required this.name,
    required this.description,
    this.negativeHint = '',
    required this.priority,
    this.visualAnchorSummary = '',
    this.targetFolder = '',
    required this.colorValue,
    this.enabled = true,
    this.pinned = false,
    required this.sortOrder,
    this.referenceImageNames = const [],
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String description;
  final String negativeHint;
  final int priority;
  final String visualAnchorSummary;
  final String targetFolder;
  final int colorValue;
  final bool enabled;
  final bool pinned;
  final int sortOrder;
  final List<String> referenceImageNames;
  final DateTime updatedAt;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'negative_hint': negativeHint,
        'priority': priority,
        'visual_anchor_summary': visualAnchorSummary,
        'target_folder': targetFolder,
        'color_value': colorValue,
        'enabled': enabled,
        'pinned': pinned,
        'sort_order': sortOrder,
        'reference_image_names': referenceImageNames,
        'updated_at': updatedAt.millisecondsSinceEpoch,
      };

  static BackupRuleItem fromCategoryRule(CategoryRuleModel rule) {
    final names = rule.referenceImages
        .map(ConfigBackupCodec.extractFileNameOnly)
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
    return BackupRuleItem(
      id: rule.id,
      name: rule.name.trim(),
      description: rule.description.trim(),
      negativeHint: rule.negativeHint.trim(),
      priority: rule.priority,
      visualAnchorSummary: rule.visualAnchorSummary.trim(),
      targetFolder: rule.targetFolder.trim(),
      colorValue: rule.colorValue,
      enabled: rule.enabled,
      pinned: rule.pinned,
      sortOrder: rule.sortOrder,
      referenceImageNames: names,
      updatedAt: rule.updatedAt,
    );
  }

  static BackupRuleItem? fromJson(Object? raw, int fallbackOrder) {
    if (raw is! Map) return null;
    final name = raw['name']?.toString().trim() ?? '';
    if (name.isEmpty) return null;
    final rawId = raw['id']?.toString().trim() ?? '';
    if (rawId.isNotEmpty && SystemCategories.isSystemId(rawId)) {
      return null;
    }
    final description = raw['description']?.toString().trim() ?? '';
    final negativeHint = raw['negative_hint']?.toString().trim() ?? '';
    final priority = (raw['priority'] as num?)?.toInt() ?? fallbackOrder;
    final sortOrder = (raw['sort_order'] as num?)?.toInt() ?? priority;
    final visualAnchorSummary =
        raw['visual_anchor_summary']?.toString().trim() ?? '';
    final rawFolder = raw['target_folder']?.toString().trim() ?? '';
    final targetFolder = rawFolder.isEmpty
        ? '${AppDefaults.defaultTargetFolderRoot}/$name'
        : rawFolder;
    final colorValue = (raw['color_value'] as num?)?.toInt() ??
        AppDefaults.categoryPalette.first;
    final enabled = raw['enabled'] is bool ? raw['enabled'] as bool : true;
    final pinned = raw['pinned'] is bool ? raw['pinned'] as bool : false;
    final updatedMs = (raw['updated_at'] as num?)?.toInt() ?? 0;

    final rawRefNames = raw['reference_image_names'];
    final refNames = <String>[];
    if (rawRefNames is List) {
      for (final item in rawRefNames) {
        final cleaned =
            ConfigBackupCodec.extractFileNameOnly(item?.toString() ?? '');
        if (cleaned.isNotEmpty) {
          refNames.add(cleaned);
        }
      }
    }

    return BackupRuleItem(
      id: rawId.isEmpty ? const Uuid().v4() : rawId,
      name: name,
      description: description,
      negativeHint: negativeHint,
      priority: priority > 0 ? priority : fallbackOrder,
      visualAnchorSummary: visualAnchorSummary,
      targetFolder: targetFolder,
      colorValue: colorValue,
      enabled: enabled,
      pinned: pinned,
      sortOrder: sortOrder > 0 ? sortOrder : fallbackOrder,
      referenceImageNames: refNames,
      updatedAt: updatedMs > 0
          ? DateTime.fromMillisecondsSinceEpoch(updatedMs)
          : DateTime.now(),
    );
  }
}

/// 解析并校验通过的配置备份载荷（不包含任何 API Key）。
class ConfigBackupPayload {
  const ConfigBackupPayload({
    required this.schemaVersion,
    required this.exportedAt,
    required this.checksum,
    required this.rules,
    required this.characterGlossary,
    required this.customSensitiveKeywords,
    required this.namingTemplate,
    required this.confidenceThreshold,
    required this.referenceVerifyMaxConfidence,
  });

  final int schemaVersion;
  final DateTime exportedAt;
  final String checksum;
  final List<BackupRuleItem> rules;
  final List<CharacterProfile> characterGlossary;
  final List<String> customSensitiveKeywords;
  final String namingTemplate;
  final double confidenceThreshold;
  final double referenceVerifyMaxConfidence;

  List<BackupRuleItem> get rulesWithReferenceNotice => rules
      .where((r) => r.referenceImageNames.isNotEmpty)
      .toList(growable: false);
}

/// 导入前的纯数据执行计划，供 UI 预览与落地执行复用。
class ConfigBackupImportPlan {
  const ConfigBackupImportPlan({
    required this.mode,
    required this.rulesToUpsert,
    required this.ruleIdsToDelete,
    required this.addedRuleCount,
    required this.updatedRuleCount,
    required this.skippedRuleCount,
    required this.addedCharacterCount,
    required this.updatedCharacterCount,
    required this.skippedCharacterCount,
    required this.nextSettings,
    required this.referenceImageReminderRules,
  });

  final BackupImportMode mode;
  final List<CategoryRuleModel> rulesToUpsert;
  final List<String> ruleIdsToDelete;
  final int addedRuleCount;
  final int updatedRuleCount;
  final int skippedRuleCount;
  final int addedCharacterCount;
  final int updatedCharacterCount;
  final int skippedCharacterCount;
  final AppSettings nextSettings;
  final List<String> referenceImageReminderRules;
}

/// 星匣相册纯 Dart 配置备份编解码器（Schema v1 + SHA-256 完整性校验）。
///
/// 安全红线：严禁读取、序列化、导出或反序列化任何 API Key 或鉴权凭据。
abstract final class ConfigBackupCodec {
  static const String appId = 'starfolio';
  static const int currentSchemaVersion = 1;

  /// 紧凑压缩备份短码前缀：`SFBK1:` + `base64Url(gzip(utf8(compactJson)))`。
  /// 单行无换行且体积较缩进 JSON 缩小 65%~75%，避免移动端剪贴板或输入法截断。
  static const String compactPrefix = 'SFBK1:';

  static const Set<String> _forbiddenSecretKeys = {
    'api_key',
    'apikey',
    'authorization',
    'bearer',
    'secret',
    'access_token',
    'token',
  };

  /// 从任意路径提取安全的文件名（屏蔽 Windows/Android 设备绝对路径）。
  static String extractFileNameOnly(String rawPath) {
    final trimmed = rawPath.trim();
    if (trimmed.isEmpty) return '';
    final normalized = trimmed.replaceAll('\\', '/');
    final parts = normalized.split('/').where((s) => s.trim().isNotEmpty);
    if (parts.isEmpty) return '';
    return parts.last.trim();
  }

  /// 将当前非系统规则与非敏感配置编码为带 checksum 的格式化 JSON 字符串。
  /// 绝对不读取或包含 `settings.apiKey`。
  static String encode({
    required List<CategoryRuleModel> customRules,
    required AppSettings settings,
    DateTime? exportedAt,
    bool pretty = true,
  }) {
    final safeRules = customRules
        .where((r) => !r.isSystem && !SystemCategories.isSystemId(r.id))
        .map(BackupRuleItem.fromCategoryRule)
        .map((r) => r.toJson())
        .toList(growable: false);

    final safeGlossary = settings.characterGlossary.map((c) {
      final json = c.toJson(includeLocalPaths: false);
      final refNames = c.referenceImages
          .map(extractFileNameOnly)
          .where((e) => e.isNotEmpty)
          .toList(growable: false);
      if (refNames.isNotEmpty) {
        json['reference_image_names'] = refNames;
      }
      return json;
    }).toList(growable: false);

    final safeKeywords = settings.customSensitiveKeywords
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList(growable: false);

    final namingTemplate = settings.namingTemplate.trim().isEmpty
        ? AppDefaults.defaultNamingTemplate
        : settings.namingTemplate.trim();

    final payloadMap = <String, dynamic>{
      'rules': safeRules,
      'character_glossary': safeGlossary,
      'custom_sensitive_keywords': safeKeywords,
      'naming_template': namingTemplate,
      'confidence_threshold': settings.confidenceThreshold.clamp(0.4, 0.95),
      'reference_verify_max_confidence':
          settings.referenceVerifyMaxConfidence.clamp(
        AppDefaults.minReferenceVerifySkipThreshold,
        AppDefaults.maxReferenceVerifySkipThreshold,
      ),
    };

    assert(!_containsForbiddenKey(payloadMap));

    final checksum = computeChecksum(payloadMap);
    final envelope = <String, dynamic>{
      'app': appId,
      'schema_version': currentSchemaVersion,
      'exported_at': (exportedAt ?? DateTime.now()).toUtc().toIso8601String(),
      'checksum': checksum,
      'payload': payloadMap,
    };

    if (pretty) {
      return const JsonEncoder.withIndent('  ').convert(envelope);
    }
    return jsonEncode(envelope);
  }

  /// 将当前非系统规则与非敏感配置编码为单行压缩备份短码（`SFBK1:` 前缀）。
  /// 绝对不读取或包含 `settings.apiKey`。
  static String encodeCompact({
    required List<CategoryRuleModel> customRules,
    required AppSettings settings,
    DateTime? exportedAt,
  }) {
    final compactJson = encode(
      customRules: customRules,
      settings: settings,
      exportedAt: exportedAt,
      pretty: false,
    );
    final compressed = gzip.encode(utf8.encode(compactJson));
    final encoded = base64UrlEncode(compressed);
    return '$compactPrefix$encoded';
  }

  /// 判断输入文本是否为 `SFBK1:` 压缩备份短码。
  static bool isCompactCode(String rawInput) {
    final cleaned = rawInput.replaceFirst('\uFEFF', '').trim();
    return cleaned.startsWith(compactPrefix);
  }

  /// 解析并校验备份内容：无缝支持 `SFBK1:` 压缩短码与原始明文 JSON（自动清理首尾空白与 BOM）。
  static ConfigBackupPayload decode(String rawJson) {
    var trimmed = rawJson.replaceFirst('\uFEFF', '').trim();
    if (trimmed.isEmpty) {
      throw const ConfigBackupException('备份内容为空，请先粘贴有效的备份码或 JSON 配置文本');
    }

    if (trimmed.startsWith(compactPrefix)) {
      final body = trimmed
          .substring(compactPrefix.length)
          .replaceAll(RegExp(r'\s+'), '');
      if (body.isEmpty) {
        throw const ConfigBackupException('备份码内容不完整，请确认已完整复制');
      }
      try {
        final normalized = base64Url.normalize(body);
        final compressed = base64Url.decode(normalized);
        final jsonBytes = gzip.decode(compressed);
        trimmed = utf8.decode(jsonBytes).replaceFirst('\uFEFF', '').trim();
      } on FormatException {
        throw const ConfigBackupException('备份码格式损坏，请确认已完整复制全部文本');
      } catch (_) {
        throw const ConfigBackupException('备份码解压失败，内容可能被截断或损坏');
      }
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException {
      throw const ConfigBackupException('JSON 格式损坏，请确认已完整复制全部文本');
    } catch (_) {
      throw const ConfigBackupException('无法解析备份内容，请检查是否为有效备份码或 JSON');
    }

    if (decoded is! Map) {
      throw const ConfigBackupException('备份结构无效：根节点必须是 JSON 对象');
    }

    final app = decoded['app']?.toString().trim() ?? '';
    if (app.isNotEmpty && app != appId) {
      throw ConfigBackupException('不支持的备份来源（app="$app"），仅支持星匣相册备份');
    }

    final schemaVersion = decoded['schema_version'];
    if (schemaVersion is! int) {
      throw const ConfigBackupException('备份缺少有效的 schema_version 字段');
    }
    if (schemaVersion != currentSchemaVersion) {
      throw ConfigBackupException(
        '不支持的备份版本（v$schemaVersion），当前仅支持 v$currentSchemaVersion',
      );
    }

    final checksum = decoded['checksum']?.toString().trim() ?? '';
    if (checksum.isEmpty) {
      throw const ConfigBackupException('备份缺少完整性校验码（checksum）');
    }

    final rawPayload = decoded['payload'];
    if (rawPayload is! Map) {
      throw const ConfigBackupException('备份缺少 payload 数据体');
    }
    final payloadMap = Map<String, dynamic>.from(rawPayload);

    final expectedChecksum = computeChecksum(payloadMap);
    if (checksum.toLowerCase() != expectedChecksum.toLowerCase()) {
      throw const ConfigBackupException('备份完整性校验失败：内容可能被截断或手动篡改');
    }

    final rawRules = payloadMap['rules'];
    if (rawRules is! List) {
      throw const ConfigBackupException('备份格式错误：rules 字段必须是列表');
    }
    final rules = <BackupRuleItem>[];
    for (var i = 0; i < rawRules.length; i++) {
      final parsed = BackupRuleItem.fromJson(rawRules[i], i + 1);
      if (parsed != null) {
        rules.add(parsed);
      }
    }

    final rawGlossary = payloadMap['character_glossary'];
    if (rawGlossary is! List) {
      throw const ConfigBackupException('备份格式错误：character_glossary 字段必须是列表');
    }
    final glossary = <CharacterProfile>[];
    for (final item in rawGlossary) {
      final parsed = CharacterProfile.fromJson(item);
      if (parsed != null) {
        glossary.add(parsed);
      }
    }

    final rawKeywords = payloadMap['custom_sensitive_keywords'];
    if (rawKeywords is! List) {
      throw const ConfigBackupException(
        '备份格式错误：custom_sensitive_keywords 字段必须是列表',
      );
    }
    final keywords = rawKeywords
        .map((e) => e?.toString().trim() ?? '')
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList(growable: false);

    final rawTemplate = payloadMap['naming_template']?.toString().trim() ?? '';
    final namingTemplate = rawTemplate.isEmpty
        ? AppDefaults.defaultNamingTemplate
        : rawTemplate;

    final rawConf = payloadMap['confidence_threshold'];
    if (rawConf is! num || rawConf.isNaN || rawConf.isInfinite) {
      throw const ConfigBackupException('备份格式错误：confidence_threshold 无效');
    }
    final confidenceThreshold = rawConf.toDouble().clamp(0.4, 0.95);

    final rawVerifyConf = payloadMap['reference_verify_max_confidence'];
    final referenceVerifyMaxConfidence =
        (rawVerifyConf is num && !rawVerifyConf.isNaN && !rawVerifyConf.isInfinite)
            ? rawVerifyConf.toDouble().clamp(
                AppDefaults.minReferenceVerifySkipThreshold,
                AppDefaults.maxReferenceVerifySkipThreshold,
              )
            : AppDefaults.defaultReferenceVerifySkipThreshold;

    final exportedAtRaw = decoded['exported_at']?.toString().trim() ?? '';
    final exportedAt = DateTime.tryParse(exportedAtRaw) ?? DateTime.now();

    return ConfigBackupPayload(
      schemaVersion: schemaVersion,
      exportedAt: exportedAt,
      checksum: checksum,
      rules: rules,
      characterGlossary: glossary,
      customSensitiveKeywords: keywords,
      namingTemplate: namingTemplate,
      confidenceThreshold: confidenceThreshold,
      referenceVerifyMaxConfidence: referenceVerifyMaxConfidence,
    );
  }

  /// 根据导入模式生成确定性的数据库与配置更新计划（始终保留本机 API Key 与系统兜底类）。
  static ConfigBackupImportPlan buildImportPlan({
    required ConfigBackupPayload backup,
    required List<CategoryRuleModel> existingRules,
    required AppSettings existingSettings,
    required BackupImportMode mode,
  }) {
    final nonSystemExisting = existingRules
        .where((r) => !r.isSystem && !SystemCategories.isSystemId(r.id))
        .toList(growable: false);

    final existingByName = <String, CategoryRuleModel>{
      for (final r in nonSystemExisting) _normKey(r.name): r,
    };
    final existingIds = <String>{for (final r in nonSystemExisting) r.id};

    final rulesToUpsert = <CategoryRuleModel>[];
    final ruleIdsToDelete = <String>[];
    final remappedRuleId = <String, String>{};
    final reminderRules = <String>[];

    var addedRules = 0;
    var updatedRules = 0;
    var skippedRules = 0;

    if (mode == BackupImportMode.replaceAll) {
      final keptIds = <String>{};
      var order = 1;
      for (final item in backup.rules) {
        final safeId = SystemCategories.isSystemId(item.id)
            ? const Uuid().v4()
            : item.id;
        keptIds.add(safeId);
        remappedRuleId[item.id] = safeId;
        rulesToUpsert.add(
          CategoryRuleModel(
            id: safeId,
            name: item.name,
            description: item.description,
            negativeHint: item.negativeHint,
            priority: order,
            referenceImages: const [],
            visualAnchorSummary: item.visualAnchorSummary,
            targetFolder: item.targetFolder,
            colorValue: item.colorValue,
            enabled: item.enabled,
            isSystem: false,
            pinned: item.pinned,
            coverMediaStoreId: '',
            sortOrder: order,
            updatedAt: item.updatedAt,
          ),
        );
        if (item.referenceImageNames.isNotEmpty) {
          reminderRules.add(item.name);
        }
        addedRules++;
        order++;
      }
      for (final old in nonSystemExisting) {
        if (!keptIds.contains(old.id)) {
          ruleIdsToDelete.add(old.id);
        }
      }
    } else {
      var nextOrder = nonSystemExisting.length + 1;
      final usedIds = Set<String>.from(existingIds);
      for (final item in backup.rules) {
        final key = _normKey(item.name);
        final matched = existingByName[key];
        if (matched != null) {
          remappedRuleId[item.id] = matched.id;
          if (mode == BackupImportMode.mergeKeepExisting) {
            skippedRules++;
            continue;
          }
          // 同名覆盖：沿用本机已有分类 ID，保留其现有已归类照片关联与本机有效参考样图。
          rulesToUpsert.add(
            matched.copyWith(
              name: item.name,
              description: item.description,
              negativeHint: item.negativeHint,
              visualAnchorSummary: item.visualAnchorSummary.isNotEmpty
                  ? item.visualAnchorSummary
                  : matched.visualAnchorSummary,
              targetFolder: item.targetFolder,
              colorValue: item.colorValue,
              enabled: item.enabled,
              pinned: item.pinned,
              updatedAt: item.updatedAt,
            ),
          );
          if (item.referenceImageNames.isNotEmpty &&
              matched.referenceImages.isEmpty) {
            reminderRules.add(item.name);
          }
          updatedRules++;
        } else {
          final safeId =
              (SystemCategories.isSystemId(item.id) || usedIds.contains(item.id))
                  ? const Uuid().v4()
                  : item.id;
          usedIds.add(safeId);
          remappedRuleId[item.id] = safeId;
          rulesToUpsert.add(
            CategoryRuleModel(
              id: safeId,
              name: item.name,
              description: item.description,
              negativeHint: item.negativeHint,
              priority: nextOrder,
              referenceImages: const [],
              visualAnchorSummary: item.visualAnchorSummary,
              targetFolder: item.targetFolder,
              colorValue: item.colorValue,
              enabled: item.enabled,
              isSystem: false,
              pinned: item.pinned,
              coverMediaStoreId: '',
              sortOrder: nextOrder,
              updatedAt: item.updatedAt,
            ),
          );
          if (item.referenceImageNames.isNotEmpty) {
            reminderRules.add(item.name);
          }
          addedRules++;
          nextOrder++;
        }
      }
    }

    // 合并或覆盖角色词典
    final mergedGlossary = <CharacterProfile>[];
    var addedChars = 0;
    var updatedChars = 0;
    var skippedChars = 0;

    CharacterProfile remapCharacter(
      CharacterProfile src, {
      String? keepId,
      List<String>? keepReferenceImages,
    }) {
      final mappedCatId = src.preferredCategoryId.trim().isEmpty
          ? ''
          : (remappedRuleId[src.preferredCategoryId.trim()] ??
              src.preferredCategoryId.trim());
      return src.copyWith(
        id: keepId ?? src.id,
        preferredCategoryId: mappedCatId,
        referenceImages: keepReferenceImages ?? const [],
      );
    }

    if (mode == BackupImportMode.replaceAll) {
      for (final c in backup.characterGlossary) {
        mergedGlossary.add(remapCharacter(c));
        addedChars++;
      }
    } else {
      mergedGlossary.addAll(existingSettings.characterGlossary);
      final indexByKey = <String, int>{};
      for (var i = 0; i < mergedGlossary.length; i++) {
        indexByKey[_charKey(mergedGlossary[i])] = i;
      }
      for (final incoming in backup.characterGlossary) {
        final key = _charKey(incoming);
        final existingIdx = indexByKey[key];
        if (existingIdx != null) {
          if (mode == BackupImportMode.mergeKeepExisting) {
            skippedChars++;
            continue;
          }
          final existingItem = mergedGlossary[existingIdx];
          mergedGlossary[existingIdx] = remapCharacter(
            incoming,
            keepId: existingItem.id,
            keepReferenceImages: existingItem.referenceImages,
          );
          updatedChars++;
        } else {
          indexByKey[key] = mergedGlossary.length;
          mergedGlossary.add(remapCharacter(incoming));
          addedChars++;
        }
      }
    }

    // 合并或覆盖自定义敏感词
    final List<String> mergedKeywords;
    if (mode == BackupImportMode.replaceAll) {
      mergedKeywords = List<String>.from(backup.customSensitiveKeywords);
    } else {
      final seen = <String>{};
      mergedKeywords = <String>[];
      for (final kw in [
        ...existingSettings.customSensitiveKeywords,
        ...backup.customSensitiveKeywords,
      ]) {
        final trimmed = kw.trim();
        if (trimmed.isNotEmpty && seen.add(trimmed)) {
          mergedKeywords.add(trimmed);
        }
      }
    }

    // 构建新配置：显式通过 existingSettings.copyWith，绝对不改动本机 apiKey。
    final nextSettings = existingSettings.copyWith(
      characterGlossary: mergedGlossary,
      customSensitiveKeywords: mergedKeywords,
      namingTemplate: backup.namingTemplate,
      confidenceThreshold: backup.confidenceThreshold,
      referenceVerifyMaxConfidence: backup.referenceVerifyMaxConfidence,
    );

    return ConfigBackupImportPlan(
      mode: mode,
      rulesToUpsert: rulesToUpsert,
      ruleIdsToDelete: ruleIdsToDelete,
      addedRuleCount: addedRules,
      updatedRuleCount: updatedRules,
      skippedRuleCount: skippedRules,
      addedCharacterCount: addedChars,
      updatedCharacterCount: updatedChars,
      skippedCharacterCount: skippedChars,
      nextSettings: nextSettings,
      referenceImageReminderRules: reminderRules,
    );
  }

  /// 对 payload 递归按键名排序后计算 SHA-256，避免缩进或键序差异导致误判。
  static String computeChecksum(Map<String, dynamic> payload) {
    final canonical = _canonicalize(payload);
    final raw = jsonEncode(canonical);
    return sha256.convert(utf8.encode(raw)).toString();
  }

  static Object? _canonicalize(Object? value) {
    if (value is Map) {
      final keys = value.keys.map((e) => e.toString()).toList()..sort();
      return <String, Object?>{
        for (final k in keys) k: _canonicalize(value[k]),
      };
    }
    if (value is List) {
      return value.map(_canonicalize).toList(growable: false);
    }
    return value;
  }

  static bool _containsForbiddenKey(Object? value) {
    if (value is Map) {
      for (final entry in value.entries) {
        final keyLower = entry.key.toString().trim().toLowerCase();
        if (_forbiddenSecretKeys.contains(keyLower)) {
          return true;
        }
        if (_containsForbiddenKey(entry.value)) return true;
      }
    } else if (value is List) {
      for (final item in value) {
        if (_containsForbiddenKey(item)) return true;
      }
    }
    return false;
  }

  static String _normKey(String raw) => raw.trim().toLowerCase();

  static String _charKey(CharacterProfile c) {
    final name = c.name.trim().toLowerCase();
    final work = c.work.trim().toLowerCase();
    return '$name|$work';
  }
}
