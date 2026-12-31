import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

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
import '../../data/services/native_file_ops_service.dart';
import '../../data/services/ocr_service.dart';
import '../../data/services/physical_organizer_service.dart';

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
    this.duplicatePhotoCount = 0,
    this.totalPending = 0,
    this.processedCount = 0,
    this.reusedCount = 0,
    this.verifiedCount = 0,
    this.sensitiveCount = 0,
    this.autoMovedCount = 0,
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
  final int duplicatePhotoCount;
  final int totalPending;
  final int processedCount;
  final int reusedCount;
  final int verifiedCount;
  final int sensitiveCount;
  final int autoMovedCount;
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
    int? duplicatePhotoCount,
    int? totalPending,
    int? processedCount,
    int? reusedCount,
    int? verifiedCount,
    int? sensitiveCount,
    int? autoMovedCount,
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
      duplicatePhotoCount: duplicatePhotoCount ?? this.duplicatePhotoCount,
      totalPending: totalPending ?? this.totalPending,
      processedCount: processedCount ?? this.processedCount,
      reusedCount: reusedCount ?? this.reusedCount,
      verifiedCount: verifiedCount ?? this.verifiedCount,
      sensitiveCount: sensitiveCount ?? this.sensitiveCount,
      autoMovedCount: autoMovedCount ?? this.autoMovedCount,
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
  Timer? _revisionThrottleTimer;
  DateTime _lastRevisionBump = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void dispose() {
    _revisionThrottleTimer?.cancel();
    super.dispose();
  }

  AppDatabase get _db => _ref.read(appDatabaseProvider);
  MediaScanService get _scanner => _ref.read(mediaScanServiceProvider);
  OcrService get _ocr => _ref.read(ocrServiceProvider);
  ImageCompressor get _compressor => _ref.read(imageCompressorProvider);
  BailianApiClient get _api => _ref.read(bailianApiClientProvider);
  NativeFileOpsService get _nativeOps => _ref.read(nativeFileOpsServiceProvider);
  PhysicalOrganizerService get _organizer =>
      _ref.read(physicalOrganizerServiceProvider);
  AppSettings get _settings => _ref.read(settingsProvider);

  void _bumpDataRevision({bool immediate = false}) {
    if (immediate) {
      _revisionThrottleTimer?.cancel();
      _revisionThrottleTimer = null;
      _lastRevisionBump = DateTime.now();
      _ref.read(dataRevisionProvider.notifier).state++;
      return;
    }
    final now = DateTime.now();
    final elapsed = now.difference(_lastRevisionBump);
    if (elapsed >= const Duration(milliseconds: 800)) {
      _lastRevisionBump = now;
      _ref.read(dataRevisionProvider.notifier).state++;
      return;
    }
    _revisionThrottleTimer ??= Timer(
      const Duration(milliseconds: 800) - elapsed,
      () {
        _revisionThrottleTimer = null;
        if (!mounted) return;
        _lastRevisionBump = DateTime.now();
        _ref.read(dataRevisionProvider.notifier).state++;
      },
    );
  }

  /// 第 1 步：增量扫描新图直入「待归类」，聚类「重复与相似」；
  /// 若已连接 AI 且存在启用规则，自动衔接从「待归类」慢慢分类。
  Future<void> scanAndPrepare() async {
    if (state.isBusy) return;
    final gen = ++_generation;
    state = const PipelineState(
      phase: PipelinePhase.scanning,
      statusMessage: '',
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
        computeDuplicateHashes: true,
        onPageSynced: () {
          if (gen == _generation) _bumpDataRevision();
        },
      );
      if (gen != _generation) return;
      _bumpDataRevision(immediate: true);

      final dupText = summary.duplicatePhotoCount > 0
          ? '，检出 ${summary.duplicatePhotoCount} 张重复或相似图'
          : '';

      if (summary.totalPendingCount == 0) {
        state = PipelineState(
          phase: PipelinePhase.completed,
          scannedCount: summary.scannedCount,
          excludedCount: summary.excludedCount,
          duplicatePhotoCount: summary.duplicatePhotoCount,
          statusMessage: '扫描完成：共 ${summary.scannedCount} 张$dupText，暂无待归类新图。',
        );
        return;
      }

      final enabledRules = await _db.getEnabledCustomCategories();
      if (gen != _generation) return;

      // 扫描完成后直接入「待归类」，若具备条件则自动衔接百炼 API 慢慢分。
      if (_settings.hasApiKey && enabledRules.isNotEmpty) {
        state = PipelineState(
          phase: PipelinePhase.idle,
          scannedCount: summary.scannedCount,
          excludedCount: summary.excludedCount,
          duplicatePhotoCount: summary.duplicatePhotoCount,
          totalPending: summary.totalPendingCount,
        );
        await startOrResumeClassification();
        return;
      }

      state = PipelineState(
        phase: PipelinePhase.completed,
        scannedCount: summary.scannedCount,
        excludedCount: summary.excludedCount,
        duplicatePhotoCount: summary.duplicatePhotoCount,
        totalPending: summary.totalPendingCount,
        statusMessage: '已将 ${summary.totalPendingCount} 张照片放入「待归类」$dupText。'
            '${!_settings.hasApiKey ? '连接 AI 服务后即可自动分类。' : '新建分类规则后即可自动分类。'}',
      );
    } catch (e) {
      if (gen != _generation) return;
      state = state.copyWith(
        phase: PipelinePhase.error,
        statusMessage: '扫描失败：$e',
      );
    }
  }

  /// 仅重新计算全库去重聚类（供「重复与相似」页面手动刷新）。
  Future<int> rescanDuplicates() async {
    final count = await _scanner.rebuildDuplicateClusters();
    _bumpDataRevision();
    return count;
  }

  /// 第 2 步：从「待归类」中读取待处理图片执行并发分类、样图复判与可选自动物理整理。
  Future<void> startOrResumeClassification() async {
    if (state.isBusy) return;

    final settings = _settings;
    if (!settings.hasApiKey) {
      state = state.copyWith(
        phase: PipelinePhase.error,
        statusMessage: '尚未连接 AI 服务，请先前往「设置」填入 API Key。',
      );
      return;
    }

    final enabledRules = await _db.getEnabledCustomCategories();
    if (enabledRules.isEmpty) {
      state = state.copyWith(
        phase: PipelinePhase.error,
        statusMessage: '请先在「规则」页创建并启用至少 1 条自定义分类。',
      );
      return;
    }

    final pendingPhotos = await _db.getUncategorizedPendingPhotos();
    if (pendingPhotos.isEmpty) {
      state = state.copyWith(
        phase: PipelinePhase.completed,
        totalPending: 0,
        statusMessage: '「待归类」中没有需要 AI 处理的照片。',
      );
      return;
    }

    final gen = ++_generation;
    final cancelToken = CancelToken();
    _cancelToken = cancelToken;

    final ruleSetHash = PromptBuilder.computeRuleSetHash(enabledRules);
    final systemPrompt = PromptBuilder.buildSystemPrompt(enabledRules);
    final ruleMap = {for (final r in enabledRules) r.id: r};
    final validEnabledIds = ruleMap.keys.toSet();
    final canAutoPhysical = settings.autoPhysicalOrganize &&
        await _nativeOps.hasAllFilesAccess();

    await _ref.read(settingsProvider.notifier).update(
          settings.copyWith(lastRuleSetHash: ruleSetHash),
        );
    if (gen != _generation) return;

    state = state.copyWith(
      phase: PipelinePhase.running,
      totalPending: pendingPhotos.length,
      processedCount: 0,
      reusedCount: 0,
      verifiedCount: 0,
      sensitiveCount: 0,
      autoMovedCount: 0,
      skippedErrorCount: 0,
      sessionPromptTokens: 0,
      sessionCompletionTokens: 0,
      sessionEstimatedCostCny: 0.0,
      statusMessage: '正在从「待归类」整理照片…',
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

          final fileHash = photo.fileHash.isNotEmpty
              ? photo.fileHash
              : await _scanner.computeFastFileHash(file);
          if (gen != _generation || cancelToken.isCancelled) return;

          // 1. 同规则集指纹去重复用，不重复计费。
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
            );
            state = state.copyWith(
              processedCount: state.processedCount + 1,
              reusedCount: state.reusedCount + 1,
            );
            _bumpDataRevision();
            continue;
          }

          // 2. 本地离线中文 OCR + 隐私硬拦截。
          final ocrText = await _ocr.recognizeFile(file);
          if (gen != _generation || cancelToken.isCancelled) return;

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

          // 3. 缩略图压缩（普通 512px / 高密度文字 768px）。
          final compressedBytes = await _compressor.compressAsset(
            asset: asset,
            ocrText: ocrText,
          );
          if (gen != _generation || cancelToken.isCancelled) return;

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

          var completion = await _api.classifyImage(
            baseUrl: settings.baseUrl,
            apiKey: settings.apiKey,
            model: settings.primaryModel,
            systemPrompt: systemPrompt,
            userPromptText: userPrompt,
            imageBytes: compressedBytes,
            cancelToken: cancelToken,
          );
          if (gen != _generation || cancelToken.isCancelled) return;

          var totalPromptTok = completion.promptTokens;
          var totalCompletionTok = completion.completionTokens;
          var parsed = PromptBuilder.parseAiClassificationJson(
            rawContent: completion.content,
            validEnabledCategoryIds: validEnabledIds,
            confidenceThreshold: settings.confidenceThreshold,
          );
          var usedModel = completion.modelName;

          // 4. M2 两段式参考样图二次复判：0.50 <= confidence < 0.80 且候选类配有参考样图。
          final shouldVerify = parsed.confidence >=
                  AppDefaults.referenceVerifyMinConfidence &&
              parsed.confidence < AppDefaults.referenceVerifyMaxConfidence;
          if (shouldVerify) {
            final candidates = await _loadReferenceCandidates(
              parsed: parsed,
              ruleMap: ruleMap,
            );
            if (candidates.isNotEmpty &&
                gen == _generation &&
                !cancelToken.isCancelled) {
              try {
                final verified = await _api.verifyWithReferenceImages(
                  baseUrl: settings.baseUrl,
                  apiKey: settings.apiKey,
                  model: settings.secondaryModel.trim().isNotEmpty
                      ? settings.secondaryModel
                      : settings.primaryModel,
                  systemPrompt: systemPrompt,
                  userPromptText: userPrompt,
                  targetImageBytes: compressedBytes,
                  candidates: candidates,
                  cancelToken: cancelToken,
                );
                totalPromptTok += verified.promptTokens;
                totalCompletionTok += verified.completionTokens;
                parsed = PromptBuilder.parseAiClassificationJson(
                  rawContent: verified.content,
                  validEnabledCategoryIds: validEnabledIds,
                  confidenceThreshold: settings.confidenceThreshold,
                );
                usedModel = verified.modelName;
                state = state.copyWith(verifiedCount: state.verifiedCount + 1);
              } catch (_) {
                // 二次复判失败时保留首轮结果，不中断整批任务。
              }
            }
          }

          await _db.saveClassificationResult(
            photoId: photo.id,
            categoryId: parsed.categoryId,
            confidence: parsed.confidence,
            secondaryCategoryId: parsed.secondaryCategoryId,
            suggestedName: parsed.suggestedName,
            reason: parsed.reason,
            tags: parsed.tags,
            ruleSetHash: ruleSetHash,
            modelName: usedModel,
            promptTokens: totalPromptTok,
            completionTokens: totalCompletionTok,
          );

          // 5. M2 可选自动物理整理（仅 confidence >= 0.85 且非系统兜底类）。
          if (canAutoPhysical &&
              parsed.categoryId != SystemCategories.uncategorized &&
              parsed.categoryId != SystemCategories.excluded &&
              parsed.confidence >= AppDefaults.autoPhysicalConfidenceThreshold) {
            final detail = await _db.getPhotoDetail(photo.id);
            if (detail != null) {
              final moveRes = await _organizer.organizePhotos(
                photos: [detail],
                categoryMap: ruleMap,
                actionType: settings.physicalActionMode,
                namingTemplate: settings.namingTemplate,
                cameraVirtualOnly: settings.cameraVirtualOnly,
              );
              if (moveRes.succeeded > 0) {
                state = state.copyWith(
                  autoMovedCount: state.autoMovedCount + moveRes.succeeded,
                );
              }
            }
          }

          final deltaCost = AppSettings.estimateCostCny(
            promptTokens: totalPromptTok,
            completionTokens: totalCompletionTok,
          );
          await _ref.read(settingsProvider.notifier).addTokenUsage(
                promptTokens: totalPromptTok,
                completionTokens: totalCompletionTok,
              );

          state = state.copyWith(
            processedCount: state.processedCount + 1,
            sessionPromptTokens: state.sessionPromptTokens + totalPromptTok,
            sessionCompletionTokens:
                state.sessionCompletionTokens + totalCompletionTok,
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
    _bumpDataRevision(immediate: true);

    if (budgetHit) {
      state = state.copyWith(
        phase: PipelinePhase.budgetExceeded,
        currentFileName: '',
        statusMessage: '已触达单次预算保护上限（¥${settings.budgetLimitCny.toStringAsFixed(2)}），'
            '已完成 ${state.processedCount}/${state.totalPending} 张。',
      );
    } else if (cancelToken.isCancelled) {
      state = state.copyWith(
        phase: PipelinePhase.paused,
        currentFileName: '',
        statusMessage: '已暂停：完成 ${state.processedCount}/${state.totalPending} 张，可随时继续。',
      );
    } else {
      final extra = <String>[
        if (state.reusedCount > 0) '复用 ${state.reusedCount}',
        if (state.verifiedCount > 0) '复判 ${state.verifiedCount}',
        if (state.sensitiveCount > 0) '拦截 ${state.sensitiveCount}',
        if (state.autoMovedCount > 0) '整理 ${state.autoMovedCount}',
        if (state.skippedErrorCount > 0) '跳过 ${state.skippedErrorCount}',
      ];
      state = state.copyWith(
        phase: PipelinePhase.completed,
        currentFileName: '',
        statusMessage: '整理完成：共 ${state.processedCount} 张'
            '${extra.isNotEmpty ? '（${extra.join(' · ')}）' : ''}。',
      );
    }
  }

  Future<List<({String categoryId, String categoryName, List<Uint8List> images})>>
      _loadReferenceCandidates({
    required ParsedAiClassification parsed,
    required Map<String, CategoryRuleModel> ruleMap,
  }) async {
    final ids = <String>{
      if (parsed.categoryId != SystemCategories.uncategorized) parsed.categoryId,
      if (parsed.secondaryCategoryId != null &&
          parsed.secondaryCategoryId!.isNotEmpty)
        parsed.secondaryCategoryId!,
    };
    final result =
        <({String categoryId, String categoryName, List<Uint8List> images})>[];
    for (final id in ids.take(2)) {
      final rule = ruleMap[id];
      if (rule == null || rule.referenceImages.isEmpty) continue;
      final imgs = <Uint8List>[];
      for (final path in rule.referenceImages
          .take(AppDefaults.maxVerifyRefImagesPerCandidate)) {
        final f = File(path);
        if (!f.existsSync()) continue;
        try {
          imgs.add(
            await _compressor.compressFile(
              f,
              maxSide: AppDefaults.normalMaxSidePx,
            ),
          );
        } catch (_) {
          // 单张参考样图损坏忽略
        }
      }
      if (imgs.isNotEmpty) {
        result.add((categoryId: rule.id, categoryName: rule.name, images: imgs));
      }
    }
    return result;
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

  /// 效果试测（Dry-Run）：不写入正式数据库。
  Future<List<DryRunResult>> runDryRun(
    List<AssetEntity> samples, {
    void Function(int done, int total)? onProgress,
  }) async {
    final settings = _settings;
    if (!settings.hasApiKey) {
      throw BailianApiException('请先在「设置」填入 API Key');
    }
    final enabledRules = await _db.getEnabledCustomCategories();
    if (enabledRules.isEmpty) {
      throw BailianApiException('请先创建并启用至少 1 条分类规则');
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
        final ocrText = (file != null && await file.exists())
            ? await _ocr.recognizeFile(file)
            : '';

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
                categoryId: SystemCategories.excluded,
                categoryName: '本地敏感·已拦截',
                reason: '检测到 ${privacy.joinedReason}，已阻断云端上传。',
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
      onProgress?.call(results.length, samples.length);
    }
    return results;
  }

  Future<String> extractVisualAnchor({
    required String categoryName,
    required String description,
    required List<String> imagePaths,
  }) async {
    final settings = _settings;
    if (!settings.hasApiKey) {
      throw BailianApiException('请先在「设置」填入 API Key');
    }
    final images = <File>[
      for (final p in imagePaths.take(AppDefaults.maxReferenceImagesPerRule))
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
    return raw
        .replaceAll('[', '')
        .replaceAll(']', '')
        .replaceAll('"', '')
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
  }
}
