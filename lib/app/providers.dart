import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/prompt_builder.dart';
import '../data/database/app_database.dart';
import '../data/models/domain_models.dart';
import '../data/repositories/settings_repository.dart';
import '../data/services/ai_trace_logger.dart';
import '../data/services/background_sync_service.dart';
import '../data/services/bailian_api_client.dart';
import '../data/services/external_picker_service.dart';
import '../data/services/image_compressor.dart';
import '../data/services/media_scan_service.dart';
import '../data/services/native_file_ops_service.dart';
import '../data/services/ocr_service.dart';
import '../data/services/physical_organizer_service.dart';

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  return SettingsRepository();
});

final settingsProvider =
    StateNotifierProvider<SettingsNotifier, AppSettings>((ref) {
  return SettingsNotifier(ref.watch(settingsRepositoryProvider));
});

final bailianApiClientProvider = Provider<BailianApiClient>((ref) {
  final client = BailianApiClient();
  ref.onDispose(client.close);
  return client;
});

final ocrServiceProvider = Provider<OcrService>((ref) {
  final service = OcrService();
  ref.onDispose(service.dispose);
  return service;
});

final imageCompressorProvider = Provider<ImageCompressor>((ref) {
  return const ImageCompressor();
});

final mediaScanServiceProvider = Provider<MediaScanService>((ref) {
  return MediaScanService(ref.watch(appDatabaseProvider));
});

final nativeFileOpsServiceProvider = Provider<NativeFileOpsService>((ref) {
  return const NativeFileOpsService();
});

final physicalOrganizerServiceProvider =
    Provider<PhysicalOrganizerService>((ref) {
  return PhysicalOrganizerService(
    ref.watch(appDatabaseProvider),
    ref.watch(nativeFileOpsServiceProvider),
  );
});

final backgroundSyncServiceProvider = Provider<BackgroundSyncService>((ref) {
  return const BackgroundSyncService();
});

final aiTraceLoggerProvider = Provider<AiTraceLogger>((ref) {
  return AiTraceLogger();
});

final externalPickerServiceProvider = Provider<ExternalPickerService>((ref) {
  return const ExternalPickerService();
});

final externalPickerRequestProvider =
    FutureProvider<ExternalPickerRequest>((ref) async {
  return ref.watch(externalPickerServiceProvider).getPickerRequest();
});

/// 触发全局数据刷新的轻量版本号（分类、规则、去重、物理账本变动后递增）。
final dataRevisionProvider = StateProvider<int>((ref) => 0);

final customCategoriesProvider =
    FutureProvider<List<CategoryRuleModel>>((ref) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(appDatabaseProvider).getAllCategories(includeSystem: false);
});

final allCategoriesWithSystemProvider =
    FutureProvider<List<CategoryRuleModel>>((ref) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(appDatabaseProvider).getAllCategories(includeSystem: true);
});

final categorySummariesProvider =
    FutureProvider<List<CategorySummary>>((ref) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(appDatabaseProvider).getCategorySummaries(includeSystem: true);
});

final currentRuleSetHashProvider = FutureProvider<String>((ref) async {
  final rules = await ref.watch(customCategoriesProvider.future);
  final glossary = ref.watch(settingsProvider).characterGlossary;
  return PromptBuilder.computeRuleSetHash(rules, characterGlossary: glossary);
});

final dbModelUsageProvider = FutureProvider<List<ModelUsageStat>>((ref) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(appDatabaseProvider).getModelUsageBreakdown();
});

final dbDailyUsageProvider = FutureProvider<List<DailyUsageStat>>((ref) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(appDatabaseProvider).getDailyUsageBreakdown();
});

final libraryStatsProvider = FutureProvider<LibraryStats>((ref) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(appDatabaseProvider).getLibraryStats();
});

final duplicateGroupsProvider =
    FutureProvider<List<DuplicateGroup>>((ref) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(appDatabaseProvider).getDuplicateGroups();
});

final moveLedgerProvider = FutureProvider<List<MoveLedgerItem>>((ref) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(appDatabaseProvider).getMoveLedgerItems();
});

final pendingCountProvider = FutureProvider<int>((ref) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(appDatabaseProvider).countPendingPhotos();
});

final trashCountProvider = FutureProvider<int>((ref) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(appDatabaseProvider).countTrashPhotos();
});

final videoCountProvider = FutureProvider<int>((ref) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(appDatabaseProvider).countVideoPhotos();
});

final trashPhotosProvider =
    FutureProvider<List<PhotoWithClassification>>((ref) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(appDatabaseProvider).getTrashPhotos();
});

final videoPhotosProvider =
    FutureProvider<List<PhotoWithClassification>>((ref) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(appDatabaseProvider).getVideoPhotos();
});

final sourceAlbumSummariesProvider =
    FutureProvider<List<SourceAlbumSummary>>((ref) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(appDatabaseProvider).getSourceAlbumSummaries();
});

final trashStorageSummaryProvider =
    FutureProvider<TrashStorageSummary>((ref) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(appDatabaseProvider).getTrashStorageSummary();
});

final missingPerceptualHashCountProvider = FutureProvider<int>((ref) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(appDatabaseProvider).countPhotosMissingPerceptualHash();
});
