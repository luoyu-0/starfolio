import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/system_categories.dart';
import '../models/domain_models.dart';

/// 开发者模式下的非破坏性「首次使用预览」内存态开关。
///
/// 仅影响首页视图是否投影为冷启动新手引导，绝不删除、清空或篡改用户真实 API Key、分类规则或相册数据，
/// 且在退出开发者模式或冷重启后自动恢复为 `false`。
final previewFirstLaunchProvider = StateProvider<bool>((ref) => false);

class AppSettings {
  const AppSettings({
    this.baseUrl = AppDefaults.defaultBaseUrl,
    this.apiKey = '',
    this.primaryModel = AppDefaults.defaultPrimaryModel,
    this.secondaryModel = AppDefaults.defaultSecondaryModel,
    this.confidenceThreshold = AppDefaults.defaultConfidenceThreshold,
    this.referenceVerifyMaxConfidence =
        AppDefaults.defaultReferenceVerifySkipThreshold,
    this.concurrency = AppDefaults.defaultConcurrency,
    this.namingTemplate = AppDefaults.defaultNamingTemplate,
    this.privacyFilterEnabled = true,
    this.customSensitiveKeywords = const [],
    this.excludedAlbums = const [],
    this.themeMode = ThemeMode.system,
    this.totalPromptTokens = 0,
    this.totalCompletionTokens = 0,
    this.estimatedCostCny = 0.0,
    this.lastRuleSetHash = '',
    this.autoPhysicalOrganize = false,
    this.physicalActionMode = PhysicalActionType.moveAndRename,
    this.cameraVirtualOnly = true,
    this.cameraRiskConfirmed = false,
    this.backgroundScanEnabled = false,
    this.backgroundAutoClassifyMode = BackgroundAutoClassifyMode.off,
    this.backgroundScanIntervalMinutes =
        AppDefaults.defaultBackgroundScanIntervalMinutes,
    this.savedSignaturesJson = const [],
    this.searchHistory = const [],
    this.aiDiagnosticLogEnabled = false,
    this.developerModeEnabled = false,
    this.excludeAppResourceDirs = true,
    this.scanUserDirsOnly = false,
    this.characterGlossary = const [],
    this.modelUsageStats = const {},
    this.channelUsageStats = const {},
    this.dailyUsageStats = const {},
    this.defaultFolderOpenerId = '',
    this.defaultFolderOpenerLabel = '',
  });

  final String baseUrl;
  final String apiKey;
  final String primaryModel;
  final String secondaryModel;
  final double confidenceThreshold;
  final double referenceVerifyMaxConfidence;
  final int concurrency;
  final String namingTemplate;
  final bool privacyFilterEnabled;
  final List<String> customSensitiveKeywords;
  final List<String> excludedAlbums;
  final ThemeMode themeMode;
  final int totalPromptTokens;
  final int totalCompletionTokens;
  final double estimatedCostCny;
  final String lastRuleSetHash;
  final bool autoPhysicalOrganize;
  final String physicalActionMode;
  final bool cameraVirtualOnly;
  final bool cameraRiskConfirmed;
  final bool backgroundScanEnabled;
  final String backgroundAutoClassifyMode;
  final int backgroundScanIntervalMinutes;
  final List<String> savedSignaturesJson;
  final List<String> searchHistory;

  bool get backgroundAutoClassify =>
      backgroundAutoClassifyMode != BackgroundAutoClassifyMode.off;

  int get backgroundIntervalHours =>
      (backgroundScanIntervalMinutes / 60).round().clamp(1, 24);
  final bool aiDiagnosticLogEnabled;
  final bool developerModeEnabled;
  final bool excludeAppResourceDirs;
  final bool scanUserDirsOnly;
  final List<CharacterProfile> characterGlossary;
  final Map<String, ModelUsageStat> modelUsageStats;
  final Map<String, ChannelUsageStat> channelUsageStats;
  final Map<String, DailyUsageStat> dailyUsageStats;
  final String defaultFolderOpenerId;
  final String defaultFolderOpenerLabel;

  bool get hasDefaultFolderOpener => defaultFolderOpenerId.trim().isNotEmpty;

  bool get hasApiKey => apiKey.trim().isNotEmpty;

  static String formatDateKey(DateTime dt) {
    final local = dt.toLocal();
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static double estimateCostCny({
    required int promptTokens,
    required int completionTokens,
    String? model,
  }) {
    final pricing = AppDefaults.pricingForModel(
      model ?? AppDefaults.defaultPrimaryModel,
    );
    return (promptTokens / 1000000.0) * pricing.inputPerMillionCny +
        (completionTokens / 1000000.0) * pricing.outputPerMillionCny;
  }

  static double estimateBatchCostCny(int imageCount, {String? model}) {
    return estimateCostCny(
      promptTokens: imageCount * AppDefaults.estimatedPromptTokensPerImage,
      completionTokens:
          imageCount * AppDefaults.estimatedCompletionTokensPerImage,
      model: model,
    );
  }

  AppSettings copyWith({
    String? baseUrl,
    String? apiKey,
    String? primaryModel,
    String? secondaryModel,
    double? confidenceThreshold,
    double? referenceVerifyMaxConfidence,
    int? concurrency,
    String? namingTemplate,
    bool? privacyFilterEnabled,
    List<String>? customSensitiveKeywords,
    List<String>? excludedAlbums,
    ThemeMode? themeMode,
    int? totalPromptTokens,
    int? totalCompletionTokens,
    double? estimatedCostCny,
    String? lastRuleSetHash,
    bool? autoPhysicalOrganize,
    String? physicalActionMode,
    bool? cameraVirtualOnly,
    bool? cameraRiskConfirmed,
    bool? backgroundScanEnabled,
    String? backgroundAutoClassifyMode,
    int? backgroundScanIntervalMinutes,
    List<String>? savedSignaturesJson,
    List<String>? searchHistory,
    bool? aiDiagnosticLogEnabled,
    bool? developerModeEnabled,
    bool? excludeAppResourceDirs,
    bool? scanUserDirsOnly,
    List<CharacterProfile>? characterGlossary,
    Map<String, ModelUsageStat>? modelUsageStats,
    Map<String, ChannelUsageStat>? channelUsageStats,
    Map<String, DailyUsageStat>? dailyUsageStats,
    String? defaultFolderOpenerId,
    String? defaultFolderOpenerLabel,
  }) {
    return AppSettings(
      baseUrl: baseUrl ?? this.baseUrl,
      apiKey: apiKey ?? this.apiKey,
      primaryModel: primaryModel ?? this.primaryModel,
      secondaryModel: secondaryModel ?? this.secondaryModel,
      confidenceThreshold: confidenceThreshold ?? this.confidenceThreshold,
      referenceVerifyMaxConfidence:
          referenceVerifyMaxConfidence ?? this.referenceVerifyMaxConfidence,
      concurrency: concurrency ?? this.concurrency,
      namingTemplate: namingTemplate ?? this.namingTemplate,
      privacyFilterEnabled: privacyFilterEnabled ?? this.privacyFilterEnabled,
      customSensitiveKeywords:
          customSensitiveKeywords ?? this.customSensitiveKeywords,
      excludedAlbums: excludedAlbums ?? this.excludedAlbums,
      themeMode: themeMode ?? this.themeMode,
      totalPromptTokens: totalPromptTokens ?? this.totalPromptTokens,
      totalCompletionTokens:
          totalCompletionTokens ?? this.totalCompletionTokens,
      estimatedCostCny: estimatedCostCny ?? this.estimatedCostCny,
      lastRuleSetHash: lastRuleSetHash ?? this.lastRuleSetHash,
      autoPhysicalOrganize: autoPhysicalOrganize ?? this.autoPhysicalOrganize,
      physicalActionMode: physicalActionMode ?? this.physicalActionMode,
      cameraVirtualOnly: cameraVirtualOnly ?? this.cameraVirtualOnly,
      cameraRiskConfirmed: cameraRiskConfirmed ?? this.cameraRiskConfirmed,
      backgroundScanEnabled:
          backgroundScanEnabled ?? this.backgroundScanEnabled,
      backgroundAutoClassifyMode:
          backgroundAutoClassifyMode ?? this.backgroundAutoClassifyMode,
      backgroundScanIntervalMinutes:
          backgroundScanIntervalMinutes ?? this.backgroundScanIntervalMinutes,
      savedSignaturesJson: savedSignaturesJson ?? this.savedSignaturesJson,
      searchHistory: searchHistory ?? this.searchHistory,
      aiDiagnosticLogEnabled:
          aiDiagnosticLogEnabled ?? this.aiDiagnosticLogEnabled,
      developerModeEnabled: developerModeEnabled ?? this.developerModeEnabled,
      excludeAppResourceDirs:
          excludeAppResourceDirs ?? this.excludeAppResourceDirs,
      scanUserDirsOnly: scanUserDirsOnly ?? this.scanUserDirsOnly,
      characterGlossary: characterGlossary ?? this.characterGlossary,
      modelUsageStats: modelUsageStats ?? this.modelUsageStats,
      channelUsageStats: channelUsageStats ?? this.channelUsageStats,
      dailyUsageStats: dailyUsageStats ?? this.dailyUsageStats,
      defaultFolderOpenerId:
          defaultFolderOpenerId ?? this.defaultFolderOpenerId,
      defaultFolderOpenerLabel:
          defaultFolderOpenerLabel ?? this.defaultFolderOpenerLabel,
    );
  }
}

class SettingsRepository {
  SettingsRepository({
    this._prefs,
    FlutterSecureStorage? secureStorage,
  }) : _secureStorage = secureStorage ?? const FlutterSecureStorage();

  SharedPreferences? _prefs;
  final FlutterSecureStorage _secureStorage;

  static const _kApiKey = 'starfolio_api_key';
  static const _kBaseUrl = 'base_url';
  static const _kPrimaryModel = 'primary_model';
  static const _kSecondaryModel = 'secondary_model';
  static const _kConfidenceThreshold = 'confidence_threshold';
  static const _kReferenceVerifyMaxConfidence =
      'reference_verify_max_confidence';
  static const _kConcurrency = 'concurrency';
  static const _kNamingTemplate = 'naming_template';
  static const _kPrivacyEnabled = 'privacy_filter_enabled';
  static const _kCustomKeywords = 'custom_sensitive_keywords';
  static const _kExcludedAlbums = 'excluded_albums';
  static const _kThemeMode = 'theme_mode';
  static const _kPromptTokens = 'total_prompt_tokens';
  static const _kCompletionTokens = 'total_completion_tokens';
  static const _kEstimatedCost = 'estimated_cost_cny';
  static const _kLastRuleHash = 'last_rule_set_hash';
  static const _kAutoPhysical = 'auto_physical_organize';
  static const _kPhysicalAction = 'physical_action_mode';
  static const _kCameraVirtualOnly = 'camera_virtual_only';
  static const _kCameraRiskConfirmed = 'camera_risk_confirmed';
  static const _kBgScanEnabled = 'background_scan_enabled';
  static const _kBgAutoClassify = 'background_auto_classify';
  static const _kBgAutoClassifyMode = 'background_auto_classify_mode';
  static const _kBgIntervalHours = 'background_interval_hours';
  static const _kBgIntervalMinutes = 'background_scan_interval_minutes';
  static const _kSavedSignatures = 'saved_signatures_json';
  static const _kSearchHistory = 'search_history';
  static const _kAiDiagnosticLogEnabled = 'ai_diagnostic_log_enabled';
  static const _kDeveloperModeEnabled = 'developer_mode_enabled';
  static const _kExcludeAppResourceDirs = 'exclude_app_resource_dirs';
  static const _kScanUserDirsOnly = 'scan_user_dirs_only';
  static const _kScanUserDirsOnlyMigratedV2 = 'scan_user_dirs_only_migrated_v2';
  static const _kCharacterGlossary = 'character_glossary';
  static const _kModelUsageStats = 'model_usage_stats';
  static const _kChannelUsageStats = 'channel_usage_stats';
  static const _kDailyUsageStats = 'daily_usage_stats';
  static const _kDefaultFolderOpenerId = 'default_folder_opener_id';
  static const _kDefaultFolderOpenerLabel = 'default_folder_opener_label';
  static const int maxRetainedDailyStatsDays = 90;

  Future<SharedPreferences> _ensurePrefs() async {
    return _prefs ??= await SharedPreferences.getInstance();
  }

  static bool _isBailianEndpoint(String baseUrl) {
    final normalized = baseUrl.trim().toLowerCase();
    return normalized.isEmpty || normalized.contains('aliyuncs.com');
  }

  Future<AppSettings> load() async {
    final prefs = await _ensurePrefs();
    String apiKey = '';
    try {
      apiKey = await _secureStorage.read(key: _kApiKey) ?? '';
    } catch (_) {
      apiKey = '';
    }
    final baseUrl = prefs.getString(_kBaseUrl) ?? AppDefaults.defaultBaseUrl;
    var primaryModel =
        prefs.getString(_kPrimaryModel) ?? AppDefaults.defaultPrimaryModel;
    var secondaryModel =
        prefs.getString(_kSecondaryModel) ?? AppDefaults.defaultSecondaryModel;

    // 仅在阿里云百炼域名下自动迁移已停服下线的旧模型，避免覆盖安装后继续触发 404。
    if (_isBailianEndpoint(baseUrl)) {
      if (AppDefaults.retiredBailianModels
          .contains(primaryModel.trim().toLowerCase())) {
        primaryModel = AppDefaults.defaultPrimaryModel;
        await prefs.setString(_kPrimaryModel, primaryModel);
      }
      if (AppDefaults.retiredBailianModels
          .contains(secondaryModel.trim().toLowerCase())) {
        secondaryModel = AppDefaults.defaultSecondaryModel;
        await prefs.setString(_kSecondaryModel, secondaryModel);
      }
    }

    // 一次性迁移：取消旧版默认将非标准目录自动归入「隐私与排除」的限制，
    // 改由用户在设置或新手引导中按需勾选排除相册；用户后续手动开启仍正常生效。
    var scanUserDirsOnly = prefs.getBool(_kScanUserDirsOnly) ?? false;
    final migratedScanUserDirs =
        prefs.getBool(_kScanUserDirsOnlyMigratedV2) ?? false;
    if (!migratedScanUserDirs) {
      scanUserDirsOnly = false;
      await prefs.setBool(_kScanUserDirsOnly, false);
      await prefs.setBool(_kScanUserDirsOnlyMigratedV2, true);
    }

    final rawClassifyMode = prefs.getString(_kBgAutoClassifyMode);
    final migratedClassifyMode = rawClassifyMode != null
        ? BackgroundAutoClassifyMode.normalize(rawClassifyMode)
        : ((prefs.getBool(_kBgAutoClassify) ?? false)
            ? BackgroundAutoClassifyMode.chargingWifi
            : BackgroundAutoClassifyMode.off);

    final rawIntervalMinutes = prefs.getInt(_kBgIntervalMinutes);
    final migratedIntervalMinutes = (rawIntervalMinutes ??
            ((prefs.getInt(_kBgIntervalHours) != null)
                ? prefs.getInt(_kBgIntervalHours)! * 60
                : AppDefaults.defaultBackgroundScanIntervalMinutes))
        .clamp(15, 1440);

    return AppSettings(
      baseUrl: baseUrl,
      apiKey: apiKey,
      primaryModel: primaryModel,
      secondaryModel: secondaryModel,
      confidenceThreshold: prefs.getDouble(_kConfidenceThreshold) ??
          AppDefaults.defaultConfidenceThreshold,
      referenceVerifyMaxConfidence:
          (prefs.getDouble(_kReferenceVerifyMaxConfidence) ??
                  AppDefaults.defaultReferenceVerifySkipThreshold)
              .clamp(
        AppDefaults.minReferenceVerifySkipThreshold,
        AppDefaults.maxReferenceVerifySkipThreshold,
      ),
      concurrency: (prefs.getInt(_kConcurrency) ?? AppDefaults.defaultConcurrency)
          .clamp(AppDefaults.minConcurrency, AppDefaults.maxConcurrency),
      namingTemplate: prefs.getString(_kNamingTemplate) ??
          AppDefaults.defaultNamingTemplate,
      privacyFilterEnabled: prefs.getBool(_kPrivacyEnabled) ?? true,
      customSensitiveKeywords:
          _decodeStringList(prefs.getString(_kCustomKeywords)),
      excludedAlbums: _decodeStringList(prefs.getString(_kExcludedAlbums)),
      themeMode: _decodeThemeMode(prefs.getString(_kThemeMode)),
      totalPromptTokens: prefs.getInt(_kPromptTokens) ?? 0,
      totalCompletionTokens: prefs.getInt(_kCompletionTokens) ?? 0,
      estimatedCostCny: prefs.getDouble(_kEstimatedCost) ?? 0.0,
      lastRuleSetHash: prefs.getString(_kLastRuleHash) ?? '',
      autoPhysicalOrganize: prefs.getBool(_kAutoPhysical) ?? false,
      physicalActionMode:
          prefs.getString(_kPhysicalAction) ?? PhysicalActionType.moveAndRename,
      cameraVirtualOnly: prefs.getBool(_kCameraVirtualOnly) ?? true,
      cameraRiskConfirmed: prefs.getBool(_kCameraRiskConfirmed) ?? false,
      backgroundScanEnabled: prefs.getBool(_kBgScanEnabled) ?? false,
      backgroundAutoClassifyMode: migratedClassifyMode,
      backgroundScanIntervalMinutes: migratedIntervalMinutes,
      savedSignaturesJson:
          _decodeStringList(prefs.getString(_kSavedSignatures)),
      searchHistory: _decodeStringList(prefs.getString(_kSearchHistory)),
      aiDiagnosticLogEnabled:
          prefs.getBool(_kAiDiagnosticLogEnabled) ?? false,
      developerModeEnabled: prefs.getBool(_kDeveloperModeEnabled) ?? false,
      excludeAppResourceDirs:
          prefs.getBool(_kExcludeAppResourceDirs) ?? true,
      scanUserDirsOnly: scanUserDirsOnly,
      characterGlossary:
          _decodeCharacterGlossary(prefs.getString(_kCharacterGlossary)),
      modelUsageStats:
          _decodeModelUsageStats(prefs.getString(_kModelUsageStats)),
      channelUsageStats:
          _decodeChannelUsageStats(prefs.getString(_kChannelUsageStats)),
      dailyUsageStats:
          _decodeDailyUsageStats(prefs.getString(_kDailyUsageStats)),
      defaultFolderOpenerId:
          prefs.getString(_kDefaultFolderOpenerId)?.trim() ?? '',
      defaultFolderOpenerLabel:
          prefs.getString(_kDefaultFolderOpenerLabel)?.trim() ?? '',
    );
  }

  Future<void> save(AppSettings settings) async {
    final prefs = await _ensurePrefs();
    await _secureStorage.write(key: _kApiKey, value: settings.apiKey.trim());
    await prefs.setString(_kBaseUrl, settings.baseUrl.trim());
    await prefs.setString(_kPrimaryModel, settings.primaryModel.trim());
    await prefs.setString(_kSecondaryModel, settings.secondaryModel.trim());
    await prefs.setDouble(_kConfidenceThreshold, settings.confidenceThreshold);
    await prefs.setDouble(
      _kReferenceVerifyMaxConfidence,
      settings.referenceVerifyMaxConfidence,
    );
    await prefs.setInt(_kConcurrency, settings.concurrency);
    await prefs.setString(_kNamingTemplate, settings.namingTemplate.trim());
    await prefs.setBool(_kPrivacyEnabled, settings.privacyFilterEnabled);
    await prefs.setString(
      _kCustomKeywords,
      jsonEncode(settings.customSensitiveKeywords),
    );
    await prefs.setString(_kExcludedAlbums, jsonEncode(settings.excludedAlbums));
    await prefs.setString(_kThemeMode, settings.themeMode.name);
    // 用量统计字段仅通过 saveUsageOnly / recordTokenUsageDelta 写入，避免前台改设置覆写后台 Isolate 记账。
    await prefs.setString(_kLastRuleHash, settings.lastRuleSetHash);
    await prefs.setBool(_kAutoPhysical, settings.autoPhysicalOrganize);
    await prefs.setString(_kPhysicalAction, settings.physicalActionMode);
    await prefs.setBool(_kCameraVirtualOnly, settings.cameraVirtualOnly);
    await prefs.setBool(_kCameraRiskConfirmed, settings.cameraRiskConfirmed);
    await prefs.setBool(_kBgScanEnabled, settings.backgroundScanEnabled);
    await prefs.setBool(_kBgAutoClassify, settings.backgroundAutoClassify);
    await prefs.setString(
      _kBgAutoClassifyMode,
      BackgroundAutoClassifyMode.normalize(settings.backgroundAutoClassifyMode),
    );
    await prefs.setInt(
      _kBgIntervalMinutes,
      settings.backgroundScanIntervalMinutes.clamp(15, 1440),
    );
    await prefs.setInt(_kBgIntervalHours, settings.backgroundIntervalHours);
    await prefs.setString(
      _kSavedSignatures,
      jsonEncode(settings.savedSignaturesJson),
    );
    await prefs.setString(_kSearchHistory, jsonEncode(settings.searchHistory));
    await prefs.setBool(
      _kAiDiagnosticLogEnabled,
      settings.aiDiagnosticLogEnabled,
    );
    await prefs.setBool(
      _kDeveloperModeEnabled,
      settings.developerModeEnabled,
    );
    await prefs.setBool(
      _kExcludeAppResourceDirs,
      settings.excludeAppResourceDirs,
    );
    await prefs.setBool(
      _kScanUserDirsOnly,
      settings.scanUserDirsOnly,
    );
    await prefs.setBool(_kScanUserDirsOnlyMigratedV2, true);
    await prefs.setString(
      _kCharacterGlossary,
      jsonEncode(
        settings.characterGlossary.map((e) => e.toJson()).toList(growable: false),
      ),
    );
    await prefs.setString(
      _kDefaultFolderOpenerId,
      settings.defaultFolderOpenerId.trim(),
    );
    await prefs.setString(
      _kDefaultFolderOpenerLabel,
      settings.defaultFolderOpenerLabel.trim(),
    );
  }

  /// 仅从磁盘刷新 6 个用量统计字段，避免前台旧缓存遮蔽后台 Isolate 记账。
  Future<AppSettings> reloadUsageOnly(AppSettings current) async {
    final prefs = await _ensurePrefs();
    try {
      await prefs.reload();
    } catch (_) {
      // 忽略测试环境 mock 实现差异。
    }
    return current.copyWith(
      totalPromptTokens: prefs.getInt(_kPromptTokens) ?? 0,
      totalCompletionTokens: prefs.getInt(_kCompletionTokens) ?? 0,
      estimatedCostCny: prefs.getDouble(_kEstimatedCost) ?? 0.0,
      modelUsageStats:
          _decodeModelUsageStats(prefs.getString(_kModelUsageStats)),
      channelUsageStats:
          _decodeChannelUsageStats(prefs.getString(_kChannelUsageStats)),
      dailyUsageStats:
          _decodeDailyUsageStats(prefs.getString(_kDailyUsageStats)),
    );
  }

  /// 原子刷新磁盘缓存后按增量累加 Token 与费用统计，彻底隔离前后台并发写冲突。
  Future<AppSettings> recordTokenUsageDelta({
    required int promptTokens,
    required int completionTokens,
    required String model,
    double? overrideCostCny,
    String channel = UsageChannel.primary,
    DateTime? timestamp,
    AppSettings? fallbackBase,
  }) async {
    final prefs = await _ensurePrefs();
    try {
      await prefs.reload();
    } catch (_) {
      // 忽略测试环境 mock 实现差异。
    }
    final effectiveModel = model.trim().isEmpty
        ? AppDefaults.defaultPrimaryModel
        : model.trim();
    final effectiveChannel =
        channel.trim().isEmpty ? UsageChannel.primary : channel.trim();
    final dateKey = AppSettings.formatDateKey(timestamp ?? DateTime.now());
    final deltaCost = overrideCostCny ??
        AppSettings.estimateCostCny(
          promptTokens: promptTokens,
          completionTokens: completionTokens,
          model: effectiveModel,
        );

    final basePrompt = prefs.getInt(_kPromptTokens) ?? 0;
    final baseCompletion = prefs.getInt(_kCompletionTokens) ?? 0;
    final baseCost = prefs.getDouble(_kEstimatedCost) ?? 0.0;
    final updatedStats = Map<String, ModelUsageStat>.from(
      _decodeModelUsageStats(prefs.getString(_kModelUsageStats)),
    );
    final prev = updatedStats[effectiveModel];
    updatedStats[effectiveModel] = ModelUsageStat(
      model: effectiveModel,
      calls: (prev?.calls ?? 0) + 1,
      promptTokens: (prev?.promptTokens ?? 0) + promptTokens,
      completionTokens: (prev?.completionTokens ?? 0) + completionTokens,
      estimatedCostCny: (prev?.estimatedCostCny ?? 0.0) + deltaCost,
    );

    final updatedChannels = Map<String, ChannelUsageStat>.from(
      _decodeChannelUsageStats(prefs.getString(_kChannelUsageStats)),
    );
    final prevCh = updatedChannels[effectiveChannel];
    updatedChannels[effectiveChannel] = ChannelUsageStat(
      channel: effectiveChannel,
      calls: (prevCh?.calls ?? 0) + 1,
      promptTokens: (prevCh?.promptTokens ?? 0) + promptTokens,
      completionTokens: (prevCh?.completionTokens ?? 0) + completionTokens,
      estimatedCostCny: (prevCh?.estimatedCostCny ?? 0.0) + deltaCost,
    );

    final updatedDaily = Map<String, DailyUsageStat>.from(
      _decodeDailyUsageStats(prefs.getString(_kDailyUsageStats)),
    );
    final prevDay = updatedDaily[dateKey];
    updatedDaily[dateKey] = DailyUsageStat(
      dateKey: dateKey,
      calls: (prevDay?.calls ?? 0) + 1,
      promptTokens: (prevDay?.promptTokens ?? 0) + promptTokens,
      completionTokens: (prevDay?.completionTokens ?? 0) + completionTokens,
      estimatedCostCny: (prevDay?.estimatedCostCny ?? 0.0) + deltaCost,
    );
    if (updatedDaily.length > maxRetainedDailyStatsDays) {
      final sortedKeys = updatedDaily.keys.toList()..sort();
      final dropCount = sortedKeys.length - maxRetainedDailyStatsDays;
      for (var i = 0; i < dropCount; i++) {
        updatedDaily.remove(sortedKeys[i]);
      }
    }

    final merged = (fallbackBase ?? const AppSettings()).copyWith(
      totalPromptTokens: basePrompt + promptTokens,
      totalCompletionTokens: baseCompletion + completionTokens,
      estimatedCostCny: baseCost + deltaCost,
      modelUsageStats: updatedStats,
      channelUsageStats: updatedChannels,
      dailyUsageStats: updatedDaily,
    );
    await saveUsageOnly(merged);
    return merged;
  }

  /// 仅持久化 Token 与费用统计字段，避免高频分类时重复写入 Android Keystore。
  Future<void> saveUsageOnly(AppSettings settings) async {
    final prefs = await _ensurePrefs();
    await prefs.setInt(_kPromptTokens, settings.totalPromptTokens);
    await prefs.setInt(_kCompletionTokens, settings.totalCompletionTokens);
    await prefs.setDouble(_kEstimatedCost, settings.estimatedCostCny);
    await prefs.setString(
      _kModelUsageStats,
      jsonEncode(
        settings.modelUsageStats.values
            .map((e) => e.toJson())
            .toList(growable: false),
      ),
    );
    await prefs.setString(
      _kChannelUsageStats,
      jsonEncode(
        settings.channelUsageStats.values
            .map((e) => e.toJson())
            .toList(growable: false),
      ),
    );
    await prefs.setString(
      _kDailyUsageStats,
      jsonEncode(
        settings.dailyUsageStats.values
            .map((e) => e.toJson())
            .toList(growable: false),
      ),
    );
  }

  List<CharacterProfile> _decodeCharacterGlossary(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .map(CharacterProfile.fromJson)
            .whereType<CharacterProfile>()
            .toList(growable: false);
      }
    } catch (_) {
      return const [];
    }
    return const [];
  }

  Map<String, ModelUsageStat> _decodeModelUsageStats(String? raw) {
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final map = <String, ModelUsageStat>{};
        for (final item in decoded) {
          final parsed = ModelUsageStat.fromJson(item);
          if (parsed != null) map[parsed.model] = parsed;
        }
        return map;
      }
    } catch (_) {
      return const {};
    }
    return const {};
  }

  Map<String, ChannelUsageStat> _decodeChannelUsageStats(String? raw) {
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final map = <String, ChannelUsageStat>{};
        for (final item in decoded) {
          final parsed = ChannelUsageStat.fromJson(item);
          if (parsed != null) map[parsed.channel] = parsed;
        }
        return map;
      }
    } catch (_) {
      return const {};
    }
    return const {};
  }

  Map<String, DailyUsageStat> _decodeDailyUsageStats(String? raw) {
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final map = <String, DailyUsageStat>{};
        for (final item in decoded) {
          final parsed = DailyUsageStat.fromJson(item);
          if (parsed != null) map[parsed.dateKey] = parsed;
        }
        return map;
      }
    } catch (_) {
      return const {};
    }
    return const {};
  }

  List<String> _decodeStringList(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList(growable: false);
      }
    } catch (_) {
      return const [];
    }
    return const [];
  }

  ThemeMode _decodeThemeMode(String? name) {
    switch (name) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }
}

class SettingsNotifier extends StateNotifier<AppSettings> {
  SettingsNotifier(this._repository) : super(const AppSettings()) {
    _hydrate();
  }

  final SettingsRepository _repository;
  bool _hydrated = false;
  Future<void> _writeChain = Future<void>.value();

  bool get isHydrated => _hydrated;

  Future<void> refreshUsageFromDisk() async {
    final refreshed = await _enqueueWrite<AppSettings>(
      () => _repository.reloadUsageOnly(state),
    );
    if (!mounted) return;
    state = state.copyWith(
      totalPromptTokens: refreshed.totalPromptTokens,
      totalCompletionTokens: refreshed.totalCompletionTokens,
      estimatedCostCny: refreshed.estimatedCostCny,
      modelUsageStats: refreshed.modelUsageStats,
      channelUsageStats: refreshed.channelUsageStats,
      dailyUsageStats: refreshed.dailyUsageStats,
    );
  }

  Future<T> _enqueueWrite<T>(Future<T> Function() op) {
    final next = _writeChain.catchError((_) {}).then((_) => op());
    _writeChain = next.then((_) {}, onError: (_) {});
    return next;
  }

  Future<void> _hydrate() async {
    final loaded = await _repository.load();
    if (!mounted) return;
    _hydrated = true;
    state = loaded;
  }

  Future<void> update(AppSettings next) async {
    state = next;
    await _enqueueWrite(() => _repository.save(next));
  }

  Future<void> addTokenUsage({
    required int promptTokens,
    required int completionTokens,
    String? model,
    double? overrideCostCny,
    String channel = UsageChannel.primary,
    DateTime? timestamp,
  }) async {
    final effectiveModel = (model ?? state.primaryModel).trim().isEmpty
        ? AppDefaults.defaultPrimaryModel
        : (model ?? state.primaryModel).trim();
    final updated = await _enqueueWrite<AppSettings>(
      () => _repository.recordTokenUsageDelta(
        promptTokens: promptTokens,
        completionTokens: completionTokens,
        model: effectiveModel,
        overrideCostCny: overrideCostCny,
        channel: channel,
        timestamp: timestamp,
        fallbackBase: state,
      ),
    );
    if (!mounted) return;
    state = state.copyWith(
      totalPromptTokens: updated.totalPromptTokens,
      totalCompletionTokens: updated.totalCompletionTokens,
      estimatedCostCny: updated.estimatedCostCny,
      modelUsageStats: updated.modelUsageStats,
      channelUsageStats: updated.channelUsageStats,
      dailyUsageStats: updated.dailyUsageStats,
    );
  }

  Future<void> resetUsageStats() async {
    final cleared = state.copyWith(
      totalPromptTokens: 0,
      totalCompletionTokens: 0,
      estimatedCostCny: 0.0,
      modelUsageStats: const {},
      channelUsageStats: const {},
      dailyUsageStats: const {},
    );
    state = cleared;
    await _enqueueWrite(() => _repository.saveUsageOnly(cleared));
  }

  Future<void> upsertCharacterProfile(CharacterProfile profile) async {
    final trimmedName = profile.name.trim();
    if (trimmedName.isEmpty) return;
    final normalized = profile.copyWith(
      name: trimmedName,
      work: profile.work.trim(),
      traits: profile.traits.trim(),
      updatedAt: DateTime.now(),
    );
    final list = List<CharacterProfile>.from(state.characterGlossary);
    final idx = list.indexWhere((e) => e.id == normalized.id);
    if (idx >= 0) {
      list[idx] = normalized;
    } else {
      list.insert(0, normalized);
    }
    await update(state.copyWith(characterGlossary: list));
  }

  Future<void> deleteCharacterProfile(String id) async {
    final next = state.characterGlossary
        .where((e) => e.id != id)
        .toList(growable: false);
    await update(state.copyWith(characterGlossary: next));
  }

  Future<void> addSearchHistory(String rawQuery) async {
    final trimmed = rawQuery.trim();
    if (trimmed.isEmpty) return;
    final next = <String>[
      trimmed,
      ...state.searchHistory.where((e) => e != trimmed),
    ].take(10).toList(growable: false);
    await update(state.copyWith(searchHistory: next));
  }

  Future<void> clearSearchHistory() async {
    await update(state.copyWith(searchHistory: const []));
  }
}
