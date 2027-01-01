import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:starfolio/data/models/domain_models.dart';
import 'package:starfolio/data/repositories/settings_repository.dart';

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
  }) async =>
      _store[key];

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
  test('SettingsRepository.save never overwrites usage written by background isolate',
      () async {
    SharedPreferences.setMockInitialValues({});
    final storage = _MemorySecureStorage();
    final fgRepo = SettingsRepository(secureStorage: storage);
    final initial = await fgRepo.load();
    expect(initial.totalPromptTokens, 0);

    // 模拟后台 Isolate 写入 50K tokens
    await fgRepo.recordTokenUsageDelta(
      promptTokens: 45000,
      completionTokens: 5000,
      model: 'qwen3.8-flash',
      channel: UsageChannel.background,
    );

    // 前台仍持有旧快照（totalPromptTokens = 0），修改搜索历史并调用 save()
    await fgRepo.save(
      initial.copyWith(
        searchHistory: const ['测试搜索'],
        totalPromptTokens: 0,
        totalCompletionTokens: 0,
        estimatedCostCny: 0.0,
      ),
    );

    // 重新读取确认后台 Token 未被前台 save() 覆写清零
    final afterFgSave = await fgRepo.load();
    expect(afterFgSave.searchHistory, ['测试搜索']);
    expect(afterFgSave.totalPromptTokens, 45000);
    expect(afterFgSave.totalCompletionTokens, 5000);
    expect(afterFgSave.channelUsageStats[UsageChannel.background]?.calls, 1);

    // 前台增量记账应在磁盘 45K 基础上叠加，而非覆盖
    final merged = await fgRepo.recordTokenUsageDelta(
      promptTokens: 1000,
      completionTokens: 200,
      model: 'qwen3.8-flash',
      channel: UsageChannel.primary,
      fallbackBase: initial,
    );
    expect(merged.totalPromptTokens, 46000);
    expect(merged.totalCompletionTokens, 5200);
    expect(merged.channelUsageStats[UsageChannel.background]?.promptTokens, 45000);
    expect(merged.channelUsageStats[UsageChannel.primary]?.promptTokens, 1000);
  });

  test('SettingsNotifier.refreshUsageFromDisk and resetUsageStats behave cleanly',
      () async {
    SharedPreferences.setMockInitialValues({});
    final storage = _MemorySecureStorage();
    final repo = SettingsRepository(secureStorage: storage);
    final notifier = SettingsNotifier(repo);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    // 模拟外部后台写入
    await repo.recordTokenUsageDelta(
      promptTokens: 12000,
      completionTokens: 3000,
      model: 'qwen3-vl-plus',
      channel: UsageChannel.background,
    );
    expect(notifier.state.totalPromptTokens, 0);

    await notifier.refreshUsageFromDisk();
    expect(notifier.state.totalPromptTokens, 12000);
    expect(notifier.state.totalCompletionTokens, 3000);

    await notifier.resetUsageStats();
    final afterReset = await repo.load();
    expect(afterReset.totalPromptTokens, 0);
    expect(afterReset.totalCompletionTokens, 0);
    expect(afterReset.modelUsageStats, isEmpty);
  });
}
