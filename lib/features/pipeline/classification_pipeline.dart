import 'dart:async';
import 'dart:convert';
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
import '../../data/services/ai_trace_logger.dart';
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
  bool _silentSyncing = false;
  DateTime _lastSilentSyncAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _trashPurgedThisSession = false;

  @override
  void dispose() {
    _generation++;
    _cancelToken?.cancel('流水线已销毁');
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
  AiTraceLogger get _traceLogger => _ref.read(aiTraceLoggerProvider);
  AppSettings get _settings => _ref.read(settingsProvider);

  void _bumpDataRevision({bool immediate = false}) {
    if (!mounted) return;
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

  /// 仅当开关已启用且归入非系统兜底的自定义分类时，执行自动物理整理（不再设置 85% 置信度硬门槛）。
  static bool shouldAutoPhysicalOrganize({
    required bool canAutoPhysical,
    required String categoryId,
  }) {
    final trimmed = categoryId.trim();
    return canAutoPhysical &&
        trimmed.isNotEmpty &&
        !SystemCategories.isSystemId(trimmed);
  }

  /// 纯本地无感增量同步（冷启/回前台/MediaStore 变动触发）：
  /// - 仅在已授权时静默运行，绝不弹出权限窗、不展示顶部横幅、不重算去重哈希、不消耗 AI Token；
  /// - 仅在检出新增、修改或外部删除媒体时才刷新界面。
  Future<void> silentSyncNewMedia({bool force = false}) async {
    if (_silentSyncing || state.isBusy) return;
    final now = DateTime.now();
    if (!force &&
        now.difference(_lastSilentSyncAt) < const Duration(seconds: 30)) {
      return;
    }
    _silentSyncing = true;
    try {
      final hasPerm = await _scanner.hasPermissionSilently();
      if (!hasPerm || !mounted || state.isBusy) return;
      _lastSilentSyncAt = DateTime.now();

      if (!_trashPurgedThisSession) {
        _trashPurgedThisSession = true;
        final purged = await _scanner.purgeExpiredTrashSilently(
          nativeOps: _nativeOps,
        );
        if (!mounted) return;
        if (purged > 0) {
          _bumpDataRevision(immediate: true);
        }
      }

      if (!force) {
        final hasChanges = await _scanner.hasLikelyMediaChanges();
        if (!hasChanges || !mounted || state.isBusy) return;
      }

      final summary = await _scanner.incrementalScan(
        excludedAlbumNames: _settings.excludedAlbums.toSet(),
        excludeAppResources: _settings.excludeAppResourceDirs,
        onlyUserPhotoDirs: _settings.scanUserDirsOnly,
        computeDuplicateHashes: false,
      );
      if (!mounted) return;
      if (summary.newOrModifiedCount > 0 || summary.removedCount > 0) {
        _bumpDataRevision(immediate: true);
      }
    } catch (_) {
      // 静默同步异常不影响前台正常浏览，手动扫描可兜底。
    } finally {
      _silentSyncing = false;
    }
  }

  /// 仅执行增量扫描（图片 + 视频 + 重复聚类），绝不自动触发 AI 分类。
  Future<void> scanOnly() async {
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
        excludeAppResources: _settings.excludeAppResourceDirs,
        onlyUserPhotoDirs: _settings.scanUserDirsOnly,
        computeDuplicateHashes: true,
        onPageSynced: () {
          if (gen == _generation) _bumpDataRevision();
        },
      );
      if (gen != _generation) return;
      _bumpDataRevision(immediate: true);

      final statusMessage = summary.newOrModifiedCount > 0
          ? '扫描完成，新增 ${summary.newOrModifiedCount} 项'
          : '扫描完成，已是最新';

      state = PipelineState(
        phase: PipelinePhase.completed,
        scannedCount: summary.scannedCount,
        excludedCount: summary.excludedCount,
        duplicatePhotoCount: summary.duplicatePhotoCount,
        totalPending: summary.totalPendingCount,
        statusMessage: statusMessage,
      );
    } catch (e) {
      if (gen != _generation) return;
      state = state.copyWith(
        phase: PipelinePhase.error,
        statusMessage: '扫描失败：$e',
      );
    }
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
        excludeAppResources: _settings.excludeAppResourceDirs,
        onlyUserPhotoDirs: _settings.scanUserDirsOnly,
        computeDuplicateHashes: true,
        onPageSynced: () {
          if (gen == _generation) _bumpDataRevision();
        },
      );
      if (gen != _generation) return;
      _bumpDataRevision(immediate: true);

      final scanMessage = summary.newOrModifiedCount > 0
          ? '扫描完成，新增 ${summary.newOrModifiedCount} 项'
          : '扫描完成，已是最新';

      if (summary.totalPendingCount == 0) {
        state = PipelineState(
          phase: PipelinePhase.completed,
          scannedCount: summary.scannedCount,
          excludedCount: summary.excludedCount,
          duplicatePhotoCount: summary.duplicatePhotoCount,
          statusMessage: scanMessage,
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
        statusMessage: scanMessage,
      );
    } catch (e) {
      if (gen != _generation) return;
      state = state.copyWith(
        phase: PipelinePhase.error,
        statusMessage: '扫描失败：$e',
      );
    }
  }

  /// 仅对单张指定照片执行完整 AI 重新识别（含本地隐私校验、角色词典与双向样图复判）。
  /// 绝不触发全局批处理 `startOrResumeClassification()`，也不触碰「待归类」中的其他照片。
  Future<({bool ok, String message, PhotoWithClassification? photo})>
      reclassifySinglePhoto(String photoId) async {
    final settings = _settings;
    if (!settings.hasApiKey) {
      return (
        ok: false,
        message: '尚未连接 AI 服务，请先前往「设置」填入 API Key。',
        photo: null,
      );
    }

    final enabledRules = await _db.getEnabledCustomCategories();
    if (enabledRules.isEmpty) {
      return (
        ok: false,
        message: '请先在「规则」页创建并启用至少 1 条自定义分类。',
        photo: null,
      );
    }

    final photo = await _db.getPhotoDetail(photoId);
    if (photo == null) {
      return (ok: false, message: '未找到该照片记录。', photo: null);
    }
    if (photo.isVideo) {
      return (ok: false, message: '视频暂不支持 AI 图像分类。', photo: photo);
    }

    try {
      final asset = await AssetEntity.fromId(photo.mediaStoreId);
      if (asset == null) {
        return (ok: false, message: '相册资源已移除或不可访问。', photo: photo);
      }

      final file = await asset.file;
      if (file == null || !await file.exists()) {
        return (ok: false, message: '本地图片文件不可读取。', photo: photo);
      }

      final rawPhoto = await _db.getPhotoByMediaStoreId(photo.mediaStoreId);
      final fileHash = (rawPhoto != null && rawPhoto.fileHash.isNotEmpty)
          ? rawPhoto.fileHash
          : await _scanner.computeFastFileHash(file);

      final sourceAlbum = _extractAlbumName(photo.relativePath);
      final String ocrText;
      if (settings.privacyFilterEnabled) {
        ocrText = await _ocr.recognizeFileStrict(file);
      } else {
        ocrText = await _ocr.recognizeFile(file);
      }

      if (settings.privacyFilterEnabled) {
        final check = PrivacyGuard.inspect(
          ocrText,
          customKeywords: settings.customSensitiveKeywords,
        );
        if (check.isSensitive) {
          await _db.savePhotoOcrAndSensitive(
            photoId: photo.photoId,
            fileHash: fileHash,
            ocrText: ocrText,
            isSensitive: true,
            hitReason: check.joinedReason,
          );
          await _traceLogger.logPrivacyBlocked(
            enabled: settings.aiDiagnosticLogEnabled,
            photoName: photo.displayName,
            sourceAlbum: sourceAlbum,
            hitReason: check.joinedReason,
          );
          _bumpDataRevision(immediate: true);
          final updated = await _db.getPhotoDetail(photo.photoId);
          return (
            ok: false,
            message: '命中本地隐私保护：${check.joinedReason}，已阻断云端上传。',
            photo: updated,
          );
        }
      }

      final ruleMap = {for (final r in enabledRules) r.id: r};
      final validEnabledIds = ruleMap.keys.toSet();
      final ruleSetHash = PromptBuilder.computeRuleSetHash(
        enabledRules,
        characterGlossary: settings.characterGlossary,
      );
      final systemPrompt = PromptBuilder.buildSystemPrompt(
        enabledRules,
        characterGlossary: settings.characterGlossary,
      );

      final initialMaxSide = ImageCompressor.targetMaxSideForOcr(ocrText);
      final compressedBytes = await _compressor.compressAsset(
        asset: asset,
        ocrText: ocrText,
      );

      final outcome = await _classifyAndMaybeVerify(
        settings: settings,
        asset: asset,
        sourceAlbum: sourceAlbum,
        fileName: photo.displayName,
        hasCameraExif: photo.dateTaken != null,
        aspectRatio: (photo.width > 0 && photo.height > 0)
            ? photo.width / photo.height
            : 0.0,
        isGif: photo.mimeType.toLowerCase().contains('gif') ||
            photo.displayName.toLowerCase().endsWith('.gif'),
        ocrText: ocrText,
        compressedBytes: compressedBytes,
        initialMaxSide: initialMaxSide,
        enabledRules: enabledRules,
        ruleMap: ruleMap,
        validEnabledIds: validEnabledIds,
        ruleSetHash: ruleSetHash,
        systemPrompt: systemPrompt,
        primaryStage: 'single_reclassify',
        verifyStage: 'single_reclassify_verify',
      );
      if (outcome == null) {
        return (ok: false, message: '重新识别已取消。', photo: photo);
      }

      final parsed = outcome.parsed;
      await _db.savePhotoOcrAndSensitive(
        photoId: photo.photoId,
        fileHash: fileHash,
        ocrText: ocrText,
        isSensitive: false,
        hitReason: '',
      );
      await _db.saveClassificationResult(
        photoId: photo.photoId,
        categoryId: parsed.categoryId,
        confidence: parsed.confidence,
        secondaryCategoryId: parsed.secondaryCategoryId,
        suggestedName: parsed.suggestedName,
        reason: parsed.reason,
        tags: parsed.tags,
        ruleSetHash: ruleSetHash,
        modelName: outcome.usedModel,
        promptTokens: outcome.totalPromptTokens,
        completionTokens: outcome.totalCompletionTokens,
        isManualOverride: false,
      );
      _bumpDataRevision(immediate: true);
      final updatedPhoto = await _db.getPhotoDetail(photo.photoId);
      final catName = ruleMap[parsed.categoryId]?.name ??
          SystemCategories.uncategorizedName;
      return (
        ok: true,
        message: '已重新识别：$catName（${(parsed.confidence * 100).round()}%）',
        photo: updatedPhoto,
      );
    } on DioException catch (e) {
      return (
        ok: false,
        message: '网络中断：${e.message ?? '请求异常'}',
        photo: photo,
      );
    } catch (e) {
      return (
        ok: false,
        message: '重新识别失败：$e',
        photo: photo,
      );
    }
  }

  /// 仅重新计算全库去重聚类（供「重复与相似」页面手动全局重算或删除后刷新）。
  /// 默认 [includeIgnored] 为 true，会先清除历史忽略标记再全量重算。
  Future<int> rescanDuplicates({bool includeIgnored = true}) async {
    final count = await _scanner.rebuildDuplicateClusters(
      includeIgnored: includeIgnored,
    );
    _bumpDataRevision(immediate: true);
    return count;
  }

  /// 仅对缺失感知哈希（dHash）的新图补算指纹并重新聚类（保留用户已忽略分组）。
  Future<({int computedCount, int duplicatePhotoCount})>
      incrementalScanMissingDuplicates() async {
    final result = await _scanner.incrementalScanMissingDuplicates();
    _bumpDataRevision(immediate: true);
    return result;
  }

  /// 第 2 步：从「待归类」中读取待处理图片执行并发分类、样图复判与可选自动物理整理。
  /// 当传入正数 [maxPhotos] 时，仅处理最新修改的前 [maxPhotos] 张，方便大批量分批整理控费。
  Future<void> startOrResumeClassification({int? maxPhotos}) async {
    if (state.isBusy) return;

    final settings = _settings;
    if (!settings.hasApiKey) {
      state = state.copyWith(
        phase: PipelinePhase.error,
        statusMessage: '未连接 AI 服务，请先填入 API Key',
      );
      return;
    }

    final enabledRules = await _db.getEnabledCustomCategories();
    if (enabledRules.isEmpty) {
      state = state.copyWith(
        phase: PipelinePhase.error,
        statusMessage: '暂无启用的分类规则，请先新建',
      );
      return;
    }

    final effectiveLimit =
        (maxPhotos != null && maxPhotos > 0) ? maxPhotos : null;
    final pendingPhotos = await _db.getUncategorizedPendingPhotos(
      limit: effectiveLimit,
    );
    if (pendingPhotos.isEmpty) {
      state = state.copyWith(
        phase: PipelinePhase.completed,
        totalPending: 0,
        statusMessage: '暂无待归类照片',
      );
      return;
    }

    final gen = ++_generation;
    final cancelToken = CancelToken();
    _cancelToken = cancelToken;

    final ruleSetHash = PromptBuilder.computeRuleSetHash(
      enabledRules,
      characterGlossary: settings.characterGlossary,
    );
    final systemPrompt = PromptBuilder.buildSystemPrompt(
      enabledRules,
      characterGlossary: settings.characterGlossary,
    );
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
      statusMessage: '正在整理照片',
    );

    final workerCount = settings.concurrency
        .clamp(AppDefaults.minConcurrency, AppDefaults.maxConcurrency);
    var nextIndex = 0;

    Future<void> runWorker() async {
      while (true) {
        if (gen != _generation || cancelToken.isCancelled) {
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

          // 2. 本地离线中文 OCR + 隐私硬拦截（开启拦截时 OCR 异常走 fail-closed 保守跳过上传）。
          final String ocrText;
          if (settings.privacyFilterEnabled) {
            ocrText = await _ocr.recognizeFileStrict(file);
          } else {
            ocrText = await _ocr.recognizeFile(file);
          }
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
              await _traceLogger.logPrivacyBlocked(
                enabled: settings.aiDiagnosticLogEnabled,
                photoName: photo.displayName,
                sourceAlbum: _extractAlbumName(photo.relativePath),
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
          final initialMaxSide = ImageCompressor.targetMaxSideForOcr(ocrText);
          final compressedBytes = await _compressor.compressAsset(
            asset: asset,
            ocrText: ocrText,
          );
          if (gen != _generation || cancelToken.isCancelled) return;

          final outcome = await _classifyAndMaybeVerify(
            settings: settings,
            asset: asset,
            sourceAlbum: _extractAlbumName(photo.relativePath),
            fileName: photo.displayName,
            hasCameraExif: photo.dateTaken != null,
            aspectRatio: (photo.width > 0 && photo.height > 0)
                ? photo.width / photo.height
                : 0.0,
            isGif: photo.mimeType.toLowerCase().contains('gif') ||
                photo.displayName.toLowerCase().endsWith('.gif'),
            ocrText: ocrText,
            compressedBytes: compressedBytes,
            initialMaxSide: initialMaxSide,
            enabledRules: enabledRules,
            ruleMap: ruleMap,
            validEnabledIds: validEnabledIds,
            ruleSetHash: ruleSetHash,
            systemPrompt: systemPrompt,
            primaryStage: 'primary',
            verifyStage: 'verify',
            cancelToken: cancelToken,
            shouldAbort: () => gen != _generation || cancelToken.isCancelled,
          );
          if (outcome == null || gen != _generation || cancelToken.isCancelled) {
            return;
          }

          if (outcome.wasVerified) {
            state = state.copyWith(verifiedCount: state.verifiedCount + 1);
          }

          final parsed = outcome.parsed;
          final usedModel = outcome.usedModel;
          final totalPromptTok = outcome.totalPromptTokens;
          final totalCompletionTok = outcome.totalCompletionTokens;
          final deltaCost = outcome.totalCostCny;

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

          // 5. M2 可选自动物理整理：只要开启开关且归入非系统自定义分类即执行，
          // 仍由 organizer 严格保留 DCIM/Camera 保护与 move_ledger 可撤销账本。
          if (shouldAutoPhysicalOrganize(
            canAutoPhysical: canAutoPhysical,
            categoryId: parsed.categoryId,
          )) {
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

          // 分模型用量已在 _classifyAndMaybeVerify 内按首轮与复判分别累加，此处仅更新会话显示。

          state = state.copyWith(
            processedCount: state.processedCount + 1,
            sessionPromptTokens: state.sessionPromptTokens + totalPromptTok,
            sessionCompletionTokens:
                state.sessionCompletionTokens + totalCompletionTok,
            sessionEstimatedCostCny: state.sessionEstimatedCostCny + deltaCost,
          );
          _bumpDataRevision();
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
    unawaited(_ocr.releaseIfIdle());

    if (cancelToken.isCancelled) {
      state = state.copyWith(
        phase: PipelinePhase.paused,
        currentFileName: '',
        statusMessage: '整理已暂停',
      );
    } else {
      final alerts = <String>[
        if (state.sensitiveCount > 0) '拦截 ${state.sensitiveCount}',
        if (state.skippedErrorCount > 0) '跳过 ${state.skippedErrorCount}',
      ];
      final suffix = alerts.isNotEmpty ? ' · ${alerts.join(' · ')}' : '';
      state = state.copyWith(
        phase: PipelinePhase.completed,
        currentFileName: '',
        statusMessage: '整理完成，已处理 ${state.processedCount} 张$suffix',
      );
    }
  }

  Future<
      ({
        ParsedAiClassification parsed,
        String usedModel,
        int totalPromptTokens,
        int totalCompletionTokens,
        double totalCostCny,
        bool wasVerified,
        String? verifyTriggerReason,
      })?> _classifyAndMaybeVerify({
    required AppSettings settings,
    required AssetEntity asset,
    required String sourceAlbum,
    required String fileName,
    required bool hasCameraExif,
    required double aspectRatio,
    required bool isGif,
    required String ocrText,
    required Uint8List compressedBytes,
    required int initialMaxSide,
    required List<CategoryRuleModel> enabledRules,
    required Map<String, CategoryRuleModel> ruleMap,
    required Set<String> validEnabledIds,
    required String ruleSetHash,
    required String systemPrompt,
    required String primaryStage,
    required String verifyStage,
    CancelToken? cancelToken,
    bool Function()? shouldAbort,
  }) async {
    final userPrompt = PromptBuilder.buildUserPromptText(
      sourceAlbum: sourceAlbum,
      hasCameraExif: hasCameraExif,
      aspectRatio: aspectRatio,
      isGif: isGif,
      ocrText: ocrText,
      fileName: fileName,
    );

    final primarySw = Stopwatch()..start();
    final AiCompletionResult completion;
    try {
      completion = await _api.classifyImage(
        baseUrl: settings.baseUrl,
        apiKey: settings.apiKey,
        model: settings.primaryModel,
        systemPrompt: systemPrompt,
        userPromptText: userPrompt,
        imageBytes: compressedBytes,
        cancelToken: cancelToken,
      );
      primarySw.stop();
    } catch (e) {
      primarySw.stop();
      if (!CancelToken.isCancel(e is DioException ? e : DioException(requestOptions: RequestOptions()))) {
        await _traceLogger.logAiCall(
          enabled: settings.aiDiagnosticLogEnabled,
          stage: primaryStage,
          model: settings.primaryModel,
          photoName: fileName,
          sourceAlbum: sourceAlbum,
          imageBytes: compressedBytes.length,
          imageMaxSide: initialMaxSide,
          ruleSetHash: ruleSetHash,
          systemPrompt: systemPrompt,
          userPrompt: userPrompt,
          latencyMs: primarySw.elapsedMilliseconds,
          error: '$e',
        );
      }
      rethrow;
    }

    // 拿到 HTTP 200 响应第一时间记账，严禁在 shouldAbort / JSON 解析之后再记账导致丢账。
    final primaryCost = AppSettings.estimateCostCny(
      promptTokens: completion.promptTokens,
      completionTokens: completion.completionTokens,
      model: completion.modelName,
    );
    await _ref.read(settingsProvider.notifier).addTokenUsage(
          promptTokens: completion.promptTokens,
          completionTokens: completion.completionTokens,
          model: completion.modelName,
          overrideCostCny: primaryCost,
          channel: primaryStage == 'dry_run'
              ? UsageChannel.dryRun
              : UsageChannel.primary,
        );

    if (shouldAbort?.call() == true) return null;

    var totalPromptTok = completion.promptTokens;
    var totalCompletionTok = completion.completionTokens;
    var totalCostCny = primaryCost;
    final aliasMap = PromptBuilder.buildRuleAliasMap(enabledRules);
    var parsed = PromptBuilder.parseAiClassificationJson(
      rawContent: completion.content,
      validEnabledCategoryIds: validEnabledIds,
      confidenceThreshold: settings.confidenceThreshold,
      enabledRules: enabledRules,
    );
    var usedModel = completion.modelName;

    await _traceLogger.logAiCall(
      enabled: settings.aiDiagnosticLogEnabled,
      stage: primaryStage,
      model: completion.modelName,
      photoName: fileName,
      sourceAlbum: sourceAlbum,
      imageBytes: compressedBytes.length,
      imageMaxSide: initialMaxSide,
      ruleSetHash: ruleSetHash,
      systemPrompt: systemPrompt,
      userPrompt: userPrompt,
      rawResponse: completion.content,
      parsed: parsed,
      promptTokens: completion.promptTokens,
      completionTokens: completion.completionTokens,
      estimatedCostCny: primaryCost,
      latencyMs: primarySw.elapsedMilliseconds,
    );

    final ocrCompactLen = ocrText.replaceAll(RegExp(r'\s+'), '').runes.length;
    final verifyPlan = PromptBuilder.planReferenceVerification(
      parsed: parsed,
      enabledRules: enabledRules,
      ocrCompactLength: ocrCompactLen,
      maxVerifyConfidence: settings.referenceVerifyMaxConfidence,
    );
    final charVerifyPlan = PromptBuilder.planCharacterReferenceVerification(
      parsed: parsed,
      enabledRules: enabledRules,
      characterGlossary: settings.characterGlossary,
      ocrCompactLength: ocrCompactLen,
      maxVerifyConfidence: settings.referenceVerifyMaxConfidence,
    );

    var wasVerified = false;
    String? verifyTriggerReason;

    if (verifyPlan.shouldVerify || charVerifyPlan.shouldVerify) {
      final candidates = verifyPlan.shouldVerify &&
              verifyPlan.candidateIds.isNotEmpty
          ? await _loadReferenceCandidatesByIds(
              candidateIds: verifyPlan.candidateIds,
              ruleMap: ruleMap,
              idToAlias: aliasMap.idToAlias,
            )
          : const <({String categoryId, String categoryName, List<Uint8List> images})>[];
      final charCandidates = charVerifyPlan.shouldVerify &&
              charVerifyPlan.characterIds.isNotEmpty
          ? await _loadCharacterCandidatesByIds(
              characterIds: charVerifyPlan.characterIds,
              glossary: settings.characterGlossary,
              idToAlias: aliasMap.idToAlias,
            )
          : const <({
              String characterName,
              String work,
              String preferredCategoryAlias,
              Uint8List sheetImage,
              int sourceImageCount,
            })>[];

      if ((candidates.isNotEmpty || charCandidates.isNotEmpty) &&
          shouldAbort?.call() != true) {
        final verifyModel = settings.secondaryModel.trim().isNotEmpty
            ? settings.secondaryModel
            : settings.primaryModel;
        final combinedReason = [
          if (candidates.isNotEmpty && verifyPlan.reason.isNotEmpty)
            verifyPlan.reason,
          if (charCandidates.isNotEmpty && charVerifyPlan.reason.isNotEmpty)
            charVerifyPlan.reason,
        ].join('+');
        final candidateNames = <String>[
          ...candidates.map((c) => c.categoryName),
          ...charCandidates.map((c) => '角色:${c.characterName}'),
        ];
        final primaryCatName = ruleMap[parsed.categoryId]?.name ??
            SystemCategories.uncategorizedName;
        final primaryShortId = aliasMap.idToAlias[parsed.categoryId] ??
            SystemCategories.uncategorized;
        final primarySummary =
            '分类：「$primaryCatName」(id="$primaryShortId")，置信度：${parsed.confidence.toStringAsFixed(2)}，标题：「${parsed.suggestedName}」，依据：${parsed.reason}';
        final verifySw = Stopwatch()..start();
        try {
          // 复判时提升目标图清晰度至 768px 以保留光环、异色瞳与发饰等关键特征。
          var targetBytes = compressedBytes;
          var targetMaxSide = initialMaxSide;
          if (initialMaxSide < AppDefaults.verifyMaxSidePx) {
            try {
              final hiRes = await asset.thumbnailDataWithSize(
                const ThumbnailSize(
                  AppDefaults.verifyMaxSidePx,
                  AppDefaults.verifyMaxSidePx,
                ),
                format: ThumbnailFormat.jpeg,
                quality: AppDefaults.jpegQuality,
              );
              if (hiRes != null && hiRes.isNotEmpty) {
                targetBytes = hiRes;
                targetMaxSide = AppDefaults.verifyMaxSidePx;
              }
            } catch (_) {
              // 升清晰度失败时沿用首轮缩略图。
            }
          }

          final verified = await _api.verifyWithReferenceImages(
            baseUrl: settings.baseUrl,
            apiKey: settings.apiKey,
            model: verifyModel,
            systemPrompt: systemPrompt,
            userPromptText: userPrompt,
            targetImageBytes: targetBytes,
            candidates: candidates,
            characterCandidates: charCandidates,
            primarySummary: primarySummary,
            cancelToken: cancelToken,
          );
          verifySw.stop();
          final verifyCost = AppSettings.estimateCostCny(
            promptTokens: verified.promptTokens,
            completionTokens: verified.completionTokens,
            model: verified.modelName,
          );
          await _ref.read(settingsProvider.notifier).addTokenUsage(
                promptTokens: verified.promptTokens,
                completionTokens: verified.completionTokens,
                model: verified.modelName,
                overrideCostCny: verifyCost,
                channel: UsageChannel.verify,
              );
          totalPromptTok += verified.promptTokens;
          totalCompletionTok += verified.completionTokens;
          totalCostCny += verifyCost;
          parsed = PromptBuilder.parseAiClassificationJson(
            rawContent: verified.content,
            validEnabledCategoryIds: validEnabledIds,
            confidenceThreshold: settings.confidenceThreshold,
            enabledRules: enabledRules,
          );
          usedModel = verified.modelName;
          wasVerified = true;
          verifyTriggerReason = combinedReason;

          await _traceLogger.logAiCall(
            enabled: settings.aiDiagnosticLogEnabled,
            stage: verifyStage,
            model: verified.modelName,
            photoName: fileName,
            sourceAlbum: sourceAlbum,
            imageBytes: targetBytes.length,
            imageMaxSide: targetMaxSide,
            ruleSetHash: ruleSetHash,
            systemPrompt: systemPrompt,
            userPrompt: userPrompt,
            verifyTriggerReason: combinedReason,
            verifyCandidates: candidateNames,
            rawResponse: verified.content,
            parsed: parsed,
            promptTokens: verified.promptTokens,
            completionTokens: verified.completionTokens,
            estimatedCostCny: verifyCost,
            latencyMs: verifySw.elapsedMilliseconds,
          );
        } catch (e) {
          verifySw.stop();
          await _traceLogger.logAiCall(
            enabled: settings.aiDiagnosticLogEnabled,
            stage: verifyStage,
            model: verifyModel,
            photoName: fileName,
            sourceAlbum: sourceAlbum,
            imageBytes: compressedBytes.length,
            imageMaxSide: initialMaxSide,
            ruleSetHash: ruleSetHash,
            systemPrompt: systemPrompt,
            userPrompt: userPrompt,
            verifyTriggerReason: combinedReason,
            verifyCandidates: candidateNames,
            latencyMs: verifySw.elapsedMilliseconds,
            error: '$e',
          );
          // 二次复判失败时保留首轮结果，不中断整批任务。
        }
      }
    }

    return (
      parsed: parsed,
      usedModel: usedModel,
      totalPromptTokens: totalPromptTok,
      totalCompletionTokens: totalCompletionTok,
      totalCostCny: totalCostCny,
      wasVerified: wasVerified,
      verifyTriggerReason: verifyTriggerReason,
    );
  }

  Future<List<({String categoryId, String categoryName, List<Uint8List> images})>>
      _loadReferenceCandidatesByIds({
    required List<String> candidateIds,
    required Map<String, CategoryRuleModel> ruleMap,
    required Map<String, String> idToAlias,
  }) async {
    final result =
        <({String categoryId, String categoryName, List<Uint8List> images})>[];
    for (final id in candidateIds.take(2)) {
      final rule = ruleMap[id];
      if (rule == null || rule.referenceImages.isEmpty) continue;
      final imgs = <Uint8List>[];
      for (final path in rule.referenceImages
          .take(AppDefaults.maxReferenceImagesPerRule)) {
        final f = File(path);
        if (!f.existsSync()) continue;
        try {
          imgs.add(
            await _compressor.compressFile(
              f,
              maxSide: rule.referenceImages.length > 4
                  ? AppDefaults.normalMaxSidePx
                  : AppDefaults.verifyMaxSidePx,
            ),
          );
        } catch (_) {
          // 单张参考样图损坏忽略
        }
      }
      if (imgs.isNotEmpty) {
        final prepared = imgs.length > AppDefaults.maxVerifyRefImagesPerCandidate
            ? await _compressor.composeReferenceContactSheets(imgs)
            : imgs;
        result.add((
          categoryId: idToAlias[rule.id] ?? rule.id,
          categoryName: rule.name,
          images: prepared,
        ));
      }
    }
    return result;
  }

  Future<
      List<({
        String characterName,
        String work,
        String preferredCategoryAlias,
        Uint8List sheetImage,
        int sourceImageCount,
      })>> _loadCharacterCandidatesByIds({
    required List<String> characterIds,
    required List<CharacterProfile> glossary,
    required Map<String, String> idToAlias,
  }) async {
    final byId = {for (final c in glossary) c.id: c};
    final result = <({
      String characterName,
      String work,
      String preferredCategoryAlias,
      Uint8List sheetImage,
      int sourceImageCount,
    })>[];
    for (final id in characterIds.take(2)) {
      final profile = byId[id];
      if (profile == null || profile.referenceImages.isEmpty) continue;
      final imgs = <Uint8List>[];
      for (final path in profile.referenceImages
          .take(AppDefaults.maxReferenceImagesPerCharacter)) {
        final f = File(path);
        if (!f.existsSync()) continue;
        try {
          imgs.add(
            await _compressor.compressFile(
              f,
              maxSide: profile.referenceImages.length > 1
                  ? AppDefaults.normalMaxSidePx
                  : AppDefaults.verifyMaxSidePx,
            ),
          );
        } catch (_) {
          // 单张角色样图损坏忽略。
        }
      }
      if (imgs.isEmpty) continue;
      final sheet = await _compressor.composeSingleContactSheet(imgs);
      if (sheet == null || sheet.isEmpty) continue;
      final preferredAlias =
          idToAlias[profile.preferredCategoryId.trim()] ?? '';
      result.add((
        characterName: profile.name.trim(),
        work: profile.work.trim(),
        preferredCategoryAlias: preferredAlias,
        sheetImage: sheet,
        sourceImageCount: imgs.length,
      ));
    }
    return result;
  }

  void pause() {
    if (state.phase != PipelinePhase.running) return;
    _cancelToken?.cancel('用户暂停');
    state = state.copyWith(
      phase: PipelinePhase.paused,
      statusMessage: '整理已暂停',
    );
  }

  void dismissBanner() {
    if (state.isBusy) return;
    state = const PipelineState();
  }

  /// 效果试测（Dry-Run）：不写入正式数据库，支持外部 `CancelToken` 在退出页面时中止。
  Future<List<DryRunResult>> runDryRun(
    List<AssetEntity> samples, {
    void Function(int done, int total)? onProgress,
    CancelToken? cancelToken,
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
    final ruleSetHash = PromptBuilder.computeRuleSetHash(
      enabledRules,
      characterGlossary: settings.characterGlossary,
    );
    final systemPrompt = PromptBuilder.buildSystemPrompt(
      enabledRules,
      characterGlossary: settings.characterGlossary,
    );
    final results = <DryRunResult>[];

    for (final asset in samples) {
      if (cancelToken?.isCancelled == true) break;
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
            await _traceLogger.logPrivacyBlocked(
              enabled: settings.aiDiagnosticLogEnabled,
              photoName: fileName,
              sourceAlbum: albumName,
              hitReason: privacy.joinedReason,
            );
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
            onProgress?.call(results.length, samples.length);
            continue;
          }
        }

        final initialMaxSide = ImageCompressor.targetMaxSideForOcr(ocrText);
        final compressed = await _compressor.compressAsset(
          asset: asset,
          ocrText: ocrText,
        );

        final outcome = await _classifyAndMaybeVerify(
          settings: settings,
          asset: asset,
          sourceAlbum: albumName,
          fileName: fileName,
          hasCameraExif: asset.createDateTime.millisecondsSinceEpoch > 0,
          aspectRatio: (asset.width > 0 && asset.height > 0)
              ? asset.width / asset.height
              : 0.0,
          isGif: (asset.mimeType ?? '').toLowerCase().contains('gif') ||
              fileName.toLowerCase().endsWith('.gif'),
          ocrText: ocrText,
          compressedBytes: compressed,
          initialMaxSide: initialMaxSide,
          enabledRules: enabledRules,
          ruleMap: ruleMap,
          validEnabledIds: validEnabledIds,
          ruleSetHash: ruleSetHash,
          systemPrompt: systemPrompt,
          primaryStage: 'dry_run',
          verifyStage: 'dry_run_verify',
          cancelToken: cancelToken,
          shouldAbort: () => cancelToken?.isCancelled == true,
        );
        if (outcome == null) {
          continue;
        }

        final parsed = outcome.parsed;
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
            promptTokens: outcome.totalPromptTokens,
            completionTokens: outcome.totalCompletionTokens,
            wasVerified: outcome.wasVerified,
            modelName: outcome.usedModel,
            verifyTriggerReason: outcome.verifyTriggerReason,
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
          maxSide: AppDefaults.verifyMaxSidePx,
        ),
    ];
    final anchorModel = settings.secondaryModel.trim().isNotEmpty
        ? settings.secondaryModel
        : settings.primaryModel;
    final sw = Stopwatch()..start();
    try {
      final anchorResult = await _api.extractVisualAnchorSummary(
        baseUrl: settings.baseUrl,
        apiKey: settings.apiKey,
        model: anchorModel,
        categoryName: categoryName,
        description: description,
        referenceImages: compressed,
      );
      sw.stop();
      final anchorCost = AppSettings.estimateCostCny(
        promptTokens: anchorResult.promptTokens,
        completionTokens: anchorResult.completionTokens,
        model: anchorResult.modelName,
      );
      await _ref.read(settingsProvider.notifier).addTokenUsage(
            promptTokens: anchorResult.promptTokens,
            completionTokens: anchorResult.completionTokens,
            model: anchorResult.modelName,
            overrideCostCny: anchorCost,
            channel: UsageChannel.anchorExtract,
          );
      await _traceLogger.logAiCall(
        enabled: settings.aiDiagnosticLogEnabled,
        stage: 'extract_anchor',
        model: anchorResult.modelName,
        photoName: categoryName,
        imageMaxSide: AppDefaults.verifyMaxSidePx,
        userPrompt: '分类：$categoryName\n说明：$description\n样图数：${compressed.length}',
        rawResponse: anchorResult.content,
        promptTokens: anchorResult.promptTokens,
        completionTokens: anchorResult.completionTokens,
        estimatedCostCny: anchorCost,
        latencyMs: sw.elapsedMilliseconds,
      );
      return anchorResult.content;
    } catch (e) {
      sw.stop();
      await _traceLogger.logAiCall(
        enabled: settings.aiDiagnosticLogEnabled,
        stage: 'extract_anchor',
        model: anchorModel,
        photoName: categoryName,
        imageMaxSide: AppDefaults.verifyMaxSidePx,
        latencyMs: sw.elapsedMilliseconds,
        error: '$e',
      );
      rethrow;
    }
  }

  /// 从 1~4 张相册资源交叉提取角色信息（核心强骨架 + 允许浮动项 + 作品不确定返回「未知」）。
  Future<({String name, String work, String traits, String flexibleTraits})>
      extractCharacterFromAssets(
    List<AssetEntity> assets, {
    String? hintName,
  }) async {
    final settings = _settings;
    if (!settings.hasApiKey) {
      throw BailianApiException('请先在「设置」填入 API Key');
    }
    if (assets.isEmpty) {
      throw BailianApiException('请先选择至少 1 张角色参考图');
    }
    final bytesList = <Uint8List>[];
    var totalBytes = 0;
    for (final asset in assets.take(AppDefaults.maxReferenceImagesPerCharacter)) {
      final thumb = await asset.thumbnailDataWithSize(
        const ThumbnailSize(
          AppDefaults.verifyMaxSidePx,
          AppDefaults.verifyMaxSidePx,
        ),
        format: ThumbnailFormat.jpeg,
        quality: AppDefaults.jpegQuality,
      );
      if (thumb != null && thumb.isNotEmpty) {
        bytesList.add(thumb);
        totalBytes += thumb.length;
      } else {
        final file = await asset.file;
        if (file == null || !await file.exists()) continue;
        final compressed = await _compressor.compressFile(
          file,
          maxSide: AppDefaults.verifyMaxSidePx,
        );
        bytesList.add(compressed);
        totalBytes += compressed.length;
      }
    }
    if (bytesList.isEmpty) {
      throw BailianApiException('无法读取所选图片文件');
    }

    final model = settings.secondaryModel.trim().isNotEmpty
        ? settings.secondaryModel
        : settings.primaryModel;
    final photoLabel = assets
        .take(AppDefaults.maxReferenceImagesPerCharacter)
        .map((a) => a.title?.trim().isNotEmpty == true ? a.title!.trim() : a.id)
        .join(', ');
    final sw = Stopwatch()..start();
    try {
      final extracted = await _api.extractCharacterProfileFromImages(
        baseUrl: settings.baseUrl,
        apiKey: settings.apiKey,
        model: model,
        imageBytesList: bytesList,
        hintName: hintName,
      );
      sw.stop();
      final cost = AppSettings.estimateCostCny(
        promptTokens: extracted.promptTokens,
        completionTokens: extracted.completionTokens,
        model: extracted.modelName,
      );
      await _ref.read(settingsProvider.notifier).addTokenUsage(
            promptTokens: extracted.promptTokens,
            completionTokens: extracted.completionTokens,
            model: extracted.modelName,
            overrideCostCny: cost,
            channel: UsageChannel.characterExtract,
          );
      await _traceLogger.logAiCall(
        enabled: settings.aiDiagnosticLogEnabled,
        stage: 'extract_character',
        model: extracted.modelName,
        photoName: photoLabel,
        imageBytes: totalBytes,
        imageMaxSide: AppDefaults.verifyMaxSidePx,
        userPrompt: '${hintName ?? ''}（参考图 ${bytesList.length} 张）'.trim(),
        rawResponse: extracted.rawContent,
        promptTokens: extracted.promptTokens,
        completionTokens: extracted.completionTokens,
        estimatedCostCny: cost,
        latencyMs: sw.elapsedMilliseconds,
      );
      return (
        name: extracted.name,
        work: extracted.work,
        traits: extracted.traits,
        flexibleTraits: extracted.flexibleTraits,
      );
    } catch (e) {
      sw.stop();
      await _traceLogger.logAiCall(
        enabled: settings.aiDiagnosticLogEnabled,
        stage: 'extract_character',
        model: model,
        photoName: photoLabel,
        imageBytes: totalBytes,
        imageMaxSide: AppDefaults.verifyMaxSidePx,
        latencyMs: sw.elapsedMilliseconds,
        error: '$e',
      );
      rethrow;
    }
  }

  /// 从单张相册资源提取角色信息（看图详情页快捷入口）。
  Future<({String name, String work, String traits, String flexibleTraits})>
      extractCharacterFromAsset(
    AssetEntity asset, {
    String? hintName,
  }) {
    return extractCharacterFromAssets([asset], hintName: hintName);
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
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList(growable: false);
      }
    } catch (_) {
      // 兼容旧格式兜底
    }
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
