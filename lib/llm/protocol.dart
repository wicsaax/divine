// 纯 Dart OpenAI 兼容协议层 (零 Flutter 依赖).
//
// 供移动端 UI (lib/llm/client.dart)、天府多智能体编排器 (lib/tianfu/)
// 与命令行 MingLi-Bench 评测器 (tool/mingli_bench_runner.dart) 共享同一套实现.
// 支持普通模型、混合推理模型 (DeepSeek V4.1 thinking / reasoning_effort / o1)
// 以及标准 OpenAI Function Calling (`tools` / `tool_calls`).

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

const String defaultDeepSeekEndpoint = 'https://api.deepseek.com/v1';
const String defaultDeepSeekModel = 'deepseek-flash';
const String homeOsProxyApiKey = 'homeos-builtin';
const int defaultMaxTokens = 8192;

const Set<String> _legacyDeepSeekFlashModels = {
  'deepseek-v4-flash',
  'deepseek-v4-flash-vision-exp',
};

/// 思考模式与推理深度控制 (适配 DeepSeek V4.1 `deepseek-flash` / `deepseek-v4-pro` 等推理模型).
enum ReasoningEffort {
  /// 跟随模型默认 (不发送额外参数; DeepSeek V4.1 默认开启 high 深度思考).
  auto('auto'),

  /// 关闭思考模式 (DeepSeek 传 `thinking: {"type": "disabled"}`, 响应更快).
  off('none'),

  /// 轻度思考 (`reasoning_effort: "low"`).
  low('low'),

  /// 深度思考 (`reasoning_effort: "high"`, DeepSeek V4.1 默认档位).
  high('high'),

  /// 极致思考 (`reasoning_effort: "max"`).
  max('max');

  const ReasoningEffort(this.apiValue);

  final String apiValue;

  static ReasoningEffort fromStorage(String? raw) {
    for (final v in ReasoningEffort.values) {
      if (v.apiValue == raw || v.name == raw) return v;
    }
    return ReasoningEffort.auto;
  }
}

bool isDeepSeekConfig(String endpoint, String model) {
  final m = model.trim().toLowerCase();
  if (m.startsWith('deepseek')) return true;
  final uri = Uri.tryParse(endpoint.trim().toLowerCase());
  final host = uri?.host ?? '';
  return host == 'api.deepseek.com' || host.endsWith('.deepseek.com');
}

/// 将已退役的旧版 DeepSeek V4 Flash 模型名自动迁移到官方 V4.1 标识 `deepseek-flash`.
String migrateLegacyDeepSeekModel(String endpoint, String model) {
  final trimmed = model.trim();
  if (!isDeepSeekConfig(endpoint, trimmed)) return trimmed;
  if (_legacyDeepSeekFlashModels.contains(trimmed.toLowerCase())) {
    return defaultDeepSeekModel;
  }
  return trimmed;
}

/// 纯 Dart LLM 连接选项 (不依赖 flutter_secure_storage / shared_preferences).
class LLMConnectionOptions {
  String endpoint;
  String model;
  String apiKey;
  double temperature;
  int maxTokens;
  ReasoningEffort reasoningEffort;
  Map<String, String> extraHeaders;

  LLMConnectionOptions({
    this.endpoint = defaultDeepSeekEndpoint,
    this.model = defaultDeepSeekModel,
    this.apiKey = '',
    this.temperature = 0.8,
    this.maxTokens = defaultMaxTokens,
    this.reasoningEffort = ReasoningEffort.auto,
    this.extraHeaders = const {},
  });

  bool get isHomeOsProxy => apiKey == homeOsProxyApiKey;

  bool get isReady =>
      (apiKey.isNotEmpty || isHomeOsProxy) &&
      endpoint.isNotEmpty &&
      model.isNotEmpty;

  bool get isDeepSeek => isDeepSeekConfig(endpoint, model);

  String get maskedKey {
    if (isHomeOsProxy) return '(HomeOS 内置代理)';
    if (apiKey.isEmpty) return '(未设置)';
    if (apiKey.length <= 8) return '*' * apiKey.length;
    return '${apiKey.substring(0, 4)}...${apiKey.substring(apiKey.length - 4)}';
  }
}

enum LLMChunkType { content, reasoning }

class LLMChunk {
  final LLMChunkType type;
  final String text;
  const LLMChunk(this.type, this.text);
}

class SseToolCallDelta {
  final int index;
  final String? id;
  final String? name;
  final String argumentsFragment;

  const SseToolCallDelta({
    required this.index,
    this.id,
    this.name,
    this.argumentsFragment = '',
  });
}

class SseParseResult {
  final List<LLMChunk> chunks;
  final List<SseToolCallDelta> toolCallDeltas;
  final String? finishReason;
  final bool done;

  const SseParseResult({
    this.chunks = const [],
    this.toolCallDeltas = const [],
    this.finishReason,
    this.done = false,
  });
}

class LLMStreamTurnEvent {
  final LLMChunk? chunk;
  final LLMTurnResponse? completedTurn;

  const LLMStreamTurnEvent._({this.chunk, this.completedTurn});

  factory LLMStreamTurnEvent.chunk(LLMChunk c) =>
      LLMStreamTurnEvent._(chunk: c);

  factory LLMStreamTurnEvent.completed(LLMTurnResponse resp) =>
      LLMStreamTurnEvent._(completedTurn: resp);
}

class LLMToolCall {
  final String id;
  final String name;
  final String argumentsJson;

  const LLMToolCall({
    required this.id,
    required this.name,
    required this.argumentsJson,
  });

  Map<String, dynamic> get parsedArguments {
    if (argumentsJson.trim().isEmpty) return const {};
    try {
      final decoded = jsonDecode(argumentsJson);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) {
        return decoded.map((k, v) => MapEntry(k.toString(), v));
      }
    } catch (_) {}
    return const {};
  }

  Map<String, dynamic> toOpenAiJson() => {
        'id': id,
        'type': 'function',
        'function': {
          'name': name,
          'arguments': argumentsJson,
        },
      };
}

class LLMTurnResponse {
  final String content;
  final String reasoning;
  final List<LLMToolCall> toolCalls;
  final String? finishReason;

  const LLMTurnResponse({
    this.content = '',
    this.reasoning = '',
    this.toolCalls = const [],
    this.finishReason,
  });

  bool get hasToolCalls => toolCalls.isNotEmpty;

  /// 构造可回传给下一轮多轮对话的 assistant message (兼容 DeepSeek 思考模式校验).
  Map<String, dynamic> toAssistantMessage() {
    final msg = <String, dynamic>{
      'role': 'assistant',
      'content': content.isEmpty && hasToolCalls ? null : content,
    };
    if (reasoning.isNotEmpty) {
      msg['reasoning_content'] = reasoning;
    }
    if (hasToolCalls) {
      msg['tool_calls'] = toolCalls.map((t) => t.toOpenAiJson()).toList();
    }
    return msg;
  }
}

class LLMException implements Exception {
  final String message;
  final int? statusCode;
  LLMException(this.message, {this.statusCode});
  @override
  String toString() => 'LLMException: $message';
}

class LLMProtocol {
  /// 组装 OpenAI 兼容请求体, 支持混合推理模型与可选 Function Calling (`tools`).
  static Map<String, dynamic> buildRequestBody(
    LLMConnectionOptions cfg,
    List<Map<String, dynamic>> messages, {
    required bool stream,
    int? maxTokensOverride,
    double? temperatureOverride,
    ReasoningEffort? reasoningEffortOverride,
    List<Map<String, dynamic>>? tools,
    dynamic toolChoice,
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

    final effort = reasoningEffortOverride ?? cfg.reasoningEffort;
    if (cfg.isDeepSeek) {
      switch (effort) {
        case ReasoningEffort.auto:
          body['temperature'] = temperature;
        case ReasoningEffort.off:
          body['thinking'] = const {'type': 'disabled'};
          body['temperature'] = temperature;
        case ReasoningEffort.low:
        case ReasoningEffort.high:
        case ReasoningEffort.max:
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

    if (tools != null && tools.isNotEmpty) {
      body['tools'] = tools;
      if (toolChoice != null) {
        body['tool_choice'] = toolChoice;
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
    final toolCallDeltas = <SseToolCallDelta>[];
    if (delta != null) {
      final reasoning = delta['reasoning_content'];
      if (reasoning is String && reasoning.isNotEmpty) {
        chunks.add(LLMChunk(LLMChunkType.reasoning, reasoning));
      }
      final content = delta['content'];
      if (content is String && content.isNotEmpty) {
        chunks.add(LLMChunk(LLMChunkType.content, content));
      }
      final rawToolCalls = delta['tool_calls'];
      if (rawToolCalls is List) {
        for (var i = 0; i < rawToolCalls.length; i++) {
          final item = rawToolCalls[i];
          if (item is! Map) continue;
          final idxRaw = item['index'];
          final idx = idxRaw is int ? idxRaw : (idxRaw is num ? idxRaw.toInt() : i);
          final id = item['id']?.toString();
          final fn = item['function'] as Map?;
          final name = fn?['name']?.toString();
          final argsFrag = fn?['arguments']?.toString() ?? '';
          toolCallDeltas.add(SseToolCallDelta(
            index: idx,
            id: (id != null && id.isNotEmpty) ? id : null,
            name: (name != null && name.isNotEmpty) ? name : null,
            argumentsFragment: argsFrag,
          ));
        }
      }
    }
    return SseParseResult(
      chunks: chunks,
      toolCallDeltas: toolCallDeltas,
      finishReason: finishReason,
    );
  }

  /// 解析非流式 `/chat/completions` JSON 响应 (支持 `content`, `reasoning_content`, `tool_calls`).
  static LLMTurnResponse parseCompletionJson(Map<String, dynamic> json) {
    final err = json['error'];
    if (err is Map) {
      final msg = err['message']?.toString();
      throw LLMException(
        (msg != null && msg.isNotEmpty) ? msg : '模型返回错误: $err',
      );
    }
    final choices = json['choices'] as List?;
    if (choices == null || choices.isEmpty) {
      throw LLMException('响应里没有 choices');
    }
    final first = choices.first as Map;
    final msg = first['message'] as Map?;
    final content = (msg?['content'] as String?) ?? '';
    final reasoning = (msg?['reasoning_content'] as String?) ?? '';
    final finishReason = first['finish_reason']?.toString();

    final parsedTools = <LLMToolCall>[];
    final rawCalls = msg?['tool_calls'];
    if (rawCalls is List) {
      for (var i = 0; i < rawCalls.length; i++) {
        final item = rawCalls[i];
        if (item is! Map) continue;
        final fn = item['function'] as Map?;
        final name = fn?['name']?.toString() ?? '';
        if (name.isEmpty) continue;
        final id = item['id']?.toString() ?? 'call_$i';
        final rawArgs = fn?['arguments'];
        final argsJson =
            rawArgs is String ? rawArgs : jsonEncode(rawArgs ?? const {});
        parsedTools.add(LLMToolCall(
          id: id,
          name: name,
          argumentsJson: argsJson,
        ));
      }
    }

    return LLMTurnResponse(
      content: content,
      reasoning: reasoning,
      toolCalls: parsedTools,
      finishReason: finishReason,
    );
  }

  /// 非流式单轮调用 (用于 Sub-Agent 工具调用循环与 MingLi-Bench 评测).
  static Future<LLMTurnResponse> completeChat(
    LLMConnectionOptions cfg,
    List<Map<String, dynamic>> messages, {
    int? maxTokensOverride,
    double? temperatureOverride,
    ReasoningEffort? reasoningEffortOverride,
    List<Map<String, dynamic>>? tools,
    dynamic toolChoice,
    Duration timeout = const Duration(seconds: 90),
    http.Client? httpClient,
  }) async {
    if (!cfg.isReady) {
      throw LLMException('LLM 还未配置, 请先完成配置.');
    }
    final rawUrl =
        '${cfg.endpoint.replaceAll(RegExp(r'/+$'), '')}/chat/completions';
    final url = rawUrl.startsWith('/') ? Uri.base.resolve(rawUrl) : Uri.parse(rawUrl);
    final body = jsonEncode(buildRequestBody(
      cfg,
      messages,
      stream: false,
      maxTokensOverride: maxTokensOverride,
      temperatureOverride: temperatureOverride,
      reasoningEffortOverride: reasoningEffortOverride,
      tools: tools,
      toolChoice: toolChoice,
    ));

    final ownClient = httpClient == null;
    final client = httpClient ?? http.Client();
    final headers = <String, String>{
      'Content-Type': 'application/json',
      ...cfg.extraHeaders,
    };
    if (!cfg.isHomeOsProxy && cfg.apiKey.isNotEmpty) {
      headers['Authorization'] = 'Bearer ${cfg.apiKey}';
    }
    try {
      final resp = await client
          .post(
            url,
            headers: headers,
            body: body,
          )
          .timeout(timeout);
      if (resp.statusCode != 200) {
        throw LLMException(
          'HTTP ${resp.statusCode}: ${utf8.decode(resp.bodyBytes)}',
          statusCode: resp.statusCode,
        );
      }
      final json =
          jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      return parseCompletionJson(json);
    } finally {
      if (ownClient) client.close();
    }
  }

  /// 纯 Dart 流式单轮调用 (完整支持 Function Calling `tools` + 思考链流式 + 增量 `tool_calls` 拼接).
  /// 边流式产出 `LLMStreamTurnEvent.chunk(...)`, 结束时产出包含完整 `content / reasoning / toolCalls` 的
  /// `LLMStreamTurnEvent.completed(LLMTurnResponse)` 供多轮 ReAct Agent 循环继续回传 `role: "tool"`.
  static Stream<LLMStreamTurnEvent> streamChatTurn(
    LLMConnectionOptions cfg,
    List<Map<String, dynamic>> messages, {
    int? maxTokensOverride,
    double? temperatureOverride,
    ReasoningEffort? reasoningEffortOverride,
    List<Map<String, dynamic>>? tools,
    dynamic toolChoice,
    http.Client? httpClient,
  }) async* {
    if (!cfg.isReady) {
      throw LLMException('LLM 还未配置, 请先到「设置」完成配置.');
    }
    final rawUrl =
        '${cfg.endpoint.replaceAll(RegExp(r'/+$'), '')}/chat/completions';
    final url = rawUrl.startsWith('/') ? Uri.base.resolve(rawUrl) : Uri.parse(rawUrl);
    final body = jsonEncode(buildRequestBody(
      cfg,
      messages,
      stream: true,
      maxTokensOverride: maxTokensOverride,
      temperatureOverride: temperatureOverride,
      reasoningEffortOverride: reasoningEffortOverride,
      tools: tools,
      toolChoice: toolChoice,
    ));

    final req = http.Request('POST', url);
    if (cfg.extraHeaders.isNotEmpty) {
      req.headers.addAll(cfg.extraHeaders);
    }
    if (!cfg.isHomeOsProxy && cfg.apiKey.isNotEmpty) {
      req.headers['Authorization'] = 'Bearer ${cfg.apiKey}';
    }
    req.headers['Content-Type'] = 'application/json';
    req.headers['Accept'] = 'text/event-stream';
    req.body = body;

    final ownClient = httpClient == null;
    final client = httpClient ?? http.Client();
    try {
      final resp = await client.send(req);
      if (resp.statusCode != 200) {
        final errBody = await resp.stream.bytesToString();
        throw LLMException(
          'HTTP ${resp.statusCode}: $errBody',
          statusCode: resp.statusCode,
        );
      }

      final lines = resp.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter());

      final contentBuf = StringBuffer();
      final reasoningBuf = StringBuffer();
      final tcIds = <int, String>{};
      final tcNames = <int, StringBuffer>{};
      final tcArgs = <int, StringBuffer>{};
      String? finishReason;

      await for (final raw in lines) {
        final parsed = parseSseLine(raw);
        if (parsed.finishReason != null) {
          finishReason = parsed.finishReason;
        }
        for (final chunk in parsed.chunks) {
          if (chunk.type == LLMChunkType.reasoning) {
            reasoningBuf.write(chunk.text);
          } else {
            contentBuf.write(chunk.text);
          }
          yield LLMStreamTurnEvent.chunk(chunk);
        }
        for (final td in parsed.toolCallDeltas) {
          if (td.id != null) {
            tcIds[td.index] = td.id!;
          }
          if (td.name != null) {
            (tcNames[td.index] ??= StringBuffer()).write(td.name!);
          }
          if (td.argumentsFragment.isNotEmpty) {
            (tcArgs[td.index] ??= StringBuffer()).write(td.argumentsFragment);
          }
        }
        if (parsed.done) break;
      }

      final sortedIdx = <int>{
        ...tcIds.keys,
        ...tcNames.keys,
        ...tcArgs.keys,
      }.toList()
        ..sort();
      final toolCalls = <LLMToolCall>[];
      for (final idx in sortedIdx) {
        final name = tcNames[idx]?.toString().trim() ?? '';
        if (name.isEmpty) continue;
        toolCalls.add(LLMToolCall(
          id: tcIds[idx] ?? 'call_$idx',
          name: name,
          argumentsJson: tcArgs[idx]?.toString() ?? '{}',
        ));
      }

      if (toolCalls.isEmpty) {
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
      }

      yield LLMStreamTurnEvent.completed(LLMTurnResponse(
        content: contentBuf.toString(),
        reasoning: reasoningBuf.toString(),
        toolCalls: toolCalls,
        finishReason: finishReason,
      ));
    } finally {
      if (ownClient) client.close();
    }
  }

  /// 纯 Dart 流式调用.
  static Stream<LLMChunk> streamChat(
    LLMConnectionOptions cfg,
    List<Map<String, dynamic>> messages, {
    int? maxTokensOverride,
    double? temperatureOverride,
    ReasoningEffort? reasoningEffortOverride,
  }) async* {
    await for (final ev in streamChatTurn(
      cfg,
      messages,
      maxTokensOverride: maxTokensOverride,
      temperatureOverride: temperatureOverride,
      reasoningEffortOverride: reasoningEffortOverride,
    )) {
      if (ev.chunk != null) {
        yield ev.chunk!;
      }
    }
  }
}
