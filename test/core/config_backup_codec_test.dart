import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:starfolio/app/providers.dart';
import 'package:starfolio/core/constants/rule_template_packs.dart';
import 'package:starfolio/core/constants/system_categories.dart';
import 'package:starfolio/core/theme/app_theme.dart';
import 'package:starfolio/core/utils/config_backup_codec.dart';
import 'package:starfolio/data/database/app_database.dart';
import 'package:starfolio/data/models/domain_models.dart';
import 'package:starfolio/data/repositories/settings_repository.dart';
import 'package:starfolio/data/services/bailian_api_client.dart';
import 'package:starfolio/features/rules/rules_page.dart';
import 'package:starfolio/features/settings/api_key_guide_sheet.dart';
import 'package:starfolio/features/settings/settings_page.dart';

typedef _StubHandler = Future<ResponseBody> Function(RequestOptions options);

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this._handler);

  final _StubHandler _handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      _handler(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResp(Map<String, dynamic> body, int statusCode) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

void main() {
  group('ConfigBackupCodec 导出与安全红线', () {
    test('导出不包含 API Key、排除系统内置类并剥离本地绝对路径', () {
      const secretKey = 'sk-secret-never-export-987654321';
      final settings = AppSettings(
        apiKey: secretKey,
        namingTemplate: '{分类}_{AI标题}',
        confidenceThreshold: 0.72,
        referenceVerifyMaxConfidence: 0.85,
        customSensitiveKeywords: const ['病历', '合同', '病历'],
        characterGlossary: [
          CharacterProfile(
            id: 'char-1',
            name: '白洲梓',
            work: '蔚蓝档案',
            traits: '银白发色、紫色瞳孔、花瓣光环',
            preferredCategoryId: 'rule-acg',
            updatedAt: DateTime.utc(2026, 3, 1),
          ),
        ],
      );

      final rules = [
        CategoryRuleModel(
          id: SystemCategories.uncategorized,
          name: SystemCategories.uncategorizedName,
          description: '系统类',
          priority: 9997,
          colorValue: SystemCategories.uncategorizedColor,
          isSystem: true,
          sortOrder: 9997,
          updatedAt: DateTime.utc(2026, 3, 1),
        ),
        CategoryRuleModel(
          id: 'rule-acg',
          name: '二次元插画',
          description: '动漫角色与同人图',
          negativeHint: '不含表情包',
          priority: 1,
          referenceImages: const [
            '/data/user/0/com.starfolio.album/app_flutter/reference_images/azusa_01.jpg',
            r'C:\Users\demo\Pictures\sample_02.png',
          ],
          visualAnchorSummary: '赛璐璐风格动漫立绘',
          targetFolder: 'Pictures/Sorted/二次元插画',
          colorValue: 0xFF7C3AED,
          enabled: true,
          pinned: true,
          sortOrder: 1,
          updatedAt: DateTime.utc(2026, 3, 2),
        ),
      ];

      final rawJson = ConfigBackupCodec.encode(
        customRules: rules,
        settings: settings,
        exportedAt: DateTime.utc(2026, 4, 1, 10, 30),
      );

      // 绝对不能泄露 API Key 或常见敏感字段名
      expect(rawJson, isNot(contains(secretKey)));
      expect(rawJson.toLowerCase(), isNot(contains('api_key')));
      expect(rawJson.toLowerCase(), isNot(contains('apikey')));
      // 绝对不能包含本机绝对路径前缀
      expect(rawJson, isNot(contains('/data/user/0/')));
      expect(rawJson, isNot(contains(r'C:\Users\demo')));

      final parsed = ConfigBackupCodec.decode(rawJson);
      expect(parsed.schemaVersion, ConfigBackupCodec.currentSchemaVersion);
      expect(parsed.rules.length, 1);
      expect(parsed.rules.first.id, 'rule-acg');
      expect(
        parsed.rules.first.referenceImageNames,
        ['azusa_01.jpg', 'sample_02.png'],
      );
      expect(parsed.rulesWithReferenceNotice.length, 1);
      expect(parsed.characterGlossary.length, 1);
      expect(parsed.characterGlossary.first.name, '白洲梓');
      expect(parsed.customSensitiveKeywords, ['病历', '合同']);
      expect(parsed.namingTemplate, '{分类}_{AI标题}');
      expect(parsed.confidenceThreshold, closeTo(0.72, 0.0001));
      expect(parsed.referenceVerifyMaxConfidence, closeTo(0.85, 0.0001));

      // SFBK1: 压缩备份短码往返校验：单行无换行、显著压缩、仍严禁含 API Key，且容忍换行/BOM
      final compactCode = ConfigBackupCodec.encodeCompact(
        customRules: rules,
        settings: settings,
        exportedAt: DateTime.utc(2026, 4, 1, 10, 30),
      );
      expect(compactCode, startsWith(ConfigBackupCodec.compactPrefix));
      expect(ConfigBackupCodec.isCompactCode(compactCode), isTrue);
      expect(compactCode, isNot(contains('\n')));
      expect(compactCode.length, lessThan(rawJson.length));

      // 解压后的底层 UTF-8 明文也 100% 不包含 API Key
      final rawCompressedBytes = base64Url.decode(
        base64Url.normalize(
          compactCode.substring(ConfigBackupCodec.compactPrefix.length),
        ),
      );
      final decompressedJson = utf8.decode(gzip.decode(rawCompressedBytes));
      expect(decompressedJson, isNot(contains(secretKey)));
      expect(decompressedJson.toLowerCase(), isNot(contains('api_key')));
      expect(decompressedJson.toLowerCase(), isNot(contains('apikey')));

      // 容忍首尾空白、BOM 以及聊天软件自动插入的换行
      final wrappedCompact =
          '\uFEFF  ${compactCode.substring(0, 32)}\n${compactCode.substring(32)}  ';
      final parsedCompact = ConfigBackupCodec.decode(wrappedCompact);
      expect(parsedCompact.rules.length, 1);
      expect(parsedCompact.rules.first.name, '二次元插画');
      expect(parsedCompact.characterGlossary.first.name, '白洲梓');
      expect(parsedCompact.customSensitiveKeywords, ['病历', '合同']);

      // 原始明文 JSON 带 BOM 与首尾空白仍无缝兼容
      final parsedWithBom = ConfigBackupCodec.decode('\uFEFF\n$rawJson\n');
      expect(parsedWithBom.rules.first.id, 'rule-acg');
    });

    test('损坏或截断的 SFBK1: 压缩短码会被准确拦截', () {
      expect(
        () => ConfigBackupCodec.decode('SFBK1:'),
        throwsA(isA<ConfigBackupException>()),
      );
      expect(
        () => ConfigBackupCodec.decode('SFBK1:not_valid_gzip_data'),
        throwsA(isA<ConfigBackupException>()),
      );
      final validCompact = ConfigBackupCodec.encodeCompact(
        customRules: [
          CategoryRuleModel(
            id: 'trunc-1',
            name: '截断测试分类',
            description: '用于验证压缩短码截断与损坏拦截',
            priority: 1,
            targetFolder: 'Pictures/Sorted/截断测试分类',
            colorValue: 0xFF3B5BFF,
            sortOrder: 1,
            updatedAt: DateTime.utc(2026, 4, 1),
          ),
        ],
        settings: const AppSettings(),
      );
      final truncated =
          validCompact.substring(0, (validCompact.length * 0.6).round());
      expect(
        () => ConfigBackupCodec.decode(truncated),
        throwsA(isA<ConfigBackupException>()),
      );
    });
  });

  group('ConfigBackupCodec 损坏与篡改 JSON 拦截', () {
    test('空文本、非法 JSON、缺少字段、版本不支持与篡改 checksum 均抛异常', () {
      expect(
        () => ConfigBackupCodec.decode('   '),
        throwsA(isA<ConfigBackupException>()),
      );
      expect(
        () => ConfigBackupCodec.decode('{not valid json'),
        throwsA(isA<ConfigBackupException>()),
      );
      expect(
        () => ConfigBackupCodec.decode('[]'),
        throwsA(isA<ConfigBackupException>()),
      );
      expect(
        () => ConfigBackupCodec.decode(
          jsonEncode({'app': 'starfolio', 'schema_version': 99, 'checksum': 'x', 'payload': {}}),
        ),
        throwsA(
          isA<ConfigBackupException>().having(
            (e) => e.message,
            'message',
            contains('v99'),
          ),
        ),
      );

      // 生成合法备份后篡改 payload 字段，校验 checksum 拦截
      final valid = ConfigBackupCodec.encode(
        customRules: const [],
        settings: const AppSettings(),
      );
      final map = jsonDecode(valid) as Map<String, dynamic>;
      (map['payload'] as Map<String, dynamic>)['naming_template'] = 'tampered';
      expect(
        () => ConfigBackupCodec.decode(jsonEncode(map)),
        throwsA(
          isA<ConfigBackupException>().having(
            (e) => e.message,
            'message',
            contains('校验失败'),
          ),
        ),
      );
    });
  });

  group('ConfigBackupCodec 合并与覆盖恢复计划', () {
    final backupJson = ConfigBackupCodec.encode(
      customRules: [
        CategoryRuleModel(
          id: 'bak-r1',
          name: '美食探店',
          description: '备份里的美食描述',
          priority: 1,
          referenceImages: const ['/local/food_ref.jpg'],
          visualAnchorSummary: '餐桌食物特写',
          targetFolder: 'Pictures/Sorted/美食探店',
          colorValue: 0xFFEA580C,
          sortOrder: 1,
          updatedAt: DateTime.utc(2026, 4, 1),
        ),
        CategoryRuleModel(
          id: 'bak-r2',
          name: '旅行风景',
          description: '山川与海边',
          priority: 2,
          targetFolder: 'Pictures/Sorted/旅行风景',
          colorValue: 0xFF0EA5E9,
          sortOrder: 2,
          updatedAt: DateTime.utc(2026, 4, 1),
        ),
      ],
      settings: AppSettings(
        apiKey: 'sk-should-be-ignored',
        namingTemplate: '{分类}_{AI标题}',
        confidenceThreshold: 0.75,
        referenceVerifyMaxConfidence: 0.85,
        customSensitiveKeywords: const ['合同', '体检单'],
        characterGlossary: [
          CharacterProfile(
            id: 'bak-c1',
            name: '阿米娅',
            work: '明日方舟',
            traits: '备份更新的兔耳特征',
            preferredCategoryId: 'bak-r1',
            updatedAt: DateTime.utc(2026, 4, 1),
          ),
          CharacterProfile(
            id: 'bak-c2',
            name: '星见雅',
            work: '绝区零',
            traits: '狐耳黑发红瞳',
            preferredCategoryId: 'bak-r2',
            updatedAt: DateTime.utc(2026, 4, 1),
          ),
        ],
      ),
    );

    final existingRules = [
      CategoryRuleModel(
        id: 'local-r1',
        name: '美食探店',
        description: '本机旧美食描述',
        priority: 1,
        referenceImages: const ['/device/existing_food.jpg'],
        targetFolder: 'Pictures/Sorted/美食探店',
        colorValue: 0xFF16A34A,
        sortOrder: 1,
        updatedAt: DateTime.utc(2026, 2, 1),
      ),
      CategoryRuleModel(
        id: 'local-r-only',
        name: '宠物日常',
        description: '仅本机存在',
        priority: 2,
        targetFolder: 'Pictures/Sorted/宠物日常',
        colorValue: 0xFFD97706,
        sortOrder: 2,
        updatedAt: DateTime.utc(2026, 2, 1),
      ),
    ];

    final existingSettings = AppSettings(
      apiKey: 'sk-local-live-key',
      customSensitiveKeywords: const ['病历', '合同'],
      characterGlossary: [
        CharacterProfile(
          id: 'local-c1',
          name: '阿米娅',
          work: '明日方舟',
          traits: '本机旧特征',
          updatedAt: DateTime.utc(2026, 2, 1),
        ),
      ],
    );

    test('mergeKeepExisting：跳过同名、追加新增并保留本机 API Key', () {
      final parsed = ConfigBackupCodec.decode(backupJson);
      final plan = ConfigBackupCodec.buildImportPlan(
        backup: parsed,
        existingRules: existingRules,
        existingSettings: existingSettings,
        mode: BackupImportMode.mergeKeepExisting,
      );

      expect(plan.ruleIdsToDelete, isEmpty);
      expect(plan.skippedRuleCount, 1);
      expect(plan.addedRuleCount, 1);
      expect(plan.updatedRuleCount, 0);
      expect(plan.rulesToUpsert.single.name, '旅行风景');
      expect(plan.skippedCharacterCount, 1);
      expect(plan.addedCharacterCount, 1);
      expect(plan.nextSettings.characterGlossary.length, 2);
      expect(
        plan.nextSettings.characterGlossary
            .firstWhere((c) => c.name == '阿米娅')
            .traits,
        '本机旧特征',
      );
      expect(plan.nextSettings.customSensitiveKeywords, ['病历', '合同', '体检单']);
      expect(plan.nextSettings.apiKey, 'sk-local-live-key');
    });

    test('mergeOverwriteSameName：覆盖同名并复用旧 ID 与本地参考图', () {
      final parsed = ConfigBackupCodec.decode(backupJson);
      final plan = ConfigBackupCodec.buildImportPlan(
        backup: parsed,
        existingRules: existingRules,
        existingSettings: existingSettings,
        mode: BackupImportMode.mergeOverwriteSameName,
      );

      expect(plan.ruleIdsToDelete, isEmpty);
      expect(plan.updatedRuleCount, 1);
      expect(plan.addedRuleCount, 1);
      final overwritten =
          plan.rulesToUpsert.firstWhere((r) => r.name == '美食探店');
      expect(overwritten.id, 'local-r1');
      expect(overwritten.description, '备份里的美食描述');
      expect(overwritten.referenceImages, ['/device/existing_food.jpg']);

      // 角色词典中指向 bak-r1 的关联应自动重映射至保留的 local-r1
      final amiya = plan.nextSettings.characterGlossary
          .firstWhere((c) => c.name == '阿米娅');
      expect(amiya.id, 'local-c1');
      expect(amiya.traits, '备份更新的兔耳特征');
      expect(amiya.preferredCategoryId, 'local-r1');
      expect(plan.nextSettings.apiKey, 'sk-local-live-key');
    });

    test('replaceAll：标记删除未命中旧规则、全量替换词典与敏感词且仍保留本机 API Key', () {
      final parsed = ConfigBackupCodec.decode(backupJson);
      final plan = ConfigBackupCodec.buildImportPlan(
        backup: parsed,
        existingRules: existingRules,
        existingSettings: existingSettings,
        mode: BackupImportMode.replaceAll,
      );

      expect(plan.ruleIdsToDelete, containsAll(['local-r1', 'local-r-only']));
      expect(plan.rulesToUpsert.length, 2);
      expect(plan.referenceImageReminderRules, ['美食探店']);
      expect(plan.nextSettings.customSensitiveKeywords, ['合同', '体检单']);
      expect(plan.nextSettings.characterGlossary.length, 2);
      expect(plan.nextSettings.apiKey, 'sk-local-live-key');
    });
  });

  group('RuleTemplatePacks 规则包模板有效性', () {
    test('内置 3 套模板包均完整、色值合法且不包含系统保留 ID', () {
      expect(RuleTemplatePacks.all.length, 3);
      expect(
        RuleTemplatePacks.all.map((p) => p.title),
        containsAll(['通用日常包', '二次元与表情包', '学习办公包']),
      );

      final packIds = <String>{};
      for (final pack in RuleTemplatePacks.all) {
        expect(packIds.add(pack.id), isTrue);
        expect(pack.subtitle.trim(), isNotEmpty);
        expect(pack.rules, isNotEmpty);

        final namesInPack = <String>{};
        for (final rule in pack.rules) {
          expect(rule.name.trim(), isNotEmpty);
          expect(rule.description.trim(), isNotEmpty);
          expect(SystemCategories.isSystemId(rule.name), isFalse);
          expect(namesInPack.add(rule.name), isTrue);
          expect(AppDefaults.categoryPalette, contains(rule.colorValue));
          expect(
            rule.defaultTargetFolder,
            '${AppDefaults.defaultTargetFolderRoot}/${rule.name}',
          );
        }
      }
    });
  });

  group('BailianApiClient 中文人话错误翻译', () {
    test('formatFriendlyError 准确覆盖 401/402/403/404/429 与超时并保留状态码', () {
      final msg401 = BailianApiClient.formatFriendlyError(
        statusCode: 401,
        rawMessage: 'Invalid API-key provided.',
      );
      expect(msg401, contains('401'));
      expect(msg401, contains('sk-'));

      final msg402 = BailianApiClient.formatFriendlyError(statusCode: 402);
      expect(msg402, contains('402'));
      expect(msg402, contains('欠费'));

      final msg403 = BailianApiClient.formatFriendlyError(statusCode: 403);
      expect(msg403, contains('403'));
      expect(msg403, contains('开通'));

      final msg404 = BailianApiClient.formatFriendlyError(
        statusCode: 404,
        modelName: 'qwen-old',
      );
      expect(msg404, contains('404'));
      expect(msg404, contains('qwen-old'));
      expect(msg404, contains('不存在或已下线'));

      final msg429 = BailianApiClient.formatFriendlyError(statusCode: 429);
      expect(msg429, contains('429'));
      expect(msg429, contains('限流'));

      final msgTimeout = BailianApiClient.formatFriendlyError(
        dioType: DioExceptionType.receiveTimeout,
      );
      expect(msgTimeout, contains('超时'));
    });

    test('testConnection 针对 401/402/429 与超时返回中文人话建议', () async {
      for (final (code, expectedKeyword) in const [
        (401, 'API Key 无效'),
        (402, '余额不足'),
        (403, '无权访问'),
        (429, '限流'),
      ]) {
        final dio = Dio();
        dio.httpClientAdapter = _StubAdapter(
          (_) async => _jsonResp(
            {
              'error': {'message': 'err_$code'},
            },
            code,
          ),
        );
        final client = BailianApiClient(dio: dio);
        final res = await client.testConnection(
          baseUrl: AppDefaults.defaultBaseUrl,
          apiKey: 'sk-test',
          model: 'qwen3.5-flash',
        );
        expect(res.ok, isFalse);
        expect(res.message, contains('$code'));
        expect(res.message, contains(expectedKeyword));
      }

      // 超时路径
      final timeoutDio = Dio();
      timeoutDio.httpClientAdapter = _StubAdapter((options) async {
        throw DioException.receiveTimeout(
          timeout: const Duration(seconds: 60),
          requestOptions: options,
        );
      });
      final timeoutClient = BailianApiClient(dio: timeoutDio);
      final timeoutRes = await timeoutClient.testConnection(
        baseUrl: AppDefaults.defaultBaseUrl,
        apiKey: 'sk-test',
        model: 'qwen3.5-flash',
      );
      expect(timeoutRes.ok, isFalse);
      expect(timeoutRes.message, contains('超时'));
    });

    test('_postWithRetry 在 classifyImage 遇到 401/402/403 时抛出中文人话异常并保留状态码',
        () async {
      for (final (code, expectedHint) in const [
        (401, 'API Key 无效'),
        (402, '欠费'),
        (403, '无权访问'),
        (404, '不存在或已下线'),
      ]) {
        final dio = Dio();
        dio.httpClientAdapter = _StubAdapter(
          (_) async => _jsonResp(
            {
              'error': {'message': 'raw_$code'},
            },
            code,
          ),
        );
        final client = BailianApiClient(dio: dio);
        await expectLater(
          client.classifyImage(
            baseUrl: AppDefaults.defaultBaseUrl,
            apiKey: 'sk-test',
            model: 'qwen3.5-flash',
            systemPrompt: 'sys',
            userPromptText: 'usr',
            imageBytes: Uint8List.fromList([1, 2, 3]),
          ),
          throwsA(
            isA<BailianApiException>()
                .having((e) => e.statusCode, 'statusCode', code)
                .having((e) => e.toString(), 'toString', contains('$code'))
                .having(
                  (e) => e.toString(),
                  'toString',
                  contains(expectedHint),
                ),
          ),
        );
      }
    });
  });

  group('UI 回归：指引弹窗、规则页快捷入口与设置页备份弹窗', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
    });

    const viewports = <(String, Size, double)>[
      ('phone_portrait', Size(1080 / 2.75, 2340 / 2.75), 2.75),
      ('tablet_portrait', Size(1600 / 2.0, 2560 / 2.0), 2.0),
      ('tablet_landscape_16_10', Size(2560 / 2.0, 1600 / 2.0), 2.0),
      ('tablet_landscape_4_3', Size(2048 / 2.0, 1536 / 2.0), 2.0),
    ];

    for (final (label, logicalSize, dpr) in viewports) {
      testWidgets('ApiKeyGuideSheet 在 $label 渲染无溢出', (tester) async {
        tester.view.devicePixelRatio = dpr;
        tester.view.physicalSize = Size(
          logicalSize.width * dpr,
          logicalSize.height * dpr,
        );
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            theme: label.contains('landscape')
                ? AppTheme.dark()
                : AppTheme.light(),
            home: const Scaffold(body: ApiKeyGuideSheet()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('3 步获取阿里云百炼 API Key'), findsOneWidget);
        expect(find.text('常见报错排查速查表'), findsOneWidget);
        expect(find.text('401'), findsOneWidget);
        expect(find.text('402'), findsOneWidget);
        expect(find.text('429'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('RulesPage 展示常驻角色词典与灵感规则包并可一键导入', (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      tester.view.devicePixelRatio = 2.75;
      tester.view.physicalSize = const Size(1080, 2340);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(body: RulesPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('常驻角色词典'), findsOneWidget);
      expect(find.text('灵感规则包'), findsOneWidget);

      await tester.tap(find.text('灵感规则包'));
      await tester.pumpAndSettle();
      expect(find.text('通用日常包'), findsOneWidget);
      expect(find.text('二次元与表情包'), findsOneWidget);
      expect(find.text('学习办公包'), findsOneWidget);

      // 一键导入第一套规则包（通用日常包）
      await tester.tap(find.text('一键导入').first);
      await tester.pumpAndSettle();

      final saved = await db.getAllCategories(includeSystem: false);
      expect(saved.length, RuleTemplatePacks.all.first.rules.length);
      expect(find.text('美食探店'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('SettingsPage 暴露获取指引与配置备份恢复入口并可校验导入', (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      tester.view.devicePixelRatio = 2.75;
      tester.view.physicalSize = const Size(1080, 2340);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(body: SettingsPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 先展开「AI 服务连接」验证 API Key 区域「获取指引」入口
      await tester.tap(find.text('AI 服务连接'));
      await tester.pumpAndSettle();
      expect(find.text('获取指引'), findsOneWidget);
      await tester.tap(find.text('获取指引'));
      await tester.pumpAndSettle();
      expect(find.text('3 步获取阿里云百炼 API Key'), findsOneWidget);
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();

      // 展开「整理、命名与角色词典」并打开「配置备份与恢复」
      await tester.scrollUntilVisible(
        find.text('整理、命名与角色词典'),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('整理、命名与角色词典'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('配置备份与恢复'),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('配置备份与恢复'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('配置备份与恢复'));
      await tester.pumpAndSettle();

      expect(find.text('复制备份码'), findsOneWidget);
      expect(find.text('写入本机备份文件'), findsOneWidget);
      expect(find.text('从本机备份文件恢复'), findsOneWidget);

      // 输入有效 SFBK1: 压缩备份短码并校验预览 -> 确认导入
      final backupCode = ConfigBackupCodec.encodeCompact(
        customRules: [
          CategoryRuleModel(
            id: 'imp-r1',
            name: '旅行风景',
            description: '自然风光',
            priority: 1,
            targetFolder: 'Pictures/Sorted/旅行风景',
            colorValue: 0xFF0EA5E9,
            sortOrder: 1,
            updatedAt: DateTime.utc(2026, 4, 1),
          ),
        ],
        settings: const AppSettings(
          apiKey: 'sk-never-exported',
          customSensitiveKeywords: ['私密合同'],
        ),
      );
      await tester.enterText(find.byType(TextField).last, backupCode);
      await tester.tap(find.text('校验并预览'));
      await tester.pumpAndSettle();

      expect(find.textContaining('校验通过'), findsOneWidget);
      await tester.ensureVisible(find.text('确认导入'));
      await tester.tap(find.text('确认导入'));
      await tester.pumpAndSettle();

      final saved = await db.getAllCategories(includeSystem: false);
      expect(saved.map((e) => e.name), contains('旅行风景'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('ConfigBackupSheet 列出本机 backups/*.json 并支持一键加载恢复',
        (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final tempDir = Directory.systemTemp.createTempSync('starfolio_bak_');
      addTearDown(() {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      final olderJson = ConfigBackupCodec.encode(
        customRules: [
          CategoryRuleModel(
            id: 'local-old',
            name: '旧备份分类',
            description: '旧文件',
            priority: 1,
            targetFolder: 'Pictures/Sorted/旧备份分类',
            colorValue: 0xFF0EA5E9,
            sortOrder: 1,
            updatedAt: DateTime.utc(2026, 3, 1),
          ),
        ],
        settings: const AppSettings(apiKey: 'sk-should-never-appear'),
        exportedAt: DateTime.utc(2026, 3, 1, 9, 0),
      );
      final newerJson = ConfigBackupCodec.encode(
        customRules: [
          CategoryRuleModel(
            id: 'local-new',
            name: '本机一键恢复分类',
            description: '来自本机备份文件',
            priority: 1,
            targetFolder: 'Pictures/Sorted/本机一键恢复分类',
            colorValue: 0xFF7C3AED,
            sortOrder: 1,
            updatedAt: DateTime.utc(2026, 4, 2),
          ),
        ],
        settings: const AppSettings(apiKey: 'sk-should-never-appear'),
        exportedAt: DateTime.utc(2026, 4, 2, 12, 0),
      );

      final olderFile =
          File(p.join(tempDir.path, 'starfolio_backup_20260301_090000.json'));
      final newerFile =
          File(p.join(tempDir.path, 'starfolio_backup_20260402_120000.json'));
      olderFile.writeAsStringSync(olderJson, encoding: utf8);
      newerFile.writeAsStringSync(newerJson, encoding: utf8);
      olderFile.setLastModifiedSync(DateTime(2026, 3, 1, 9, 0));
      newerFile.setLastModifiedSync(DateTime(2026, 4, 2, 12, 0));

      tester.view.devicePixelRatio = 2.75;
      tester.view.physicalSize = const Size(1080, 2340);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: ConfigBackupSheet(
                backupDirectoryResolver: () async => tempDir,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 验证最新文件排在较早文件之前
      final newerFinder = find.text('starfolio_backup_20260402_120000.json');
      final olderFinder = find.text('starfolio_backup_20260301_090000.json');
      expect(newerFinder, findsOneWidget);
      expect(olderFinder, findsOneWidget);
      expect(
        tester.getTopLeft(newerFinder).dy,
        lessThan(tester.getTopLeft(olderFinder).dy),
      );

      // 点击本机文件条目直接加载并自动校验预览
      await tester.tap(newerFinder);
      await tester.pumpAndSettle();
      expect(find.textContaining('已加载本机文件'), findsOneWidget);
      expect(find.textContaining('校验通过'), findsOneWidget);

      await tester.ensureVisible(find.text('确认导入'));
      await tester.tap(find.text('确认导入'));
      await tester.pumpAndSettle();

      final saved = await db.getAllCategories(includeSystem: false);
      expect(saved.map((e) => e.name), contains('本机一键恢复分类'));
      expect(tester.takeException(), isNull);
    });

    test('导出保留 flexible_traits 但严禁泄露角色本地 reference_images 绝对路径', () {
      final settings = AppSettings(
        apiKey: 'sk-never-export',
        characterGlossary: [
          CharacterProfile(
            id: 'c-local',
            name: 'GPT龙娘',
            work: '二创',
            traits: '银白长发、白色龙角',
            flexibleTraits: '含Q版与换装，瞳色可浮动',
            referenceImages: const [
              '/data/user/0/com.starfolio.album/app_flutter/character_reference_images/ref_1.jpg',
            ],
            updatedAt: DateTime.utc(2027, 1, 2),
          ),
        ],
      );

      final encoded = ConfigBackupCodec.encode(
        customRules: const [],
        settings: settings,
      );
      expect(encoded, isNot(contains('sk-never-export')));
      expect(encoded, isNot(contains('/data/user/0/')));
      expect(encoded, contains('flexible_traits'));
      expect(encoded, contains('ref_1.jpg'));

      final decoded = ConfigBackupCodec.decode(encoded);
      expect(decoded.characterGlossary.single.flexibleTraits, '含Q版与换装，瞳色可浮动');
      expect(decoded.characterGlossary.single.referenceImages, isEmpty);

      // 合并覆盖同名角色时保留本机原有的本地样图路径
      final plan = ConfigBackupCodec.buildImportPlan(
        backup: decoded,
        existingRules: const [],
        existingSettings: settings,
        mode: BackupImportMode.mergeOverwriteSameName,
      );
      expect(
        plan.nextSettings.characterGlossary.single.referenceImages,
        settings.characterGlossary.single.referenceImages,
      );
    });
  });
}
