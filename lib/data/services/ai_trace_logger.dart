import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/domain_models.dart';

class AiTraceLogStats {
  const AiTraceLogStats({
    required this.entryCount,
    required this.fileSizeBytes,
    required this.filePath,
  });

  final int entryCount;
  final int fileSizeBytes;
  final String filePath;
}

/// 开发阶段脱敏 AI 输入输出日志记录器（JSONL）。
///
/// 隐私边界：
/// - 绝不记录 API Key / Authorization 头；
/// - 绝不落盘图片 Base64；
/// - 隐私硬拦截命中的照片仅记录命中类型，绝不接收或写入 OCR 原文；
/// - 同 `rule_set_hash` 的 `system_prompt` 仅在当前文件首次出现时保存全文，后续引用 hash。
class AiTraceLogger {
  AiTraceLogger({
    Future<Directory> Function()? directoryProvider,
    this.maxEntries = defaultMaxEntries,
  }) : _directoryProvider = directoryProvider ?? getApplicationDocumentsDirectory;

  static const int defaultMaxEntries = 300;
  static const String _logFolderName = 'debug_logs';
  static const String _logFileName = 'ai_trace.jsonl';

  static final RegExp _apiKeyPattern = RegExp(r'sk-[A-Za-z0-9_-]{8,}');
  static final RegExp _base64ImagePattern = RegExp(
    r'data:image/[^;]+;base64,[A-Za-z0-9+/=]+',
    caseSensitive: false,
  );

  final Future<Directory> Function() _directoryProvider;
  final int maxEntries;
  Future<void> _writeLock = Future<void>.value();

  Future<void> _runSerialized(Future<void> Function() op) {
    final next = _writeLock.catchError((_) {}).then((_) => op());
    _writeLock = next.then((_) {}, onError: (_) {});
    return next;
  }

  /// 脱敏文本：打码潜在 API Key 与内联图片 Base64。
  static String sanitizeText(String input) {
    if (input.isEmpty) return input;
    return input
        .replaceAll(_base64ImagePattern, '[IMAGE_BASE64_OMITTED]')
        .replaceAll(_apiKeyPattern, 'sk-***REDACTED***');
  }

  Future<File> _resolveLogFile() async {
    final baseDir = await _directoryProvider();
    final logDir = Directory(p.join(baseDir.path, _logFolderName));
    if (!await logDir.exists()) {
      await logDir.create(recursive: true);
    }
    return File(p.join(logDir.path, _logFileName));
  }

  Future<String> getLogFilePath() async {
    try {
      final file = await _resolveLogFile();
      return file.path;
    } catch (_) {
      return '';
    }
  }

  Future<void> logAiCall({
    required bool enabled,
    required String stage,
    required String model,
    String photoName = '',
    String sourceAlbum = '',
    int? imageBytes,
    int? imageMaxSide,
    String ruleSetHash = '',
    String systemPrompt = '',
    String userPrompt = '',
    String? verifyTriggerReason,
    List<String> verifyCandidates = const [],
    String? rawResponse,
    ParsedAiClassification? parsed,
    int promptTokens = 0,
    int completionTokens = 0,
    double estimatedCostCny = 0.0,
    int latencyMs = 0,
    String? error,
  }) async {
    if (!enabled) return;
    await _runSerialized(() async {
      try {
        final file = await _resolveLogFile();
        final existingLines = await _readLinesSafe(file);
        final hasSystemPrompt = ruleSetHash.isNotEmpty &&
            _containsSystemPromptHash(existingLines, ruleSetHash);

        final record = <String, dynamic>{
          'ts': DateTime.now().toIso8601String(),
          'stage': stage,
          'model': sanitizeText(model),
          if (photoName.isNotEmpty) 'photo_name': sanitizeText(photoName),
          if (sourceAlbum.isNotEmpty) 'source_album': sanitizeText(sourceAlbum),
          'image_bytes': ?imageBytes,
          'image_max_side': ?imageMaxSide,
          if (ruleSetHash.isNotEmpty) 'rule_set_hash': ruleSetHash,
          if (systemPrompt.isNotEmpty)
            if (hasSystemPrompt)
              'system_prompt_ref': ruleSetHash
            else
              'system_prompt': sanitizeText(systemPrompt),
          if (userPrompt.isNotEmpty) 'user_prompt': sanitizeText(userPrompt),
          if (verifyTriggerReason != null && verifyTriggerReason.isNotEmpty)
            'verify_trigger_reason': verifyTriggerReason,
          if (verifyCandidates.isNotEmpty) 'verify_candidates': verifyCandidates,
          if (rawResponse != null) 'raw_response': sanitizeText(rawResponse),
          if (parsed != null)
            'parsed': {
              'category_id': parsed.categoryId,
              'confidence': parsed.confidence,
              'secondary_category_id': parsed.secondaryCategoryId,
              'suggested_name': sanitizeText(parsed.suggestedName),
              'reason': sanitizeText(parsed.reason),
              'tags': parsed.tags.map(sanitizeText).toList(growable: false),
            },
          'prompt_tokens': promptTokens,
          'completion_tokens': completionTokens,
          'estimated_cost_cny': double.parse(estimatedCostCny.toStringAsFixed(6)),
          'latency_ms': latencyMs,
          if (error != null && error.isNotEmpty) 'error': sanitizeText(error),
        };

        await _appendWithRotation(file, existingLines, jsonEncode(record));
      } catch (_) {
        // 诊断日志异常绝不中断主分类流程。
      }
    });
  }

  /// 记录本地隐私拦截事件（仅含命中规则类型，严禁传入或写入 OCR 原文）。
  Future<void> logPrivacyBlocked({
    required bool enabled,
    required String photoName,
    required String sourceAlbum,
    required String hitReason,
  }) async {
    if (!enabled) return;
    await _runSerialized(() async {
      try {
        final file = await _resolveLogFile();
        final existingLines = await _readLinesSafe(file);
        final record = <String, dynamic>{
          'ts': DateTime.now().toIso8601String(),
          'stage': 'privacy_blocked',
          'photo_name': sanitizeText(photoName),
          'source_album': sanitizeText(sourceAlbum),
          'hit_reason': sanitizeText(hitReason),
        };
        await _appendWithRotation(file, existingLines, jsonEncode(record));
      } catch (_) {
        // 静默忽略写盘错误。
      }
    });
  }

  Future<List<Map<String, dynamic>>> readRecentEntries({
    int limit = 100,
  }) async {
    try {
      final file = await _resolveLogFile();
      final lines = await _readLinesSafe(file);
      final start = lines.length > limit ? lines.length - limit : 0;
      final items = <Map<String, dynamic>>[];
      for (var i = lines.length - 1; i >= start; i--) {
        try {
          final decoded = jsonDecode(lines[i]);
          if (decoded is Map<String, dynamic>) {
            items.add(decoded);
          }
        } catch (_) {
          // 跳过单行损坏日志。
        }
      }
      return items;
    } catch (_) {
      return const [];
    }
  }

  Future<String> readRawJsonl() async {
    try {
      final file = await _resolveLogFile();
      if (!await file.exists()) return '';
      return await file.readAsString();
    } catch (_) {
      return '';
    }
  }

  Future<AiTraceLogStats> getStats() async {
    try {
      final file = await _resolveLogFile();
      if (!await file.exists()) {
        return AiTraceLogStats(
          entryCount: 0,
          fileSizeBytes: 0,
          filePath: file.path,
        );
      }
      final lines = await _readLinesSafe(file);
      final stat = await file.stat();
      return AiTraceLogStats(
        entryCount: lines.length,
        fileSizeBytes: stat.size,
        filePath: file.path,
      );
    } catch (_) {
      return const AiTraceLogStats(
        entryCount: 0,
        fileSizeBytes: 0,
        filePath: '',
      );
    }
  }

  Future<void> clear() async {
    try {
      final file = await _resolveLogFile();
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // 静默忽略清空错误。
    }
  }

  Future<List<String>> _readLinesSafe(File file) async {
    if (!await file.exists()) return const [];
    final raw = await file.readAsString();
    if (raw.isEmpty) return const [];
    return raw
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList(growable: true);
  }

  bool _containsSystemPromptHash(List<String> lines, String ruleSetHash) {
    final targetKey = '"rule_set_hash":"$ruleSetHash"';
    for (final line in lines) {
      if (line.contains(targetKey) && line.contains('"system_prompt":')) {
        return true;
      }
    }
    return false;
  }

  Future<void> _appendWithRotation(
    File file,
    List<String> existingLines,
    String newLine,
  ) async {
    final safeMax = maxEntries < 1 ? 1 : maxEntries;
    if (existingLines.length + 1 <= safeMax) {
      await file.writeAsString(
        '$newLine\n',
        mode: FileMode.append,
        flush: true,
      );
      return;
    }
    final nextLines = <String>[...existingLines, newLine];
    final trimmed = nextLines.sublist(nextLines.length - safeMax);
    await file.writeAsString(
      '${trimmed.join('\n')}\n',
      mode: FileMode.write,
      flush: true,
    );
  }
}
