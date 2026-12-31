import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:starfolio/data/models/domain_models.dart';
import 'package:starfolio/data/services/ai_trace_logger.dart';

void main() {
  late Directory tempDir;
  late AiTraceLogger logger;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('starfolio_trace_test_');
    logger = AiTraceLogger(
      directoryProvider: () async => tempDir,
      maxEntries: 5,
    );
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('does not write anything when disabled', () async {
    await logger.logAiCall(
      enabled: false,
      stage: 'primary',
      model: 'qwen3.8-flash',
      userPrompt: 'hello',
    );
    final stats = await logger.getStats();
    expect(stats.entryCount, 0);
  });

  test('redacts api keys and inline base64 images', () async {
    await logger.logAiCall(
      enabled: true,
      stage: 'primary',
      model: 'qwen3.8-flash',
      photoName: 'test.jpg',
      ruleSetHash: 'hash1234',
      systemPrompt: 'sys sk-1234567890abcdef',
      userPrompt: 'img data:image/jpeg;base64,/9j/4AAQSkZJRg== end',
      rawResponse: '{"reason":"ok sk-secretkey9999"}',
      parsed: const ParsedAiClassification(
        categoryId: 'cat-1',
        confidence: 0.75,
        suggestedName: '测试图',
        reason: '命中测试',
        tags: ['测试'],
      ),
      promptTokens: 500,
      completionTokens: 80,
      estimatedCostCny: 0.0006,
      latencyMs: 320,
    );

    final raw = await logger.readRawJsonl();
    expect(raw, isNot(contains('sk-1234567890abcdef')));
    expect(raw, isNot(contains('sk-secretkey9999')));
    expect(raw, isNot(contains('/9j/4AAQSkZJRg==')));
    expect(raw, contains('sk-***REDACTED***'));
    expect(raw, contains('[IMAGE_BASE64_OMITTED]'));
  });

  test('deduplicates system_prompt by rule_set_hash', () async {
    await logger.logAiCall(
      enabled: true,
      stage: 'primary',
      model: 'qwen3.8-flash',
      ruleSetHash: 'abc123',
      systemPrompt: 'full system prompt body',
    );
    await logger.logAiCall(
      enabled: true,
      stage: 'verify',
      model: 'qwen3-vl-plus',
      ruleSetHash: 'abc123',
      systemPrompt: 'full system prompt body',
      verifyTriggerReason: 'strict_ref_hit',
      verifyCandidates: const ['AI形象'],
    );

    final raw = await logger.readRawJsonl();
    final lines = raw.trim().split('\n');
    expect(lines.length, 2);
    final first = jsonDecode(lines[0]) as Map<String, dynamic>;
    final second = jsonDecode(lines[1]) as Map<String, dynamic>;
    expect(first['system_prompt'], 'full system prompt body');
    expect(second.containsKey('system_prompt'), isFalse);
    expect(second['system_prompt_ref'], 'abc123');
    expect(second['verify_trigger_reason'], 'strict_ref_hit');
  });

  test('logPrivacyBlocked never writes OCR content', () async {
    await logger.logPrivacyBlocked(
      enabled: true,
      photoName: 'id_card.jpg',
      sourceAlbum: 'Camera',
      hitReason: '身份证号',
    );
    final entries = await logger.readRecentEntries();
    expect(entries.length, 1);
    expect(entries.first['stage'], 'privacy_blocked');
    expect(entries.first['hit_reason'], '身份证号');
    expect(entries.first.containsKey('ocr_text'), isFalse);
    expect(entries.first.containsKey('user_prompt'), isFalse);
  });

  test('rotates entries to maxEntries and clears cleanly', () async {
    for (var i = 0; i < 8; i++) {
      await logger.logAiCall(
        enabled: true,
        stage: 'primary',
        model: 'qwen3.8-flash',
        photoName: 'photo_$i.jpg',
      );
    }
    final stats = await logger.getStats();
    expect(stats.entryCount, 5);
    final recent = await logger.readRecentEntries(limit: 10);
    expect(recent.first['photo_name'], 'photo_7.jpg');
    expect(recent.last['photo_name'], 'photo_3.jpg');

    await logger.clear();
    final afterClear = await logger.getStats();
    expect(afterClear.entryCount, 0);
  });
}
