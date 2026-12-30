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
    required this.ocrText,
    required this.privacyFlag,
    required this.privacyHitReason,
    required this.status,
    this.errorMessage,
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
  final String ocrText;
  final bool privacyFlag;
  final String privacyHitReason;
  final String status;
  final String? errorMessage;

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

  String get displayTitle {
    final trimmed = suggestedName?.trim() ?? '';
    return trimmed.isNotEmpty ? trimmed : displayName;
  }
}

class LibraryStats {
  const LibraryStats({
    required this.totalPhotos,
    required this.classifiedCount,
    required this.pendingCount,
    required this.inboxCount,
    required this.sensitiveCount,
    required this.excludedCount,
    required this.totalPromptTokens,
    required this.totalCompletionTokens,
  });

  final int totalPhotos;
  final int classifiedCount;
  final int pendingCount;
  final int inboxCount;
  final int sensitiveCount;
  final int excludedCount;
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
}

enum RuleRerunScope {
  newOnly,
  uncategorizedAndLowConfidence,
  allExceptManual,
}
