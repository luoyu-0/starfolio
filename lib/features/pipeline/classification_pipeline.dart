import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../app/providers.dart';
import '../../core/constants/system_categories.dart';
import '../../core/utils/naming_formatter.dart';
import '../../core/utils/privacy_guard.dart';
import '../../core/utils/prompt_builder.dart';
import '../../data/database/app_database.dart';
import '../../data/models/domain_models.dart';
import '../../data/repositories/settings_repository.dart';
import '../../data/services/bailian_api_client.dart';
import '../../data/services/image_compressor.dart';
import '../../data/services/media_scan_service.dart';
import '../../data/services/ocr_service.dart';

enum PipelinePhase {
  idle,
  scanning,
  readyToConfirm,
  running,
  paused,
  budgetExceeded,
  completed,
  error,
}

class PipelineState {
  const PipelineState({
    this.phase = PipelinePhase.idle,
    this.scannedCount = 0,
    this.excludedCount = 0,
    this.totalPending = 0,
    this.processedCount = 0,
    this.reusedCount = 0,
    this.sensitiveCount = 0,
    this.skippedErrorCount = 0,
    this.sessionPromptTokens = 0,
    this.sessionCompletionTokens = 0,
    this.sessionEstimatedCostCny = 0.0,
    this.currentFileName = '',
    this.statusMessage = '',
  });

  final PipelinePhase phase;
  final int scannedCount;
  final int excludedCount;
  final int totalPending;
  final int processedCount;
  final int reusedCount;
  final int sensitiveCount;
  final int skippedErrorCount;
  final int sessionPromptTokens;
  final int sessionCompletionTokens;
  final double sessionEstimatedCostCny;
  final String currentFileName;
  final String statusMessage;

  bool get isBusy =>
      phase == PipelinePhase.scanning || phase == PipelinePhase.running;

  double get progress {
    if (totalPending <= 0) return 0.0;
    return (processedCount / totalPending).clamp(0.0, 1.0);
  }

  PipelineState copyWith({
    PipelinePhase? phase,
    int? scannedCount,
    int? excludedCount,
    int? totalPending,
    int? processedCount,
    int? reusedCount,
    int? sensitiveCount,
    int? skippedErrorCount,
    int? sessionPromptTokens,
    int? sessionCompletionTokens,
    double? sessionEstimatedCostCny,
    String? currentFileName,
    String? statusMessage,
  }) {
    return PipelineState(
      phase: phase ?? this.phase,
      scannedCount: scannedCount ?? this.scannedCount,
      excludedCount: excludedCount ?? this.excludedCount,
      totalPending: totalPending ?? this.totalPending,
      processedCount: processedCount ?? this.processedCount,
      reusedCount: reusedCount ?? this.reusedCount,
      sensitiveCount: sensitiveCount ?? this.sensitiveCount,
      skippedErrorCount: skippedErrorCount ?? this.skippedErrorCount,
      sessionPromptTokens: sessionPromptTokens ?? this.sessionPromptTokens,
      sessionCompletionTokens:
          sessionCompletionTokens ?? this.sessionCompletionTokens,
      sessionEstimatedCostCny:
          sessionEstimatedCostCny ?? this.sessionEstimatedCostCny,
      currentFileName: currentFileName ?? this.currentFileName,
      statusMessage: statusMessage ?? this.statusMessage,
    );
  }
}

final classificationPipelineProvider =
    StateNotifierProvider<ClassificationPipelineNotifier, PipelineState>((ref) {
  return ClassificationPipelineNotifier(ref);
});

class ClassificationPipelineNotifier extends StateNotifier<PipelineState> {
  ClassificationPipelineNotifier(this._ref) : super(const PipelineState());

  final Ref _ref;
  CancelToken? _cancelToken;
  int _generation = 0;

  AppDatabase get _db => _ref.read(appDatabaseProvider);
  MediaScanService get _scanner => _ref.read(mediaScanServiceProvider);
  OcrService get _ocr => _ref.read(ocrServiceProvider);
  ImageCompressor get _compressor => _ref.read(imageCompressorProvider);
  BailianApiClient get _api => _ref.read(bailianApiClientProvider);
  AppSettings get _settings => _ref.read(settingsProvider);

  void _bumpDataRevision() {
    _ref.read(dataRevisionProvider.notifier).state++;
  }

  /// 第 1 步：申请相册权限并执行增量扫描，展示待处理张数与预估费用等待确认。
  Future<void> scanAndPrepare() async {
    if (state.isBusy) return;
    final gen = ++_generation;
    state = const PipelineState(
      phase: PipelinePhase.scanning,
      statusMessage: '正在申请相册权限并增量扫描新图片…',
    );

    try {
      final permission = await _scanner.requestPermission();
      if (gen != _generation) return;
      if (!permission.hasAccess) {
        state = state.copyWith(
          phase: PipelinePhase.error,
          statusMessage: '未获得相册读取权限，请在系统设置中授权后重试。',
        );
        return;
      }

      final summary = await _scanner.incrementalScan(
        excludedAlbumNames: _settings.excludedAlbums.toSet(),
      );
      if (gen != _generation) return;
      _bumpDataRevision();

      if (summary.totalPendingCount == 0) {
        state = PipelineState(
          phase: PipelinePhase.completed,
          scannedCount: summary.scannedCount,
          excludedCount: summary.excludedCount,
          statusMessage: '扫描完成：共 ${summary.scannedCount} 张，暂无待分类新图。',
        );
        return;
      }

      final estCost =
          AppSettings.estimateBatchCostCny(summary.totalPendingCount);
      state = PipelineState(
        phase: PipelinePhase.readyToConfirm,
        scannedCount: summary.scannedCount,
        excludedCount: summary.excludedCount,
        totalPending: summary.totalPendingCount,
        statusMessage: '发现 ${summary.totalPendingCount} 张待处理图片，'
            '预估费用约 ¥${estCost.toStringAsFixed(4)}（含本地离线 OCR 与隐私拦截）。',
      );
    } catch (e) {
      if (gen != _generation) return;
      state = state.copyWith(
        phase: PipelinePhase.error,
        statusMessage: '扫描失败：$e',
      );
    }
  }

  /// 第 2 步：用户确认后执行并发 AI 分类流水线（断点续跑 + 隐私硬拦截 + 预算熔断）。
  Future<void> startOrResumeClassification() async {
    if (state.isBusy) return;

    final settings = _settings;
    if (!settings.hasApiKey) {
      state = state.copyWith(
        phase: PipelinePhase.error,
        statusMessage: '尚未配置百炼 API Key，请先前往「设置」页填写并测试连通性。',
      );
      return;
    }

    final enabledRules = await _db.getEnabledCustomCategories();
    if (enabledRules.isEmpty) {
      state = state.copyWith(
        phase: PipelinePhase.error,
        statusMessage: '请先在「规则」页创建并启用至少 1 条自定义分类规则。',
      );
      return;
    }

    final pendingPhotos = await _db.getPendingPhotos();
    if (pendingPhotos.isEmpty) {
      state = state.copyWith(
        phase: PipelinePhase.completed,
        totalPending: 0,
        statusMessage: '当前没有待处理的照片。',
      );
      return;
    }

    final gen = ++_generation;
    final cancelToken = CancelToken();
    _cancelToken = cancelToken;

    final ruleSetHash = PromptBuilder.computeRuleSetHash(enabledRules);
    final systemPrompt = PromptBuilder.buildSystemPrompt(enabledRules);
    final validEnabledIds = enabledRules.map((r) => r.id).toSet();

    await _ref.read(settingsProvider.notifier).update(
          settings.copyWith(lastRuleSetHash: ruleSetHash),
        );
    if (gen != _generation) return;

    state = state.copyWith(
      phase: PipelinePhase.running,
      totalPending: pendingPhotos.length,
      processedCount: 0,
      reusedCount: 0,
      sensitiveCount: 0,
      skippedErrorCount: 0,
      sessionPromptTokens: 0,
      sessionCompletionTokens: 0,
      sessionEstimatedCostCny: 0.0,
      statusMessage: '正在执行离线 OCR、隐私检测与并发分类…',
    );

    final workerCount = settings.concurrency
        .clamp(AppDefaults.minConcurrency, AppDefaults.maxConcurrency);
    var nextIndex = 0;
    var budgetHit = false;

    Future<void> runWorker() async {
      while (true) {
        if (gen != _generation || cancelToken.isCancelled || budgetHit) {
          return;
        }
        final currentIndex = nextIndex++;
        if (currentIndex >= pendingPhotos.length) return;
        final photo = pendingPhotos[currentIndex];

        state = state.copyWith(currentFileName: photo.displayName);

        try {
          final asset = await AssetEntity.fromId(photo.mediaStoreId);
          if (gen != _generation || cancelToken.isCancelled) return;
          if (asset == null) {
            await _db.markPhotoSkippedError(
              photoId: photo.id,
              message: '相册资源已移除或不可访问',
            );
            state = state.copyWith(
              processedCount: state.processedCount + 1,
              skippedErrorCount: state.skippedErrorCount + 1,
            );
            continue;
          }

          final file = await asset.file;
          if (gen != _generation || cancelToken.isCancelled) return;
          if (file == null || !await file.exists()) {
            await _db.markPhotoSkippedError(
              photoId: photo.id,
              message: '本地文件不可读取',
            );
            state = state.copyWith(
              processedCount: state.processedCount + 1,
              skippedErrorCount: state.skippedErrorCount + 1,
            );
            continue;
          }

          // 1. 计算快速文件指纹，命中同规则集已有结果直接复用不重复计费。
          final fileHash = await _scanner.computeFastFileHash(file);
          if (gen != _generation || cancelToken.isCancelled) return;
          final reusable = await _db.findReusableClassification(
            fileHash: fileHash,
            ruleSetHash: ruleSetHash,
            excludePhotoId: photo.id,
          );
          if (reusable != null) {
            await _db.savePhotoOcrAndSensitive(
              photoId: photo.id,
              fileHash: fileHash,
              ocrText: photo.ocrText,
              isSensitive: false,
              hitReason: '',
            );
            await _db.saveClassificationResult(
              photoId: photo.id,
              categoryId: reusable.categoryId,
              confidence: reusable.confidence,
              secondaryCategoryId: reusable.secondaryCategoryId,
              suggestedName: reusable.suggestedName,
              reason: '${reusable.reason}（重复图复用）',
              tags: _decodeTags(reusable.tagsJson),
              ruleSetHash: ruleSetHash,
              modelName: reusable.modelName,
              isManualOverride: false,
            );
            state = state.copyWith(
              processedCount: state.processedCount + 1,
              reusedCount: state.reusedCount + 1,
            );
            _bumpDataRevision();
            continue;
          }

          // 2. 本地离线中文 OCR。
          final ocrText = await _ocr.recognizeFile(file);
          if (gen != _generation || cancelToken.isCancelled) return;

          // 3. 本地隐私正则拦截，命中则严禁上传云端。
          if (settings.privacyFilterEnabled) {
            final check = PrivacyGuard.inspect(
              ocrText,
              customKeywords: settings.customSensitiveKeywords,
            );
            if (check.isSensitive) {
              await _db.savePhotoOcrAndSensitive(
                photoId: photo.id,
                fileHash: fileHash,
                ocrText: ocrText,
                isSensitive: true,
                hitReason: check.joinedReason,
              );
              state = state.copyWith(
                processedCount: state.processedCount + 1,
                sensitiveCount: state.sensitiveCount + 1,
              );
              _bumpDataRevision();
              continue;
            }
          }

          await _db.savePhotoOcrAndSensitive(
            photoId: photo.id,
            fileHash: fileHash,
            ocrText: ocrText,
            isSensitive: false,
            hitReason: '',
          );

          // 4. 按 OCR 密度选择 512px / 768px 缩略图压缩。
          final compressedBytes = await _compressor.compressAsset(
            asset: asset,
            ocrText: ocrText,
          );
          if (gen != _generation || cancelToken.isCancelled) return;

          // 5. 预算熔断检查（上传前）。
          if (settings.budgetLimitCny > 0 &&
              state.sessionEstimatedCostCny >= settings.budgetLimitCny) {
            budgetHit = true;
            cancelToken.cancel('达到单次预算上限');
            return;
          }

          final userPrompt = PromptBuilder.buildUserPromptText(
            sourceAlbum: _extractAlbumName(photo.relativePath),
            hasCameraExif: photo.dateTaken != null,
            aspectRatio: (photo.width > 0 && photo.height > 0)
                ? photo.width / photo.height
                : 0.0,
            isGif: photo.mimeType.toLowerCase().contains('gif') ||
                photo.displayName.toLowerCase().endsWith('.gif'),
            ocrText: ocrText,
          );

          final completion = await _api.classifyImage(
            baseUrl: settings.baseUrl,
            apiKey: settings.apiKey,
            model: settings.primaryModel,
            systemPrompt: systemPrompt,
            userPromptText: userPrompt,
            imageBytes: compressedBytes,
            cancelToken: cancelToken,
          );
          if (gen != _generation || cancelToken.isCancelled) return;

          final parsed = PromptBuilder.parseAiClassificationJson(
            rawContent: completion.content,
            validEnabledCategoryIds: validEnabledIds,
            confidenceThreshold: settings.confidenceThreshold,
          );

          await _db.saveClassificationResult(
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
          );
          await _ref.read(settingsProvider.notifier).addTokenUsage(
                promptTokens: completion.promptTokens,
                completionTokens: completion.completionTokens,
              );

          state = state.copyWith(
            processedCount: state.processedCount + 1,
            sessionPromptTokens:
                state.sessionPromptTokens + completion.promptTokens,
            sessionCompletionTokens:
                state.sessionCompletionTokens + completion.completionTokens,
            sessionEstimatedCostCny: state.sessionEstimatedCostCny + deltaCost,
          );
          _bumpDataRevision();

          if (settings.budgetLimitCny > 0 &&
              state.sessionEstimatedCostCny >= settings.budgetLimitCny) {
            budgetHit = true;
            cancelToken.cancel('达到单次预算上限');
            return;
          }
        } on DioException catch (e) {
          if (CancelToken.isCancel(e)) return;
          await _db.markPhotoSkippedError(
            photoId: photo.id,
            message: '网络中断：${e.message ?? '请求异常'}',
          );
          state = state.copyWith(
            processedCount: state.processedCount + 1,
            skippedErrorCount: state.skippedErrorCount + 1,
          );
          _bumpDataRevision();
        } catch (e) {
          await _db.markPhotoSkippedError(
            photoId: photo.id,
            message: '$e',
          );
          state = state.copyWith(
            processedCount: state.processedCount + 1,
            skippedErrorCount: state.skippedErrorCount + 1,
          );
          _bumpDataRevision();
        }
      }
    }

    await Future.wait(
      List.generate(
        workerCount.clamp(1, pendingPhotos.length),
        (_) => runWorker(),
      ),
    );

    if (gen != _generation) return;
    _cancelToken = null;
    _bumpDataRevision();

    if (budgetHit) {
      state = state.copyWith(
        phase: PipelinePhase.budgetExceeded,
        currentFileName: '',
        statusMessage: '已触达单次预算上限（¥${settings.budgetLimitCny.toStringAsFixed(2)}），'
            '已完成 ${state.processedCount}/${state.totalPending} 张，进度已保存可续跑。',
      );
    } else if (cancelToken.isCancelled) {
      state = state.copyWith(
        phase: PipelinePhase.paused,
        currentFileName: '',
        statusMessage: '已暂停：已完成 ${state.processedCount}/${state.totalPending} 张，'
            '点击继续可断点续跑。',
      );
    } else {
      state = state.copyWith(
        phase: PipelinePhase.completed,
        currentFileName: '',
        statusMessage: '处理完成：共 ${state.processedCount} 张'
            '（复用 ${state.reusedCount}、敏感拦截 ${state.sensitiveCount}、跳过 ${state.skippedErrorCount}）。',
      );
    }
  }

  void pause() {
    if (state.phase != PipelinePhase.running) return;
    _cancelToken?.cancel('用户暂停');
    state = state.copyWith(
      phase: PipelinePhase.paused,
      statusMessage: '正在暂停并保存当前进度…',
    );
  }

  void dismissBanner() {
    if (state.isBusy) return;
    state = const PipelineState();
  }

  /// Dry-Run 小批量试测：不写入正式数据库，仅返回预览结果。
  Future<List<DryRunResult>> runDryRun(List<AssetEntity> samples) async {
    final settings = _settings;
    if (!settings.hasApiKey) {
      throw BailianApiException('请先在「设置」页配置百炼 API Key');
    }
    final enabledRules = await _db.getEnabledCustomCategories();
    if (enabledRules.isEmpty) {
      throw BailianApiException('请先创建并启用至少 1 条自定义分类规则');
    }
    final ruleMap = {for (final r in enabledRules) r.id: r};
    final validEnabledIds = ruleMap.keys.toSet();
    final systemPrompt = PromptBuilder.buildSystemPrompt(enabledRules);
    final results = <DryRunResult>[];

    for (final asset in samples) {
      final fileName = asset.title?.trim().isNotEmpty == true
          ? asset.title!.trim()
          : '${asset.id}.jpg';
      final albumName = _extractAlbumName(asset.relativePath ?? '');
      try {
        final file = await asset.file;
        final ocrText =
            (file != null && await file.exists()) ? await _ocr.recognizeFile(file) : '';

        if (settings.privacyFilterEnabled) {
          final privacy = PrivacyGuard.inspect(
            ocrText,
            customKeywords: settings.customSensitiveKeywords,
          );
          if (privacy.isSensitive) {
            results.add(
              DryRunResult(
                assetId: asset.id,
                fileName: fileName,
                albumName: albumName,
                ocrText: ocrText,
                isSensitiveBlocked: true,
                sensitiveReason: privacy.joinedReason,
                categoryId: SystemCategories.uncategorized,
                categoryName: '本地敏感·待人工确认',
                reason: '本地隐私规则命中（${privacy.joinedReason}），已阻断云端上传。',
              ),
            );
            continue;
          }
        }

        final compressed = await _compressor.compressAsset(
          asset: asset,
          ocrText: ocrText,
        );
        final userPrompt = PromptBuilder.buildUserPromptText(
          sourceAlbum: albumName,
          hasCameraExif: asset.createDateTime.millisecondsSinceEpoch > 0,
          aspectRatio: (asset.width > 0 && asset.height > 0)
              ? asset.width / asset.height
              : 0.0,
          isGif: (asset.mimeType ?? '').toLowerCase().contains('gif') ||
              fileName.toLowerCase().endsWith('.gif'),
          ocrText: ocrText,
        );

        final completion = await _api.classifyImage(
          baseUrl: settings.baseUrl,
          apiKey: settings.apiKey,
          model: settings.primaryModel,
          systemPrompt: systemPrompt,
          userPromptText: userPrompt,
          imageBytes: compressed,
        );

        final parsed = PromptBuilder.parseAiClassificationJson(
          rawContent: completion.content,
          validEnabledCategoryIds: validEnabledIds,
          confidenceThreshold: settings.confidenceThreshold,
        );

        final catName = ruleMap[parsed.categoryId]?.name ??
            SystemCategories.uncategorizedName;
        final secName = parsed.secondaryCategoryId != null
            ? ruleMap[parsed.secondaryCategoryId!]?.name
            : null;
        final renamed = NamingFormatter.formatFileName(
          template: settings.namingTemplate,
          categoryName: catName,
          suggestedTitle: parsed.suggestedName,
          originalFileName: fileName,
          dateTaken: asset.createDateTime,
          dateModified: asset.modifiedDateTime,
        );

        await _ref.read(settingsProvider.notifier).addTokenUsage(
              promptTokens: completion.promptTokens,
              completionTokens: completion.completionTokens,
            );

        results.add(
          DryRunResult(
            assetId: asset.id,
            fileName: fileName,
            albumName: albumName,
            ocrText: ocrText,
            isSensitiveBlocked: false,
            categoryId: parsed.categoryId,
            categoryName: catName,
            confidence: parsed.confidence,
            secondaryCategoryName: secName,
            suggestedName: parsed.suggestedName,
            renamedPreview: renamed,
            reason: parsed.reason,
            tags: parsed.tags,
            promptTokens: completion.promptTokens,
            completionTokens: completion.completionTokens,
          ),
        );
      } catch (e) {
        results.add(
          DryRunResult(
            assetId: asset.id,
            fileName: fileName,
            albumName: albumName,
            ocrText: '',
            isSensitiveBlocked: false,
            errorMessage: '$e',
          ),
        );
      }
    }
    return results;
  }

  /// 调用视觉模型根据参考样图路径提炼高密度视觉锚点文本。
  Future<String> extractVisualAnchor({
    required String categoryName,
    required String description,
    required List<String> imagePaths,
  }) async {
    final settings = _settings;
    if (!settings.hasApiKey) {
      throw BailianApiException('请先在「设置」页配置百炼 API Key');
    }
    final images = <File>[
      for (final p in imagePaths.take(3))
        if (File(p).existsSync()) File(p),
    ];
    if (images.isEmpty) {
      throw BailianApiException('未找到有效的本地参考样图');
    }
    final compressed = [
      for (final f in images)
        await _compressor.compressFile(
          f,
          maxSide: AppDefaults.normalMaxSidePx,
        ),
    ];
    return _api.extractVisualAnchorSummary(
      baseUrl: settings.baseUrl,
      apiKey: settings.apiKey,
      model: settings.primaryModel,
      categoryName: categoryName,
      description: description,
      referenceImages: compressed,
    );
  }

  static String _extractAlbumName(String relativePath) {
    final cleaned =
        relativePath.replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '');
    if (cleaned.isEmpty) return '未知相册';
    final segments = cleaned.split('/').where((s) => s.isNotEmpty).toList();
    return segments.isEmpty ? '未知相册' : segments.last;
  }

  static List<String> _decodeTags(String raw) {
    if (raw.isEmpty) return const [];
    final stripped = raw
        .replaceAll('[', '')
        .replaceAll(']', '')
        .replaceAll('"', '')
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
    return stripped;
  }
}
