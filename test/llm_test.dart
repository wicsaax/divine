import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:divine/llm/client.dart';
import 'package:divine/llm/config.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DeepSeek V4.1 config & migration', () {
    test('defaults use deepseek-flash and 8192 max tokens', () {
      final cfg = LLMConfig();
      expect(cfg.endpoint, 'https://api.deepseek.com/v1');
      expect(cfg.model, 'deepseek-flash');
      expect(cfg.maxTokens, 8192);
      expect(cfg.reasoningEffort, ReasoningEffort.auto);
      expect(cfg.isDeepSeek, true);
    });

    test('presets expose DeepSeek V4.1 Flash first', () {
      final presets = allPresets();
      expect(presets.first.label, 'DeepSeek V4.1 Flash');
      expect(presets.first.model, 'deepseek-flash');
      expect(presets.first.defaultMaxTokens, 8192);
      expect(presets.any((p) => p.model == 'deepseek-v4-pro'), true);
    });

    test('detects DeepSeek official endpoint and proxied deepseek models', () {
      expect(
        isDeepSeekConfig('https://api.deepseek.com/v1', 'custom-alias'),
        true,
      );
      expect(
        isDeepSeekConfig('https://relay.example.com/v1', 'deepseek-flash'),
        true,
      );
      expect(
        isDeepSeekConfig('https://api.openai.com/v1', 'gpt-4o-mini'),
        false,
      );
    });

    test('migrates retired deepseek-v4-flash identifiers to deepseek-flash', () {
      expect(
        migrateLegacyDeepSeekModel(
          'https://api.deepseek.com/v1',
          'deepseek-v4-flash',
        ),
        'deepseek-flash',
      );
      expect(
        migrateLegacyDeepSeekModel(
          'https://api.deepseek.com/v1',
          'deepseek-v4-flash-vision-exp',
        ),
        'deepseek-flash',
      );
      expect(
        migrateLegacyDeepSeekModel(
          'https://api.deepseek.com/v1',
          'deepseek-v4-pro',
        ),
        'deepseek-v4-pro',
      );
      expect(
        migrateLegacyDeepSeekModel(
          'https://api.openai.com/v1',
          'gpt-4o-mini',
        ),
        'gpt-4o-mini',
      );
    });

    test('LLMConfigStore migrates legacy model and legacy 2048 default maxTokens', () async {
      SharedPreferences.setMockInitialValues({
        'llm_endpoint': 'https://api.deepseek.com/v1',
        'llm_model': 'deepseek-v4-flash',
        'llm_max_tokens': 2048,
      });

      final cfg = await LLMConfigStore.load();
      expect(cfg.model, 'deepseek-flash');
      expect(cfg.maxTokens, 8192);
      expect(cfg.reasoningEffort, ReasoningEffort.auto);
    });

    test('LLMConfigStore preserves custom maxTokens during legacy migration', () async {
      SharedPreferences.setMockInitialValues({
        'llm_endpoint': 'https://api.deepseek.com/v1',
        'llm_model': 'deepseek-v4-flash',
        'llm_max_tokens': 4096,
      });

      final cfg = await LLMConfigStore.load();
      expect(cfg.model, 'deepseek-flash');
      expect(cfg.maxTokens, 4096);
    });

    test('LLMConfigStore persists reasoningEffort across save and load', () async {
      SharedPreferences.setMockInitialValues({});
      final cfg = LLMConfig(
        model: 'deepseek-flash',
        maxTokens: 16384,
        reasoningEffort: ReasoningEffort.low,
      );
      await LLMConfigStore.save(cfg);

      final loaded = await LLMConfigStore.load();
      expect(loaded.model, 'deepseek-flash');
      expect(loaded.maxTokens, 16384);
      expect(loaded.reasoningEffort, ReasoningEffort.low);
    });
  });

  group('LLMClient request body for DeepSeek V4.1', () {
    const sampleMessages = [
      {'role': 'user', 'content': 'hello'},
    ];

    test('auto effort omits thinking and reasoning_effort', () {
      final cfg = LLMConfig(
        model: 'deepseek-flash',
        reasoningEffort: ReasoningEffort.auto,
      );
      final body = LLMClient.buildRequestBody(cfg, sampleMessages, stream: true);
      expect(body['model'], 'deepseek-flash');
      expect(body['max_tokens'], 8192);
      expect(body['temperature'], 0.8);
      expect(body.containsKey('thinking'), false);
      expect(body.containsKey('reasoning_effort'), false);
    });

    test('off effort disables DeepSeek thinking and keeps temperature', () {
      final cfg = LLMConfig(
        model: 'deepseek-flash',
        reasoningEffort: ReasoningEffort.off,
      );
      final body = LLMClient.buildRequestBody(cfg, sampleMessages, stream: true);
      expect(body['thinking'], {'type': 'disabled'});
      expect(body.containsKey('reasoning_effort'), false);
      expect(body['temperature'], 0.8);
    });

    test('low/high/max effort enables DeepSeek thinking and omits temperature', () {
      for (final effort in [
        ReasoningEffort.low,
        ReasoningEffort.high,
        ReasoningEffort.max,
      ]) {
        final cfg = LLMConfig(
          model: 'deepseek-flash',
          reasoningEffort: effort,
        );
        final body = LLMClient.buildRequestBody(cfg, sampleMessages, stream: true);
        expect(body['thinking'], {'type': 'enabled'});
        expect(body['reasoning_effort'], effort.apiValue);
        expect(body.containsKey('temperature'), false);
      }
    });

    test('non-DeepSeek provider never receives DeepSeek thinking object', () {
      final openaiDefault = LLMConfig(
        endpoint: 'https://api.openai.com/v1',
        model: 'gpt-4o-mini',
        maxTokens: 4096,
        reasoningEffort: ReasoningEffort.off,
      );
      final bodyOff = LLMClient.buildRequestBody(
        openaiDefault,
        sampleMessages,
        stream: true,
      );
      expect(bodyOff.containsKey('thinking'), false);
      expect(bodyOff.containsKey('reasoning_effort'), false);
      expect(bodyOff['temperature'], 0.8);

      final openaiReasoning = LLMConfig(
        endpoint: 'https://api.openai.com/v1',
        model: 'o3-mini',
        maxTokens: 4096,
        reasoningEffort: ReasoningEffort.high,
      );
      final bodyHigh = LLMClient.buildRequestBody(
        openaiReasoning,
        sampleMessages,
        stream: true,
      );
      expect(bodyHigh.containsKey('thinking'), false);
      expect(bodyHigh['reasoning_effort'], 'high');
    });
  });

  group('LLMClient SSE line parser', () {
    test('ignores empty lines and keep-alive comments', () {
      expect(LLMClient.parseSseLine('').chunks, isEmpty);
      expect(LLMClient.parseSseLine(': keep-alive').chunks, isEmpty);
    });

    test('parses DONE sentinel', () {
      final res = LLMClient.parseSseLine('data: [DONE]');
      expect(res.done, true);
      expect(res.chunks, isEmpty);
    });

    test('parses reasoning_content and content chunks', () {
      final r1 = LLMClient.parseSseLine(
        'data: {"choices":[{"delta":{"reasoning_content":"先看牌面"}}]}',
      );
      expect(r1.chunks.length, 1);
      expect(r1.chunks.first.type, LLMChunkType.reasoning);
      expect(r1.chunks.first.text, '先看牌面');

      final r2 = LLMClient.parseSseLine(
        'data: {"choices":[{"delta":{"content":"整体趋势向好"}}]}',
      );
      expect(r2.chunks.length, 1);
      expect(r2.chunks.first.type, LLMChunkType.content);
      expect(r2.chunks.first.text, '整体趋势向好');
    });

    test('captures finish_reason even when delta is empty', () {
      final res = LLMClient.parseSseLine(
        'data: {"choices":[{"delta":{},"finish_reason":"length"}],"usage":{"total_tokens":8192}}',
      );
      expect(res.finishReason, 'length');
      expect(res.chunks, isEmpty);
    });

    test('throws LLMException on in-stream error payload', () {
      expect(
        () => LLMClient.parseSseLine(
          'data: {"error":{"message":"rate limit exceeded"}}',
        ),
        throwsA(isA<LLMException>()),
      );
    });
  });
}
