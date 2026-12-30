abstract final class SystemCategories {
  static const String uncategorized = 'uncategorized';
  static const String excluded = 'excluded';

  static const String uncategorizedName = '未分类';
  static const String excludedName = '已排除';

  static const int uncategorizedColor = 0xFF64748B;
  static const int excludedColor = 0xFF94A3B8;

  static const Set<String> builtInIds = {uncategorized, excluded};

  static bool isSystemId(String id) => builtInIds.contains(id);
}

abstract final class AppDefaults {
  static const String appName = '星匣相册';
  static const String defaultBaseUrl =
      'https://dashscope.aliyuncs.com/compatible-mode/v1';
  static const String defaultPrimaryModel = 'qwen3-vl-flash';
  static const String defaultSecondaryModel = 'qwen3-vl-plus';
  static const double defaultConfidenceThreshold = 0.65;
  static const int defaultConcurrency = 3;
  static const int minConcurrency = 1;
  static const int maxConcurrency = 5;
  static const double defaultBudgetLimitCny = 0.0; // 0 表示不限制
  static const String defaultNamingTemplate = '{YYYYMMDD}_{分类}_{AI标题}';
  static const String defaultTargetFolderRoot = 'Pictures/Sorted';

  /// 估算单价（元 / 百万 Tokens），仅用于界面预算预估与展示，实际费用以平台账单为准。
  static const double flashInputPricePerMillionCny = 0.2;
  static const double flashOutputPricePerMillionCny = 1.6;
  static const int estimatedPromptTokensPerImage = 650;
  static const int estimatedCompletionTokensPerImage = 120;

  /// 缩略图压缩参数。
  static const int normalMaxSidePx = 512;
  static const int denseTextMaxSidePx = 768;
  static const int denseTextOcrCharThreshold = 60;
  static const int jpegQuality = 75;

  static const List<int> categoryPalette = [
    0xFF4F46E5, // 靛蓝
    0xFF7C3AED, // 紫罗兰
    0xFF0EA5E9, // 天空蓝
    0xFF0D9488, // 青绿
    0xFF16A34A, // 翠绿
    0xFFD97706, // 琥珀
    0xFFEA580C, // 暖橙
    0xFFDB2777, // 玫红
    0xFFE11D48, // 绯红
    0xFF6366F1, // 星芒蓝
  ];
}

abstract final class PhotoStatus {
  static const String pending = 'pending';
  static const String classified = 'classified';
  static const String sensitive = 'sensitive';
  static const String excluded = 'excluded';
  static const String missing = 'missing';
}
