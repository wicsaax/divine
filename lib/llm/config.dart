// LLM 配置 model.
//
// API key 通过 flutter_secure_storage 存到系统 keychain (iOS) / keystore (Android).
// 其他非敏感字段走 shared_preferences (key/value, 写入 plist/SharedPreferences).

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'protocol.dart';

export 'protocol.dart';

const String _kEndpoint = 'llm_endpoint';
const String _kModel = 'llm_model';
const String _kTemperature = 'llm_temperature';
const String _kMaxTokens = 'llm_max_tokens';
const String _kReasoningEffort = 'llm_reasoning_effort';
const String _kApiKeySecure = 'llm_api_key';
// 当某些平台 (如未适配的桌面端/异常 keystore) 的 secure storage 不可用时的私有沙箱兜底键.
// 导出备份时会被过滤, 避免明文导出.
const String kApiKeyFallbackPrefKey = 'llm_api_key_fallback';

const int _legacyDefaultMaxTokens = 2048;

class LLMConfig extends LLMConnectionOptions {
  LLMConfig({
    super.endpoint = defaultDeepSeekEndpoint,
    super.model = defaultDeepSeekModel,
    super.apiKey = '',
    super.temperature = 0.8,
    super.maxTokens = defaultMaxTokens,
    super.reasoningEffort = ReasoningEffort.auto,
    super.extraHeaders = const {},
  });

  LLMConfig copy() => LLMConfig(
        endpoint: endpoint,
        model: model,
        apiKey: apiKey,
        temperature: temperature,
        maxTokens: maxTokens,
        reasoningEffort: reasoningEffort,
        extraHeaders: Map<String, String>.from(extraHeaders),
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
    String key = '';
    bool secureAvailable = false;
    try {
      key = (await _secure.read(key: _kApiKeySecure)) ?? '';
      secureAvailable = true;
    } catch (_) {
      key = '';
    }
    if (key.isEmpty) {
      final fallback = prefs.getString(kApiKeyFallbackPrefKey) ?? '';
      if (fallback.isNotEmpty) {
        key = fallback;
        // 如果 secure storage 现已可用, 自动将兜底 key 迁移回加密存储.
        if (secureAvailable) {
          try {
            await _secure.write(key: _kApiKeySecure, value: fallback);
            final verified = await _secure.read(key: _kApiKeySecure);
            if (verified == fallback) {
              await prefs.remove(kApiKeyFallbackPrefKey);
            }
          } catch (_) {}
        }
      }
    }
    cfg.apiKey = key;
    if (kIsWeb && Uri.base.path.startsWith('/app/divine')) {
      if (cfg.isHomeOsProxy) {
        cfg.endpoint = Uri.base.resolve('/app/divine/api/v1').toString();
      } else if (cfg.apiKey.isEmpty) {
        final auto = await detectHomeOsProxy();
        if (auto != null) return auto;
      }
    }
    return cfg;
  }

  /// 检测当前 Web 宿主是否为 HomeOS (`/app/divine/`) 且已提供内置 DeepSeek 免密代理.
  static Future<LLMConfig?> detectHomeOsProxy() async {
    if (!kIsWeb || !Uri.base.path.startsWith('/app/divine')) return null;
    final client = http.Client();
    try {
      final resp = await client
          .get(Uri.base.resolve('/app/divine/api/v1/config'))
          .timeout(const Duration(seconds: 2));
      if (resp.statusCode != 200) return null;
      final data = jsonDecode(utf8.decode(resp.bodyBytes));
      if (data is! Map || data['proxy_available'] != true) return null;
      final model = (data['default_model'] as String?)?.trim();
      return LLMConfig(
        endpoint: Uri.base.resolve('/app/divine/api/v1').toString(),
        model: (model != null && model.isNotEmpty) ? model : defaultDeepSeekModel,
        apiKey: homeOsProxyApiKey,
        temperature: 0.8,
        maxTokens: defaultMaxTokens,
        reasoningEffort: ReasoningEffort.auto,
      );
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  static Future<void> save(LLMConfig cfg) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kEndpoint, cfg.endpoint);
    await prefs.setString(_kModel, cfg.model);
    await prefs.setDouble(_kTemperature, cfg.temperature);
    await prefs.setInt(_kMaxTokens, cfg.maxTokens);
    await prefs.setString(_kReasoningEffort, cfg.reasoningEffort.apiValue);
    bool secureSaved = false;
    try {
      if (cfg.apiKey.isEmpty) {
        await _secure.delete(key: _kApiKeySecure);
        await prefs.remove(kApiKeyFallbackPrefKey);
        secureSaved = true;
      } else {
        await _secure.write(key: _kApiKeySecure, value: cfg.apiKey);
        final verified = await _secure.read(key: _kApiKeySecure);
        if (verified == cfg.apiKey) {
          secureSaved = true;
          await prefs.remove(kApiKeyFallbackPrefKey);
        }
      }
    } catch (_) {
      secureSaved = false;
    }
    if (!secureSaved && cfg.apiKey.isNotEmpty) {
      await prefs.setString(kApiKeyFallbackPrefKey, cfg.apiKey);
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
