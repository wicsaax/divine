// App 层面的偏好 (语言/主题/字号/通知/历史/...).
// 与 LLMConfig 分开, LLMConfig 只管模型连接.
//
// 全局通过 AppSettings.instance 拿, 改完调 save() 持久化 + notify().

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../tianfu/models.dart';

const _kLocale = 'app_locale';
const _kThemeMode = 'app_theme_mode';
const _kFontScale = 'app_font_scale';
const _kFgNotification = 'app_fg_notification';
const _kStreaming = 'app_streaming';
const _kSaveHistory = 'app_save_history';
const _kDefaultEngine = 'app_default_engine';
const _kTianfuMode = 'app_reasoning_mode_v2';
const _kActiveProfileId = 'app_active_profile_id';
const _kReasoningDepth = 'app_reasoning_depth_v2';
const _kAutoFollowChart = 'app_auto_follow_chart_v2';
const _kTimelineAutoSave = 'app_timeline_auto_save_v2';
const _kProactiveQuestions = 'app_proactive_questions_v2';
const _kPrivacyMode = 'app_privacy_mode_v2';
const _kQimenRegion = 'app_qimen_region_v2';
const _kQimenCity = 'app_qimen_city_v2';

enum AppThemeMode { system, light, dark }

extension on AppThemeMode {
  ThemeMode get materialMode => switch (this) {
        AppThemeMode.system => ThemeMode.system,
        AppThemeMode.light => ThemeMode.light,
        AppThemeMode.dark => ThemeMode.dark,
      };
}

class AppSettings extends ChangeNotifier {
  static final AppSettings instance = AppSettings._();
  AppSettings._();

  String _locale = 'zh';                   // 'zh' | 'en'
  AppThemeMode _themeMode = AppThemeMode.dark;
  double _fontScale = 1.0;                 // 0.9 / 1.0 / 1.15
  bool _fgNotification = true;             // 解读时挂前台服务通知 (Android)
  bool _streaming = true;                  // 流式输出
  bool _saveHistory = true;                // 自动存历史
  String? _defaultEngine;                  // 启动时默认引擎 id
  TianfuInferenceMode _tianfuMode = TianfuInferenceMode.harness;
  String? _activeProfileId;
  String _reasoningDepth = 'medium';       // 'low' | 'medium' | 'high'
  bool _autoFollowChart = true;            // 推演时自动切盘并高亮当前步骤
  bool _timelineAutoSave = true;           // 自动将关键节点沉淀到我的记忆
  bool _proactiveQuestions = true;         // 条件不足时先反问澄清
  bool _privacyMode = false;               // 隐私模式: 不持久化历史与记忆
  String _qimenRegion = 'china';           // 'china' | 'overseas'
  String? _qimenCity;                      // 占问地点城市 (用于真太阳时修正)

  String get locale => _locale;
  AppThemeMode get themeMode => _themeMode;
  ThemeMode get materialThemeMode => _themeMode.materialMode;
  double get fontScale => _fontScale;
  bool get fgNotification => _fgNotification;
  bool get streaming => _streaming;
  bool get saveHistory => _saveHistory;
  String? get defaultEngine => _defaultEngine;
  TianfuInferenceMode get tianfuMode => _tianfuMode;
  String? get activeProfileId => _activeProfileId;
  String get reasoningDepth => _reasoningDepth;
  bool get autoFollowChart => _autoFollowChart;
  bool get timelineAutoSave => _timelineAutoSave;
  bool get proactiveQuestions => _proactiveQuestions;
  bool get privacyMode => _privacyMode;
  String get qimenRegion => _qimenRegion;
  String? get qimenCity => _qimenCity;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _locale = prefs.getString(_kLocale) ?? 'zh';
    final rawTheme = prefs.getInt(_kThemeMode);
    _themeMode = rawTheme == null
        ? AppThemeMode.dark
        : AppThemeMode.values[rawTheme.clamp(0, AppThemeMode.values.length - 1)];
    _fontScale = prefs.getDouble(_kFontScale) ?? 1.0;
    _fgNotification = prefs.getBool(_kFgNotification) ?? true;
    _streaming = prefs.getBool(_kStreaming) ?? true;
    _saveHistory = prefs.getBool(_kSaveHistory) ?? true;
    _defaultEngine = prefs.getString(_kDefaultEngine);
    final rawMode = prefs.getString(_kTianfuMode);
    _tianfuMode = rawMode == null
        ? TianfuInferenceMode.harness
        : TianfuInferenceMode.fromStorage(rawMode);
    _activeProfileId = prefs.getString(_kActiveProfileId);
    _reasoningDepth = prefs.getString(_kReasoningDepth) ?? 'medium';
    _autoFollowChart = prefs.getBool(_kAutoFollowChart) ?? true;
    _timelineAutoSave = prefs.getBool(_kTimelineAutoSave) ?? true;
    _proactiveQuestions = prefs.getBool(_kProactiveQuestions) ?? true;
    _privacyMode = prefs.getBool(_kPrivacyMode) ?? false;
    _qimenRegion = prefs.getString(_kQimenRegion) ?? 'china';
    _qimenCity = prefs.getString(_kQimenCity);
    notifyListeners();
  }

  Future<void> setLocale(String v) async {
    if (v == _locale) return;
    _locale = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kLocale, v);
    notifyListeners();
  }

  Future<void> setThemeMode(AppThemeMode v) async {
    if (v == _themeMode) return;
    _themeMode = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kThemeMode, v.index);
    notifyListeners();
  }

  Future<void> setFontScale(double v) async {
    if (v == _fontScale) return;
    _fontScale = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_kFontScale, v);
    notifyListeners();
  }

  Future<void> setFgNotification(bool v) async {
    if (v == _fgNotification) return;
    _fgNotification = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kFgNotification, v);
    notifyListeners();
  }

  Future<void> setStreaming(bool v) async {
    if (v == _streaming) return;
    _streaming = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kStreaming, v);
    notifyListeners();
  }

  Future<void> setSaveHistory(bool v) async {
    if (v == _saveHistory) return;
    _saveHistory = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kSaveHistory, v);
    notifyListeners();
  }

  Future<void> setDefaultEngine(String? v) async {
    if (v == _defaultEngine) return;
    _defaultEngine = v;
    final prefs = await SharedPreferences.getInstance();
    if (v == null) {
      await prefs.remove(_kDefaultEngine);
    } else {
      await prefs.setString(_kDefaultEngine, v);
    }
    notifyListeners();
  }

  Future<void> setTianfuMode(TianfuInferenceMode v) async {
    if (v == _tianfuMode) return;
    _tianfuMode = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kTianfuMode, v.storageKey);
    notifyListeners();
  }

  Future<void> setActiveProfileId(String? v) async {
    if (v == _activeProfileId) return;
    _activeProfileId = v;
    final prefs = await SharedPreferences.getInstance();
    if (v == null || v.isEmpty) {
      await prefs.remove(_kActiveProfileId);
    } else {
      await prefs.setString(_kActiveProfileId, v);
    }
    notifyListeners();
  }

  Future<void> setReasoningDepth(String v) async {
    if (v == _reasoningDepth) return;
    _reasoningDepth = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kReasoningDepth, v);
    notifyListeners();
  }

  Future<void> setAutoFollowChart(bool v) async {
    if (v == _autoFollowChart) return;
    _autoFollowChart = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kAutoFollowChart, v);
    notifyListeners();
  }

  Future<void> setTimelineAutoSave(bool v) async {
    if (v == _timelineAutoSave) return;
    _timelineAutoSave = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kTimelineAutoSave, v);
    notifyListeners();
  }

  Future<void> setProactiveQuestions(bool v) async {
    if (v == _proactiveQuestions) return;
    _proactiveQuestions = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kProactiveQuestions, v);
    notifyListeners();
  }

  Future<void> setPrivacyMode(bool v) async {
    if (v == _privacyMode) return;
    _privacyMode = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kPrivacyMode, v);
    notifyListeners();
  }

  Future<void> setQimenLocation({required String region, String? city}) async {
    _qimenRegion = region;
    _qimenCity = (city != null && city.trim().isNotEmpty) ? city.trim() : null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kQimenRegion, _qimenRegion);
    if (_qimenCity == null) {
      await prefs.remove(_kQimenCity);
    } else {
      await prefs.setString(_kQimenCity, _qimenCity!);
    }
    notifyListeners();
  }

  /// 清空全部 App 偏好 + 占卜历史 + 档案 + LLM 配置.
  /// 谨慎调用, UI 上必须二次确认.
  Future<void> wipeAll() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    _locale = 'zh';
    _themeMode = AppThemeMode.dark;
    _fontScale = 1.0;
    _fgNotification = true;
    _streaming = true;
    _saveHistory = true;
    _defaultEngine = null;
    _tianfuMode = TianfuInferenceMode.harness;
    _activeProfileId = null;
    _reasoningDepth = 'medium';
    _autoFollowChart = true;
    _timelineAutoSave = true;
    _proactiveQuestions = true;
    _privacyMode = false;
    _qimenRegion = 'china';
    _qimenCity = null;
    notifyListeners();
  }
}
