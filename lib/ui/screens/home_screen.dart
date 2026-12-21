// divine 主工作台（全面重构版）:
//   - 对话优先 + 实时动态三合一命盘（紫微斗数 | 八字奇门 | 分析报告）
//   - 宽屏 (HomeOS 网页端 ≥ 880px): 左侧会话栏 + 中央对话流 + 右侧实时联动命盘分栏
//   - 窄屏 (纯血鸿蒙端 / 手机端 < 880px): 全屏对话 + 顶部实时命盘状态条 + 全屏命盘弹窗 (含 × 关闭)
//   - 原有 15 种非重叠占卜法（是否占卜、塔罗、六爻、梅花、占星、解梦等）统一收敛至「其他占卜」入口。

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../core/divination.dart';
import '../../core/qimen.dart';
import '../../core/tianfu_engine.dart';
import '../../i18n/strings.dart';
import '../../llm/client.dart';
import '../../llm/config.dart';
import '../../llm/stream_service.dart';
import '../../storage/app_settings.dart';
import '../../storage/history.dart';
import '../../storage/profile.dart';
import '../../storage/prompt_store.dart';
import '../../tianfu/distilled_prompt.dart';
import '../../tianfu/harness_orchestrator.dart';
import '../../tianfu/models.dart';
import '../../tianfu/rule_pruner.dart';
import '../widgets/tianfu_trace_panel.dart';
import '../widgets/tianfu_tri_chart_widget.dart';
import 'history_screen.dart';
import 'other_divination_screen.dart';
import 'profiles_screen.dart';
import 'reading_screen.dart';
import 'settings_screen.dart';

const Color _kBrandAccent = Color(0xFF7A4E1D);

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.config});
  final LLMConfig config;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  final _inputCtl = TextEditingController();
  final _inputFocus = FocusNode();
  final _scrollCtl = ScrollController();

  late LLMConfig _config = widget.config;
  late TianfuInferenceMode _mode = AppSettings.instance.tianfuMode;
  bool _autoOpenedDefault = false;

  List<BirthProfile> _profiles = [];
  BirthProfile? _activeProfile;
  List<ReadingRecord> _history = [];

  // 当前对话会话态
  late String _sessionId = DateTime.now().microsecondsSinceEpoch.toString();
  String _sessionTitle = '';
  DivinationResult? _activeResult;
  TianfuLiveChartState? _liveChartState;
  final List<ChatMessage> _messages = [];

  // 流式运行态
  bool _streaming = false;
  String _streamingText = '';
  String _streamingReasoning = '';
  String _streamingStatus = '';
  TianfuHarnessTrace? _streamingTrace;
  String? _error;
  StreamSubscription<dynamic>? _activeSub;

  // 宽屏分栏开关
  bool _showChartPane = true;
  bool _showSidebar = true;
  int _chartInitialTab = 1; // 0=紫微斗数, 1=八字奇门, 2=分析报告
  StateSetter? _modalSheetSetState;

  @override
  void initState() {
    super.initState();
    _bootstrap();
    AppSettings.instance.addListener(_onSettingsChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_autoOpenedDefault) return;
      final defaultId = AppSettings.instance.defaultEngine;
      if (defaultId == null || kCoreUnifiedEngineIds.contains(defaultId)) {
        return;
      }
      final engine = DivinationRegistry.get(defaultId);
      if (engine == null) return;
      _autoOpenedDefault = true;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ReadingScreen(engine: engine, config: _config),
        ),
      );
    });
  }

  void _onSettingsChanged() {
    if (!mounted) return;
    if (_mode != AppSettings.instance.tianfuMode) {
      setState(() => _mode = AppSettings.instance.tianfuMode);
    }
  }

  @override
  void dispose() {
    AppSettings.instance.removeListener(_onSettingsChanged);
    _activeSub?.cancel();
    _inputCtl.dispose();
    _inputFocus.dispose();
    _scrollCtl.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    final profiles = await ProfileStore.loadAll();
    final history = await HistoryStore.loadAll();
    if (!mounted) return;

    BirthProfile? picked;
    final savedPid = AppSettings.instance.activeProfileId;
    if (savedPid != null && savedPid.isNotEmpty) {
      for (final p in profiles) {
        if (p.id == savedPid) {
          picked = p;
          break;
        }
      }
    }
    picked ??= profiles.isNotEmpty ? profiles.first : null;

    setState(() {
      _profiles = profiles;
      _activeProfile = picked;
      _history = history.reversed.toList();
      if (picked != null) {
        _rebuildBaseChartForProfile(picked);
      }
    });
  }

  void _rebuildBaseChartForProfile(BirthProfile profile) {
    if ((profile.birthDate ?? '').trim().isEmpty) {
      _activeResult = null;
      _liveChartState = null;
      return;
    }
    final res = TianfuEngine().perform(
      variantKey: 'overall',
      inputs: profile.toEngineInputs(),
    );
    final charts = TianfuDistilledBuilder.extractCharts(res);
    _activeResult = res;
    _liveChartState = TianfuDistilledBuilder.buildLiveChartState(
      baziExtras: charts.bazi,
      ziweiExtras: charts.ziwei,
      preferredTab: 'bazi_qimen',
    );
  }

  void _notifyChartUi() {
    _modalSheetSetState?.call(() {});
  }

  void _mergeLiveChartState(TianfuLiveChartState? next) {
    if (next == null) return;
    if (_liveChartState == null) {
      _liveChartState = next;
    } else {
      _liveChartState = _liveChartState!.mergeWith(next);
    }
    _notifyChartUi();
  }

  /// 手动切换原局 / 指定流年（实时刷新八字 6 列与紫微大限流年叠宫）。
  void _onManualSelectYear(int? year) {
    final res = _activeResult;
    if (res == null) return;
    final charts = TianfuDistilledBuilder.extractCharts(res);
    final next = TianfuDistilledBuilder.buildLiveChartState(
      baziExtras: charts.bazi,
      ziweiExtras: charts.ziwei,
      liveQiMenChart: _liveChartState?.liveQiMenChart,
      activeYear: year,
      preferredTab: 'bazi_qimen',
    );
    setState(() {
      _liveChartState = next;
    });
    _notifyChartUi();
  }

  /// 手动一键以当前时刻重起实时奇门盘。
  void _onCastRealtimeQiMen() {
    final now = DateTime.now();
    final gender = _activeProfile?.gender ?? '';
    final qm = QiMenRuleEngine.buildChart(
      dateTime: now,
      gender: gender,
      isDestinyChart: false,
    );
    final decision = QiMenRuleEngine.analyzeDecisionPalaces(qm, '即时问事');
    final charts = _activeResult != null
        ? TianfuDistilledBuilder.extractCharts(_activeResult!)
        : null;
    final next = TianfuDistilledBuilder.buildLiveChartState(
      baziExtras: charts?.bazi,
      ziweiExtras: charts?.ziwei,
      liveQiMenChart: qm,
      qimenDecision: decision,
      activeYear: _liveChartState?.activeYear,
      preferredTab: 'bazi_qimen',
    );
    setState(() {
      _activeResult ??= QiMenEngine().perform(
        variantKey: 'oracle',
        inputs: {'gender': gender},
      );
      _liveChartState = next;
    });
    _notifyChartUi();
  }

  void _startNewSession() {
    if (_streaming) _stopStreaming();
    setState(() {
      _sessionId = DateTime.now().microsecondsSinceEpoch.toString();
      _sessionTitle = '';
      _messages.clear();
      _streamingText = '';
      _streamingReasoning = '';
      _streamingStatus = '';
      _streamingTrace = null;
      _error = null;
      if (_activeProfile != null) {
        _rebuildBaseChartForProfile(_activeProfile!);
      } else {
        _activeResult = null;
        _liveChartState = null;
      }
    });
    _notifyChartUi();
  }

  Future<void> _selectProfile(BirthProfile p) async {
    await AppSettings.instance.setActiveProfileId(p.id);
    if (!mounted) return;
    setState(() {
      _activeProfile = p;
      if (_messages.isEmpty) {
        _rebuildBaseChartForProfile(p);
      } else {
        // 切换命主档案时自动开启新会话，避免串盘
        _sessionId = DateTime.now().microsecondsSinceEpoch.toString();
        _sessionTitle = '';
        _messages.clear();
        _error = null;
        _rebuildBaseChartForProfile(p);
      }
    });
    _notifyChartUi();
  }

  Future<void> _openSessionRecord(ReadingRecord rec) async {
    if (_streaming) _stopStreaming();
    if (!kCoreUnifiedEngineIds.contains(rec.engineId)) {
      final engine = DivinationRegistry.get(rec.engineId);
      if (engine == null) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ReadingScreen(
            engine: engine,
            config: _config,
            replay: rec,
          ),
        ),
      );
      _reloadHistory();
      return;
    }

    // 恢复主工作台会话 + 实时动态命盘状态
    final visibleMsgs =
        rec.messages.where((m) => m.role != 'system').toList();
    TianfuLiveChartState? restoredLive;
    final rawLive = rec.result.extras['liveState'];
    if (rawLive is Map) {
      restoredLive = TianfuLiveChartState.fromJson(
        Map<String, dynamic>.from(rawLive),
      );
    } else {
      for (final m in visibleMsgs.reversed) {
        final rawTr = m.tianfuTrace;
        if (rawTr != null && rawTr['liveChartState'] is Map) {
          restoredLive = TianfuLiveChartState.fromJson(
            Map<String, dynamic>.from(rawTr['liveChartState'] as Map),
          );
          break;
        }
      }
    }
    if (restoredLive == null) {
      final charts = TianfuDistilledBuilder.extractCharts(rec.result);
      restoredLive = TianfuDistilledBuilder.buildLiveChartState(
        baziExtras: charts.bazi,
        ziweiExtras: charts.ziwei,
      );
    }

    final pid = rec.result.extras['profileId'] as String?;
    BirthProfile? matchedProfile;
    if (pid != null) {
      for (final p in _profiles) {
        if (p.id == pid) {
          matchedProfile = p;
          break;
        }
      }
    }

    setState(() {
      _sessionId = rec.id;
      _sessionTitle = rec.question;
      _activeResult = rec.result;
      _liveChartState = restoredLive;
      if (matchedProfile != null) _activeProfile = matchedProfile;
      _messages
        ..clear()
        ..addAll(visibleMsgs);
      _error = null;
    });
    _notifyChartUi();
    _scrollToBottom();
  }

  Future<void> _reloadHistory() async {
    final history = await HistoryStore.loadAll();
    if (!mounted) return;
    setState(() => _history = history.reversed.toList());
  }

  Future<void> _reloadProfiles() async {
    final profiles = await ProfileStore.loadAll();
    if (!mounted) return;
    setState(() {
      _profiles = profiles;
      if (_activeProfile != null) {
        final found = profiles.where((p) => p.id == _activeProfile!.id);
        if (found.isNotEmpty) {
          _activeProfile = found.first;
          if (_messages.isEmpty) _rebuildBaseChartForProfile(_activeProfile!);
        } else {
          _activeProfile = profiles.isNotEmpty ? profiles.first : null;
          if (_messages.isEmpty && _activeProfile != null) {
            _rebuildBaseChartForProfile(_activeProfile!);
          }
        }
      } else if (profiles.isNotEmpty) {
        _activeProfile = profiles.first;
        if (_messages.isEmpty) _rebuildBaseChartForProfile(_activeProfile!);
      }
    });
  }

  Future<void> _saveCurrentSession() async {
    if (!AppSettings.instance.saveHistory) return;
    if (_activeResult == null || _messages.isEmpty) return;

    final mergedExtras = Map<String, dynamic>.from(_activeResult!.extras);
    if (_liveChartState != null) {
      mergedExtras['liveState'] = _liveChartState!.toJson();
    }
    if (_activeProfile != null) {
      mergedExtras['profileId'] = _activeProfile!.id;
    }

    final resultToSave = DivinationResult(
      engineId: _activeResult!.engineId,
      engineName: 'divine',
      variantKey: _activeResult!.variantKey,
      variantName: _activeResult!.variantName,
      items: _activeResult!.items,
      extras: mergedExtras,
      drawnAt: _activeResult!.drawnAt,
    );

    final firstQ = _sessionTitle.isNotEmpty
        ? _sessionTitle
        : (_messages
                .where((m) => m.role == 'user')
                .map((m) => m.content)
                .firstOrNull ??
            '命理推演');

    final rec = ReadingRecord(
      id: _sessionId,
      engineId: 'tianfu',
      engineName: 'divine',
      question: firstQ,
      result: resultToSave,
      messages: List<ChatMessage>.from(_messages),
    );
    await HistoryStore.append(rec);
    await _reloadHistory();
  }

  Future<void> _deleteSession(ReadingRecord rec) async {
    await HistoryStore.deleteById(rec.id);
    if (rec.id == _sessionId) {
      _startNewSession();
    }
    await _reloadHistory();
  }

  List<TianfuReportEntry> _buildReportEntries() {
    final entries = <TianfuReportEntry>[];
    String lastQ = _sessionTitle;
    var turn = 0;
    for (final m in _messages) {
      if (m.role == 'user') {
        lastQ = m.content.trim();
        continue;
      }
      if (m.role == 'assistant' && m.content.trim().isNotEmpty) {
        turn++;
        TianfuLiveChartState? st;
        if (m.tianfuTrace != null &&
            m.tianfuTrace!['liveChartState'] is Map) {
          st = TianfuLiveChartState.fromJson(
            Map<String, dynamic>.from(
              m.tianfuTrace!['liveChartState'] as Map,
            ),
          );
        }
        final label = (st != null && st.badgeLabel.isNotEmpty)
            ? '第 $turn 轮 · ${st.badgeLabel}'
            : '第 $turn 轮分析';
        entries.add(TianfuReportParser.parse(
          turnLabel: label,
          question: lastQ,
          content: m.content,
        ));
      }
    }
    return entries;
  }

  Future<void> _openSettings() async {
    final updated = await Navigator.of(context).push<LLMConfig>(
      MaterialPageRoute(builder: (_) => SettingsScreen(initial: _config)),
    );
    if (updated != null && mounted) {
      setState(() => _config = updated);
    }
  }

  Future<void> _openOtherDivinations() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => OtherDivinationScreen(
          config: _config,
          onConfigUpdated: (cfg) {
            if (mounted) setState(() => _config = cfg);
          },
        ),
      ),
    );
    await _reloadHistory();
  }

  Future<void> _openProfilesManager() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const ProfilesScreen()),
    );
    await _reloadProfiles();
  }

  Future<void> _openFullHistory() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const HistoryScreen()),
    );
    await _reloadHistory();
  }

  Future<BirthProfile?> _showQuickProfileSheet({BirthProfile? initial}) async {
    final created = await showModalBottomSheet<BirthProfile>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _QuickProfileSheet(
        profiles: _profiles,
        activeProfile: _activeProfile,
        initialEdit: initial,
        onPickExisting: (p) => Navigator.of(ctx).pop(p),
      ),
    );
    if (created != null) {
      await ProfileStore.save(created);
      await _reloadProfiles();
      await _selectProfile(created);
    }
    return created;
  }

  void _openChartModal({int? initialTab, TianfuLiveChartState? focusState}) {
    if (focusState != null) {
      setState(() => _liveChartState = focusState);
    }
    final width = MediaQuery.of(context).size.width;
    if (width >= 880) {
      setState(() {
        _showChartPane = true;
        if (initialTab != null) _chartInitialTab = initialTab;
      });
      return;
    }

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          _modalSheetSetState = setSheetState;
          return SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.90,
            child: TianfuTriChartWidget(
              extras: _activeResult?.extras ?? const {},
              accent: _kBrandAccent,
              liveState: _liveChartState,
              reportEntries: _buildReportEntries(),
              isModalSheet: true,
              initialTab: initialTab ?? _chartInitialTab,
              onClose: () => Navigator.of(ctx).pop(),
              onSelectYear: _onManualSelectYear,
              onCastRealtimeQiMen: _onCastRealtimeQiMen,
            ),
          );
        },
      ),
    ).whenComplete(() {
      _modalSheetSetState = null;
    });
  }

  Future<void> _stopStreaming() async {
    await _activeSub?.cancel();
    _activeSub = null;
    if (!mounted || !_streaming) return;
    final partial = _streamingText;
    final partialReasoning = _streamingReasoning;
    final tr = _streamingTrace;
    setState(() {
      if (partial.isNotEmpty || partialReasoning.isNotEmpty) {
        _messages.add(ChatMessage(
          role: 'assistant',
          content: partial,
          reasoning: partialReasoning,
          interrupted: true,
          tianfuTrace: tr?.toJson(),
        ));
      }
      _streaming = false;
      _streamingText = '';
      _streamingReasoning = '';
      _streamingStatus = '';
      _streamingTrace = null;
    });
    await LlmStreamService.stop();
    await _saveCurrentSession();
  }

  Future<void> _sendPrompt([String? presetText]) async {
    if (_streaming) return;
    final text = (presetText ?? _inputCtl.text).trim();
    if (text.isEmpty) return;

    if (!_config.isReady) {
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('先配置 AI 模型'),
          content: const Text('还没有配置 LLM API Key，去「设置」配置后即可开始推演对话。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('去设置'),
            ),
          ],
        ),
      );
      if (go == true) await _openSettings();
      return;
    }

    // 判断是否为纯即时奇门问事（无生辰也可直接起即时盘）
    final intent = RulePruner.extractQueryIntent(text);
    if (_activeResult == null) {
      if (intent.isRealtimeQiMenDecision) {
        final qmRes = QiMenEngine().perform(
          variantKey: 'oracle',
          inputs: {
            'question': text,
            if (_activeProfile?.gender != null)
              'gender': _activeProfile!.gender!,
          },
        );
        setState(() {
          _activeResult = qmRes;
        });
      } else {
        // 没有生辰档案且询问八字/紫微/流年，引导快速建档
        final picked = await _showQuickProfileSheet();
        if (picked == null || _activeResult == null) return;
      }
    }

    if (presetText == null) _inputCtl.clear();
    if (_sessionTitle.isEmpty) _sessionTitle = text;

    final customActive = PromptStore.instance.activeFor('tianfu');
    if (_mode == TianfuInferenceMode.harness) {
      await _runHarnessTurn(
        question: text,
        customSystemPromptOverride: customActive?.body,
      );
    } else {
      await _runDistilledTurn(
        question: text,
        customSystemPromptOverride: customActive?.body,
      );
    }
  }

  Future<void> _runHarnessTurn({
    required String question,
    String? customSystemPromptOverride,
  }) async {
    final liveStreaming = AppSettings.instance.streaming;
    final priorConv = <Map<String, String>>[
      for (final m in _messages)
        if (m.role == 'user' || m.role == 'assistant')
          {'role': m.role, 'content': m.content},
    ];

    setState(() {
      _messages.add(ChatMessage(role: 'user', content: question));
      _streaming = true;
      _streamingText = '';
      _streamingReasoning = '';
      _streamingStatus = priorConv.isEmpty
          ? '正在排盘并启动分阶段推演…'
          : '正在承接前序命盘并动态推演…';
      _streamingTrace = null;
      _error = null;
    });
    _scrollToBottom();

    final contentBuf = StringBuffer();
    final reasoningBuf = StringBuffer();
    TianfuHarnessTrace? latestTrace;

    await LlmStreamService.start();
    final completer = Completer<void>();
    try {
      final stream = TianfuHarnessOrchestrator.runStream(
        config: _config,
        result: _activeResult!,
        question: question,
        customSystemPromptOverride: customSystemPromptOverride,
        priorConversation: priorConv,
      );
      _activeSub = stream.listen(
        (ev) {
          if (!mounted) return;
          switch (ev.kind) {
            case TianfuEventKind.status:
              setState(() => _streamingStatus = ev.statusText ?? '');
            case TianfuEventKind.trace:
              latestTrace = ev.trace;
              setState(() {
                _streamingTrace = ev.trace;
                _mergeLiveChartState(ev.trace?.liveChartState);
              });
            case TianfuEventKind.resetDraft:
              contentBuf.clear();
              setState(() => _streamingText = '');
            case TianfuEventKind.chunk:
              final chunk = ev.chunk!;
              if (chunk.type == LLMChunkType.reasoning) {
                reasoningBuf.write(chunk.text);
                if (liveStreaming) {
                  setState(() => _streamingReasoning = reasoningBuf.toString());
                }
              } else {
                contentBuf.write(chunk.text);
                if (liveStreaming) {
                  setState(() => _streamingText = contentBuf.toString());
                }
              }
          }
          if (liveStreaming) _scrollToBottom();
        },
        onError: (Object e) {
          if (!completer.isCompleted) completer.completeError(e);
        },
        onDone: () {
          if (!completer.isCompleted) completer.complete();
        },
        cancelOnError: true,
      );
      await completer.future;
      if (!mounted || !_streaming) return;
      setState(() {
        _messages.add(ChatMessage(
          role: 'assistant',
          content: contentBuf.toString(),
          reasoning: reasoningBuf.toString(),
          tianfuTrace: latestTrace?.toJson(),
        ));
        _streaming = false;
        _streamingText = '';
        _streamingReasoning = '';
        _streamingStatus = '';
        _streamingTrace = null;
      });
      _notifyChartUi();
      _scrollToBottom();
      await _saveCurrentSession();
    } catch (e) {
      if (!mounted) return;
      final partial = contentBuf.toString();
      final partialReasoning = reasoningBuf.toString();
      setState(() {
        if (partial.isNotEmpty || partialReasoning.isNotEmpty) {
          _messages.add(ChatMessage(
            role: 'assistant',
            content: partial,
            reasoning: partialReasoning,
            interrupted: true,
            tianfuTrace: latestTrace?.toJson(),
          ));
        }
        _streaming = false;
        _streamingText = '';
        _streamingReasoning = '';
        _streamingStatus = '';
        _streamingTrace = null;
        _error = e.toString();
      });
      await _saveCurrentSession();
    } finally {
      _activeSub = null;
      await LlmStreamService.stop();
    }
  }

  Future<void> _runDistilledTurn({
    required String question,
    String? customSystemPromptOverride,
  }) async {
    final liveStreaming = AppSettings.instance.streaming;
    final bundle = TianfuDistilledBuilder.build(
      result: _activeResult!,
      question: question,
      customSystemPromptOverride: customSystemPromptOverride,
    );

    final apiMessages = <Map<String, String>>[
      {'role': 'system', 'content': bundle.systemPrompt},
      for (final m in _messages)
        if (m.role == 'user' || m.role == 'assistant')
          {'role': m.role, 'content': m.content},
      {'role': 'user', 'content': bundle.userPrompt},
    ];

    setState(() {
      _messages.add(ChatMessage(role: 'user', content: question));
      _mergeLiveChartState(bundle.trace.liveChartState);
      _streaming = true;
      _streamingText = '';
      _streamingReasoning = '';
      _streamingStatus = '正在进行规则剪枝与三式极速合参…';
      _streamingTrace = bundle.trace;
      _error = null;
    });
    _scrollToBottom();

    final contentBuf = StringBuffer();
    final reasoningBuf = StringBuffer();
    final completer = Completer<void>();

    try {
      final stream = LLMClient.streamChat(_config, apiMessages);
      _activeSub = stream.listen(
        (chunk) {
          if (!mounted) return;
          if (chunk.type == LLMChunkType.reasoning) {
            reasoningBuf.write(chunk.text);
            if (liveStreaming) {
              setState(() => _streamingReasoning = reasoningBuf.toString());
            }
          } else {
            contentBuf.write(chunk.text);
            if (liveStreaming) {
              setState(() => _streamingText = contentBuf.toString());
            }
          }
          if (liveStreaming) _scrollToBottom();
        },
        onError: (Object e) {
          if (!completer.isCompleted) completer.completeError(e);
        },
        onDone: () {
          if (!completer.isCompleted) completer.complete();
        },
        cancelOnError: true,
      );
      await completer.future;
      if (!mounted || !_streaming) return;
      setState(() {
        _messages.add(ChatMessage(
          role: 'assistant',
          content: contentBuf.toString(),
          reasoning: reasoningBuf.toString(),
          tianfuTrace: bundle.trace.toJson(),
        ));
        _streaming = false;
        _streamingText = '';
        _streamingReasoning = '';
        _streamingStatus = '';
        _streamingTrace = null;
      });
      _notifyChartUi();
      _scrollToBottom();
      await _saveCurrentSession();
    } catch (e) {
      if (!mounted) return;
      final partial = contentBuf.toString();
      final partialReasoning = reasoningBuf.toString();
      setState(() {
        if (partial.isNotEmpty || partialReasoning.isNotEmpty) {
          _messages.add(ChatMessage(
            role: 'assistant',
            content: partial,
            reasoning: partialReasoning,
            interrupted: true,
            tianfuTrace: bundle.trace.toJson(),
          ));
        }
        _streaming = false;
        _streamingText = '';
        _streamingReasoning = '';
        _streamingStatus = '';
        _streamingTrace = null;
        _error = e.toString();
      });
      await _saveCurrentSession();
    } finally {
      _activeSub = null;
    }
  }

  Future<void> _continueInterrupted() async {
    if (_streaming || _messages.isEmpty) return;
    final last = _messages.last;
    if (last.role != 'assistant' || !last.interrupted) return;
    await _runDistilledTurn(question: '请接着上面中断的地方继续写完，不要重复已输出内容。');
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollCtl.hasClients) return;
      _scrollCtl.animateTo(
        _scrollCtl.position.maxScrollExtent + 120,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  String _profilePillLabel() {
    final p = _activeProfile;
    if (p == null) return '新建命主档案';
    final bazi = _activeResult?.extras['bazi'] as Map?;
    final pillars = bazi?['pillars'] as Map?;
    if (pillars != null) {
      return '${p.name} · ${pillars['year']} ${pillars['month']} ${pillars['day']} ${pillars['hour']}';
    }
    return '${p.name}${p.birthDate != null ? ' · ${p.birthDate}' : ''}';
  }

  String _liveBarSummary() {
    final live = _liveChartState;
    if (live == null) {
      return _activeProfile != null
          ? '已就绪 · 点击展开紫微 / 八字奇门 / 分析报告'
          : '未选档案 · 可建档或直接即时起奇门';
    }
    final parts = <String>[];
    if (live.activeYear != null && live.activeLiuNianGz != null) {
      parts.add('${live.activeYear} ${live.activeLiuNianGz}流年');
      if (live.activeDaYunGz != null) parts.add('${live.activeDaYunGz}大运');
    } else if (live.badgeLabel.isNotEmpty) {
      parts.add(live.badgeLabel);
    }
    if (live.liveQiMenChart != null) {
      parts.add('实时奇门 ${live.liveQiMenChart!['dunLabel'] ?? ''}');
    }
    final repCount = _buildReportEntries().length;
    if (repCount > 0) parts.add('$repCount 份报告');
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final width = MediaQuery.of(context).size.width;
    final isWide = width >= 880;
    final isExtraWide = width >= 1220;

    return Scaffold(
      key: _scaffoldKey,
      drawer: isExtraWide ? null : Drawer(child: _buildSidebarContent(theme, isDrawer: true)),
      appBar: _buildAppBar(theme, isWide: isWide, isExtraWide: isExtraWide),
      body: SafeArea(
        child: Row(
          children: [
            if (isExtraWide && _showSidebar) ...[
              SizedBox(
                width: 264,
                child: _buildSidebarContent(theme, isDrawer: false),
              ),
              VerticalDivider(
                width: 1,
                color: theme.dividerColor.withValues(alpha: 0.45),
              ),
            ],
            Expanded(
              child: Column(
                children: [
                  if (!_config.isReady) _buildUnconfiguredStrip(theme),
                  if (!isWide) _buildMobileLiveChartBar(theme),
                  Expanded(
                    child: _messages.isEmpty && !_streaming
                        ? _buildWelcomePane(theme, isWide: isWide)
                        : _buildChatList(theme),
                  ),
                  if (_error != null) _buildErrorBar(theme),
                  _buildComposer(theme),
                ],
              ),
            ),
            if (isWide && _showChartPane) ...[
              VerticalDivider(
                width: 1,
                color: theme.dividerColor.withValues(alpha: 0.45),
              ),
              SizedBox(
                width: width >= 1440 ? 480 : 428,
                child: Container(
                  color: theme.colorScheme.surface,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                    child: TianfuTriChartWidget(
                      extras: _activeResult?.extras ?? const {},
                      accent: _kBrandAccent,
                      liveState: _liveChartState,
                      reportEntries: _buildReportEntries(),
                      initialTab: _chartInitialTab,
                      onSelectYear: _onManualSelectYear,
                      onCastRealtimeQiMen: _onCastRealtimeQiMen,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(
    ThemeData theme, {
    required bool isWide,
    required bool isExtraWide,
  }) {
    return AppBar(
      titleSpacing: 4,
      leading: IconButton(
        tooltip: isExtraWide ? '切换侧栏' : '历史与菜单',
        icon: const Icon(Icons.menu_rounded),
        onPressed: () {
          if (isExtraWide) {
            setState(() => _showSidebar = !_showSidebar);
          } else {
            _scaffoldKey.currentState?.openDrawer();
          }
        },
      ),
      title: Row(
        children: [
          Text(
            S.t('app.title'),
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: InkWell(
              onTap: _showQuickProfileSheet,
              borderRadius: BorderRadius.circular(18),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: _kBrandAccent.withValues(alpha: 0.11),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: _kBrandAccent.withValues(alpha: 0.28),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _activeProfile != null
                          ? Icons.person_outline_rounded
                          : Icons.person_add_alt_1_outlined,
                      size: 14,
                      color: _kBrandAccent,
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        _profilePillLabel(),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: _kBrandAccent,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 2),
                    const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 15,
                      color: _kBrandAccent,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      actions: [
        if (isWide)
          TextButton.icon(
            onPressed: _openOtherDivinations,
            icon: const Icon(Icons.grid_view_rounded, size: 17),
            label: Text(S.t('home.other_divination')),
          )
        else
          IconButton(
            tooltip: S.t('home.other_divination'),
            onPressed: _openOtherDivinations,
            icon: const Icon(Icons.grid_view_rounded, size: 21),
          ),
        if (isWide)
          IconButton(
            tooltip: _showChartPane ? '收起实时命盘' : '展开实时命盘',
            onPressed: () => setState(() => _showChartPane = !_showChartPane),
            icon: Icon(
              _showChartPane
                  ? Icons.view_sidebar_rounded
                  : Icons.view_sidebar_outlined,
            ),
          ),
        IconButton(
          tooltip: S.t('home.new_chat'),
          onPressed: _startNewSession,
          icon: const Icon(Icons.edit_square, size: 20),
        ),
        IconButton(
          tooltip: S.t('tip.settings'),
          onPressed: _openSettings,
          icon: const Icon(Icons.settings_outlined, size: 21),
        ),
      ],
    );
  }

  Widget _buildSidebarContent(ThemeData theme, {required bool isDrawer}) {
    final fmt = DateFormat('MM-dd HH:mm');
    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () {
                      _startNewSession();
                      if (isDrawer) Navigator.of(context).pop();
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: _kBrandAccent,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 11),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: Text(S.t('home.new_chat')),
                  ),
                ),
              ],
            ),
          ),
          // 「其他占卜」独立卡片入口
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: InkWell(
              onTap: () {
                if (isDrawer) Navigator.of(context).pop();
                _openOtherDivinations();
              },
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: theme.colorScheme.outlineVariant
                        .withValues(alpha: 0.5),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.grid_view_rounded,
                      size: 18,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            S.t('home.other_divination'),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            '是否 · 塔罗 · 六爻 · 梅花 · 占星等 15 种',
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 11,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 6),
            child: Row(
              children: [
                Text(
                  '历史对话',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                Text(
                  '${_history.length}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: _history.isEmpty
                ? Center(
                    child: Text(
                      '还没有历史对话',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    itemCount: _history.length,
                    itemBuilder: (ctx, i) {
                      final rec = _history[i];
                      final active = rec.id == _sessionId && _messages.isNotEmpty;
                      final isOther =
                          !kCoreUnifiedEngineIds.contains(rec.engineId);
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: ListTile(
                          dense: true,
                          selected: active,
                          selectedTileColor:
                              _kBrandAccent.withValues(alpha: 0.12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          title: Text(
                            rec.question.isNotEmpty ? rec.question : rec.engineName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight:
                                  active ? FontWeight.w700 : FontWeight.w500,
                            ),
                          ),
                          subtitle: Text(
                            '${isOther ? '${rec.engineName} · ' : ''}${fmt.format(rec.ts)}',
                            style: TextStyle(
                              fontSize: 11,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline, size: 16),
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _deleteSession(rec),
                          ),
                          onTap: () {
                            if (isDrawer) Navigator.of(context).pop();
                            _openSessionRecord(rec);
                          },
                        ),
                      );
                    },
                  ),
          ),
          Divider(height: 1, color: theme.dividerColor.withValues(alpha: 0.45)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                TextButton.icon(
                  onPressed: () {
                    if (isDrawer) Navigator.of(context).pop();
                    _openProfilesManager();
                  },
                  icon: const Icon(Icons.contacts_outlined, size: 16),
                  label: const Text('档案', style: TextStyle(fontSize: 12)),
                ),
                TextButton.icon(
                  onPressed: () {
                    if (isDrawer) Navigator.of(context).pop();
                    _openFullHistory();
                  },
                  icon: const Icon(Icons.ios_share_outlined, size: 16),
                  label: const Text('归档', style: TextStyle(fontSize: 12)),
                ),
                TextButton.icon(
                  onPressed: () {
                    if (isDrawer) Navigator.of(context).pop();
                    _openSettings();
                  },
                  icon: const Icon(Icons.tune_rounded, size: 16),
                  label: const Text('设置', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUnconfiguredStrip(ThemeData theme) {
    return InkWell(
      onTap: _openSettings,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        color: theme.colorScheme.tertiaryContainer,
        child: Row(
          children: [
            Icon(Icons.key_outlined,
                size: 16, color: theme.colorScheme.onTertiaryContainer),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '尚未配置模型 API Key，点此前往设置（排盘可离线查看）',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onTertiaryContainer,
                ),
              ),
            ),
            Icon(Icons.chevron_right,
                size: 18, color: theme.colorScheme.onTertiaryContainer),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileLiveChartBar(ThemeData theme) {
    return InkWell(
      onTap: () => _openChartModal(),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerLow,
          border: Border(
            bottom: BorderSide(
              color: theme.dividerColor.withValues(alpha: 0.45),
            ),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _activeResult != null
                    ? Colors.green.shade600
                    : Colors.amber.shade700,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _liveBarSummary(),
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurface,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: _kBrandAccent.withValues(alpha: 0.13),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '实时命盘',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: _kBrandAccent,
                    ),
                  ),
                  SizedBox(width: 2),
                  Icon(Icons.open_in_full_rounded,
                      size: 12, color: _kBrandAccent),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWelcomePane(ThemeData theme, {required bool isWide}) {
    final nextYear = DateTime.now().year + 1;
    final quickPrompts = <String>[
      '看看我的八字',
      '$nextYear年如何',
      '这周想休假，休几天，什么时候休假合适',
      '最近事业与财运走势怎么样',
      '帮我看看感情与婚姻方向',
    ];

    final bazi = _activeResult?.extras['bazi'] as Map?;
    final ziwei = _activeResult?.extras['ziwei'] as Map?;
    final pillars = bazi?['pillars'] as Map?;
    final bureau = (ziwei?['bureau'] as String?) ?? '';

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _kBrandAccent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(
                    Icons.explore_outlined,
                    size: 24,
                    color: _kBrandAccent,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'divine',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.3,
                        ),
                      ),
                      Text(
                        '八字 · 紫微钦天 · 实时奇门三式合参，对话随问随变盘',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            // 命主档案状态卡
            if (_activeProfile == null)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: _kBrandAccent.withValues(alpha: 0.35),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '先建立一个命主档案，即可开启实时三盘联动',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '只需录入一次阳历生日、时辰与性别，后续问原局、流年大运或随时起奇门都将自动同步排盘。也可以不填生辰，直接发问即时起奇门。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: _showQuickProfileSheet,
                          style: FilledButton.styleFrom(
                            backgroundColor: _kBrandAccent,
                            foregroundColor: Colors.white,
                          ),
                          icon: const Icon(Icons.person_add_alt_1_outlined,
                              size: 18),
                          label: const Text('新建命主档案'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _onCastRealtimeQiMen,
                          icon: const Icon(Icons.bolt_rounded, size: 18),
                          label: const Text('直接即时起奇门'),
                        ),
                      ],
                    ),
                  ],
                ),
              )
            else
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: theme.colorScheme.outlineVariant
                        .withValues(alpha: 0.55),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          _activeProfile!.name,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _activeProfile!.summary(),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        TextButton(
                          onPressed: _showQuickProfileSheet,
                          child: const Text('切换', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                    if (pillars != null) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          _pillarChip('年', '${pillars['year']}'),
                          _pillarChip('月', '${pillars['month']}'),
                          _pillarChip('日', '${pillars['day']}'),
                          _pillarChip('时', '${pillars['hour']}'),
                          if (bureau.isNotEmpty)
                            _pillarChip('紫微', bureau, accent: const Color(0xFF5C2E91)),
                        ],
                      ),
                    ],
                    if (!isWide) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => _openChartModal(initialTab: 0),
                              icon: const Icon(Icons.auto_awesome_mosaic_outlined,
                                  size: 16),
                              label: const Text('紫微斗数'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => _openChartModal(initialTab: 1),
                              icon: const Icon(Icons.view_week_outlined, size: 16),
                              label: const Text('八字奇门'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            const SizedBox(height: 20),
            Text(
              '直接发问，命盘会随问题实时变化',
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final q in quickPrompts)
                  ActionChip(
                    label: Text(q, style: const TextStyle(fontSize: 12.5)),
                    onPressed: () => _sendPrompt(q),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            // 其他占卜轻量入口卡
            InkWell(
              onTap: _openOtherDivinations,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest
                      .withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(Icons.grid_view_rounded,
                        size: 18, color: theme.colorScheme.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '想用其他方式？点这里选「其他占卜」（是否占卜、塔罗、六爻、梅花、占星、解梦等 15 种）',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded,
                        size: 18, color: theme.colorScheme.onSurfaceVariant),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pillarChip(String label, String val, {Color accent = _kBrandAccent}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        '$label $val',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: accent,
        ),
      ),
    );
  }

  Widget _buildChatList(ThemeData theme) {
    final total = _messages.length + (_streaming ? 1 : 0);
    return ListView.builder(
      controller: _scrollCtl,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      itemCount: total,
      itemBuilder: (ctx, i) {
        if (i < _messages.length) {
          return _buildMessageItem(theme, _messages[i], i == _messages.length - 1);
        }
        return _buildStreamingItem(theme);
      },
    );
  }

  Widget _buildMessageItem(ThemeData theme, ChatMessage m, bool isLast) {
    final isUser = m.role == 'user';
    if (isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 560),
          margin: const EdgeInsets.only(bottom: 14, left: 48),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: _kBrandAccent.withValues(alpha: 0.13),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _kBrandAccent.withValues(alpha: 0.3)),
          ),
          child: SelectableText(
            m.content,
            style: theme.textTheme.bodyMedium?.copyWith(height: 1.5),
          ),
        ),
      );
    }

    TianfuHarnessTrace? trace;
    if (m.tianfuTrace != null) {
      trace = TianfuHarnessTrace.fromJson(m.tianfuTrace!);
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (trace != null)
            TianfuTracePanel(
              trace: trace,
              accent: _kBrandAccent,
              initialExpanded: false,
            ),
          if (m.reasoning.isNotEmpty && (trace == null || trace.stages.isEmpty))
            _ReasoningAccordion(text: m.reasoning),
          if (m.content.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: _FormattedAnswer(text: m.content),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (trace?.liveChartState != null)
                InkWell(
                  onTap: () => _openChartModal(
                    initialTab: 1,
                    focusState: trace!.liveChartState,
                  ),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: _kBrandAccent.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.view_week_outlined,
                            size: 13, color: _kBrandAccent),
                        const SizedBox(width: 4),
                        Text(
                          '查看本轮命盘 · ${trace!.liveChartState!.badgeLabel}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: _kBrandAccent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              InkWell(
                onTap: () {
                  Clipboard.setData(ClipboardData(text: m.content));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('已复制解读内容'),
                      duration: Duration(seconds: 1),
                    ),
                  );
                },
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.copy_outlined,
                          size: 14, color: theme.colorScheme.onSurfaceVariant),
                      const SizedBox(width: 4),
                      Text(
                        '复制',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (m.interrupted && isLast && !_streaming)
                TextButton.icon(
                  onPressed: _continueInterrupted,
                  icon: const Icon(Icons.play_arrow_rounded, size: 16),
                  label: const Text('继续生成', style: TextStyle(fontSize: 12)),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStreamingItem(ThemeData theme) {
    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_streamingTrace != null)
            TianfuTracePanel(
              trace: _streamingTrace!,
              accent: _kBrandAccent,
              initialExpanded: _streamingText.isEmpty,
              live: _streamingText.isEmpty,
            )
          else if (_streamingStatus.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest
                    .withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: _kBrandAccent,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      _streamingStatus,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (_streamingReasoning.isNotEmpty &&
              (_streamingTrace == null || _streamingTrace!.stages.isEmpty))
            _ReasoningAccordion(
              text: _streamingReasoning,
              initialExpanded: _streamingText.isEmpty,
            ),
          if (_streamingText.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: _FormattedAnswer(text: _streamingText),
            ),
        ],
      ),
    );
  }

  Widget _buildErrorBar(ThemeData theme) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      color: theme.colorScheme.errorContainer,
      child: Row(
        children: [
          Icon(Icons.error_outline,
              size: 16, color: theme.colorScheme.onErrorContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _error!,
              style: TextStyle(
                fontSize: 12,
                color: theme.colorScheme.onErrorContainer,
              ),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.close,
                size: 16, color: theme.colorScheme.onErrorContainer),
            onPressed: () => setState(() => _error = null),
          ),
        ],
      ),
    );
  }

  Widget _buildComposer(ThemeData theme) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          top: BorderSide(color: theme.dividerColor.withValues(alpha: 0.45)),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 顶部精简模式切换条（深度推演 / 极速合参）
          Row(
            children: [
              _modeToggleChip(theme, TianfuInferenceMode.harness),
              const SizedBox(width: 6),
              _modeToggleChip(theme, TianfuInferenceMode.distilled),
              const Spacer(),
              if (_config.isHomeOsProxy)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.green.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'HomeOS 内置模型',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.green.shade700,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  controller: _inputCtl,
                  focusNode: _inputFocus,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _sendPrompt(),
                  decoration: const InputDecoration(
                    hintText: '问八字原局、某年流年运势，或随时问近期决策起奇门…',
                    isDense: true,
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (_streaming)
                FilledButton.tonal(
                  onPressed: _stopStreaming,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 11),
                    minimumSize: const Size(44, 42),
                  ),
                  child: const Icon(Icons.stop_rounded, size: 20),
                )
              else
                FilledButton(
                  onPressed: _sendPrompt,
                  style: FilledButton.styleFrom(
                    backgroundColor: _kBrandAccent,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 11),
                    minimumSize: const Size(44, 42),
                  ),
                  child: const Icon(Icons.arrow_upward_rounded, size: 20),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _modeToggleChip(ThemeData theme, TianfuInferenceMode target) {
    final selected = _mode == target;
    return InkWell(
      onTap: () {
        setState(() => _mode = target);
        AppSettings.instance.setTianfuMode(target);
      },
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: selected
              ? _kBrandAccent.withValues(alpha: 0.14)
              : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected
                ? _kBrandAccent.withValues(alpha: 0.5)
                : Colors.transparent,
          ),
        ),
        child: Text(
          target.labelZh,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected
                ? _kBrandAccent
                : theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// 渲染结构化命理正文（自动高亮「主判断 / 备选判断 / 行动方向」及盘面标签，保持全文可复制）。
class _FormattedAnswer extends StatelessWidget {
  const _FormattedAnswer({required this.text});
  final String text;

  static const Set<String> _sectionTitles = {
    '主判断',
    '备选判断',
    '行动方向',
    '综合建议',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final baseStyle = theme.textTheme.bodyMedium?.copyWith(
          fontSize: 14.8,
          height: 1.65,
        ) ??
        const TextStyle(fontSize: 14.8, height: 1.65);

    final lines = text.split('\n');
    final spans = <TextSpan>[];
    for (var i = 0; i < lines.length; i++) {
      final raw = lines[i];
      final trimmed = raw.trim().replaceFirst(RegExp(r'^#{1,4}\s*'), '');
      final nl = i < lines.length - 1 ? '\n' : '';

      if (_sectionTitles.contains(trimmed) ||
          (trimmed.endsWith('行动方向') && trimmed.length <= 12)) {
        spans.add(TextSpan(
          text: '$trimmed$nl',
          style: baseStyle.copyWith(
            fontSize: 15.5,
            fontWeight: FontWeight.w800,
            color: _kBrandAccent,
            height: 1.9,
          ),
        ));
        continue;
      }

      final metaMatch = RegExp(
        r'^(把握|盘面依据|现实表现|成立条件|分辨迹象|事业|钱财|财运|家宅|感情|健康)([：:])(.*)$',
      ).firstMatch(trimmed);
      if (metaMatch != null) {
        spans.add(TextSpan(
          text: '${metaMatch.group(1)}${metaMatch.group(2)}',
          style: baseStyle.copyWith(
            fontWeight: FontWeight.w700,
            color: theme.colorScheme.onSurface,
          ),
        ));
        spans.add(TextSpan(
          text: '${metaMatch.group(3)}$nl',
          style: baseStyle.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ));
        continue;
      }

      spans.add(TextSpan(text: '$raw$nl', style: baseStyle));
    }

    return SelectableText.rich(TextSpan(children: spans));
  }
}

class _ReasoningAccordion extends StatefulWidget {
  const _ReasoningAccordion({
    required this.text,
    this.initialExpanded = false,
  });
  final String text;
  final bool initialExpanded;

  @override
  State<_ReasoningAccordion> createState() => _ReasoningAccordionState();
}

class _ReasoningAccordionState extends State<_ReasoningAccordion> {
  late bool _expanded = widget.initialExpanded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            child: Row(
              children: [
                Icon(Icons.psychology_outlined,
                    size: 15, color: theme.colorScheme.onSurfaceVariant),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '模型原生思考链 (${widget.text.length} 字)',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Icon(
                  _expanded ? Icons.expand_less : Icons.expand_more,
                  size: 16,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
          if (_expanded) ...[
            const SizedBox(height: 6),
            SelectableText(
              widget.text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.55,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 快捷选择/新建命主档案弹窗，避免跳离当前对话流。
class _QuickProfileSheet extends StatefulWidget {
  const _QuickProfileSheet({
    required this.profiles,
    required this.activeProfile,
    required this.onPickExisting,
    this.initialEdit,
  });

  final List<BirthProfile> profiles;
  final BirthProfile? activeProfile;
  final ValueChanged<BirthProfile> onPickExisting;
  final BirthProfile? initialEdit;

  @override
  State<_QuickProfileSheet> createState() => _QuickProfileSheetState();
}

class _QuickProfileSheetState extends State<_QuickProfileSheet> {
  late bool _creating = widget.profiles.isEmpty || widget.initialEdit != null;
  late final _nameCtl =
      TextEditingController(text: widget.initialEdit?.name ?? '');
  late final _dateCtl = TextEditingController(
      text: widget.initialEdit?.birthDate ?? '1996-09-01');
  late final _timeCtl =
      TextEditingController(text: widget.initialEdit?.birthTime ?? '04:00');
  late final _placeCtl =
      TextEditingController(text: widget.initialEdit?.birthPlace ?? '');
  late String _gender = widget.initialEdit?.gender ?? '男';

  @override
  void dispose() {
    _nameCtl.dispose();
    _dateCtl.dispose();
    _timeCtl.dispose();
    _placeCtl.dispose();
    super.dispose();
  }

  void _submitNew() {
    final date = _dateCtl.text.trim();
    if (!RegExp(r'^\d{4}-\d{1,2}-\d{1,2}$').hasMatch(date)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请按 YYYY-MM-DD 格式填写阳历出生日期')),
      );
      return;
    }
    final name = _nameCtl.text.trim().isEmpty ? '命主' : _nameCtl.text.trim();
    final time = _timeCtl.text.trim();
    final place = _placeCtl.text.trim();
    final p = BirthProfile(
      id: widget.initialEdit?.id ?? ProfileStore.newId(),
      name: name,
      gender: _gender,
      birthDate: date,
      birthTime: time.isEmpty ? null : time,
      birthPlace: place.isEmpty ? null : place,
    );
    Navigator.of(context).pop(p);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 14, 16, 16 + bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  _creating ? '新建命主档案' : '切换命主档案',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                if (!_creating)
                  TextButton.icon(
                    onPressed: () => setState(() => _creating = true),
                    icon: const Icon(Icons.add, size: 17),
                    label: const Text('新建'),
                  )
                else if (widget.profiles.isNotEmpty)
                  TextButton(
                    onPressed: () => setState(() => _creating = false),
                    child: const Text('返回列表'),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            if (!_creating) ...[
              for (final p in widget.profiles)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                  leading: CircleAvatar(
                    backgroundColor: _kBrandAccent.withValues(alpha: 0.14),
                    child: Text(
                      p.name.isNotEmpty ? p.name.characters.first : '命',
                      style: const TextStyle(
                        color: _kBrandAccent,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  title: Text(p.name,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(p.summary()),
                  trailing: widget.activeProfile?.id == p.id
                      ? const Icon(Icons.check_circle, color: _kBrandAccent)
                      : null,
                  onTap: () => widget.onPickExisting(p),
                ),
            ] else ...[
              TextField(
                controller: _nameCtl,
                decoration: const InputDecoration(
                  labelText: '称呼 / 姓名',
                  hintText: '例：我 / 小明',
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: _dateCtl,
                      decoration: const InputDecoration(
                        labelText: '阳历出生日期 *',
                        hintText: 'YYYY-MM-DD',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _timeCtl,
                      decoration: const InputDecoration(
                        labelText: '出生时辰',
                        hintText: 'HH:MM',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  ChoiceChip(
                    label: const Text('男'),
                    selected: _gender == '男',
                    onSelected: (_) => setState(() => _gender = '男'),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Text('女'),
                    selected: _gender == '女',
                    onSelected: (_) => setState(() => _gender = '女'),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _placeCtl,
                      decoration: const InputDecoration(
                        labelText: '出生地（可选·真太阳时）',
                        hintText: '例：北京 / 杭州',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _submitNew,
                style: FilledButton.styleFrom(
                  backgroundColor: _kBrandAccent,
                  foregroundColor: Colors.white,
                ),
                child: const Text('保存并排盘'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
