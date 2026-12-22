// HomeOS 账号鉴权与云端双向同步引擎 (支持鸿蒙原生一键免密接力 + 独立登录 + 双路选路 + 账号隔离).
// 严格遵循零硬编码隐私原则：不内置任何个人域名、内网 IP 或账号凭据.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../llm/config.dart';
import '../tianfu/models.dart';
import 'app_settings.dart';
import 'focus_store.dart';
import 'history.dart';
import 'memory_store.dart';
import 'profile.dart';

const _kHomeOsMeta = 'homeos_sync_meta_v1';
const _kHomeOsTokenSecure = 'homeos_sync_token_v1';
const _kHomeOsTokenFallback = 'homeos_sync_token_fallback_v1';
const _kSyncedAccountUser = 'homeos_synced_username_v1';

class HomeOsAccountSession {
  final String lanUrl;
  final String wanUrl;
  final String activeBaseUrl;
  final String username;
  final String displayName;
  final String sessionToken;
  final String csrf;

  const HomeOsAccountSession({
    this.lanUrl = '',
    this.wanUrl = '',
    this.activeBaseUrl = '',
    required this.username,
    required this.displayName,
    required this.sessionToken,
    this.csrf = '',
  });

  bool get isValid =>
      username.isNotEmpty &&
      sessionToken.isNotEmpty &&
      (activeBaseUrl.isNotEmpty || lanUrl.isNotEmpty || wanUrl.isNotEmpty);

  HomeOsAccountSession copyWith({
    String? lanUrl,
    String? wanUrl,
    String? activeBaseUrl,
    String? username,
    String? displayName,
    String? sessionToken,
    String? csrf,
  }) =>
      HomeOsAccountSession(
        lanUrl: lanUrl ?? this.lanUrl,
        wanUrl: wanUrl ?? this.wanUrl,
        activeBaseUrl: activeBaseUrl ?? this.activeBaseUrl,
        username: username ?? this.username,
        displayName: displayName ?? this.displayName,
        sessionToken: sessionToken ?? this.sessionToken,
        csrf: csrf ?? this.csrf,
      );

  Map<String, dynamic> toPublicMetaJson() => {
        'lanUrl': lanUrl,
        'wanUrl': wanUrl,
        'activeBaseUrl': activeBaseUrl,
        'username': username,
        'displayName': displayName,
        'csrf': csrf,
      };
}

class HomeOsLoginOutcome {
  final bool ok;
  final bool requireTotp;
  final String message;

  const HomeOsLoginOutcome({
    required this.ok,
    this.requireTotp = false,
    this.message = '',
  });
}

class HomeOsSyncService extends ChangeNotifier {
  static final HomeOsSyncService instance = HomeOsSyncService._();
  HomeOsSyncService._();

  static const _channel = MethodChannel('top.heshuyi.divine/homeos_handoff');
  static const _secure = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  HomeOsAccountSession? _session;
  bool _syncing = false;
  DateTime? _lastSyncAt;
  String? _lastError;
  bool _proxyAvailable = false;

  HomeOsAccountSession? get session => _session;
  bool get isLinked => _session?.isValid ?? false;
  bool get syncing => _syncing;
  DateTime? get lastSyncAt => _lastSyncAt;
  String? get lastError => _lastError;
  bool get proxyAvailable => _proxyAvailable;

  String get activeBaseUrl {
    final s = _session;
    if (s == null) return '';
    if (s.activeBaseUrl.isNotEmpty) return s.activeBaseUrl;
    if (s.lanUrl.isNotEmpty) return s.lanUrl;
    return s.wanUrl;
  }

  static String normalizeUrl(String raw) {
    var u = raw.trim();
    if (u.isEmpty) return '';
    if (!u.startsWith('http://') && !u.startsWith('https://')) {
      u = 'https://$u';
    }
    return u.replaceAll(RegExp(r'/+$'), '');
  }

  Future<void> init() async {
    await _loadSavedSession();
    _registerHandoffListener();
    await _checkPendingHandoff();
    if (isLinked) {
      await _resolveBestBaseUrl();
      await _refreshCsrfAndVerify();
    }
  }

  void _registerHandoffListener() {
    if (kIsWeb) return;
    try {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'onHandoff' && call.arguments is Map) {
          await applyHandoff(Map<String, dynamic>.from(call.arguments as Map));
        }
      });
    } catch (_) {}
  }

  Future<void> _checkPendingHandoff() async {
    if (kIsWeb) return;
    try {
      final raw = await _channel.invokeMethod<dynamic>('getPendingHandoff');
      if (raw is Map && raw.isNotEmpty) {
        await applyHandoff(Map<String, dynamic>.from(raw));
      }
    } catch (_) {
      // Non-HarmonyOS platform or channel unavailable
    }
  }

  /// 接收来自 `homeos-harmony` 拉起时传递的免密账号与服务器参数.
  Future<void> applyHandoff(Map<String, dynamic> params) async {
    final token = (params['homeosToken']?.toString() ?? '').trim();
    final uname = (params['homeosUsername']?.toString() ?? '').trim();
    final lan = normalizeUrl(params['homeosLanUrl']?.toString() ?? '');
    final wan = normalizeUrl(params['homeosWanUrl']?.toString() ?? '');
    final csrf = (params['homeosCsrf']?.toString() ?? '').trim();
    final dname = (params['homeosDisplayName']?.toString() ?? '').trim();
    if (token.isEmpty || uname.isEmpty || (lan.isEmpty && wan.isEmpty)) return;

    final next = HomeOsAccountSession(
      lanUrl: lan,
      wanUrl: wan,
      activeBaseUrl: lan.isNotEmpty ? lan : wan,
      username: uname,
      displayName: dname.isNotEmpty ? dname : uname,
      sessionToken: token,
      csrf: csrf,
    );
    await _switchToSession(next);
    await _resolveBestBaseUrl();
    await _refreshCsrfAndVerify();
    await syncAll();
  }

  Future<void> _loadSavedSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final metaStr = prefs.getString(_kHomeOsMeta);
      if (metaStr == null || metaStr.isEmpty) return;
      final meta = jsonDecode(metaStr) as Map<String, dynamic>;
      String tok = '';
      try {
        tok = (await _secure.read(key: _kHomeOsTokenSecure)) ?? '';
      } catch (_) {}
      if (tok.isEmpty) {
        tok = prefs.getString(_kHomeOsTokenFallback) ?? '';
      }
      if (tok.isEmpty) return;
      _session = HomeOsAccountSession(
        lanUrl: (meta['lanUrl'] as String?) ?? '',
        wanUrl: (meta['wanUrl'] as String?) ?? '',
        activeBaseUrl: (meta['activeBaseUrl'] as String?) ?? '',
        username: (meta['username'] as String?) ?? '',
        displayName: (meta['displayName'] as String?) ?? '',
        sessionToken: tok,
        csrf: (meta['csrf'] as String?) ?? '',
      );
      if (!_session!.isValid) _session = null;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _saveSession(HomeOsAccountSession s) async {
    _session = s;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kHomeOsMeta, jsonEncode(s.toPublicMetaJson()));
    bool secOk = false;
    try {
      await _secure.write(key: _kHomeOsTokenSecure, value: s.sessionToken);
      secOk = (await _secure.read(key: _kHomeOsTokenSecure)) == s.sessionToken;
      if (secOk) await prefs.remove(_kHomeOsTokenFallback);
    } catch (_) {}
    if (!secOk) {
      await prefs.setString(_kHomeOsTokenFallback, s.sessionToken);
    }
    notifyListeners();
  }

  /// 严格账号隔离：切换到不同 HomeOS 账号时自动清空上一账号的本地缓存再拉取新账号云端数据.
  Future<void> _switchToSession(HomeOsAccountSession next) async {
    final prefs = await SharedPreferences.getInstance();
    final prevUser = prefs.getString(_kSyncedAccountUser) ?? '';
    if (prevUser.isNotEmpty && prevUser != next.username) {
      await prefs.remove('birth_profiles_v1');
      await prefs.remove('divine_history_v1');
      await prefs.remove('divine_memory_v1');
      await prefs.remove('divine_focus_v1');
      await AppSettings.instance.setActiveProfileId(null);
    }
    await prefs.setString(_kSyncedAccountUser, next.username);
    await _saveSession(next);
  }

  Future<void> unlinkAccount({bool clearLocalData = true}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kHomeOsMeta);
    await prefs.remove(_kHomeOsTokenFallback);
    try {
      await _secure.delete(key: _kHomeOsTokenSecure);
    } catch (_) {}
    if (clearLocalData) {
      await prefs.remove('birth_profiles_v1');
      await prefs.remove('divine_history_v1');
      await prefs.remove('divine_memory_v1');
      await prefs.remove('divine_focus_v1');
      await prefs.remove(_kSyncedAccountUser);
      await AppSettings.instance.setActiveProfileId(null);
    }
    _session = null;
    _proxyAvailable = false;
    _lastError = null;
    notifyListeners();
  }

  /// 独立登录 HomeOS（获取鸿蒙永久设备会话令牌）.
  Future<HomeOsLoginOutcome> login({
    required String serverUrl,
    String wanUrl = '',
    required String username,
    required String password,
    String totpCode = '',
  }) async {
    final primary = normalizeUrl(serverUrl);
    final secondary = normalizeUrl(wanUrl);
    if (primary.isEmpty) {
      return const HomeOsLoginOutcome(ok: false, message: '请填写 HomeOS 服务器地址');
    }
    final client = http.Client();
    try {
      final resp = await client
          .post(
            Uri.parse('$primary/api/auth/login'),
            headers: const {
              'Content-Type': 'application/json',
              'X-HomeOS-Client': 'harmonyos',
              'X-HomeOS-Device': 'divine-harmonyos',
            },
            body: jsonEncode({
              'username': username.trim(),
              'password': password,
              'totp_code': totpCode.trim(),
              'device_name': 'divine HarmonyOS',
            }),
          )
          .timeout(const Duration(seconds: 12));
      final body = jsonDecode(utf8.decode(resp.bodyBytes));
      if (resp.statusCode != 200) {
        final msg = (body is Map ? body['detail'] : null)?.toString() ??
            '登录失败 (HTTP ${resp.statusCode})';
        return HomeOsLoginOutcome(ok: false, message: msg);
      }
      if (body is Map && body['require_totp'] == true) {
        return const HomeOsLoginOutcome(
          ok: false,
          requireTotp: true,
          message: '该账号已开启 2FA，请输入 6 位动态验证码',
        );
      }
      if (body is! Map || body['ok'] != true) {
        return const HomeOsLoginOutcome(ok: false, message: '服务器返回异常');
      }
      final tok = (body['session_token'] as String?) ?? '';
      if (tok.isEmpty) {
        return const HomeOsLoginOutcome(ok: false, message: '未获取到设备会话令牌');
      }
      final isLanPrimary = _looksLan(primary);
      final sess = HomeOsAccountSession(
        lanUrl: isLanPrimary ? primary : secondary,
        wanUrl: isLanPrimary ? secondary : primary,
        activeBaseUrl: primary,
        username: (body['username'] as String?) ?? username.trim(),
        displayName: (body['display_name'] as String?) ?? username.trim(),
        sessionToken: tok,
        csrf: (body['csrf'] as String?) ?? '',
      );
      await _switchToSession(sess);
      await syncAll();
      return HomeOsLoginOutcome(ok: true, message: '已绑定 HomeOS 账号 ${sess.displayName}');
    } catch (e) {
      return HomeOsLoginOutcome(ok: false, message: '连接服务器失败: $e');
    } finally {
      client.close();
    }
  }

  static bool _looksLan(String url) {
    final host = Uri.tryParse(url)?.host ?? '';
    return host == 'localhost' ||
        host.startsWith('10.') ||
        host.startsWith('192.168.') ||
        host.startsWith('172.');
  }

  Future<void> _resolveBestBaseUrl() async {
    final s = _session;
    if (s == null) return;
    final candidates = <String>[
      if (s.lanUrl.isNotEmpty) s.lanUrl,
      if (s.wanUrl.isNotEmpty && s.wanUrl != s.lanUrl) s.wanUrl,
      if (s.activeBaseUrl.isNotEmpty &&
          s.activeBaseUrl != s.lanUrl &&
          s.activeBaseUrl != s.wanUrl)
        s.activeBaseUrl,
    ];
    if (candidates.length <= 1) return;
    final client = http.Client();
    try {
      for (final c in candidates) {
        try {
          final r = await client
              .get(Uri.parse('$c/api/health'))
              .timeout(const Duration(seconds: 2));
          if (r.statusCode == 200) {
            if (c != s.activeBaseUrl) {
              await _saveSession(s.copyWith(activeBaseUrl: c));
            }
            return;
          }
        } catch (_) {}
      }
    } finally {
      client.close();
    }
  }

  Map<String, String> authHeaders({bool mutating = false}) {
    final s = _session;
    if (s == null) return const {};
    return {
      'Authorization': 'Bearer ${s.sessionToken}',
      'Cookie': 'homeos_sid=${s.sessionToken}',
      if (mutating && s.csrf.isNotEmpty) 'X-CSRF-Token': s.csrf,
    };
  }

  Future<bool> _refreshCsrfAndVerify() async {
    final base = activeBaseUrl;
    if (base.isEmpty || _session == null) return false;
    final client = http.Client();
    try {
      final resp = await client
          .get(
            Uri.parse('$base/api/auth/me'),
            headers: {
              ...authHeaders(),
              'X-HomeOS-Client': 'harmonyos',
            },
          )
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode != 200) return false;
      final data = jsonDecode(utf8.decode(resp.bodyBytes));
      if (data is Map && data['authenticated'] == true) {
        final next = _session!.copyWith(
          username: (data['username'] as String?) ?? _session!.username,
          displayName: (data['display_name'] as String?) ?? _session!.displayName,
          csrf: (data['csrf'] as String?) ?? _session!.csrf,
        );
        await _saveSession(next);
        return true;
      }
    } catch (_) {} finally {
      client.close();
    }
    return false;
  }

  /// 构建免密直连 HomeOS 内置 DeepSeek 代理的 LLMConfig（手机端免填 API Key）.
  LLMConfig? buildProxyLlmConfig() {
    if (!isLinked || activeBaseUrl.isEmpty) return null;
    return LLMConfig(
      endpoint: '$activeBaseUrl/api/divine/v1',
      model: defaultDeepSeekModel,
      apiKey: homeOsProxyApiKey,
      temperature: 0.8,
      maxTokens: defaultMaxTokens,
      reasoningEffort: ReasoningEffort.auto,
      extraHeaders: authHeaders(mutating: true),
    );
  }

  /// 双向全量同步：拉取 HomeOS 当前账号的档案、对话历史、收藏、记忆、关注与设置，并上传本地离线新增项.
  Future<bool> syncAll() async {
    if (!isLinked || _syncing) return false;
    _syncing = true;
    _lastError = null;
    notifyListeners();
    final client = http.Client();
    try {
      await _resolveBestBaseUrl();
      final base = activeBaseUrl;
      if (base.isEmpty) return false;
      if ((_session?.csrf ?? '').isEmpty) {
        await _refreshCsrfAndVerify();
      }
      final resp = await client
          .get(Uri.parse('$base/api/divine/bootstrap'), headers: authHeaders())
          .timeout(const Duration(seconds: 12));
      if (resp.statusCode == 401 || resp.statusCode == 403) {
        final ok = await _refreshCsrfAndVerify();
        if (!ok) {
          _lastError = 'HomeOS 会话已失效，请重新绑定';
          return false;
        }
      }
      if (resp.statusCode != 200) {
        _lastError = '同步失败 (HTTP ${resp.statusCode})';
        return false;
      }
      final data = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      _proxyAvailable = data['proxyAvailable'] == true;

      // 1. 双向合并 Profiles
      final remoteProfiles = ((data['profiles'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => BirthProfile.fromJson(Map<String, dynamic>.from(m)))
          .toList();
      final localProfiles = await ProfileStore.loadAll();
      final remotePids = remoteProfiles.map((p) => p.id).toSet();
      final mergedProfiles = <BirthProfile>[...remoteProfiles];
      for (final lp in localProfiles) {
        if (!remotePids.contains(lp.id)) {
          mergedProfiles.add(lp);
          await _postJson(client, '$base/api/divine/profiles', lp.toJson());
        }
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'birth_profiles_v1',
        jsonEncode(mergedProfiles.map((e) => e.toJson()).toList()),
      );

      // 2. 双向合并 Sessions (对话历史 & 收藏)
      final remoteSessions = <ReadingRecord>[];
      for (final item in ((data['sessions'] as List?) ?? const [])) {
        if (item is Map) {
          try {
            remoteSessions.add(ReadingRecord.fromJson(Map<String, dynamic>.from(item)));
          } catch (_) {}
        }
      }
      final localSessions = await HistoryStore.loadAll();
      final byId = <String, ReadingRecord>{
        for (final s in localSessions) s.id: s,
      };
      final remoteSids = <String>{};
      for (final rs in remoteSessions) {
        remoteSids.add(rs.id);
        final loc = byId[rs.id];
        if (loc == null || rs.messages.length >= loc.messages.length) {
          byId[rs.id] = rs;
        } else {
          // Local has more messages (offline turn): push up
          await _postJson(client, '$base/api/divine/sessions', loc.toJson());
        }
      }
      for (final ls in localSessions) {
        if (!remoteSids.contains(ls.id)) {
          await _postJson(client, '$base/api/divine/sessions', ls.toJson());
        }
      }
      final mergedSessions = byId.values.toList()
        ..sort((a, b) => a.ts.compareTo(b.ts));
      if (mergedSessions.length > 100) {
        mergedSessions.removeRange(0, mergedSessions.length - 100);
      }
      await prefs.setString(
        'divine_history_v1',
        jsonEncode(mergedSessions.map((e) => e.toJson()).toList()),
      );

      // 3. 双向合并 Memories
      final remoteMems = ((data['memories'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => MemoryEvent(
                id: (m['id'] as String?) ?? '',
                profileId: (m['profileId'] as String?) ??
                    (mergedProfiles.isNotEmpty ? mergedProfiles.first.id : ''),
                dateLabel: (m['eventDate'] as String?) ?? '',
                title: (m['title'] as String?) ?? '',
                detail: (m['detail'] as String?) ?? '',
                source: (m['category'] as String?) ?? 'manual',
                createdAt: DateTime.tryParse((m['createdAt'] as String?) ?? '') ??
                    DateTime.now(),
              ))
          .toList();
      final localMems = await MemoryStore.loadAll();
      final memById = <String, MemoryEvent>{for (final m in remoteMems) m.id: m};
      for (final lm in localMems) {
        if (!memById.containsKey(lm.id)) {
          memById[lm.id] = lm;
          await _postJson(client, '$base/api/divine/memories', {
            'id': lm.id,
            'profileId': lm.profileId,
            'category': lm.source == 'manual' ? '事件' : lm.source,
            'title': lm.title,
            'eventDate': lm.dateLabel,
            'detail': lm.detail,
            'createdAt': lm.createdAt.toIso8601String(),
          });
        }
      }
      await prefs.setString(
        'divine_memory_v1',
        jsonEncode(memById.values.map((e) => e.toJson()).toList()),
      );

      // 4. 合并 Focuses
      final remoteFoc = ((data['focuses'] as List?) ?? const [])
          .whereType<Map>()
          .map((f) => FocusTracker(
                id: (f['id'] as String?) ?? '',
                profileId: (f['profileId'] as String?) ??
                    (mergedProfiles.isNotEmpty ? mergedProfiles.first.id : ''),
                title: (f['title'] as String?) ?? '',
                category: (f['category'] as String?) ?? '事业',
                description: (f['notes'] as String?) ?? '',
                createdAt: DateTime.tryParse((f['createdAt'] as String?) ?? '') ??
                    DateTime.now(),
              ))
          .toList();
      final localFoc = await FocusStore.loadAll();
      final focById = <String, FocusTracker>{for (final f in localFoc) f.id: f};
      for (final rf in remoteFoc) {
        focById.putIfAbsent(rf.id, () => rf);
      }
      await prefs.setString(
        'divine_focus_v1',
        jsonEncode(focById.values.map((e) => e.toJson()).toList()),
      );

      // 5. 同步关键偏好设置
      final rs = data['settings'];
      if (rs is Map) {
        final activePid = rs['activeProfileId'] as String?;
        if (activePid != null && activePid.isNotEmpty) {
          await AppSettings.instance.setActiveProfileId(activePid);
        }
        final modeStr = rs['tianfuMode'] as String?;
        if (modeStr != null) {
          await AppSettings.instance
              .setTianfuMode(TianfuInferenceMode.fromStorage(modeStr));
        }
        final depth = rs['reasoningDepth'] as String?;
        if (depth != null && depth.isNotEmpty) {
          await AppSettings.instance.setReasoningDepth(depth);
        }
      }

      _lastSyncAt = DateTime.now();
      return true;
    } catch (e) {
      _lastError = '同步异常: $e';
      return false;
    } finally {
      client.close();
      _syncing = false;
      notifyListeners();
    }
  }

  Future<void> _postJson(http.Client client, String url, Map<String, dynamic> body) async {
    try {
      await client
          .post(
            Uri.parse(url),
            headers: {
              'Content-Type': 'application/json',
              ...authHeaders(mutating: true),
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 8));
    } catch (_) {}
  }

  Future<void> pushProfile(BirthProfile p) async {
    if (!isLinked) return;
    final c = http.Client();
    try {
      await _postJson(c, '$activeBaseUrl/api/divine/profiles', p.toJson());
    } finally {
      c.close();
    }
  }

  Future<void> pushDeleteProfile(String id) async {
    if (!isLinked) return;
    final c = http.Client();
    try {
      await c
          .delete(
            Uri.parse('$activeBaseUrl/api/divine/profiles/${Uri.encodeComponent(id)}'),
            headers: authHeaders(mutating: true),
          )
          .timeout(const Duration(seconds: 6));
    } catch (_) {} finally {
      c.close();
    }
  }

  Future<void> pushSession(ReadingRecord r) async {
    if (!isLinked) return;
    final c = http.Client();
    try {
      await _postJson(c, '$activeBaseUrl/api/divine/sessions', r.toJson());
    } finally {
      c.close();
    }
  }

  Future<void> pushDeleteSession(String id) async {
    if (!isLinked) return;
    final c = http.Client();
    try {
      await c
          .delete(
            Uri.parse('$activeBaseUrl/api/divine/sessions/${Uri.encodeComponent(id)}'),
            headers: authHeaders(mutating: true),
          )
          .timeout(const Duration(seconds: 6));
    } catch (_) {} finally {
      c.close();
    }
  }

  Future<void> pushMemory(MemoryEvent m) async {
    if (!isLinked) return;
    final c = http.Client();
    try {
      await _postJson(c, '$activeBaseUrl/api/divine/memories', {
        'id': m.id,
        'profileId': m.profileId,
        'category': m.source == 'manual' ? '事件' : m.source,
        'title': m.title,
        'eventDate': m.dateLabel,
        'detail': m.detail,
        'createdAt': m.createdAt.toIso8601String(),
      });
    } finally {
      c.close();
    }
  }

  Future<void> pushDeleteMemory(String id) async {
    if (!isLinked) return;
    final c = http.Client();
    try {
      await c
          .delete(
            Uri.parse('$activeBaseUrl/api/divine/memories/${Uri.encodeComponent(id)}'),
            headers: authHeaders(mutating: true),
          )
          .timeout(const Duration(seconds: 6));
    } catch (_) {} finally {
      c.close();
    }
  }

  Future<void> pushFocus(FocusTracker f) async {
    if (!isLinked) return;
    final c = http.Client();
    try {
      await _postJson(c, '$activeBaseUrl/api/divine/focuses', {
        'id': f.id,
        'profileId': f.profileId,
        'title': f.title,
        'category': f.category,
        'notes': f.description,
        'active': true,
        'createdAt': f.createdAt.toIso8601String(),
      });
    } finally {
      c.close();
    }
  }

  Future<void> pushDeleteFocus(String id) async {
    if (!isLinked) return;
    final c = http.Client();
    try {
      await c
          .delete(
            Uri.parse('$activeBaseUrl/api/divine/focuses/${Uri.encodeComponent(id)}'),
            headers: authHeaders(mutating: true),
          )
          .timeout(const Duration(seconds: 6));
    } catch (_) {} finally {
      c.close();
    }
  }

  Future<void> pushSettings(Map<String, dynamic> patch) async {
    if (!isLinked) return;
    final c = http.Client();
    try {
      await c
          .put(
            Uri.parse('$activeBaseUrl/api/divine/settings'),
            headers: {
              'Content-Type': 'application/json',
              ...authHeaders(mutating: true),
            },
            body: jsonEncode(patch),
          )
          .timeout(const Duration(seconds: 6));
    } catch (_) {} finally {
      c.close();
    }
  }
}
