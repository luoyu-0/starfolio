import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

class AiCompletionResult {
  const AiCompletionResult({
    required this.content,
    required this.promptTokens,
    required this.completionTokens,
    required this.modelName,
  });

  final String content;
  final int promptTokens;
  final int completionTokens;
  final String modelName;
}

class ConnectionTestResult {
  const ConnectionTestResult({
    required this.ok,
    required this.message,
    this.latencyMs = 0,
  });

  final bool ok;
  final String message;
  final int latencyMs;
}

class BailianApiException implements Exception {
  BailianApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() =>
      statusCode != null ? 'HTTP $statusCode: $message' : message;
}

/// 阿里云百炼 / 标准 OpenAI 兼容 `/chat/completions` 客户端。
class BailianApiClient {
  BailianApiClient({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 20),
                receiveTimeout: const Duration(seconds: 60),
                sendTimeout: const Duration(seconds: 30),
              ),
            );

  final Dio _dio;

  String _endpoint(String baseUrl) {
    final trimmed = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.endsWith('/chat/completions')) return trimmed;
    return '$trimmed/chat/completions';
  }

  /// 调用视觉模型执行单图分类与命名（支持 response_format 自动降级与指数退避抗 429）。
  Future<AiCompletionResult> classifyImage({
    required String baseUrl,
    required String apiKey,
    required String model,
    required String systemPrompt,
    required String userPromptText,
    required Uint8List imageBytes,
    CancelToken? cancelToken,
  }) async {
    final dataUrl = 'data:image/jpeg;base64,${base64Encode(imageBytes)}';
    final body = <String, dynamic>{
      'model': model.trim(),
      'temperature': 0.1,
      'response_format': {'type': 'json_object'},
      'messages': [
        {'role': 'system', 'content': systemPrompt},
        {
          'role': 'user',
          'content': [
            {
              'type': 'image_url',
              'image_url': {'url': dataUrl},
            },
            {'type': 'text', 'text': userPromptText},
          ],
        },
      ],
    };

    try {
      return await _postWithRetry(
        url: _endpoint(baseUrl),
        apiKey: apiKey,
        body: body,
        fallbackModel: model.trim(),
        cancelToken: cancelToken,
      );
    } on BailianApiException catch (e) {
      // 部分兼容端点不支持 response_format，自动移除该参数降级重试一次。
      if (e.statusCode == 400 &&
          e.message.toLowerCase().contains('response_format')) {
        final fallbackBody = Map<String, dynamic>.from(body)
          ..remove('response_format');
        return _postWithRetry(
          url: _endpoint(baseUrl),
          apiKey: apiKey,
          body: fallbackBody,
          fallbackModel: model.trim(),
          cancelToken: cancelToken,
        );
      }
      rethrow;
    }
  }

  /// 根据 1~3 张参考样图一次性提炼高密度视觉锚点文本。
  Future<String> extractVisualAnchorSummary({
    required String baseUrl,
    required String apiKey,
    required String model,
    required String categoryName,
    required String description,
    required List<Uint8List> referenceImages,
    CancelToken? cancelToken,
  }) async {
    if (referenceImages.isEmpty) {
      throw BailianApiException('请先添加至少 1 张参考样图');
    }
    final userContent = <Map<String, dynamic>>[
      for (final bytes in referenceImages)
        {
          'type': 'image_url',
          'image_url': {'url': 'data:image/jpeg;base64,${base64Encode(bytes)}'},
        },
      {
        'type': 'text',
        'text': '这是相册自定义分类“$categoryName”的参考样图。补充说明：$description。\n'
            '请提炼可用于跨图识别的高密度视觉锚点特征（如角色发色/瞳色/服饰标志、物体轮廓、配色、文字特征或构图特点），'
            '用 1~2 句精炼中文输出（不超过 120 字），不要输出多余前缀。',
      },
    ];

    final result = await _postWithRetry(
      url: _endpoint(baseUrl),
      apiKey: apiKey,
      body: {
        'model': model.trim(),
        'temperature': 0.2,
        'messages': [
          {
            'role': 'system',
            'content': '你是专业的视觉特征提炼助手，擅长总结稳定可复用的视觉辨识锚点。',
          },
          {'role': 'user', 'content': userContent},
        ],
      },
      fallbackModel: model.trim(),
      cancelToken: cancelToken,
    );
    return result.content.trim();
  }

  /// 低置信度二次复判：仅附带 1~2 个候选分类的参考样图与待分类图做对比判定（M2）。
  Future<AiCompletionResult> verifyWithReferenceImages({
    required String baseUrl,
    required String apiKey,
    required String model,
    required String systemPrompt,
    required String userPromptText,
    required Uint8List targetImageBytes,
    required List<({String categoryId, String categoryName, List<Uint8List> images})>
        candidates,
    CancelToken? cancelToken,
  }) async {
    final userContent = <Map<String, dynamic>>[];
    for (final candidate in candidates) {
      if (candidate.images.isEmpty) continue;
      userContent.add({
        'type': 'text',
        'text': '候选分类「${candidate.categoryName}」(id="${candidate.categoryId}") 的参考样图如下：',
      });
      for (final img in candidate.images.take(2)) {
        userContent.add({
          'type': 'image_url',
          'image_url': {
            'url': 'data:image/jpeg;base64,${base64Encode(img)}',
          },
        });
      }
    }
    userContent.add({
      'type': 'text',
      'text': '待分类的目标图片如下，请严格对比上述参考样图特征做出最终归类判断：',
    });
    userContent.add({
      'type': 'image_url',
      'image_url': {
        'url': 'data:image/jpeg;base64,${base64Encode(targetImageBytes)}',
      },
    });
    userContent.add({'type': 'text', 'text': userPromptText});

    final body = <String, dynamic>{
      'model': model.trim(),
      'temperature': 0.05,
      'response_format': {'type': 'json_object'},
      'messages': [
        {'role': 'system', 'content': systemPrompt},
        {'role': 'user', 'content': userContent},
      ],
    };

    try {
      return await _postWithRetry(
        url: _endpoint(baseUrl),
        apiKey: apiKey,
        body: body,
        fallbackModel: model.trim(),
        cancelToken: cancelToken,
      );
    } on BailianApiException catch (e) {
      if (e.statusCode == 400 &&
          e.message.toLowerCase().contains('response_format')) {
        final fallbackBody = Map<String, dynamic>.from(body)
          ..remove('response_format');
        return _postWithRetry(
          url: _endpoint(baseUrl),
          apiKey: apiKey,
          body: fallbackBody,
          fallbackModel: model.trim(),
          cancelToken: cancelToken,
        );
      }
      rethrow;
    }
  }

  /// 测试百炼 API 配置连通性。
  Future<ConnectionTestResult> testConnection({
    required String baseUrl,
    required String apiKey,
    required String model,
  }) async {
    if (apiKey.trim().isEmpty) {
      return const ConnectionTestResult(ok: false, message: '请先填写 API Key');
    }
    if (baseUrl.trim().isEmpty) {
      return const ConnectionTestResult(ok: false, message: '请先填写 Base URL');
    }
    final sw = Stopwatch()..start();
    try {
      final result = await _postWithRetry(
        url: _endpoint(baseUrl),
        apiKey: apiKey,
        body: {
          'model': model.trim(),
          'max_tokens': 16,
          'messages': [
            {'role': 'user', 'content': '请仅回复 OK'},
          ],
        },
        fallbackModel: model.trim(),
        maxRetries: 0,
      );
      sw.stop();
      final reply = result.content.trim().isEmpty ? '已收到响应' : result.content.trim();
      return ConnectionTestResult(
        ok: true,
        latencyMs: sw.elapsedMilliseconds,
        message: '连通成功（${sw.elapsedMilliseconds}ms）：$reply',
      );
    } on BailianApiException catch (e) {
      sw.stop();
      return ConnectionTestResult(
        ok: false,
        latencyMs: sw.elapsedMilliseconds,
        message: e.toString(),
      );
    } catch (e) {
      sw.stop();
      return ConnectionTestResult(
        ok: false,
        latencyMs: sw.elapsedMilliseconds,
        message: '请求失败：$e',
      );
    }
  }

  Future<AiCompletionResult> _postWithRetry({
    required String url,
    required String apiKey,
    required Map<String, dynamic> body,
    required String fallbackModel,
    CancelToken? cancelToken,
    int maxRetries = 3,
  }) async {
    for (var attempt = 0; attempt <= maxRetries; attempt++) {
      try {
        final response = await _dio.post<Map<String, dynamic>>(
          url,
          data: body,
          cancelToken: cancelToken,
          options: Options(
            headers: {
              'Authorization': 'Bearer ${apiKey.trim()}',
              'Content-Type': 'application/json',
            },
            validateStatus: (status) => status != null && status < 600,
          ),
        );

        final status = response.statusCode ?? 0;
        final data = response.data;
        if (status >= 200 && status < 300 && data != null) {
          final choices = data['choices'];
          if (choices is! List || choices.isEmpty) {
            throw BailianApiException('响应缺少 choices 字段', statusCode: status);
          }
          final first = choices.first;
          final message = first is Map ? first['message'] : null;
          final content = _extractContent(message is Map ? message['content'] : null);
          final usage = data['usage'];
          final promptTokens = usage is Map
              ? ((usage['prompt_tokens'] as num?)?.toInt() ?? 0)
              : 0;
          final completionTokens = usage is Map
              ? ((usage['completion_tokens'] as num?)?.toInt() ?? 0)
              : 0;
          final modelName = (data['model'] as String?) ?? fallbackModel;
          return AiCompletionResult(
            content: content,
            promptTokens: promptTokens,
            completionTokens: completionTokens,
            modelName: modelName,
          );
        }

        final errorMsg = _extractErrorMessage(data) ?? '服务端异常';
        final shouldRetry =
            (status == 429 || status >= 500) && attempt < maxRetries;
        if (!shouldRetry) {
          throw BailianApiException(errorMsg, statusCode: status);
        }
        await _sleepWithCancel(
          Duration(milliseconds: 800 * (1 << attempt)),
          cancelToken,
        );
      } on DioException catch (e) {
        if (CancelToken.isCancel(e)) rethrow;
        final status = e.response?.statusCode;
        final shouldRetry = attempt < maxRetries &&
            (status == null || status == 429 || status >= 500);
        if (!shouldRetry) {
          throw BailianApiException(
            e.message ?? '网络请求失败',
            statusCode: status,
          );
        }
        await _sleepWithCancel(
          Duration(milliseconds: 800 * (1 << attempt)),
          cancelToken,
        );
      }
    }
    throw BailianApiException('超过最大重试次数');
  }

  String _extractContent(Object? raw) {
    if (raw is String) return raw;
    if (raw is List) {
      final buffer = StringBuffer();
      for (final item in raw) {
        if (item is Map && item['text'] is String) {
          buffer.write(item['text'] as String);
        }
      }
      return buffer.toString();
    }
    return '';
  }

  String? _extractErrorMessage(Map<String, dynamic>? data) {
    if (data == null) return null;
    final error = data['error'];
    if (error is Map && error['message'] is String) {
      return error['message'] as String;
    }
    if (data['message'] is String) {
      return data['message'] as String;
    }
    return null;
  }

  Future<void> _sleepWithCancel(
    Duration delay,
    CancelToken? cancelToken,
  ) async {
    if (cancelToken == null) {
      await Future<void>.delayed(delay);
      return;
    }
    if (cancelToken.isCancelled) {
      throw DioException.requestCancelled(
        requestOptions: RequestOptions(),
        reason: '任务已暂停',
      );
    }
    final completer = Completer<void>();
    final timer = Timer(delay, () {
      if (!completer.isCompleted) completer.complete();
    });
    cancelToken.whenCancel.then((err) {
      timer.cancel();
      if (!completer.isCompleted) completer.completeError(err);
    });
    return completer.future;
  }
}
