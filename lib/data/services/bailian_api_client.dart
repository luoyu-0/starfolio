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
  String toString() {
    if (statusCode == null) return message;
    if (message.contains('HTTP $statusCode')) return message;
    return 'HTTP $statusCode: $message';
  }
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

  /// 将常见 HTTP 状态码与网络超时转换为清晰的中文排查建议，同时保留原始状态码与细节。
  static String formatFriendlyError({
    int? statusCode,
    String? rawMessage,
    DioExceptionType? dioType,
    String? modelName,
  }) {
    final detail = _trimDetail(rawMessage);
    final suffix = detail.isEmpty ? '' : '（原始信息：$detail）';
    final trimmedModel = (modelName ?? '').trim();

    if (dioType == DioExceptionType.connectionTimeout ||
        dioType == DioExceptionType.sendTimeout ||
        dioType == DioExceptionType.receiveTimeout) {
      return '请求超时（网络较慢或云端响应偏慢），请检查网络连接、代理配置，或在设置中适当调低并发后重试$suffix';
    }
    if (dioType == DioExceptionType.connectionError) {
      return '无法连接到服务器，请检查手机网络、代理配置及 Base URL 是否正确$suffix';
    }

    switch (statusCode) {
      case 401:
        return 'HTTP 401：API Key 无效或已失效，请检查是否完整复制 sk- 开头密钥且不含多余空格$suffix';
      case 402:
        return 'HTTP 402：百炼账户余额不足或已欠费，请前往阿里云百炼控制台充值或确认免费额度$suffix';
      case 403:
        return 'HTTP 403：无权访问该模型或账号尚未开通百炼服务，请在百炼控制台确认实名认证与模型授权$suffix';
      case 404:
        final modelHint = trimmedModel.isNotEmpty
            ? '模型「$trimmedModel」不存在或已下线'
            : '请求的模型或接口地址不存在或已下线';
        return 'HTTP 404：$modelHint，请切换可用模型（如 qwen3.5-flash）或核对 Base URL$suffix';
      case 429:
        return 'HTTP 429：请求过于频繁触发限流（RPM/TPM 达上限），请稍后重试或在设置中调低并发速度$suffix';
      default:
        if (statusCode != null && statusCode >= 500) {
          return 'HTTP $statusCode：百炼云端服务暂时繁忙或维护中，请稍后重试$suffix';
        }
        if (statusCode != null) {
          return detail.isNotEmpty
              ? 'HTTP $statusCode：$detail'
              : 'HTTP $statusCode：服务端返回异常';
        }
        return detail.isNotEmpty ? detail : '网络请求失败，请检查网络连接后重试';
    }
  }

  static String _trimDetail(String? raw) {
    final cleaned = (raw ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.isEmpty || cleaned == '服务端异常') return '';
    final runes = cleaned.runes;
    if (runes.length <= 160) return cleaned;
    return '${String.fromCharCodes(runes.take(160))}…';
  }

  void close() => _dio.close();

  String _endpoint(String baseUrl) {
    final trimmed = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.endsWith('/chat/completions')) return trimmed;
    return '$trimmed/chat/completions';
  }

  String _modelsEndpoint(String baseUrl) {
    var trimmed = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.endsWith('/chat/completions')) {
      trimmed = trimmed.substring(
        0,
        trimmed.length - '/chat/completions'.length,
      );
    }
    if (trimmed.endsWith('/models')) return trimmed;
    return '$trimmed/models';
  }

  bool _shouldDisableThinking(String baseUrl, String model) {
    final host = baseUrl.trim().toLowerCase();
    final name = model.trim().toLowerCase();
    return host.contains('aliyuncs.com') && name.startsWith('qwen');
  }

  /// 调用 `/models` 接口动态拉取当前账号/网关可用的模型 ID 列表。
  Future<List<String>> fetchAvailableModels({
    required String baseUrl,
    required String apiKey,
    CancelToken? cancelToken,
  }) async {
    final key = apiKey.trim();
    if (key.isEmpty) {
      throw BailianApiException('请先填写 API Key');
    }
    if (baseUrl.trim().isEmpty) {
      throw BailianApiException('请先填写 Base URL');
    }

    try {
      final response = await _dio.get<Map<String, dynamic>>(
        _modelsEndpoint(baseUrl),
        cancelToken: cancelToken,
        options: Options(
          headers: {
            'Authorization': 'Bearer $key',
            'Content-Type': 'application/json',
          },
          validateStatus: (status) => status != null && status < 600,
        ),
      );

      final status = response.statusCode ?? 0;
      final data = response.data;
      if (status < 200 || status >= 300 || data == null) {
        final errorMsg = _extractErrorMessage(data) ?? '服务端异常';
        throw BailianApiException(
          formatFriendlyError(statusCode: status, rawMessage: errorMsg),
          statusCode: status,
        );
      }

      final ids = <String>{};
      final openAiList = data['data'];
      if (openAiList is List) {
        for (final item in openAiList) {
          if (item is Map && item['id'] is String) {
            final id = (item['id'] as String).trim();
            if (id.isNotEmpty) ids.add(id);
          }
        }
      }
      final output = data['output'];
      if (output is Map && output['models'] is List) {
        for (final item in output['models'] as List) {
          if (item is Map && item['model'] is String) {
            final id = (item['model'] as String).trim();
            if (id.isNotEmpty) ids.add(id);
          }
        }
      }

      final sorted = ids.toList()..sort();
      return sorted;
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) rethrow;
      final status = e.response?.statusCode;
      final serverMsg = e.response?.data is Map<String, dynamic>
          ? _extractErrorMessage(e.response?.data as Map<String, dynamic>)
          : null;
      throw BailianApiException(
        formatFriendlyError(
          statusCode: status,
          rawMessage: serverMsg ?? e.message ?? '拉取模型列表失败',
          dioType: e.type,
        ),
        statusCode: status,
      );
    }
  }

  /// 调用视觉模型执行单图分类与命名（支持 response_format / enable_thinking 精确降级与指数退避抗 429）。
  Future<AiCompletionResult> classifyImage({
    required String baseUrl,
    required String apiKey,
    required String model,
    required String systemPrompt,
    required String userPromptText,
    required Uint8List imageBytes,
    CancelToken? cancelToken,
  }) async {
    final trimmedModel = model.trim();
    final dataUrl = 'data:image/jpeg;base64,${base64Encode(imageBytes)}';
    final body = <String, dynamic>{
      'model': trimmedModel,
      'temperature': 0.1,
      'response_format': {'type': 'json_object'},
      if (_shouldDisableThinking(baseUrl, trimmedModel))
        'enable_thinking': false,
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

    return _postWithCompatFallback(
      url: _endpoint(baseUrl),
      apiKey: apiKey,
      body: body,
      fallbackModel: trimmedModel,
      cancelToken: cancelToken,
    );
  }

  /// 根据多张参考样图一次性提炼高密度视觉锚点文本（并返回完整 usage 供计费统计）。
  Future<AiCompletionResult> extractVisualAnchorSummary({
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
    final trimmedModel = model.trim();
    final userContent = <Map<String, dynamic>>[
      for (final bytes in referenceImages)
        {
          'type': 'image_url',
          'image_url': {'url': 'data:image/jpeg;base64,${base64Encode(bytes)}'},
        },
      {
        'type': 'text',
        'text': '这是相册自定义分类“$categoryName”的参考样图。补充说明：$description。\n'
            '请严格按以下两段结构输出可用于跨图识别的视觉锚点（总长不超过 220 字，不要输出多余前缀）：\n'
            '核心不变特征：总结跨换装、跨场景、跨画风仍稳定的身份特征（如发色渐变、瞳色/异色瞳、耳型/角/光环、标志性发饰或主体结构）。\n'
            '允许变化与边界：说明服饰、背景、古风/现代/Q版画风可变；若只是画风相似但核心身份特征不同的人物或物体，应明确排除。',
      },
    ];

    final result = await _postWithCompatFallback(
      url: _endpoint(baseUrl),
      apiKey: apiKey,
      body: {
        'model': trimmedModel,
        'temperature': 0.2,
        if (_shouldDisableThinking(baseUrl, trimmedModel))
          'enable_thinking': false,
        'messages': [
          {
            'role': 'system',
            'content': '你是专业的视觉特征提炼助手，擅长总结稳定可复用的视觉辨识锚点。',
          },
          {'role': 'user', 'content': userContent},
        ],
      },
      fallbackModel: trimmedModel,
      cancelToken: cancelToken,
    );
    return AiCompletionResult(
      content: result.content.trim(),
      promptTokens: result.promptTokens,
      completionTokens: result.completionTokens,
      modelName: result.modelName,
    );
  }

  /// 从 1~3 张角色参考图快速提取角色名（可选）、所属作品（不确定填「未知」）及弱化服饰的核心外貌特征。
  Future<
      ({
        String name,
        String work,
        String traits,
        String flexibleTraits,
        int promptTokens,
        int completionTokens,
        String modelName,
        String rawContent,
      })> extractCharacterProfileFromImages({
    required String baseUrl,
    required String apiKey,
    required String model,
    required List<Uint8List> imageBytesList,
    String? hintName,
    CancelToken? cancelToken,
  }) async {
    if (imageBytesList.isEmpty) {
      throw BailianApiException('请先选择至少 1 张角色参考图');
    }
    final trimmedModel = model.trim();
    final selectedImages = imageBytesList.take(4).toList(growable: false);
    final hintClause = (hintName != null && hintName.trim().isNotEmpty)
        ? '参考线索（当前图片标题，仅作辅助，可能不准确）：${hintName.trim()}。\n'
        : '';
    final multiHint = selectedImages.length > 1
        ? '以上共 ${selectedImages.length} 张均为同一角色的参考图，请交叉比对提炼多图共同保持不变的核心强骨架特征，并将不同图之间变化的瞳色偏移、配饰增减、形态差异总结到 flexible_traits。\n'
        : '';

    final userContent = <Map<String, dynamic>>[
      for (final img in selectedImages)
        {
          'type': 'image_url',
          'image_url': {
            'url': 'data:image/jpeg;base64,${base64Encode(img)}',
          },
        },
      {
        'type': 'text',
        'text': '$hintClause$multiHint请识别图中主要角色并输出严格 JSON：\n'
            '{"name":"角色名（不确定可留空）","work":"作品简称（若无法确定或疑似原创OC/二创，请明确填写\\"未知\\"）","traits":"35~90字核心强骨架特征","flexible_traits":"20~60字常见形态与允许浮动项"}\n'
            '要求：\n'
            '1. name 仅在确信时填具体角色名，不要编造；\n'
            '2. work 不确定时必须明确写"未知"；\n'
            '3. traits 仅提炼跨表情、跨姿势、跨换装、跨正比/Q版仍永久稳定的核心强骨架特征（主发色与渐变、核心发型轮廓、兽耳/角/光环/尾型、标志发饰或面部印记）；\n'
            '4. flexible_traits 总结二创或不同画风下容易浮动的次要项（如“含少女/Q版/换装变体，瞳色可随画风偏暖冷、流苏/发夹等小配饰可能省略，服饰与背景可变”）；\n'
            '5. traits 与 flexible_traits 均严禁写入任何具体表情情绪（笑脸、哭泣、脸红等）或瞬时动作姿势；\n'
            '6. 禁止输出 Markdown 代码块或任何额外解释。',
      },
    ];

    final result = await _postWithCompatFallback(
      url: _endpoint(baseUrl),
      apiKey: apiKey,
      body: {
        'model': trimmedModel,
        'temperature': 0.15,
        'response_format': {'type': 'json_object'},
        if (_shouldDisableThinking(baseUrl, trimmedModel))
          'enable_thinking': false,
        'messages': [
          {
            'role': 'system',
            'content': '你是精准的动漫、游戏及原创角色特征提取助手，严格输出单个 JSON 对象。',
          },
          {
            'role': 'user',
            'content': userContent,
          },
        ],
      },
      fallbackModel: trimmedModel,
      cancelToken: cancelToken,
    );

    String name = '';
    String work = '未知';
    String traits = '';
    String flexibleTraits = '';
    try {
      var trimmed = result.content.trim();
      if (trimmed.startsWith('```')) {
        trimmed = trimmed
            .replaceFirst(RegExp(r'^```(?:json)?\s*', caseSensitive: false), '')
            .replaceFirst(RegExp(r'\s*```$'), '')
            .trim();
      }
      final start = trimmed.indexOf('{');
      final end = trimmed.lastIndexOf('}');
      if (start != -1 && end > start) {
        final decoded = jsonDecode(trimmed.substring(start, end + 1));
        if (decoded is Map<String, dynamic>) {
          name = (decoded['name']?.toString() ?? '').trim();
          final rawWork = (decoded['work']?.toString() ?? '').trim();
          work = rawWork.isEmpty ? '未知' : rawWork;
          traits = (decoded['traits']?.toString() ?? '').trim();
          flexibleTraits = (decoded['flexible_traits']?.toString() ?? '').trim();
        }
      }
    } catch (_) {
      traits = result.content.trim();
    }

    return (
      name: name,
      work: work,
      traits: traits,
      flexibleTraits: flexibleTraits,
      promptTokens: result.promptTokens,
      completionTokens: result.completionTokens,
      modelName: result.modelName,
      rawContent: result.content,
    );
  }

  /// 单张图片角色提取快捷入口（向后兼容调用）。
  Future<
      ({
        String name,
        String work,
        String traits,
        String flexibleTraits,
        int promptTokens,
        int completionTokens,
        String modelName,
        String rawContent,
      })> extractCharacterProfileFromImage({
    required String baseUrl,
    required String apiKey,
    required String model,
    required Uint8List imageBytes,
    String? hintName,
    CancelToken? cancelToken,
  }) {
    return extractCharacterProfileFromImages(
      baseUrl: baseUrl,
      apiKey: apiKey,
      model: model,
      imageBytesList: [imageBytes],
      hintName: hintName,
      cancelToken: cancelToken,
    );
  }

  /// 双向参考样图复判：支持规则参考样图与角色多态拼贴参考图合并单次调用（省流降延迟）。
  Future<AiCompletionResult> verifyWithReferenceImages({
    required String baseUrl,
    required String apiKey,
    required String model,
    required String systemPrompt,
    required String userPromptText,
    required Uint8List targetImageBytes,
    required List<({String categoryId, String categoryName, List<Uint8List> images})>
        candidates,
    List<({
      String characterName,
      String work,
      String preferredCategoryAlias,
      Uint8List sheetImage,
      int sourceImageCount,
    })> characterCandidates = const [],
    String? primarySummary,
    CancelToken? cancelToken,
  }) async {
    final trimmedModel = model.trim();
    final userContent = <Map<String, dynamic>>[];
    if (primarySummary != null && primarySummary.trim().isNotEmpty) {
      userContent.add({
        'type': 'text',
        'text': '【首轮初判参考】（请审慎核验，勿盲目推翻也勿盲目维持）：\n${primarySummary.trim()}',
      });
    }
    for (final candidate in candidates) {
      if (candidate.images.isEmpty) continue;
      userContent.add({
        'type': 'text',
        'text': '候选分类「${candidate.categoryName}」(id="${candidate.categoryId}") 的参考样图如下（若为多宫格拼图，每格代表该分类下不同角色或不同角度样图，只要目标图核心身份特征与其中任意一格高度吻合即属于该分类）：',
      });
      for (final img in candidate.images.take(4)) {
        userContent.add({
          'type': 'image_url',
          'image_url': {
            'url': 'data:image/jpeg;base64,${base64Encode(img)}',
          },
        });
      }
    }
    for (final charCandidate in characterCandidates) {
      final workLabel = charCandidate.work.trim().isNotEmpty &&
              charCandidate.work.trim() != '未知'
          ? '（作品：${charCandidate.work.trim()}）'
          : '';
      final catHint = charCandidate.preferredCategoryAlias.trim().isNotEmpty
          ? '，命中时优先归属分类 id="${charCandidate.preferredCategoryAlias.trim()}"'
          : '';
      final sheetDesc = charCandidate.sourceImageCount > 1
          ? '（由 ${charCandidate.sourceImageCount} 张同一角色不同形态拼贴而成，每格代表该角色的少女/Q版/换装等变体）'
          : '';
      userContent.add({
        'type': 'text',
        'text': '候选词典角色「${charCandidate.characterName}」$workLabel参考图如下$sheetDesc$catHint：',
      });
      userContent.add({
        'type': 'image_url',
        'image_url': {
          'url': 'data:image/jpeg;base64,${base64Encode(charCandidate.sheetImage)}',
        },
      });
    }
    userContent.add({
      'type': 'text',
      'text': '待分类的目标图片如下。请注意：目标图很可能并不属于上述参考样图分类或角色，严禁因提供了参考图就牵强附会！\n'
          '1. 逐项核对核心强骨架特征（发色渐变、发型轮廓、耳型/角/光环、标志装饰）。若与某角色多态拼图中任意一格的核心骨架特征匹配，即使二创简化（Q版/省去小流苏/瞳色冷暖偏移）、换装或画面含陌生英文装饰字（如背景艺术字），仍应认出该角色并在标题/tags 写入其名字；\n'
          '2. 严禁因画面存在孤立英文/拉丁艺术字或画师水印就否定视觉特征匹配的词典角色；但若核心骨架明显冲突，或首轮已准确辨认出其他公域动漫/游戏角色（如《蔚蓝档案》《绝区零》等），严禁改判为参考样图分类或套用无关词典角色；\n'
          '3. 严格输出与系统规则一致的短 category_id（如 r1、r2 或 "uncategorized"），在 reason 中明确写出与参考图逐项对比的相同点与冲突点。',
    });
    userContent.add({
      'type': 'image_url',
      'image_url': {
        'url': 'data:image/jpeg;base64,${base64Encode(targetImageBytes)}',
      },
    });
    userContent.add({'type': 'text', 'text': userPromptText});

    final body = <String, dynamic>{
      'model': trimmedModel,
      'temperature': 0.05,
      'response_format': {'type': 'json_object'},
      if (_shouldDisableThinking(baseUrl, trimmedModel))
        'enable_thinking': false,
      'messages': [
        {'role': 'system', 'content': systemPrompt},
        {'role': 'user', 'content': userContent},
      ],
    };

    return _postWithCompatFallback(
      url: _endpoint(baseUrl),
      apiKey: apiKey,
      body: body,
      fallbackModel: trimmedModel,
      cancelToken: cancelToken,
    );
  }

  /// 测试百炼 API 配置连通性。
  Future<ConnectionTestResult> testConnection({
    required String baseUrl,
    required String apiKey,
    required String model,
  }) async {
    final trimmedModel = model.trim();
    if (apiKey.trim().isEmpty) {
      return const ConnectionTestResult(ok: false, message: '请先填写 API Key');
    }
    if (baseUrl.trim().isEmpty) {
      return const ConnectionTestResult(ok: false, message: '请先填写 Base URL');
    }
    final sw = Stopwatch()..start();
    try {
      final result = await _postWithCompatFallback(
        url: _endpoint(baseUrl),
        apiKey: apiKey,
        body: {
          'model': trimmedModel,
          'max_tokens': 32,
          if (_shouldDisableThinking(baseUrl, trimmedModel))
            'enable_thinking': false,
          'messages': [
            {'role': 'user', 'content': '请仅回复 OK'},
          ],
        },
        fallbackModel: trimmedModel,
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
      final message = e.statusCode == 404 &&
              trimmedModel.isNotEmpty &&
              !e.message.contains(trimmedModel)
          ? formatFriendlyError(
              statusCode: 404,
              rawMessage: e.message,
              modelName: trimmedModel,
            )
          : e.toString();
      return ConnectionTestResult(
        ok: false,
        latencyMs: sw.elapsedMilliseconds,
        message: message,
      );
    } on DioException catch (e) {
      sw.stop();
      return ConnectionTestResult(
        ok: false,
        latencyMs: sw.elapsedMilliseconds,
        message: formatFriendlyError(
          statusCode: e.response?.statusCode,
          rawMessage: e.message,
          dioType: e.type,
          modelName: trimmedModel,
        ),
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

  /// 精确兼容降级：仅在 HTTP 400 且错误文本明确指向 response_format 或 enable_thinking 时剥离并重试。
  Future<AiCompletionResult> _postWithCompatFallback({
    required String url,
    required String apiKey,
    required Map<String, dynamic> body,
    required String fallbackModel,
    CancelToken? cancelToken,
    int maxRetries = 3,
  }) async {
    var currentBody = Map<String, dynamic>.from(body);
    for (var compatAttempt = 0; compatAttempt <= 2; compatAttempt++) {
      try {
        return await _postWithRetry(
          url: url,
          apiKey: apiKey,
          body: currentBody,
          fallbackModel: fallbackModel,
          cancelToken: cancelToken,
          maxRetries: maxRetries,
        );
      } on BailianApiException catch (e) {
        if (e.statusCode != 400 || compatAttempt == 2) rethrow;
        final lowerMsg = e.message.toLowerCase();
        var stripped = false;
        if (currentBody.containsKey('response_format') &&
            lowerMsg.contains('response_format')) {
          currentBody = Map<String, dynamic>.from(currentBody)
            ..remove('response_format');
          stripped = true;
        }
        if (currentBody.containsKey('enable_thinking') &&
            lowerMsg.contains('enable_thinking')) {
          currentBody = Map<String, dynamic>.from(currentBody)
            ..remove('enable_thinking');
          stripped = true;
        }
        if (!stripped) rethrow;
      }
    }
    throw BailianApiException('超过最大重试次数');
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
          var content =
              _extractContent(message is Map ? message['content'] : null);
          if (content.trim().isEmpty && message is Map) {
            final reasoning = message['reasoning_content'];
            if (reasoning is String && reasoning.trim().isNotEmpty) {
              content = reasoning;
            }
          }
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
          throw BailianApiException(
            formatFriendlyError(
              statusCode: status,
              rawMessage: errorMsg,
              modelName: fallbackModel,
            ),
            statusCode: status,
          );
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
          final serverMsg = e.response?.data is Map<String, dynamic>
              ? _extractErrorMessage(e.response?.data as Map<String, dynamic>)
              : null;
          throw BailianApiException(
            formatFriendlyError(
              statusCode: status,
              rawMessage: serverMsg ?? e.message ?? '网络请求失败',
              dioType: e.type,
              modelName: fallbackModel,
            ),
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
