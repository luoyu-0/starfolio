import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/system_categories.dart';

class AppSettings {
  const AppSettings({
    this.baseUrl = AppDefaults.defaultBaseUrl,
    this.apiKey = '',
    this.primaryModel = AppDefaults.defaultPrimaryModel,
    this.secondaryModel = AppDefaults.defaultSecondaryModel,
    this.confidenceThreshold = AppDefaults.defaultConfidenceThreshold,
    this.concurrency = AppDefaults.defaultConcurrency,
    this.budgetLimitCny = AppDefaults.defaultBudgetLimitCny,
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
    this.backgroundAutoClassify = false,
    this.backgroundIntervalHours = 6,
    this.searchHistory = const [],
    this.aiDiagnosticLogEnabled = false,
  });

  final String baseUrl;
  final String apiKey;
  final String primaryModel;
  final String secondaryModel;
  final double confidenceThreshold;
  final int concurrency;
  final double budgetLimitCny;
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
  final bool backgroundAutoClassify;
  final int backgroundIntervalHours;
  final List<String> searchHistory;
  final bool aiDiagnosticLogEnabled;

  bool get hasApiKey => apiKey.trim().isNotEmpty;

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
    int? concurrency,
    double? budgetLimitCny,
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
    bool? backgroundAutoClassify,
    int? backgroundIntervalHours,
    List<String>? searchHistory,
    bool? aiDiagnosticLogEnabled,
  }) {
    return AppSettings(
      baseUrl: baseUrl ?? this.baseUrl,
      apiKey: apiKey ?? this.apiKey,
      primaryModel: primaryModel ?? this.primaryModel,
      secondaryModel: secondaryModel ?? this.secondaryModel,
      confidenceThreshold: confidenceThreshold ?? this.confidenceThreshold,
      concurrency: concurrency ?? this.concurrency,
      budgetLimitCny: budgetLimitCny ?? this.budgetLimitCny,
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
      backgroundAutoClassify:
          backgroundAutoClassify ?? this.backgroundAutoClassify,
      backgroundIntervalHours:
          backgroundIntervalHours ?? this.backgroundIntervalHours,
      searchHistory: searchHistory ?? this.searchHistory,
      aiDiagnosticLogEnabled:
          aiDiagnosticLogEnabled ?? this.aiDiagnosticLogEnabled,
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
  static const _kConcurrency = 'concurrency';
  static const _kBudgetLimit = 'budget_limit_cny';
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
  static const _kBgIntervalHours = 'background_interval_hours';
  static const _kSearchHistory = 'search_history';
  static const _kAiDiagnosticLogEnabled = 'ai_diagnostic_log_enabled';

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

    return AppSettings(
      baseUrl: baseUrl,
      apiKey: apiKey,
      primaryModel: primaryModel,
      secondaryModel: secondaryModel,
      confidenceThreshold: prefs.getDouble(_kConfidenceThreshold) ??
          AppDefaults.defaultConfidenceThreshold,
      concurrency: (prefs.getInt(_kConcurrency) ?? AppDefaults.defaultConcurrency)
          .clamp(AppDefaults.minConcurrency, AppDefaults.maxConcurrency),
      budgetLimitCny:
          prefs.getDouble(_kBudgetLimit) ?? AppDefaults.defaultBudgetLimitCny,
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
      backgroundAutoClassify: prefs.getBool(_kBgAutoClassify) ?? false,
      backgroundIntervalHours:
          (prefs.getInt(_kBgIntervalHours) ?? 6).clamp(1, 24),
      searchHistory: _decodeStringList(prefs.getString(_kSearchHistory)),
      aiDiagnosticLogEnabled:
          prefs.getBool(_kAiDiagnosticLogEnabled) ?? false,
    );
  }

  Future<void> save(AppSettings settings) async {
    final prefs = await _ensurePrefs();
    await _secureStorage.write(key: _kApiKey, value: settings.apiKey.trim());
    await prefs.setString(_kBaseUrl, settings.baseUrl.trim());
    await prefs.setString(_kPrimaryModel, settings.primaryModel.trim());
    await prefs.setString(_kSecondaryModel, settings.secondaryModel.trim());
    await prefs.setDouble(_kConfidenceThreshold, settings.confidenceThreshold);
    await prefs.setInt(_kConcurrency, settings.concurrency);
    await prefs.setDouble(_kBudgetLimit, settings.budgetLimitCny);
    await prefs.setString(_kNamingTemplate, settings.namingTemplate.trim());
    await prefs.setBool(_kPrivacyEnabled, settings.privacyFilterEnabled);
    await prefs.setString(
      _kCustomKeywords,
      jsonEncode(settings.customSensitiveKeywords),
    );
    await prefs.setString(_kExcludedAlbums, jsonEncode(settings.excludedAlbums));
    await prefs.setString(_kThemeMode, settings.themeMode.name);
    await prefs.setInt(_kPromptTokens, settings.totalPromptTokens);
    await prefs.setInt(_kCompletionTokens, settings.totalCompletionTokens);
    await prefs.setDouble(_kEstimatedCost, settings.estimatedCostCny);
    await prefs.setString(_kLastRuleHash, settings.lastRuleSetHash);
    await prefs.setBool(_kAutoPhysical, settings.autoPhysicalOrganize);
    await prefs.setString(_kPhysicalAction, settings.physicalActionMode);
    await prefs.setBool(_kCameraVirtualOnly, settings.cameraVirtualOnly);
    await prefs.setBool(_kCameraRiskConfirmed, settings.cameraRiskConfirmed);
    await prefs.setBool(_kBgScanEnabled, settings.backgroundScanEnabled);
    await prefs.setBool(_kBgAutoClassify, settings.backgroundAutoClassify);
    await prefs.setInt(_kBgIntervalHours, settings.backgroundIntervalHours);
    await prefs.setString(_kSearchHistory, jsonEncode(settings.searchHistory));
    await prefs.setBool(
      _kAiDiagnosticLogEnabled,
      settings.aiDiagnosticLogEnabled,
    );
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

  bool get isHydrated => _hydrated;

  Future<void> _hydrate() async {
    final loaded = await _repository.load();
    if (!mounted) return;
    state = loaded;
    _hydrated = true;
  }

  Future<void> update(AppSettings next) async {
    state = next;
    await _repository.save(next);
  }

  Future<void> addTokenUsage({
    required int promptTokens,
    required int completionTokens,
    String? model,
    double? overrideCostCny,
  }) async {
    final deltaCost = overrideCostCny ??
        AppSettings.estimateCostCny(
          promptTokens: promptTokens,
          completionTokens: completionTokens,
          model: model ?? state.primaryModel,
        );
    final next = state.copyWith(
      totalPromptTokens: state.totalPromptTokens + promptTokens,
      totalCompletionTokens: state.totalCompletionTokens + completionTokens,
      estimatedCostCny: state.estimatedCostCny + deltaCost,
    );
    state = next;
    await _repository.save(next);
  }

  Future<void> resetUsageStats() async {
    await update(
      state.copyWith(
        totalPromptTokens: 0,
        totalCompletionTokens: 0,
        estimatedCostCny: 0.0,
      ),
    );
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
