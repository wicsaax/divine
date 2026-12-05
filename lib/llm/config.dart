// LLM 配置 model.
//
// API key 通过 flutter_secure_storage 存到系统 keychain (iOS) / keystore (Android).
// 其他非敏感字段走 shared_preferences (key/value, 写入 plist/SharedPreferences).

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _kEndpoint = 'llm_endpoint';
const String _kModel = 'llm_model';
const String _kTemperature = 'llm_temperature';
const String _kMaxTokens = 'llm_max_tokens';
const String _kReasoningEffort = 'llm_reasoning_effort';
const String _kApiKeySecure = 'llm_api_key';

const String defaultDeepSeekEndpoint = 'https://api.deepseek.com/v1';
const String defaultDeepSeekModel = 'deepseek-flash';
const int defaultMaxTokens = 8192;
const int _legacyDefaultMaxTokens = 2048;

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

class LLMConfig {
  String endpoint;
  String model;
  String apiKey;
  double temperature;
  int maxTokens;
  ReasoningEffort reasoningEffort;

  LLMConfig({
    this.endpoint = defaultDeepSeekEndpoint,
    this.model = defaultDeepSeekModel,
    this.apiKey = '',
    this.temperature = 0.8,
    this.maxTokens = defaultMaxTokens,
    this.reasoningEffort = ReasoningEffort.auto,
  });

  bool get isReady => apiKey.isNotEmpty && endpoint.isNotEmpty && model.isNotEmpty;

  bool get isDeepSeek => isDeepSeekConfig(endpoint, model);

  String get maskedKey {
    if (apiKey.isEmpty) return '(未设置)';
    if (apiKey.length <= 8) return '*' * apiKey.length;
    return '${apiKey.substring(0, 4)}...${apiKey.substring(apiKey.length - 4)}';
  }

  LLMConfig copy() => LLMConfig(
        endpoint: endpoint,
        model: model,
        apiKey: apiKey,
        temperature: temperature,
        maxTokens: maxTokens,
        reasoningEffort: reasoningEffort,
      );
}

class LLMConfigStore {
  static const _secure = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  static Future<LLMConfig> load() async {
    final prefs = await SharedPreferences.getInstance();
    final endpoint = prefs.getString(_kEndpoint) ?? defaultDeepSeekEndpoint;
    final storedModel = prefs.getString(_kModel) ?? defaultDeepSeekModel;
    final migratedModel = migrateLegacyDeepSeekModel(endpoint, storedModel);
    final storedMaxTokens = prefs.getInt(_kMaxTokens);
    final int maxTokens;
    if (storedMaxTokens == null) {
      maxTokens = defaultMaxTokens;
    } else if (migratedModel != storedModel &&
        storedMaxTokens == _legacyDefaultMaxTokens) {
      // 旧版默认 2048 在 DeepSeek V4.1 默认开启思考模式时容易在思考阶段耗尽并截断正文.
      maxTokens = defaultMaxTokens;
    } else {
      maxTokens = storedMaxTokens;
    }

    if (migratedModel != storedModel) {
      await prefs.setString(_kModel, migratedModel);
      if (maxTokens != storedMaxTokens) {
        await prefs.setInt(_kMaxTokens, maxTokens);
      }
    }

    final cfg = LLMConfig(
      endpoint: endpoint,
      model: migratedModel,
      temperature: prefs.getDouble(_kTemperature) ?? 0.8,
      maxTokens: maxTokens,
      reasoningEffort: ReasoningEffort.fromStorage(prefs.getString(_kReasoningEffort)),
    );
    try {
      cfg.apiKey = (await _secure.read(key: _kApiKeySecure)) ?? '';
    } catch (_) {
      // secure storage 在某些 desktop/web 平台不可用, 回退到不持久化的 key
      cfg.apiKey = '';
    }
    return cfg;
  }

  static Future<void> save(LLMConfig cfg) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kEndpoint, cfg.endpoint);
    await prefs.setString(_kModel, cfg.model);
    await prefs.setDouble(_kTemperature, cfg.temperature);
    await prefs.setInt(_kMaxTokens, cfg.maxTokens);
    await prefs.setString(_kReasoningEffort, cfg.reasoningEffort.apiValue);
    try {
      if (cfg.apiKey.isEmpty) {
        await _secure.delete(key: _kApiKeySecure);
      } else {
        await _secure.write(key: _kApiKeySecure, value: cfg.apiKey);
      }
    } catch (_) {
      // 写入 secure storage 失败 (例如 web 平台), 当前进程内的 key 仍有效.
    }
  }
}

class LLMPreset {
  final String label;
  final String endpoint;
  final String model;
  final int? defaultMaxTokens;
  final ReasoningEffort defaultReasoningEffort;

  const LLMPreset(
    this.label,
    this.endpoint,
    this.model, {
    this.defaultMaxTokens,
    this.defaultReasoningEffort = ReasoningEffort.auto,
  });
}

const List<LLMPreset> _commonPresets = [
  LLMPreset(
    'DeepSeek V4.1 Flash',
    'https://api.deepseek.com/v1',
    'deepseek-flash',
    defaultMaxTokens: 8192,
  ),
  LLMPreset(
    'DeepSeek V4 Pro',
    'https://api.deepseek.com/v1',
    'deepseek-v4-pro',
    defaultMaxTokens: 8192,
  ),
  LLMPreset(
    'OpenAI gpt-4o-mini',
    'https://api.openai.com/v1',
    'gpt-4o-mini',
    defaultMaxTokens: 4096,
  ),
  LLMPreset(
    'OpenAI gpt-4o',
    'https://api.openai.com/v1',
    'gpt-4o',
    defaultMaxTokens: 4096,
  ),
  LLMPreset(
    'Kimi 8k',
    'https://api.moonshot.cn/v1',
    'moonshot-v1-8k',
    defaultMaxTokens: 2048,
  ),
  LLMPreset(
    '智谱 GLM-4-Flash',
    'https://open.bigmodel.cn/api/paas/v4',
    'glm-4-flash',
    defaultMaxTokens: 2048,
  ),
  LLMPreset(
    'Ollama 本地',
    'http://localhost:11434/v1',
    'qwen2.5:7b',
    defaultMaxTokens: 4096,
  ),
];

List<LLMPreset> allPresets() => _commonPresets;
