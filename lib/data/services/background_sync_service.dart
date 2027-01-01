import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:workmanager/workmanager.dart';

import '../../core/constants/system_categories.dart';
import '../../core/utils/privacy_guard.dart';
import '../../core/utils/prompt_builder.dart';
import '../database/app_database.dart';
import '../models/domain_models.dart';
import '../repositories/settings_repository.dart';
import 'bailian_api_client.dart';
import 'image_compressor.dart';
import 'media_scan_service.dart';
import 'ocr_service.dart';

const String kBackgroundScanTaskName = 'starfolio_periodic_incremental_scan';
const String kBackgroundScanUniqueName = 'starfolio_bg_scan_unique';
const String kBackgroundClassifyTaskName = 'starfolio_periodic_auto_classify';
const String kBackgroundClassifyUniqueName = 'starfolio_bg_classify_unique';

/// 后台定时任务每轮最多自动分类张数，防止未知耗电或意外高额费用。
const int _kBackgroundMaxClassifyPerRun = 20;

@pragma('vm:entry-point')
void starfolioWorkmanagerDispatcher() {
  Workmanager().executeTask((taskName, inputData) async {
    if (taskName != kBackgroundScanTaskName &&
        taskName != kBackgroundClassifyTaskName) {
      return true;
    }
    WidgetsFlutterBinding.ensureInitialized();
    final db = AppDatabase();
    final ocr = OcrService();
    try {
      final repo = SettingsRepository();
      final settings = await repo.load();
      final scanner = MediaScanService(db);

      if (taskName == kBackgroundScanTaskName) {
        if (!settings.backgroundScanEnabled) return true;
        await scanner.incrementalScan(
          excludedAlbumNames: settings.excludedAlbums.toSet(),
          excludeAppResources: settings.excludeAppResourceDirs,
          onlyUserPhotoDirs: settings.scanUserDirsOnly,
          computeDuplicateHashes: true,
        );
        return true;
      }

      // 独立后台自动 AI 整理任务（充电+Wi-Fi 或 实时兜底），不依赖旧版定时扫描开关。
      if (!BackgroundSyncService.shouldRunBackgroundClassify(settings)) {
        return true;
      }

      await scanner.incrementalScan(
        excludedAlbumNames: settings.excludedAlbums.toSet(),
        excludeAppResources: settings.excludeAppResourceDirs,
        onlyUserPhotoDirs: settings.scanUserDirsOnly,
        computeDuplicateHashes: true,
      );

      final enabledRules = await db.getEnabledCustomCategories();
      if (enabledRules.isEmpty) return true;

      final pending = await db.getUncategorizedPendingPhotos(
        limit: _kBackgroundMaxClassifyPerRun,
      );
      if (pending.isEmpty) return true;

      final ruleSetHash = PromptBuilder.computeRuleSetHash(
        enabledRules,
        characterGlossary: settings.characterGlossary,
      );
      final systemPrompt = PromptBuilder.buildSystemPrompt(
        enabledRules,
        characterGlossary: settings.characterGlossary,
      );
      final validIds = enabledRules.map((r) => r.id).toSet();
      final api = BailianApiClient();
      const compressor = ImageCompressor();

      for (final photo in pending) {
        try {
          final asset = await AssetEntity.fromId(photo.mediaStoreId);
          final file = await asset?.file;
          if (asset == null || file == null || !await file.exists()) continue;

          final fileHash = photo.fileHash.isNotEmpty
              ? photo.fileHash
              : await scanner.computeFastFileHash(file);
          final ocrText = await ocr.recognizeFile(file);

          if (settings.privacyFilterEnabled) {
            final check = PrivacyGuard.inspect(
              ocrText,
              customKeywords: settings.customSensitiveKeywords,
            );
            if (check.isSensitive) {
              await db.savePhotoOcrAndSensitive(
                photoId: photo.id,
                fileHash: fileHash,
                ocrText: ocrText,
                isSensitive: true,
                hitReason: check.joinedReason,
              );
              continue;
            }
          }

          await db.savePhotoOcrAndSensitive(
            photoId: photo.id,
            fileHash: fileHash,
            ocrText: ocrText,
            isSensitive: false,
            hitReason: '',
          );

          final compressed = await compressor.compressAsset(
            asset: asset,
            ocrText: ocrText,
          );
          final completion = await api.classifyImage(
            baseUrl: settings.baseUrl,
            apiKey: settings.apiKey,
            model: settings.primaryModel,
            systemPrompt: systemPrompt,
            userPromptText: PromptBuilder.buildUserPromptText(
              sourceAlbum: photo.relativePath.isEmpty
                  ? '未知相册'
                  : photo.relativePath,
              hasCameraExif: photo.dateTaken != null,
              aspectRatio: (photo.width > 0 && photo.height > 0)
                  ? photo.width / photo.height
                  : 0.0,
              isGif: photo.mimeType.toLowerCase().contains('gif'),
              ocrText: ocrText,
              fileName: photo.displayName,
            ),
            imageBytes: compressed,
          );
          final parsed = PromptBuilder.parseAiClassificationJson(
            rawContent: completion.content,
            validEnabledCategoryIds: validIds,
            confidenceThreshold: settings.confidenceThreshold,
            enabledRules: enabledRules,
          );
          await db.saveClassificationResult(
            photoId: photo.id,
            categoryId: parsed.categoryId,
            confidence: parsed.confidence,
            secondaryCategoryId: parsed.secondaryCategoryId,
            suggestedName: parsed.suggestedName,
            reason: parsed.reason,
            tags: parsed.tags,
            ruleSetHash: ruleSetHash,
            modelName: completion.modelName,
            promptTokens: completion.promptTokens,
            completionTokens: completion.completionTokens,
          );
          final deltaCost = AppSettings.estimateCostCny(
            promptTokens: completion.promptTokens,
            completionTokens: completion.completionTokens,
            model: completion.modelName,
          );
          final latest = await repo.load();
          final updatedStats =
              Map<String, ModelUsageStat>.from(latest.modelUsageStats);
          final prev = updatedStats[completion.modelName];
          updatedStats[completion.modelName] = ModelUsageStat(
            model: completion.modelName,
            calls: (prev?.calls ?? 0) + 1,
            promptTokens: (prev?.promptTokens ?? 0) + completion.promptTokens,
            completionTokens:
                (prev?.completionTokens ?? 0) + completion.completionTokens,
            estimatedCostCny: (prev?.estimatedCostCny ?? 0.0) + deltaCost,
          );
          final updatedChannels =
              Map<String, ChannelUsageStat>.from(latest.channelUsageStats);
          final prevCh = updatedChannels[UsageChannel.background];
          updatedChannels[UsageChannel.background] = ChannelUsageStat(
            channel: UsageChannel.background,
            calls: (prevCh?.calls ?? 0) + 1,
            promptTokens: (prevCh?.promptTokens ?? 0) + completion.promptTokens,
            completionTokens:
                (prevCh?.completionTokens ?? 0) + completion.completionTokens,
            estimatedCostCny: (prevCh?.estimatedCostCny ?? 0.0) + deltaCost,
          );
          final dateKey = AppSettings.formatDateKey(DateTime.now());
          final updatedDaily =
              Map<String, DailyUsageStat>.from(latest.dailyUsageStats);
          final prevDay = updatedDaily[dateKey];
          updatedDaily[dateKey] = DailyUsageStat(
            dateKey: dateKey,
            calls: (prevDay?.calls ?? 0) + 1,
            promptTokens:
                (prevDay?.promptTokens ?? 0) + completion.promptTokens,
            completionTokens:
                (prevDay?.completionTokens ?? 0) + completion.completionTokens,
            estimatedCostCny: (prevDay?.estimatedCostCny ?? 0.0) + deltaCost,
          );
          await repo.saveUsageOnly(
            latest.copyWith(
              totalPromptTokens:
                  latest.totalPromptTokens + completion.promptTokens,
              totalCompletionTokens:
                  latest.totalCompletionTokens + completion.completionTokens,
              estimatedCostCny: latest.estimatedCostCny + deltaCost,
              modelUsageStats: updatedStats,
              channelUsageStats: updatedChannels,
              dailyUsageStats: updatedDaily,
            ),
          );
        } catch (_) {
          // 后台单张异常跳过，避免阻塞整批任务。
        }
      }
      return true;
    } catch (_) {
      return false;
    } finally {
      await ocr.dispose();
      await db.close();
    }
  });
}

typedef BackgroundCancelTaskCallback = Future<void> Function(String uniqueName);
typedef BackgroundRegisterPeriodicTaskCallback = Future<void> Function({
  required String uniqueName,
  required String taskName,
  required Duration frequency,
  required Constraints constraints,
});

/// 后台自动 AI 整理（关闭 / 充电+Wi-Fi / 实时）调度服务；旧版定时扫描任务会自动清理。
class BackgroundSyncService {
  const BackgroundSyncService({
    this.onCancel,
    this.onRegister,
  });

  final BackgroundCancelTaskCallback? onCancel;
  final BackgroundRegisterPeriodicTaskCallback? onRegister;

  /// 判断后台自动 AI 整理任务是否具备执行条件（独立于旧版 `backgroundScanEnabled` 开关）。
  static bool shouldRunBackgroundClassify(AppSettings settings) {
    final normalized =
        BackgroundAutoClassifyMode.normalize(settings.backgroundAutoClassifyMode);
    return normalized != BackgroundAutoClassifyMode.off && settings.hasApiKey;
  }

  static Future<void> initialize() async {
    if (kIsWeb) return;
    try {
      await Workmanager().initialize(starfolioWorkmanagerDispatcher);
    } catch (_) {
      // 单元测试或非 Android 环境忽略初始化异常。
    }
  }

  Future<void> _cancelTask(String uniqueName) {
    if (onCancel != null) {
      return onCancel!(uniqueName);
    }
    return Workmanager().cancelByUniqueName(uniqueName);
  }

  Future<void> _registerPeriodicTask({
    required String uniqueName,
    required String taskName,
    required Duration frequency,
    required Constraints constraints,
  }) {
    if (onRegister != null) {
      return onRegister!(
        uniqueName: uniqueName,
        taskName: taskName,
        frequency: frequency,
        constraints: constraints,
      );
    }
    return Workmanager().registerPeriodicTask(
      uniqueName,
      taskName,
      frequency: frequency,
      existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
      constraints: constraints,
    );
  }

  /// 同步后台自动 AI 整理三档调度（独立于定时扫描开关；默认取消历史残留的定时扫描任务）。
  Future<void> syncSchedules({
    bool scanEnabled = false,
    int scanIntervalMinutes = AppDefaults.defaultBackgroundScanIntervalMinutes,
    required String autoClassifyMode,
  }) async {
    if (kIsWeb) return;
    if (!scanEnabled) {
      await _cancelTask(kBackgroundScanUniqueName);
    } else {
      await _registerPeriodicTask(
        uniqueName: kBackgroundScanUniqueName,
        taskName: kBackgroundScanTaskName,
        frequency: Duration(minutes: scanIntervalMinutes.clamp(15, 1440)),
        constraints: Constraints(),
      );
    }

    final normalizedMode = BackgroundAutoClassifyMode.normalize(autoClassifyMode);
    if (normalizedMode == BackgroundAutoClassifyMode.off) {
      await _cancelTask(kBackgroundClassifyUniqueName);
    } else if (normalizedMode == BackgroundAutoClassifyMode.chargingWifi) {
      await _registerPeriodicTask(
        uniqueName: kBackgroundClassifyUniqueName,
        taskName: kBackgroundClassifyTaskName,
        frequency: const Duration(hours: 1),
        constraints: Constraints(
          networkType: NetworkType.unmetered,
          requiresCharging: true,
        ),
      );
    } else {
      await _registerPeriodicTask(
        uniqueName: kBackgroundClassifyUniqueName,
        taskName: kBackgroundClassifyTaskName,
        frequency: const Duration(minutes: 15),
        constraints: Constraints(
          networkType: NetworkType.connected,
        ),
      );
    }
  }

  /// 兼容旧调用签名：转发至 [syncSchedules]。
  Future<void> syncSchedule({
    required bool enabled,
    int intervalHours = 6,
  }) {
    return syncSchedules(
      scanEnabled: enabled,
      scanIntervalMinutes: (intervalHours * 60).clamp(15, 1440),
      autoClassifyMode: BackgroundAutoClassifyMode.off,
    );
  }
}
