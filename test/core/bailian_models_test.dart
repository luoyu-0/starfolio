import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:starfolio/core/constants/system_categories.dart';
import 'package:starfolio/data/models/domain_models.dart';
import 'package:starfolio/data/repositories/settings_repository.dart';
import 'package:starfolio/data/services/bailian_api_client.dart';
import 'package:starfolio/data/services/native_file_ops_service.dart';

typedef _Handler = Future<ResponseBody> Function(
  RequestOptions options,
  String? bodyText,
);

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this._handler);

  final _Handler _handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    String? bodyText;
    if (options.data != null) {
      bodyText = jsonEncode(options.data);
    } else if (requestStream != null) {
      final bytes = <int>[];
      await for (final chunk in requestStream) {
        bytes.addAll(chunk);
      }
      bodyText = utf8.decode(bytes);
    }
    return _handler(options, bodyText);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(Map<String, dynamic> body, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

void main() {
  test('SettingsRepository migrates retired Bailian models on default endpoint',
      () async {
    SharedPreferences.setMockInitialValues({
      'base_url': AppDefaults.defaultBaseUrl,
      'primary_model': 'qwen3-vl-flash',
      'secondary_model': 'qwen-vl-max',
    });
    final repo = SettingsRepository();
    final loaded = await repo.load();

    expect(loaded.primaryModel, AppDefaults.defaultPrimaryModel);
    expect(loaded.secondaryModel, AppDefaults.defaultSecondaryModel);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('primary_model'), AppDefaults.defaultPrimaryModel);
    expect(
      prefs.getString('secondary_model'),
      AppDefaults.defaultSecondaryModel,
    );
  });

  test('SettingsRepository keeps custom models on third-party Base URL',
      () async {
    SharedPreferences.setMockInitialValues({
      'base_url': 'https://custom-gateway.example.com/v1',
      'primary_model': 'qwen3-vl-flash',
      'secondary_model': 'qwen-vl-max',
    });
    final repo = SettingsRepository();
    final loaded = await repo.load();

    expect(loaded.primaryModel, 'qwen3-vl-flash');
    expect(loaded.secondaryModel, 'qwen-vl-max');
  });

  test('BailianApiClient fetchAvailableModels parses OpenAI compatible list',
      () async {
    String? requestedPath;
    final dio = Dio();
    dio.httpClientAdapter = _StubAdapter((options, _) async {
      requestedPath = options.uri.toString();
      return _jsonResponse({
        'data': [
          {'id': 'qwen3.8-flash'},
          {'id': 'qwen3.5-flash'},
          {'id': 'qwen3-vl-plus'},
          {'id': 'qwen3.5-flash'},
        ],
      });
    });

    final client = BailianApiClient(dio: dio);
    final models = await client.fetchAvailableModels(
      baseUrl: '${AppDefaults.defaultBaseUrl}/chat/completions',
      apiKey: 'sk-test',
    );

    expect(requestedPath, '${AppDefaults.defaultBaseUrl}/models');
    expect(models, ['qwen3-vl-plus', 'qwen3.5-flash', 'qwen3.8-flash']);
  });

  test(
      'BailianApiClient sends enable_thinking=false and strips it on explicit 400',
      () async {
    final seenBodies = <Map<String, dynamic>>[];
    final dio = Dio();
    dio.httpClientAdapter = _StubAdapter((options, bodyText) async {
      final decoded = jsonDecode(bodyText ?? '{}') as Map<String, dynamic>;
      seenBodies.add(decoded);
      if (seenBodies.length == 1) {
        return _jsonResponse(
          {
            'error': {'message': 'Unsupported parameter: enable_thinking'},
          },
          statusCode: 400,
        );
      }
      return _jsonResponse({
        'model': 'qwen3.5-flash',
        'choices': [
          {
            'message': {'content': '{"category_id":"c1","confidence":0.9}'},
          },
        ],
        'usage': {'prompt_tokens': 10, 'completion_tokens': 5},
      });
    });

    final client = BailianApiClient(dio: dio);
    final res = await client.classifyImage(
      baseUrl: AppDefaults.defaultBaseUrl,
      apiKey: 'sk-test',
      model: 'qwen3.5-flash',
      systemPrompt: 'return json',
      userPromptText: 'classify in json',
      imageBytes: Uint8List.fromList([1, 2, 3]),
    );

    expect(seenBodies.length, 2);
    expect(seenBodies.first['enable_thinking'], isFalse);
    expect(seenBodies.last.containsKey('enable_thinking'), isFalse);
    expect(res.modelName, 'qwen3.5-flash');
  });

  test('BailianApiClient testConnection adds friendly guidance on HTTP 404',
      () async {
    final dio = Dio();
    dio.httpClientAdapter = _StubAdapter((options, _) async {
      return _jsonResponse(
        {
          'error': {'message': 'Model not exist.'},
        },
        statusCode: 404,
      );
    });

    final client = BailianApiClient(dio: dio);
    final res = await client.testConnection(
      baseUrl: AppDefaults.defaultBaseUrl,
      apiKey: 'sk-test',
      model: 'qwen3-vl-flash',
    );

    expect(res.ok, isFalse);
    expect(res.message, contains('qwen3-vl-flash'));
    expect(res.message, contains('不存在或已下线'));
  });

  test('AppDefaults.pricingForModel and estimateCostCny calculate per model',
      () {
    expect(
      AppDefaults.pricingForModel('qwen3.5-flash-2026-02-23'),
      (inputPerMillionCny: 0.2, outputPerMillionCny: 2.0),
    );
    expect(
      AppDefaults.pricingForModel('qwen3.8-flash'),
      (inputPerMillionCny: 0.8, outputPerMillionCny: 2.7),
    );
    expect(
      AppDefaults.pricingForModel('qwen3-vl-plus'),
      (inputPerMillionCny: 1.0, outputPerMillionCny: 10.0),
    );
    expect(
      AppDefaults.pricingForModel('qwen3.7-plus'),
      (inputPerMillionCny: 2.0, outputPerMillionCny: 8.0),
    );
    expect(
      AppDefaults.pricingForModel('qwen4-max'),
      (inputPerMillionCny: 10.0, outputPerMillionCny: 30.0),
    );

    final cost35 = AppSettings.estimateCostCny(
      promptTokens: 1000000,
      completionTokens: 100000,
      model: 'qwen3.5-flash',
    );
    final cost38 = AppSettings.estimateCostCny(
      promptTokens: 1000000,
      completionTokens: 100000,
      model: 'qwen3.8-flash',
    );
    final costMax = AppSettings.estimateCostCny(
      promptTokens: 1000000,
      completionTokens: 100000,
      model: 'qwen4-max',
    );

    expect(cost35, closeTo(0.4, 1e-6));
    expect(cost38, closeTo(1.07, 1e-6));
    expect(costMax, closeTo(13.0, 1e-6));
  });

  test('SettingsRepository persists aiDiagnosticLogEnabled flag', () async {
    SharedPreferences.setMockInitialValues({});
    final repo = SettingsRepository(secureStorage: _MemorySecureStorage());
    final initial = await repo.load();
    expect(initial.aiDiagnosticLogEnabled, isFalse);

    await repo.save(initial.copyWith(aiDiagnosticLogEnabled: true));
    final reloaded = await repo.load();
    expect(reloaded.aiDiagnosticLogEnabled, isTrue);
  });

  test('SettingsRepository persists verify cap, character glossary, and model stats',
      () async {
    SharedPreferences.setMockInitialValues({});
    final repo = SettingsRepository(secureStorage: _MemorySecureStorage());
    final initial = await repo.load();
    expect(initial.referenceVerifyMaxConfidence, closeTo(0.90, 1e-6));
    expect(initial.characterGlossary, isEmpty);
    expect(initial.modelUsageStats, isEmpty);

    final charItem = CharacterProfile(
      id: 'c1',
      name: '千夏',
      work: '绝区零',
      traits: '薄荷绿发、三角发卡',
      updatedAt: DateTime(2026, 12, 31),
    );
    final statItem = const ModelUsageStat(
      model: 'qwen3.8-flash',
      calls: 4,
      promptTokens: 5200,
      completionTokens: 640,
      estimatedCostCny: 0.005888,
    );

    final updated = initial.copyWith(
      referenceVerifyMaxConfidence: 0.85,
      characterGlossary: [charItem],
      modelUsageStats: {'qwen3.8-flash': statItem},
    );
    await repo.save(updated);
    await repo.saveUsageOnly(updated);
    final reloaded = await repo.load();
    expect(reloaded.referenceVerifyMaxConfidence, closeTo(0.85, 1e-6));
    expect(reloaded.characterGlossary.length, 1);
    expect(reloaded.characterGlossary.first.name, '千夏');
    expect(reloaded.characterGlossary.first.work, '绝区零');
    expect(reloaded.modelUsageStats['qwen3.8-flash']?.calls, 4);
    expect(reloaded.modelUsageStats['qwen3.8-flash']?.totalTokens, 5840);
  });

  test('SettingsNotifier tracks channel and daily usage and resets cleanly',
      () async {
    SharedPreferences.setMockInitialValues({});
    final repo = SettingsRepository(secureStorage: _MemorySecureStorage());
    final notifier = SettingsNotifier(repo);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    await notifier.addTokenUsage(
      promptTokens: 1000,
      completionTokens: 200,
      model: 'qwen3.5-flash',
      channel: UsageChannel.primary,
      timestamp: DateTime(2027, 1, 1),
    );
    await notifier.addTokenUsage(
      promptTokens: 500,
      completionTokens: 100,
      model: 'qwen3.8-flash',
      channel: UsageChannel.characterExtract,
      timestamp: DateTime(2027, 1, 1),
    );

    final reloaded = await repo.load();
    expect(reloaded.channelUsageStats[UsageChannel.primary]?.totalTokens, 1200);
    expect(
      reloaded.channelUsageStats[UsageChannel.characterExtract]?.totalTokens,
      600,
    );
    expect(reloaded.dailyUsageStats['2027-01-01']?.calls, 2);
    expect(reloaded.dailyUsageStats['2027-01-01']?.totalTokens, 1800);

    await notifier.resetUsageStats();
    final afterReset = await repo.load();
    expect(afterReset.channelUsageStats, isEmpty);
    expect(afterReset.dailyUsageStats, isEmpty);
    expect(afterReset.modelUsageStats, isEmpty);
    notifier.dispose();
  });

  test('SettingsRepository migrates scanUserDirsOnly to false once and respects later opt-in',
      () async {
    SharedPreferences.setMockInitialValues({
      'scan_user_dirs_only': true,
    });
    final repo = SettingsRepository(secureStorage: _MemorySecureStorage());
    final migrated = await repo.load();
    expect(migrated.scanUserDirsOnly, isFalse);

    await repo.save(migrated.copyWith(scanUserDirsOnly: true));
    final reloaded = await repo.load();
    expect(reloaded.scanUserDirsOnly, isTrue);
  });

  test('BailianApiClient extractCharacterProfileFromImages sends up to 4 images',
      () async {
    Map<String, dynamic>? capturedBody;
    final dio = Dio();
    dio.httpClientAdapter = _StubAdapter((options, bodyText) async {
      capturedBody = jsonDecode(bodyText ?? '{}') as Map<String, dynamic>;
      return _jsonResponse({
        'model': 'qwen3.8-flash',
        'choices': [
          {
            'message': {
              'content':
                  '{"name":"Gemini猫娘","work":"未知","traits":"蓝紫渐变长发、异色瞳","flexible_traits":"含Q版/换装变体，瞳色可偏移"}',
            },
          },
        ],
        'usage': {'prompt_tokens': 120, 'completion_tokens': 30},
      });
    });

    final client = BailianApiClient(dio: dio);
    final res = await client.extractCharacterProfileFromImages(
      baseUrl: AppDefaults.defaultBaseUrl,
      apiKey: 'sk-test',
      model: 'qwen3.8-flash',
      imageBytesList: [
        Uint8List.fromList([1, 2]),
        Uint8List.fromList([3, 4]),
        Uint8List.fromList([5, 6]),
        Uint8List.fromList([7, 8]),
        Uint8List.fromList([9, 10]),
      ],
    );

    final messages = capturedBody?['messages'] as List<dynamic>;
    final userMsg = messages.last as Map<String, dynamic>;
    final content = userMsg['content'] as List<dynamic>;
    final imageParts =
        content.where((e) => e is Map && e['type'] == 'image_url').toList();
    expect(imageParts.length, 4);
    expect(content.last['text'].toString(), contains('4 张'));
    expect(res.name, 'Gemini猫娘');
    expect(res.work, '未知');
    expect(res.flexibleTraits, '含Q版/换装变体，瞳色可偏移');
  });
  test('SettingsRepository persists defaultFolderOpenerId and label', () async {
    SharedPreferences.setMockInitialValues({});
    final repo = SettingsRepository(secureStorage: _MemorySecureStorage());
    final initial = await repo.load();
    expect(initial.hasDefaultFolderOpener, isFalse);
    expect(initial.defaultFolderOpenerId, isEmpty);

    await repo.save(
      initial.copyWith(
        defaultFolderOpenerId: 'mt:bin.mt.plus',
        defaultFolderOpenerLabel: 'MT 管理器',
      ),
    );
    final reloaded = await repo.load();
    expect(reloaded.hasDefaultFolderOpener, isTrue);
    expect(reloaded.defaultFolderOpenerId, 'mt:bin.mt.plus');
    expect(reloaded.defaultFolderOpenerLabel, 'MT 管理器');

    await repo.save(
      reloaded.copyWith(
        defaultFolderOpenerId: '',
        defaultFolderOpenerLabel: '',
      ),
    );
    final cleared = await repo.load();
    expect(cleared.hasDefaultFolderOpener, isFalse);
  });

  test('FolderOpenerOption.fromMap parses iconBytes cleanly', () {
    final option = FolderOpenerOption.fromMap({
      'id': 'mt:bin.mt.plus',
      'label': 'MT 管理器',
      'packageName': 'bin.mt.plus',
      'activityName': 'bin.mt.plus.OpenFileActivity',
      'isMtManager': true,
      'subtitle': '官方适配 · 直达高亮定位',
      'iconBytes': Uint8List.fromList([137, 80, 78, 71]),
    });
    expect(option.id, 'mt:bin.mt.plus');
    expect(option.label, 'MT 管理器');
    expect(option.isMtManager, isTrue);
    expect(option.iconBytes, isNotNull);
    expect(option.iconBytes!.length, 4);
  });
}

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
