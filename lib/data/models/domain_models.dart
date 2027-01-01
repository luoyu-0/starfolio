import 'dart:convert';

class CategoryRuleModel {
  const CategoryRuleModel({
    required this.id,
    required this.name,
    required this.description,
    this.negativeHint = '',
    required this.priority,
    this.referenceImages = const [],
    this.visualAnchorSummary = '',
    this.targetFolder = '',
    required this.colorValue,
    this.enabled = true,
    this.isSystem = false,
    this.pinned = false,
    this.coverMediaStoreId = '',
    required this.sortOrder,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String description;
  final String negativeHint;
  final int priority;
  final List<String> referenceImages;
  final String visualAnchorSummary;
  final String targetFolder;
  final int colorValue;
  final bool enabled;
  final bool isSystem;
  final bool pinned;
  final String coverMediaStoreId;
  final int sortOrder;
  final DateTime updatedAt;

  String get referenceImagesJson => jsonEncode(referenceImages);

  CategoryRuleModel copyWith({
    String? id,
    String? name,
    String? description,
    String? negativeHint,
    int? priority,
    List<String>? referenceImages,
    String? visualAnchorSummary,
    String? targetFolder,
    int? colorValue,
    bool? enabled,
    bool? isSystem,
    bool? pinned,
    String? coverMediaStoreId,
    int? sortOrder,
    DateTime? updatedAt,
  }) {
    return CategoryRuleModel(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      negativeHint: negativeHint ?? this.negativeHint,
      priority: priority ?? this.priority,
      referenceImages: referenceImages ?? this.referenceImages,
      visualAnchorSummary: visualAnchorSummary ?? this.visualAnchorSummary,
      targetFolder: targetFolder ?? this.targetFolder,
      colorValue: colorValue ?? this.colorValue,
      enabled: enabled ?? this.enabled,
      isSystem: isSystem ?? this.isSystem,
      pinned: pinned ?? this.pinned,
      coverMediaStoreId: coverMediaStoreId ?? this.coverMediaStoreId,
      sortOrder: sortOrder ?? this.sortOrder,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

class CategorySummary {
  const CategorySummary({
    required this.category,
    required this.photoCount,
    this.coverMediaStoreId,
  });

  final CategoryRuleModel category;
  final int photoCount;
  final String? coverMediaStoreId;
}

/// 本机来源目录相册聚合摘要（按 MediaStore `relative_path` 归类）。
class SourceAlbumSummary {
  const SourceAlbumSummary({
    required this.relativePath,
    required this.displayName,
    required this.photoCount,
    required this.totalBytes,
    this.coverMediaStoreId,
    this.latestModifiedAt,
  });

  /// 标准化后的完整相对路径（如 `DCIM/Camera`、`Pictures/WeiXin`）。
  final String relativePath;

  /// 目录显示名（取相对路径末段，如 `Camera`、`Screenshots`、`WeiXin`）。
  final String displayName;
  final int photoCount;
  final int totalBytes;
  final String? coverMediaStoreId;
  final DateTime? latestModifiedAt;

  /// 标准化相对路径（统一正斜杠并去除首尾斜杠）。
  static String normalizeRelativePath(String raw) {
    return raw
        .trim()
        .replaceAll('\\', '/')
        .replaceAll(RegExp(r'^/+|/+$'), '');
  }

  /// 从标准化相对路径提取目录显示名。
  static String extractDisplayName(String relativePath) {
    final normalized = normalizeRelativePath(relativePath);
    if (normalized.isEmpty) return '未知相册';
    final segments = normalized.split('/').where((s) => s.isNotEmpty).toList();
    return segments.isEmpty ? '未知相册' : segments.last;
  }
}

/// 回收站存储占用与 30 天到期清理统计摘要。
class TrashStorageSummary {
  const TrashStorageSummary({
    required this.totalCount,
    required this.totalBytes,
    required this.expiredCount,
    required this.expiredPhotoIds,
  });

  static const TrashStorageSummary empty = TrashStorageSummary(
    totalCount: 0,
    totalBytes: 0,
    expiredCount: 0,
    expiredPhotoIds: [],
  );

  final int totalCount;
  final int totalBytes;
  final int expiredCount;
  final List<String> expiredPhotoIds;

  bool get isEmpty => totalCount <= 0;
  bool get hasExpired => expiredCount > 0;
}

class ParsedAiClassification {
  const ParsedAiClassification({
    required this.categoryId,
    required this.confidence,
    this.secondaryCategoryId,
    required this.suggestedName,
    required this.reason,
    required this.tags,
  });

  final String categoryId;
  final double confidence;
  final String? secondaryCategoryId;
  final String suggestedName;
  final String reason;
  final List<String> tags;
}

class PhotoScanSnapshot {
  const PhotoScanSnapshot({
    required this.id,
    required this.mediaStoreId,
    required this.dateModified,
    required this.fileSize,
    required this.fileHash,
    required this.perceptualHash,
    required this.status,
    required this.contentUri,
    this.mediaType = 'image',
    this.durationMs = 0,
    this.deletedAt,
  });

  final String id;
  final String mediaStoreId;
  final int dateModified;
  final int fileSize;
  final String fileHash;
  final String perceptualHash;
  final String status;
  final String contentUri;
  final String mediaType;
  final int durationMs;
  final int? deletedAt;

  bool get isVideo => mediaType == 'video';
  bool get isTrashed => deletedAt != null;
}

class PhotoWithClassification {
  const PhotoWithClassification({
    required this.photoId,
    required this.mediaStoreId,
    required this.contentUri,
    required this.relativePath,
    required this.displayName,
    required this.fileSize,
    this.dateTaken,
    required this.dateModified,
    required this.width,
    required this.height,
    required this.mimeType,
    this.mediaType = 'image',
    this.durationMs = 0,
    this.deletedAt,
    this.isFavorite = false,
    required this.ocrText,
    required this.privacyFlag,
    required this.privacyHitReason,
    required this.status,
    this.errorMessage,
    this.perceptualHash = '',
    this.duplicateGroupId,
    this.duplicateKind = '',
    this.categoryId,
    this.categoryName,
    this.categoryColorValue,
    this.confidence,
    this.secondaryCategoryId,
    this.suggestedName,
    this.reason,
    this.tags = const [],
    this.isManualOverride = false,
    this.modelName,
  });

  final String photoId;
  final String mediaStoreId;
  final String contentUri;
  final String relativePath;
  final String displayName;
  final int fileSize;
  final DateTime? dateTaken;
  final DateTime dateModified;
  final int width;
  final int height;
  final String mimeType;
  final String mediaType;
  final int durationMs;
  final DateTime? deletedAt;
  final bool isFavorite;
  final String ocrText;
  final bool privacyFlag;
  final String privacyHitReason;
  final String status;
  final String? errorMessage;
  final String perceptualHash;
  final String? duplicateGroupId;
  final String duplicateKind;

  final String? categoryId;
  final String? categoryName;
  final int? categoryColorValue;
  final double? confidence;
  final String? secondaryCategoryId;
  final String? suggestedName;
  final String? reason;
  final List<String> tags;
  final bool isManualOverride;
  final String? modelName;

  bool get isVideo => mediaType == 'video';
  bool get isTrashed => deletedAt != null;

  PhotoWithClassification copyWithFavorite(bool value) {
    return PhotoWithClassification(
      photoId: photoId,
      mediaStoreId: mediaStoreId,
      contentUri: contentUri,
      relativePath: relativePath,
      displayName: displayName,
      fileSize: fileSize,
      dateTaken: dateTaken,
      dateModified: dateModified,
      width: width,
      height: height,
      mimeType: mimeType,
      mediaType: mediaType,
      durationMs: durationMs,
      deletedAt: deletedAt,
      isFavorite: value,
      ocrText: ocrText,
      privacyFlag: privacyFlag,
      privacyHitReason: privacyHitReason,
      status: status,
      errorMessage: errorMessage,
      perceptualHash: perceptualHash,
      duplicateGroupId: duplicateGroupId,
      duplicateKind: duplicateKind,
      categoryId: categoryId,
      categoryName: categoryName,
      categoryColorValue: categoryColorValue,
      confidence: confidence,
      secondaryCategoryId: secondaryCategoryId,
      suggestedName: suggestedName,
      reason: reason,
      tags: tags,
      isManualOverride: isManualOverride,
      modelName: modelName,
    );
  }

  String get displayTitle {
    final trimmed = suggestedName?.trim() ?? '';
    return trimmed.isNotEmpty ? trimmed : displayName;
  }
}

class DuplicateGroup {
  const DuplicateGroup({
    required this.groupId,
    required this.kind,
    required this.photos,
    this.similarityPercent,
  });

  final String groupId;
  final String kind; // exact | similar
  final List<PhotoWithClassification> photos;
  final int? similarityPercent;

  bool get isExact => kind == 'exact';

  /// 组内最新时间（优先 `dateTaken`，缺省 `dateModified`），用于默认时间降序展示。
  DateTime get latestPhotoTime {
    var latest = DateTime.fromMillisecondsSinceEpoch(0);
    for (final p in photos) {
      final dt = p.dateTaken ?? p.dateModified;
      if (dt.isAfter(latest)) latest = dt;
    }
    return latest;
  }

  /// 是否包含截图或高文字信息图片（重要且误删成本高，优先置顶提示核对）。
  bool get hasScreenshotOrText {
    for (final p in photos) {
      final lowerPath = p.relativePath.toLowerCase();
      final lowerName = p.displayName.toLowerCase();
      if (lowerPath.contains('screenshot') ||
          lowerName.contains('screenshot') ||
          lowerPath.contains('截图') ||
          lowerPath.contains('截屏') ||
          lowerName.contains('截图') ||
          lowerName.contains('截屏')) {
        return true;
      }
      final ocrCompactLen =
          p.ocrText.replaceAll(RegExp(r'\s+'), '').runes.length;
      if (ocrCompactLen >= 12) return true;
      final catName = p.categoryName ?? '';
      if (catName.contains('截图') ||
          catName.contains('资料') ||
          catName.contains('笔记') ||
          catName.contains('文档') ||
          catName.contains('票据') ||
          catName.contains('账单')) {
        return true;
      }
    }
    return false;
  }

  /// 推荐保留分辨率最高、文件最大且最早拍摄的一张，其余作为默认待清理副本。
  String get recommendedKeepPhotoId {
    final sorted = List<PhotoWithClassification>.from(photos)
      ..sort((a, b) {
        final pxA = a.width * a.height;
        final pxB = b.width * b.height;
        if (pxA != pxB) return pxB.compareTo(pxA);
        if (a.fileSize != b.fileSize) return b.fileSize.compareTo(a.fileSize);
        return a.dateModified.compareTo(b.dateModified);
      });
    return sorted.first.photoId;
  }
}

class MoveLedgerItem {
  const MoveLedgerItem({
    required this.id,
    required this.batchId,
    required this.photoId,
    required this.photoDisplayName,
    required this.actionType,
    required this.srcPath,
    required this.dstPath,
    required this.originalMtime,
    required this.movedAt,
    this.revertedAt,
  });

  final String id;
  final String batchId;
  final String photoId;
  final String photoDisplayName;
  final String actionType;
  final String srcPath;
  final String dstPath;
  final int originalMtime;
  final DateTime movedAt;
  final DateTime? revertedAt;

  bool get isReverted => revertedAt != null;
}

class LibraryStats {
  const LibraryStats({
    required this.totalPhotos,
    required this.classifiedCount,
    required this.pendingCount,
    required this.sensitiveCount,
    required this.excludedCount,
    required this.duplicateCount,
    this.trashCount = 0,
    this.videoCount = 0,
    this.favoriteCount = 0,
    required this.totalPromptTokens,
    required this.totalCompletionTokens,
  });

  final int totalPhotos;
  final int classifiedCount;
  final int pendingCount;
  final int sensitiveCount;
  final int excludedCount;
  final int duplicateCount;
  final int trashCount;
  final int videoCount;
  final int favoriteCount;
  final int totalPromptTokens;
  final int totalCompletionTokens;
}

class DryRunResult {
  const DryRunResult({
    required this.assetId,
    required this.fileName,
    required this.albumName,
    required this.ocrText,
    required this.isSensitiveBlocked,
    this.sensitiveReason = '',
    this.categoryId,
    this.categoryName,
    this.confidence,
    this.secondaryCategoryName,
    this.suggestedName,
    this.renamedPreview,
    this.reason,
    this.tags = const [],
    this.errorMessage,
    this.promptTokens = 0,
    this.completionTokens = 0,
    this.wasVerified = false,
    this.modelName,
    this.verifyTriggerReason,
  });

  final String assetId;
  final String fileName;
  final String albumName;
  final String ocrText;
  final bool isSensitiveBlocked;
  final String sensitiveReason;
  final String? categoryId;
  final String? categoryName;
  final double? confidence;
  final String? secondaryCategoryName;
  final String? suggestedName;
  final String? renamedPreview;
  final String? reason;
  final List<String> tags;
  final String? errorMessage;
  final int promptTokens;
  final int completionTokens;
  final bool wasVerified;
  final String? modelName;
  final String? verifyTriggerReason;
}

enum RuleRerunScope {
  newOnly,
  uncategorizedAndLowConfidence,
  allExceptManual,
}

enum PhotoSortOrder {
  newestFirst,
  oldestFirst,
  largestFirst,
  confidenceDesc,
}

class PhotoSearchFilter {
  const PhotoSearchFilter({
    this.query = '',
    this.startTimeMs,
    this.endTimeMs,
    this.hasOcrOnly = false,
    this.orientation,
    this.mediaKind,
    this.sourceAlbum,
  });

  final String query;
  final int? startTimeMs;
  final int? endTimeMs;
  final bool hasOcrOnly;

  /// 'portrait' | 'landscape' | 'square'
  final String? orientation;

  /// 'gif' | 'screenshot'
  final String? mediaKind;
  final String? sourceAlbum;

  bool get hasAnyCriteria =>
      query.trim().isNotEmpty ||
      startTimeMs != null ||
      endTimeMs != null ||
      hasOcrOnly ||
      (orientation != null && orientation!.isNotEmpty) ||
      (mediaKind != null && mediaKind!.isNotEmpty) ||
      (sourceAlbum != null && sourceAlbum!.isNotEmpty);

  PhotoSearchFilter copyWith({
    String? query,
    int? startTimeMs,
    int? endTimeMs,
    bool clearTime = false,
    bool? hasOcrOnly,
    String? orientation,
    bool clearOrientation = false,
    String? mediaKind,
    bool clearMediaKind = false,
    String? sourceAlbum,
    bool clearSourceAlbum = false,
  }) {
    return PhotoSearchFilter(
      query: query ?? this.query,
      startTimeMs: clearTime ? null : (startTimeMs ?? this.startTimeMs),
      endTimeMs: clearTime ? null : (endTimeMs ?? this.endTimeMs),
      hasOcrOnly: hasOcrOnly ?? this.hasOcrOnly,
      orientation:
          clearOrientation ? null : (orientation ?? this.orientation),
      mediaKind: clearMediaKind ? null : (mediaKind ?? this.mediaKind),
      sourceAlbum:
          clearSourceAlbum ? null : (sourceAlbum ?? this.sourceAlbum),
    );
  }
}

/// 常驻角色命名词典条目（用于边缘角色与原创 OC 的精准跨换装命名及优先分类路由）。
class CharacterProfile {
  const CharacterProfile({
    required this.id,
    required this.name,
    this.work = '',
    this.traits = '',
    this.flexibleTraits = '',
    this.referenceImages = const [],
    this.preferredCategoryId = '',
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String work;
  final String traits;

  /// 可选：常见形态与允许浮动项（如 Q 版简化、二创画风、瞳色冷暖偏移、配饰省略）。
  final String flexibleTraits;

  /// 可选：0~4 张本地角色参考样图绝对路径（调用核验时自动拼贴为单张多态拼图）。
  final List<String> referenceImages;

  /// 可选：命中该角色核心外貌特征时优先归属的自定义分类 ID（为空表示仅辅助命名）。
  final String preferredCategoryId;
  final DateTime updatedAt;

  CharacterProfile copyWith({
    String? id,
    String? name,
    String? work,
    String? traits,
    String? flexibleTraits,
    List<String>? referenceImages,
    String? preferredCategoryId,
    DateTime? updatedAt,
  }) {
    return CharacterProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      work: work ?? this.work,
      traits: traits ?? this.traits,
      flexibleTraits: flexibleTraits ?? this.flexibleTraits,
      referenceImages: referenceImages ?? this.referenceImages,
      preferredCategoryId: preferredCategoryId ?? this.preferredCategoryId,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson({bool includeLocalPaths = true}) => {
        'id': id,
        'name': name.trim(),
        'work': work.trim(),
        'traits': traits.trim(),
        if (flexibleTraits.trim().isNotEmpty)
          'flexible_traits': flexibleTraits.trim(),
        if (includeLocalPaths && referenceImages.isNotEmpty)
          'reference_images': referenceImages,
        if (preferredCategoryId.trim().isNotEmpty)
          'preferred_category_id': preferredCategoryId.trim(),
        'updated_at': updatedAt.millisecondsSinceEpoch,
      };

  static CharacterProfile? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id']?.toString().trim() ?? '';
    final name = raw['name']?.toString().trim() ?? '';
    if (id.isEmpty || name.isEmpty) return null;
    final work = raw['work']?.toString().trim() ?? '';
    final traits = raw['traits']?.toString().trim() ?? '';
    final flexibleTraits = raw['flexible_traits']?.toString().trim() ?? '';
    final rawRefs = raw['reference_images'];
    final refs = <String>[];
    if (rawRefs is List) {
      for (final item in rawRefs) {
        final path = item?.toString().trim() ?? '';
        if (path.isNotEmpty && !refs.contains(path)) {
          refs.add(path);
        }
      }
    }
    final preferredCategoryId =
        raw['preferred_category_id']?.toString().trim() ?? '';
    final updatedMs = (raw['updated_at'] as num?)?.toInt() ?? 0;
    return CharacterProfile(
      id: id,
      name: name,
      work: work,
      traits: traits,
      flexibleTraits: flexibleTraits,
      referenceImages: refs.take(4).toList(growable: false),
      preferredCategoryId: preferredCategoryId,
      updatedAt: updatedMs > 0
          ? DateTime.fromMillisecondsSinceEpoch(updatedMs)
          : DateTime.now(),
    );
  }
}

/// 分模型 Token 与费用消耗统计项。
class ModelUsageStat {
  const ModelUsageStat({
    required this.model,
    required this.calls,
    required this.promptTokens,
    required this.completionTokens,
    required this.estimatedCostCny,
  });

  final String model;
  final int calls;
  final int promptTokens;
  final int completionTokens;
  final double estimatedCostCny;

  int get totalTokens => promptTokens + completionTokens;

  Map<String, dynamic> toJson() => {
        'model': model,
        'calls': calls,
        'prompt_tokens': promptTokens,
        'completion_tokens': completionTokens,
        'estimated_cost_cny': estimatedCostCny,
      };

  static ModelUsageStat? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final model = raw['model']?.toString().trim() ?? '';
    if (model.isEmpty) return null;
    return ModelUsageStat(
      model: model,
      calls: (raw['calls'] as num?)?.toInt() ?? 0,
      promptTokens: (raw['prompt_tokens'] as num?)?.toInt() ?? 0,
      completionTokens: (raw['completion_tokens'] as num?)?.toInt() ?? 0,
      estimatedCostCny: (raw['estimated_cost_cny'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

/// AI 调用业务渠道标识。
abstract final class UsageChannel {
  static const String primary = 'primary';
  static const String verify = 'verify';
  static const String dryRun = 'dry_run';
  static const String characterExtract = 'character_extract';
  static const String anchorExtract = 'anchor_extract';
  static const String background = 'background';
  static const String historical = 'historical';

  static String label(String channel) {
    switch (channel) {
      case primary:
        return '自动初判';
      case verify:
        return '样图复判';
      case dryRun:
        return '效果试测';
      case characterExtract:
        return '角色词典提取';
      case anchorExtract:
        return '视觉锚点提炼';
      case background:
        return '后台自动分类';
      case historical:
        return '历史分类累计';
      default:
        return channel.trim().isEmpty ? '其他调用' : channel.trim();
    }
  }
}

/// 分渠道 Token 与费用消耗统计项。
class ChannelUsageStat {
  const ChannelUsageStat({
    required this.channel,
    required this.calls,
    required this.promptTokens,
    required this.completionTokens,
    required this.estimatedCostCny,
  });

  final String channel;
  final int calls;
  final int promptTokens;
  final int completionTokens;
  final double estimatedCostCny;

  int get totalTokens => promptTokens + completionTokens;

  Map<String, dynamic> toJson() => {
        'channel': channel,
        'calls': calls,
        'prompt_tokens': promptTokens,
        'completion_tokens': completionTokens,
        'estimated_cost_cny': estimatedCostCny,
      };

  static ChannelUsageStat? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final channel = raw['channel']?.toString().trim() ?? '';
    if (channel.isEmpty) return null;
    return ChannelUsageStat(
      channel: channel,
      calls: (raw['calls'] as num?)?.toInt() ?? 0,
      promptTokens: (raw['prompt_tokens'] as num?)?.toInt() ?? 0,
      completionTokens: (raw['completion_tokens'] as num?)?.toInt() ?? 0,
      estimatedCostCny: (raw['estimated_cost_cny'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

/// 按自然日（`YYYY-MM-DD`）聚合的 Token 与费用消耗统计项。
class DailyUsageStat {
  const DailyUsageStat({
    required this.dateKey,
    required this.calls,
    required this.promptTokens,
    required this.completionTokens,
    required this.estimatedCostCny,
  });

  /// 本地自然日字符串，格式 `YYYY-MM-DD`。
  final String dateKey;
  final int calls;
  final int promptTokens;
  final int completionTokens;
  final double estimatedCostCny;

  int get totalTokens => promptTokens + completionTokens;

  Map<String, dynamic> toJson() => {
        'date_key': dateKey,
        'calls': calls,
        'prompt_tokens': promptTokens,
        'completion_tokens': completionTokens,
        'estimated_cost_cny': estimatedCostCny,
      };

  static DailyUsageStat? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final dateKey = raw['date_key']?.toString().trim() ?? '';
    if (dateKey.isEmpty) return null;
    return DailyUsageStat(
      dateKey: dateKey,
      calls: (raw['calls'] as num?)?.toInt() ?? 0,
      promptTokens: (raw['prompt_tokens'] as num?)?.toInt() ?? 0,
      completionTokens: (raw['completion_tokens'] as num?)?.toInt() ?? 0,
      estimatedCostCny: (raw['estimated_cost_cny'] as num?)?.toDouble() ?? 0.0,
    );
  }
}
