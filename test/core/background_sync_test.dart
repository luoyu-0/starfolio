import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:starfolio/core/constants/system_categories.dart';
import 'package:starfolio/data/repositories/settings_repository.dart';
import 'package:starfolio/data/services/background_sync_service.dart';
import 'package:workmanager/workmanager.dart';

class _MemorySecureStorage extends FlutterSecureStorage {
  _MemorySecureStorage();

  final Map<String, String> _store = {};

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    return _store[key];
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      _store.remove(key);
    } else {
      _store[key] = value;
    }
  }
}

void main() {
  test('AppDefaults.snackBarDuration is unified to 1.5 seconds', () {
    expect(AppDefaults.snackBarDuration, const Duration(milliseconds: 1500));
  });

  test('BackgroundAutoClassifyMode normalizes values and exposes labels', () {
    expect(
      BackgroundAutoClassifyMode.normalize('charging_wifi'),
      BackgroundAutoClassifyMode.chargingWifi,
    );
    expect(
      BackgroundAutoClassifyMode.normalize('realtime'),
      BackgroundAutoClassifyMode.realtime,
    );
    expect(
      BackgroundAutoClassifyMode.normalize('unknown'),
      BackgroundAutoClassifyMode.off,
    );
    expect(BackgroundAutoClassifyMode.label('off'), '关闭');
    expect(BackgroundAutoClassifyMode.label('charging_wifi'), '充电+Wi-Fi');
    expect(BackgroundAutoClassifyMode.label('realtime'), '实时');
  });

  test('SettingsRepository migrates legacy background keys and persists new fields',
      () async {
    SharedPreferences.setMockInitialValues({
      'background_scan_enabled': true,
      'background_auto_classify': true,
      'background_interval_hours': 6,
    });
    final repo = SettingsRepository(secureStorage: _MemorySecureStorage());
    final migrated = await repo.load();

    expect(migrated.backgroundScanEnabled, isTrue);
    expect(
      migrated.backgroundAutoClassifyMode,
      BackgroundAutoClassifyMode.chargingWifi,
    );
    expect(migrated.backgroundScanIntervalMinutes, 360);
    expect(migrated.savedSignaturesJson, isEmpty);

    await repo.save(
      migrated.copyWith(
        backgroundAutoClassifyMode: BackgroundAutoClassifyMode.realtime,
        backgroundScanIntervalMinutes: 15,
        savedSignaturesJson: const ['{"id":"sig1","aspectRatio":2.0,"strokes":[[[0,0],[1,1]]]}'],
      ),
    );
    final reloaded = await repo.load();
    expect(
      reloaded.backgroundAutoClassifyMode,
      BackgroundAutoClassifyMode.realtime,
    );
    expect(reloaded.backgroundScanIntervalMinutes, 15);
    expect(reloaded.savedSignaturesJson.length, 1);
    expect(reloaded.backgroundAutoClassify, isTrue);
  });

  test('BackgroundSyncService enforces batteryNotLow and cancels legacy scan task',
      () async {
    final cancelled = <String>[];
    final registered = <({
      String uniqueName,
      String taskName,
      Duration frequency,
      Constraints constraints,
    })>[];

    final service = BackgroundSyncService(
      onCancel: (name) async => cancelled.add(name),
      onRegister: ({
        required uniqueName,
        required taskName,
        required frequency,
        required constraints,
      }) async {
        registered.add((
          uniqueName: uniqueName,
          taskName: taskName,
          frequency: frequency,
          constraints: constraints,
        ));
      },
    );

    await service.syncSchedules(
      scanEnabled: false,
      autoClassifyMode: BackgroundAutoClassifyMode.realtime,
    );
    expect(cancelled, [kBackgroundScanUniqueName]);
    expect(registered.length, 1);
    expect(registered.single.uniqueName, kBackgroundClassifyUniqueName);
    expect(registered.single.frequency, const Duration(minutes: 30));
    expect(registered.single.constraints.requiresBatteryNotLow, isTrue);

    cancelled.clear();
    registered.clear();
    await service.syncSchedules(
      scanEnabled: false,
      autoClassifyMode: BackgroundAutoClassifyMode.chargingWifi,
    );
    expect(cancelled, [kBackgroundScanUniqueName]);
    expect(registered.single.frequency, const Duration(hours: 1));
    expect(registered.single.constraints.requiresCharging, isTrue);
    expect(registered.single.constraints.requiresBatteryNotLow, isTrue);
    expect(registered.single.constraints.networkType, NetworkType.unmetered);
  });
}
