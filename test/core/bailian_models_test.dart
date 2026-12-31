import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:starfolio/core/constants/system_categories.dart';
import 'package:starfolio/data/repositories/settings_repository.dart';
import 'package:starfolio/data/services/bailian_api_client.dart';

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
}
