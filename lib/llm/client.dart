// OpenAI 兼容协议的流式聊天客户端 (HTTP + Server-Sent Events).
//
// 委托给纯 Dart 的 LLMProtocol, 在移动端流式期间包裹 Android 前台保活服务.

import 'dart:async';

import 'config.dart';
import 'stream_service.dart';

export 'protocol.dart';

class LLMClient {
  /// 组装 OpenAI 兼容请求体, 针对 DeepSeek V4.1 正确处理 thinking / reasoning_effort / temperature / tools.
  static Map<String, dynamic> buildRequestBody(
    LLMConnectionOptions cfg,
    List<Map<String, dynamic>> messages, {
    required bool stream,
    int? maxTokensOverride,
    double? temperatureOverride,
    ReasoningEffort? reasoningEffortOverride,
    List<Map<String, dynamic>>? tools,
    dynamic toolChoice,
  }) =>
      LLMProtocol.buildRequestBody(
        cfg,
        messages,
        stream: stream,
        maxTokensOverride: maxTokensOverride,
        temperatureOverride: temperatureOverride,
        reasoningEffortOverride: reasoningEffortOverride,
        tools: tools,
        toolChoice: toolChoice,
      );

  /// 解析单行 SSE 文本. 忽略空行与 `: keep-alive` 等注释行.
  static SseParseResult parseSseLine(String raw) =>
      LLMProtocol.parseSseLine(raw);

  /// 非流式单轮调用 (支持 tools / tool_calls).
  static Future<LLMTurnResponse> completeChat(
    LLMConnectionOptions cfg,
    List<Map<String, dynamic>> messages, {
    int? maxTokensOverride,
    double? temperatureOverride,
    ReasoningEffort? reasoningEffortOverride,
    List<Map<String, dynamic>>? tools,
    dynamic toolChoice,
    Duration timeout = const Duration(seconds: 90),
  }) =>
      LLMProtocol.completeChat(
        cfg,
        messages,
        maxTokensOverride: maxTokensOverride,
        temperatureOverride: temperatureOverride,
        reasoningEffortOverride: reasoningEffortOverride,
        tools: tools,
        toolChoice: toolChoice,
        timeout: timeout,
      );

  /// 发一个最小请求验证 endpoint/key/model 三件套配的对.
  static Future<String> testConnection(LLMConfig cfg) async {
    if (!cfg.isReady) {
      throw LLMException('endpoint/key/model 至少有一项未填.');
    }
    final testMaxTokens =
        cfg.isDeepSeek && cfg.reasoningEffort == ReasoningEffort.off ? 256 : 2048;
    final resp = await LLMProtocol.completeChat(
      cfg,
      const [
        {'role': 'user', 'content': '回 4 个字: 连接正常.'},
      ],
      maxTokensOverride: testMaxTokens,
      temperatureOverride: 0.0,
    );
    if (resp.content.trim().isNotEmpty) {
      return '连接成功: ${resp.content.trim()}';
    }
    if (resp.reasoning.trim().isNotEmpty) {
      return '连接成功 (推理模型还在思考中, 但通路正常). finish=${resp.finishReason}';
    }
    throw LLMException(
      '响应中没有 content (finish_reason=${resp.finishReason}). '
      '若是推理模型可能 max_tokens 不够, 已设 $testMaxTokens 应该够.',
    );
  }

  /// 流式调用. 每个 chunk 标注类型, 推理模型的 chain-of-thought 与正文分开传出.
  static Stream<LLMChunk> streamChat(
    LLMConnectionOptions cfg,
    List<Map<String, dynamic>> messages, {
    int? maxTokensOverride,
    double? temperatureOverride,
    ReasoningEffort? reasoningEffortOverride,
  }) async* {
    if (!cfg.isReady) {
      throw LLMException('LLM 还未配置, 请先到「设置」完成配置.');
    }
    await LlmStreamService.start();
    try {
      yield* LLMProtocol.streamChat(
        cfg,
        messages,
        maxTokensOverride: maxTokensOverride,
        temperatureOverride: temperatureOverride,
        reasoningEffortOverride: reasoningEffortOverride,
      );
    } finally {
      await LlmStreamService.stop();
    }
  }
}
