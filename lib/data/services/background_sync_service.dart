import 'package:flutter/foundation.dart';
import 'package:workmanager/workmanager.dart';

import '../database/app_database.dart';
import '../repositories/settings_repository.dart';
import 'media_scan_service.dart';

const String kBackgroundScanTaskName = 'starfolio_periodic_incremental_scan';
const String kBackgroundScanUniqueName = 'starfolio_bg_scan_unique';

@pragma('vm:entry-point')
void starfolioWorkmanagerDispatcher() {
  Workmanager().executeTask((taskName, inputData) async {
    if (taskName != kBackgroundScanTaskName) return true;
    final db = AppDatabase();
    try {
      final settings = await SettingsRepository().load();
      if (!settings.backgroundScanEnabled) return true;
      final scanner = MediaScanService(db);
      await scanner.incrementalScan(
        excludedAlbumNames: settings.excludedAlbums.toSet(),
        computeDuplicateHashes: true,
      );
      return true;
    } catch (_) {
      return false;
    } finally {
      await db.close();
    }
  });
}

/// 充电 + Wi-Fi 后台定时增量扫描调度服务（仅入库「待归类」与更新去重聚类，不自动消耗云端 Token）。
class BackgroundSyncService {
  const BackgroundSyncService();

  static Future<void> initialize() async {
    if (kIsWeb) return;
    try {
      await Workmanager().initialize(starfolioWorkmanagerDispatcher);
    } catch (_) {
      // 单元测试或非 Android 环境忽略初始化异常。
    }
  }

  Future<void> syncSchedule({
    required bool enabled,
    int intervalHours = 6,
  }) async {
    if (kIsWeb) return;
    if (!enabled) {
      await Workmanager().cancelByUniqueName(kBackgroundScanUniqueName);
      return;
    }
    await Workmanager().registerPeriodicTask(
      kBackgroundScanUniqueName,
      kBackgroundScanTaskName,
      frequency: Duration(hours: intervalHours.clamp(1, 24)),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
      constraints: Constraints(
        networkType: NetworkType.unmetered, // 仅 Wi-Fi
        requiresCharging: true, // 仅充电
      ),
    );
  }
}
