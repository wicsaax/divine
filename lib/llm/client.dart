// OpenAI 兼容协议的流式聊天客户端 (HTTP + Server-Sent Events).
//
// 同时支持普通模型和混合推理模型 (如 DeepSeek V4.1 `deepseek-flash` / `deepseek-v4-pro` / o1 系列).
// 思考模式下模型会先输出 reasoning_content (思考链), 再输出 content (正文),
// 我们把两者作为不同 chunk type 传给上层 UI 区分展示.

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'config.dart';
import 'stream_service.dart';

enum LLMChunkType { content, reasoning }

class LLMChunk {
  final LLMChunkType type;
  final String text;
  const LLMChunk(this.type, this.text);
}

class SseParseResult {
  final List<LLMChunk> chunks;
  final String? finishReason;
  final bool done;

  const SseParseResult({
    this.chunks = const [],
    this.finishReason,
    this.done = false,
  });
}

class LLMException implements Exception {
  final String message;
  LLMException(this.message);
  @override
  String toString() => 'LLMException: $message';
}

class LLMClient {
  /// 组装 OpenAI 兼容请求体, 针对 DeepSeek V4.1 正确处理 thinking / reasoning_effort / temperature.
  static Map<String, dynamic> buildRequestBody(
    LLMConfig cfg,
    List<Map<String, String>> messages, {
    required bool stream,
    int? maxTokensOverride,
    double? temperatureOverride,
  }) {
    final maxTokens = maxTokensOverride ?? cfg.maxTokens;
    final temperature = temperatureOverride ?? cfg.temperature;
    final body = <String, dynamic>{
      'model': cfg.model,
      'messages': messages,
      'stream': stream,
    };
    if (maxTokens > 0) {
      body['max_tokens'] = maxTokens;
    }

    final effort = cfg.reasoningEffort;
    if (cfg.isDeepSeek) {
      switch (effort) {
        case ReasoningEffort.auto:
          // 不传 thinking / reasoning_effort, 沿用模型默认 (DeepSeek V4.1 默认开启 high 思考).
          // 官方文档说明思考模式下传 temperature 会被忽略且不报错, 保留以兼容旧模型/非思考模式.
          body['temperature'] = temperature;
        case ReasoningEffort.off:
          body['thinking'] = const {'type': 'disabled'};
          body['temperature'] = temperature;
        case ReasoningEffort.low:
        case ReasoningEffort.high:
        case ReasoningEffort.max:
          // DeepSeek V4.1 思考模式显式控制: 传 thinking.enabled + reasoning_effort,
          // 思考模式不支持 temperature, 按官方规范省略.
          body['thinking'] = const {'type': 'enabled'};
          body['reasoning_effort'] = effort.apiValue;
      }
    } else {
      body['temperature'] = temperature;
      if (effort == ReasoningEffort.low ||
          effort == ReasoningEffort.high ||
          effort == ReasoningEffort.max) {
        body['reasoning_effort'] = effort.apiValue;
      }
    }
    return body;
  }

  /// 解析单行 SSE 文本. 忽略空行与 `: keep-alive` 等注释行.
  static SseParseResult parseSseLine(String raw) {
    final line = raw.trim();
    if (line.isEmpty || !line.startsWith('data:')) {
      return const SseParseResult();
    }
    final payload = line.substring(5).trim();
    if (payload == '[DONE]') {
      return const SseParseResult(done: true);
    }
    Map<String, dynamic> json;
    try {
      final decoded = jsonDecode(payload);
      if (decoded is! Map<String, dynamic>) {
        return const SseParseResult();
      }
      json = decoded;
    } catch (_) {
      return const SseParseResult();
    }
    final err = json['error'];
    if (err is Map) {
      final msg = err['message']?.toString();
      throw LLMException(
        (msg != null && msg.isNotEmpty) ? msg : '模型返回错误: $err',
      );
    }
    final choices = json['choices'] as List?;
    if (choices == null || choices.isEmpty) {
      return const SseParseResult();
    }
    final first = choices.first;
    if (first is! Map) {
      return const SseParseResult();
    }
    final rawFinish = first['finish_reason'];
    final finishReason =
        rawFinish is String && rawFinish.isNotEmpty ? rawFinish : null;
    final delta = first['delta'] as Map?;
    final chunks = <LLMChunk>[];
    if (delta != null) {
      final reasoning = delta['reasoning_content'];
      if (reasoning is String && reasoning.isNotEmpty) {
        chunks.add(LLMChunk(LLMChunkType.reasoning, reasoning));
      }
      final content = delta['content'];
      if (content is String && content.isNotEmpty) {
        chunks.add(LLMChunk(LLMChunkType.content, content));
      }
    }
    return SseParseResult(chunks: chunks, finishReason: finishReason);
  }

  /// 发一个最小请求验证 endpoint/key/model 三件套配的对.
  /// 推理模型 (DeepSeek V4.1 `deepseek-flash` / `deepseek-v4-pro` / o1 等) 会先输出
  /// reasoning_content 再 content, 所以留足够 max_tokens, 并把 reasoning_content 也视为连通证据.
  static Future<String> testConnection(LLMConfig cfg) async {
    if (!cfg.isReady) {
      throw LLMException('endpoint/key/model 至少有一项未填.');
    }
    final url = Uri.parse('${cfg.endpoint.replaceAll(RegExp(r'/+$'), '')}/chat/completions');
    final testMaxTokens =
        cfg.isDeepSeek && cfg.reasoningEffort == ReasoningEffort.off ? 256 : 2048;
    final body = jsonEncode(buildRequestBody(
      cfg,
      const [
        {'role': 'user', 'content': '回 4 个字: 连接正常.'},
      ],
      stream: false,
      maxTokensOverride: testMaxTokens,
      temperatureOverride: 0.0,
    ));
    final client = http.Client();
    try {
      final resp = await client
          .post(
            url,
            headers: {
              'Authorization': 'Bearer ${cfg.apiKey}',
              'Content-Type': 'application/json',
            },
            body: body,
          )
          .timeout(const Duration(seconds: 90));
      if (resp.statusCode != 200) {
        throw LLMException('HTTP ${resp.statusCode}: ${utf8.decode(resp.bodyBytes)}');
      }
      final json = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      final choices = json['choices'] as List?;
      if (choices == null || choices.isEmpty) {
        throw LLMException('响应里没有 choices');
      }
      final first = choices.first as Map;
      final msg = first['message'] as Map?;
      final content = msg?['content'];
      final reasoning = msg?['reasoning_content'];
      final finishReason = first['finish_reason'];
      if (content is String && content.trim().isNotEmpty) {
        return '连接成功: ${content.trim()}';
      }
      // content 为空, 但推理模型若有 reasoning_content 也算连通
      if (reasoning is String && reasoning.trim().isNotEmpty) {
        return '连接成功 (推理模型还在思考中, 但通路正常). finish=$finishReason';
      }
      throw LLMException(
        '响应中没有 content (finish_reason=$finishReason). '
        '若是推理模型可能 max_tokens 不够, 已设 $testMaxTokens 应该够.',
      );
    } finally {
      client.close();
    }
  }

  /// 流式调用. 每个 chunk 标注类型, 推理模型的 chain-of-thought 与正文分开传出.
  static Stream<LLMChunk> streamChat(
    LLMConfig cfg,
    List<Map<String, String>> messages,
  ) async* {
    if (!cfg.isReady) {
      throw LLMException('LLM 还未配置, 请先到「设置」完成配置.');
    }

    final url = Uri.parse('${cfg.endpoint.replaceAll(RegExp(r'/+$'), '')}/chat/completions');
    final body = jsonEncode(buildRequestBody(cfg, messages, stream: true));

    final req = http.Request('POST', url);
    req.headers['Authorization'] = 'Bearer ${cfg.apiKey}';
    req.headers['Content-Type'] = 'application/json';
    req.headers['Accept'] = 'text/event-stream';
    req.body = body;

    final client = http.Client();
    await LlmStreamService.start();
    try {
      final resp = await client.send(req);
      if (resp.statusCode != 200) {
        final errBody = await resp.stream.bytesToString();
        throw LLMException('HTTP ${resp.statusCode}: $errBody');
      }

      final lines = resp.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter());

      String? finishReason;
      await for (final raw in lines) {
        final parsed = parseSseLine(raw);
        if (parsed.finishReason != null) {
          finishReason = parsed.finishReason;
        }
        for (final chunk in parsed.chunks) {
          yield chunk;
        }
        if (parsed.done) break;
      }
      if (finishReason == 'length') {
        throw LLMException(
          '输出达到 Max tokens 上限，可点「继续」接着生成，或在设置中调大 Max tokens。',
        );
      }
      if (finishReason == 'insufficient_system_resource') {
        throw LLMException(
          'DeepSeek 服务器繁忙 (insufficient_system_resource)，请稍后重试或点「继续」。',
        );
      }
      if (finishReason == 'content_filter') {
        throw LLMException('输出触发内容安全过滤 (content_filter)。');
      }
    } finally {
      client.close();
      await LlmStreamService.stop();
    }
  }
}
