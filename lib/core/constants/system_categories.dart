abstract final class SystemCategories {
  static const String uncategorized = 'uncategorized';
  static const String duplicates = 'duplicates';
  static const String excluded = 'excluded';
  static const String allPhotos = '__all__';
  static const String favorites = '__favorites__';
  static const String trash = '__trash__';
  static const String videos = '__videos__';

  static const String uncategorizedName = '待归类';
  static const String duplicatesName = '重复与相似';
  static const String excludedName = '隐私与排除';
  static const String allPhotosName = '全部照片';
  static const String favoritesName = '我的收藏';
  static const String trashName = '回收站';
  static const String videosName = '视频';

  static const int uncategorizedColor = 0xFF3B5BFF;
  static const int duplicatesColor = 0xFFD97706;
  static const int excludedColor = 0xFF64748B;
  static const int favoritesColor = 0xFFE11D48;
  static const int trashColor = 0xFFEF4444;
  static const int videosColor = 0xFF0EA5E9;

  static const Set<String> builtInIds = {uncategorized, duplicates, excluded};

  static bool isSystemId(String id) => builtInIds.contains(id);
}

abstract final class AppDefaults {
  static const String appName = '星匣相册';
  static const String appVersionName = '1.0.0';
  static const int appBuildNumber = 1;
  static String get appVersionDisplay => 'v$appVersionName ($appBuildNumber)';
  static const String defaultBaseUrl =
      'https://dashscope.aliyuncs.com/compatible-mode/v1';
  static const String defaultPrimaryModel = 'qwen3.5-flash';
  static const String defaultSecondaryModel = 'qwen3-vl-plus';
  static const Set<String> retiredBailianModels = {
    'qwen3-vl-flash',
    'qwen-vl-plus',
    'qwen-vl-max',
    'qwen-vl-plus-latest',
    'qwen-vl-max-latest',
  };
  static const double defaultConfidenceThreshold = 0.65;
  static const double autoPhysicalConfidenceThreshold = 0.85;
  static const double defaultReferenceVerifySkipThreshold = 0.90;
  static const double minReferenceVerifySkipThreshold = 0.60;
  static const double maxReferenceVerifySkipThreshold = 1.00;
  static const double referenceVerifyMinConfidence = 0.50;
  static const double referenceVerifyMaxConfidence = 0.80;
  static const List<String> presetModelIds = [
    'qwen3.5-flash',
    'qwen3.8-flash',
    'qwen3-vl-plus',
    'qwen3.7-plus',
    'qwen4-max',
  ];
  static const int nearDuplicateMaxHamming = 5;
  static const int defaultConcurrency = 3;
  static const int minConcurrency = 1;
  static const int maxConcurrency = 5;
  static const int maxDryRunSamples = 20;
  static const int maxReferenceImagesPerRule = 9;
  static const int maxVerifyRefImagesPerCandidate = 4;
  static const String defaultNamingTemplate = '{YYYYMMDD}_{分类}_{AI标题}';
  static const String defaultTargetFolderRoot = 'Pictures/Sorted';
  static const String defaultVideoFolder = 'Movies/Starfolio';
  static const Duration snackBarDuration = Duration(milliseconds: 1500);
  static const int defaultBackgroundScanIntervalMinutes = 60;
  static const List<int> backgroundScanIntervalOptionsMinutes = [15, 60, 360];

  /// 估算单价（元 / 百万 Tokens），仅用于界面预算预估与展示，实际费用以平台账单为准。
  static const double flashInputPricePerMillionCny = 0.2;
  static const double flashOutputPricePerMillionCny = 2.0;
  static const int estimatedPromptTokensPerImage = 650;
  static const int estimatedCompletionTokensPerImage = 120;

  /// 按模型 ID 返回百炼国内按量付费参考单价（元 / 百万 Tokens）。
  /// 支持带日期后缀的快照名（如 `qwen3.5-flash-2026-02-23`）。
  static ({double inputPerMillionCny, double outputPerMillionCny})
      pricingForModel(String? model) {
    final normalized = (model ?? '').trim().toLowerCase();
    if (normalized.startsWith('qwen4-max')) {
      return (inputPerMillionCny: 10.0, outputPerMillionCny: 30.0);
    }
    if (normalized.startsWith('qwen3.7-plus')) {
      return (inputPerMillionCny: 2.0, outputPerMillionCny: 8.0);
    }
    if (normalized.startsWith('qwen3-vl-plus')) {
      return (inputPerMillionCny: 1.0, outputPerMillionCny: 10.0);
    }
    if (normalized.startsWith('qwen3.8-flash')) {
      return (inputPerMillionCny: 0.8, outputPerMillionCny: 2.7);
    }
    if (normalized.startsWith('qwen3.5-flash')) {
      return (inputPerMillionCny: 0.2, outputPerMillionCny: 2.0);
    }
    return (
      inputPerMillionCny: flashInputPricePerMillionCny,
      outputPerMillionCny: flashOutputPricePerMillionCny,
    );
  }

  /// 缩略图压缩参数。
  static const int normalMaxSidePx = 512;
  static const int verifyMaxSidePx = 768;
  static const int denseTextMaxSidePx = 768;
  static const int denseTextOcrCharThreshold = 60;
  static const int jpegQuality = 75;

  static const List<int> categoryPalette = [
    0xFF3B5BFF, // 星匣靛蓝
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
  static const String video = 'video';
}

abstract final class MediaTypes {
  static const String image = 'image';
  static const String video = 'video';
}

abstract final class DuplicateKind {
  static const String none = '';
  static const String exact = 'exact';
  static const String similar = 'similar';
}

abstract final class PhysicalActionType {
  static const String move = 'move';
  static const String rename = 'rename';
  static const String moveAndRename = 'move_and_rename';

  static String label(String actionType) {
    switch (actionType) {
      case move:
        return '仅移动';
      case rename:
        return '仅重命名';
      default:
        return '移动并重命名';
    }
  }
}

abstract final class BackgroundAutoClassifyMode {
  static const String off = 'off';
  static const String chargingWifi = 'charging_wifi';
  static const String realtime = 'realtime';

  static const List<String> values = [off, chargingWifi, realtime];

  static String label(String mode) {
    switch (mode) {
      case chargingWifi:
        return '充电+Wi-Fi';
      case realtime:
        return '实时';
      default:
        return '关闭';
    }
  }

  static String normalize(String? raw) {
    switch (raw) {
      case chargingWifi:
      case realtime:
      case off:
        return raw!;
      default:
        return off;
    }
  }
}
