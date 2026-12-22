// divine v2.0.0 主工作台（像素级单色炭黑 / 宣纸浅白双主题 + 实时步进三合一命盘 + 多波次隔离 Sub-Agent）
// 左侧导航栏（命主切换 / 我的记忆 / 我的关注 / 新对话 / 收藏 / 历史 / 其他占卜 / 主题切换 / 设置）
// 中央工作区（新对话三大场景入口 & 复合输入框 / 纵线思考时间轴 & 推荐追问 / 我的记忆 / 我的关注）
// 右侧悬浮抽屉（紫微斗数 | 八字奇门 | 分析报告 + Step X/N 步进回放滑块）

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../core/divination.dart';
import '../../core/qimen.dart';
import '../../core/tianfu_engine.dart';
import '../../llm/client.dart';
import '../../llm/config.dart';
import '../../llm/stream_service.dart';
import '../../storage/app_settings.dart';
import '../../storage/history.dart';
import '../../storage/homeos_sync.dart';
import '../../storage/memory_store.dart';
import '../../storage/profile.dart';
import '../../storage/prompt_store.dart';
import '../../tianfu/distilled_prompt.dart';
import '../../tianfu/harness_orchestrator.dart';
import '../../tianfu/models.dart';
import '../../tianfu/rule_pruner.dart';
import '../theme/tianfu_theme.dart';
import '../widgets/tianfu_popovers.dart';
import '../widgets/tianfu_subpages.dart';
import '../widgets/tianfu_trace_panel.dart';
import '../widgets/tianfu_tri_chart_widget.dart';
import 'other_divination_screen.dart';
import 'reading_screen.dart';
import 'settings_screen.dart';

enum _HomeView { chat, memory, focus }

class _PromptExample {
  final String category;
  final String prompt;
  const _PromptExample(this.category, this.prompt);
}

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
  _HomeView _view = _HomeView.chat;
  TianfuScenario _scenario = TianfuScenario.recentDecisions;
  PartnerSpec? _partner;
  DateTime? _customQimenTime;
  int _promptSetIndex = 0;

  List<BirthProfile> _profiles = [];
  BirthProfile? _activeProfile;
  List<ReadingRecord> _history = [];
  bool _favoritesOpen = true;
  bool _historyOpen = true;

  // 当前对话会话态
  late String _sessionId = DateTime.now().microsecondsSinceEpoch.toString();
  String _sessionTitle = '';
  bool _sessionFavorite = false;
  DivinationResult? _activeResult;
  TianfuLiveChartState? _liveChartState;
  List<ChartStepSnapshot> _chartSteps = [];
  int _activeChartStepIndex = 0; // 0-based
  final List<ChatMessage> _messages = [];

  // 流式运行态
  bool _streaming = false;
  String _streamingText = '';
  String _streamingReasoning = '';
  String _streamingStatus = '';
  TianfuHarnessTrace? _streamingTrace;
  String? _error;
  StreamSubscription<dynamic>? _activeSub;

  // 布局开关
  bool _showSidebar = true;
  bool _showChartPane = false; // 欢迎页默认收起，对话或点击缩略盘条即展开
  int? _chartInitialTab;
  StateSetter? _modalSheetSetState;
  bool _autoOpenedDefault = false;
  String? _syncedUsername;
  bool _reloadingFromSync = false;

  static const Map<TianfuScenario, List<List<_PromptExample>>> _scenarioPrompts = {
    TianfuScenario.recentDecisions: [
      [
        _PromptExample('择日', '这周想休假，休几天、哪天开始休合适？'),
        _PromptExample('抉择', '朋友想借钱，既担心还款又怕伤感情，怎么处理？'),
        _PromptExample('风险', '下周有一场重要面试，但只准备了一半，结果会如何？'),
      ],
      [
        _PromptExample('择日', '近期哪几天更适合签约或推进关键谈判？'),
        _PromptExample('抉择', '手头有个副业合作机会，现在入场合适吗？'),
        _PromptExample('风险', '这笔大额消费或投资，近期推进有什么隐患？'),
      ],
    ],
    TianfuScenario.lifeTracking: [
      [
        _PromptExample('事业', '看看我的八字原局格局，适合走哪条发展路线？'),
        _PromptExample('流年', '2027年整体运势如何，事业与感情要注意什么？'),
        _PromptExample('成长', '我最大的优势和盲区是什么，如何发挥所长？'),
      ],
      [
        _PromptExample('事业', '现在工作稳定但成长有限，今年适合变动吗？'),
        _PromptExample('感情', '稳定的感情对我的事业是助力还是牵制？'),
        _PromptExample('财运', '我的财路先天厚薄如何，未来三年哪个窗口更强？'),
      ],
    ],
    TianfuScenario.oneOnOne: [
      [
        _PromptExample('协作', '我们最近沟通总卡壳，矛盾根源可能在哪里？'),
        _PromptExample('感情', '对方最近联系变少，这段关系的发展趋势如何？'),
        _PromptExample('亲友', '该如何理解对方的性格，相处边界怎么把握？'),
      ],
      [
        _PromptExample('合作', '我们适合长期合伙做事吗，分工和利益怎么定更稳？'),
        _PromptExample('婚恋', '双方性格互补还是容易硬碰硬，需要注意哪些节点？'),
        _PromptExample('亲友', '在重要家庭决策上，怎样沟通阻力最小？'),
      ],
    ],
  };

  @override
  void initState() {
    super.initState();
    _syncedUsername = HomeOsSyncService.instance.session?.username;
    _bootstrap();
    AppSettings.instance.addListener(_onSettingsChanged);
    HomeOsSyncService.instance.addListener(_onHomeOsSyncChanged);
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
    if (mounted) setState(() {});
  }

  void _onHomeOsSyncChanged() {
    if (!mounted) return;
    final svc = HomeOsSyncService.instance;
    final curUser = svc.session?.username;
    final accountChanged = curUser != _syncedUsername;
    if (accountChanged) {
      _syncedUsername = curUser;
      // 严格账号隔离：切换或解绑账号时清空当前屏幕对话态
      if (_streaming) _stopStreaming();
      _messages.clear();
      _sessionId = DateTime.now().microsecondsSinceEpoch.toString();
      _sessionTitle = '';
      _sessionFavorite = false;
      _activeResult = null;
      _liveChartState = null;
      _chartSteps = [];
      _activeChartStepIndex = 0;
      _error = null;
    }
    if (svc.isLinked) {
      final proxyCfg = svc.buildProxyLlmConfig();
      if (proxyCfg != null && (!_config.isReady || _config.isHomeOsProxy)) {
        _config = proxyCfg;
      }
    } else if (_config.isHomeOsProxy) {
      _config = LLMConfig();
    }
    if (!svc.syncing && !_reloadingFromSync) {
      _reloadAllFromDisk();
    } else {
      setState(() {});
    }
  }

  Future<void> _reloadAllFromDisk() async {
    _reloadingFromSync = true;
    try {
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
        if (_messages.isEmpty) {
          if (picked != null) {
            _rebuildBaseChartForProfile(picked);
          } else {
            _activeResult = null;
            _liveChartState = null;
            _chartSteps = [];
            _activeChartStepIndex = 0;
          }
        }
      });
    } finally {
      _reloadingFromSync = false;
    }
  }

  @override
  void dispose() {
    AppSettings.instance.removeListener(_onSettingsChanged);
    HomeOsSyncService.instance.removeListener(_onHomeOsSyncChanged);
    _activeSub?.cancel();
    _inputCtl.dispose();
    _inputFocus.dispose();
    _scrollCtl.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    await _reloadAllFromDisk();
    if (HomeOsSyncService.instance.isLinked) {
      final proxyCfg = HomeOsSyncService.instance.buildProxyLlmConfig();
      if (proxyCfg != null && (!_config.isReady || _config.isHomeOsProxy)) {
        if (mounted) setState(() => _config = proxyCfg);
      }
      final ok = await HomeOsSyncService.instance.syncAll();
      if (ok && mounted) {
        await _reloadAllFromDisk();
      }
    }
  }

  void _rebuildBaseChartForProfile(BirthProfile profile) {
    if ((profile.birthDate ?? '').trim().isEmpty) {
      _activeResult = null;
      _liveChartState = null;
      _chartSteps = [];
      _activeChartStepIndex = 0;
      return;
    }
    final res = TianfuEngine().perform(
      variantKey: 'overall',
      inputs: profile.toEngineInputs(),
    );
    final charts = TianfuDistilledBuilder.extractCharts(res);
    final baseState = TianfuDistilledBuilder.buildLiveChartState(
      baziExtras: charts.bazi,
      ziweiExtras: charts.ziwei,
      preferredTab: charts.ziwei != null ? 'ziwei' : 'bazi_qimen',
      badgeLabel: '原局',
    );
    _activeResult = res;
    _liveChartState = baseState;
    _chartSteps = [
      ChartStepSnapshot(
        stepIndex: 1,
        categoryTag: charts.ziwei != null ? 'Ziwei' : 'BaZi Qimen',
        title: '命盘初始化完成',
        toolName: 'init',
        liveState: baseState,
      ),
    ];
    _activeChartStepIndex = 0;
  }

  void _notifyChartUi() {
    _modalSheetSetState?.call(() {});
  }

  void _syncTraceSteps(TianfuHarnessTrace? trace) {
    if (trace == null) return;
    if (trace.chartSteps.isNotEmpty) {
      final wasAtTail =
          _chartSteps.isEmpty || _activeChartStepIndex >= _chartSteps.length - 1;
      _chartSteps = List<ChartStepSnapshot>.from(trace.chartSteps);
      if (AppSettings.instance.autoFollowChart || wasAtTail) {
        _activeChartStepIndex = _chartSteps.length - 1;
      } else {
        _activeChartStepIndex =
            _activeChartStepIndex.clamp(0, _chartSteps.length - 1);
      }
      _liveChartState = _chartSteps[_activeChartStepIndex].liveState;
    } else if (trace.liveChartState != null) {
      _liveChartState = _liveChartState == null
          ? trace.liveChartState
          : _liveChartState!.mergeWith(trace.liveChartState);
    }
    _notifyChartUi();
  }

  void _jumpToStepIndex(int oneBasedStep) {
    if (_chartSteps.isEmpty) return;
    final idx = (oneBasedStep - 1).clamp(0, _chartSteps.length - 1);
    final st = _chartSteps[idx].liveState;
    setState(() {
      _activeChartStepIndex = idx;
      _liveChartState = st;
      _chartInitialTab = _tabFromPref(st.preferredTab);
    });
    _openChartDrawer(initialTab: _chartInitialTab);
    _notifyChartUi();
  }

  int _tabFromPref(String pref) {
    if (pref == 'ziwei') return 0;
    if (pref == 'report') return 2;
    return 1;
  }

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
      _chartSteps = [
        ..._chartSteps,
        ChartStepSnapshot(
          stepIndex: _chartSteps.length + 1,
          categoryTag: 'BaZi Qimen',
          title: year == null ? '切回原局' : '查看 $year 流年大运',
          toolName: 'manual_year',
          liveState: next,
        ),
      ];
      _activeChartStepIndex = _chartSteps.length - 1;
    });
    _notifyChartUi();
  }

  void _onCastRealtimeQiMen() {
    final now = _customQimenTime ?? DateTime.now();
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
      _chartSteps = [
        ..._chartSteps,
        ChartStepSnapshot(
          stepIndex: _chartSteps.length + 1,
          categoryTag: 'BaZi Qimen',
          title: '即时起奇门局',
          toolName: 'manual_qimen',
          liveState: next,
        ),
      ];
      _activeChartStepIndex = _chartSteps.length - 1;
    });
    _notifyChartUi();
  }

  void _startNewSession() {
    if (_streaming) _stopStreaming();
    setState(() {
      _view = _HomeView.chat;
      _sessionId = DateTime.now().microsecondsSinceEpoch.toString();
      _sessionTitle = '';
      _sessionFavorite = false;
      _messages.clear();
      _streamingText = '';
      _streamingReasoning = '';
      _streamingStatus = '';
      _streamingTrace = null;
      _error = null;
      _showChartPane = false;
      if (_activeProfile != null) {
        _rebuildBaseChartForProfile(_activeProfile!);
      } else {
        _activeResult = null;
        _liveChartState = null;
        _chartSteps = [];
        _activeChartStepIndex = 0;
      }
    });
    _notifyChartUi();
  }

  Future<void> _selectProfile(BirthProfile p) async {
    await AppSettings.instance.setActiveProfileId(p.id);
    HomeOsSyncService.instance.pushSettings({'activeProfileId': p.id});
    if (!mounted) return;
    setState(() {
      _activeProfile = p;
      _sessionId = DateTime.now().microsecondsSinceEpoch.toString();
      _sessionTitle = '';
      _sessionFavorite = false;
      _messages.clear();
      _error = null;
      _rebuildBaseChartForProfile(p);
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

    final visibleMsgs =
        rec.messages.where((m) => m.role != 'system').toList();

    // 汇集所有消息中保存的盘面快照帧
    final restoredSteps = <ChartStepSnapshot>[];
    TianfuLiveChartState? restoredLive;
    for (final m in visibleMsgs) {
      final tr = m.tianfuTrace;
      if (tr == null) continue;
      final parsed = TianfuHarnessTrace.fromJson(tr);
      if (parsed.chartSteps.isNotEmpty) {
        restoredSteps.addAll(parsed.chartSteps);
      } else if (parsed.liveChartState != null) {
        restoredLive = parsed.liveChartState;
      }
    }
    if (restoredLive == null && rec.result.extras['liveState'] is Map) {
      restoredLive = TianfuLiveChartState.fromJson(
        Map<String, dynamic>.from(rec.result.extras['liveState'] as Map),
      );
    }
    if (restoredSteps.isEmpty) {
      final charts = TianfuDistilledBuilder.extractCharts(rec.result);
      final st = restoredLive ??
          TianfuDistilledBuilder.buildLiveChartState(
            baziExtras: charts.bazi,
            ziweiExtras: charts.ziwei,
          );
      restoredSteps.add(ChartStepSnapshot(
        stepIndex: 1,
        categoryTag: st.preferredTab == 'ziwei' ? 'Ziwei' : 'BaZi Qimen',
        title: st.badgeLabel.isNotEmpty ? st.badgeLabel : '命盘快照',
        liveState: st,
      ));
      restoredLive = st;
    } else {
      restoredLive = restoredSteps.last.liveState;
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
      _view = _HomeView.chat;
      _sessionId = rec.id;
      _sessionTitle = rec.question;
      _sessionFavorite = rec.favorite;
      _activeResult = rec.result;
      _chartSteps = restoredSteps;
      _activeChartStepIndex = restoredSteps.length - 1;
      _liveChartState = restoredLive;
      if (matchedProfile != null) _activeProfile = matchedProfile;
      _messages
        ..clear()
        ..addAll(visibleMsgs);
      _error = null;
      _showChartPane = MediaQuery.of(context).size.width >= 1080;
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

  Future<void> _saveCurrentSession({bool? forceFavorite}) async {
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
      engineName: '观象台',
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
      engineName: '观象台',
      question: firstQ,
      result: resultToSave,
      messages: List<ChatMessage>.from(_messages),
      favorite: forceFavorite ?? _sessionFavorite,
    );
    await HistoryStore.append(rec);
    await _reloadHistory();
  }

  Future<void> _toggleSessionFavorite([ReadingRecord? target]) async {
    if (target == null) {
      final next = !_sessionFavorite;
      setState(() => _sessionFavorite = next);
      await _saveCurrentSession(forceFavorite: next);
      return;
    }
    final next = target.copyWith(favorite: !target.favorite);
    await HistoryStore.append(next);
    if (target.id == _sessionId) {
      setState(() => _sessionFavorite = next.favorite);
    }
    await _reloadHistory();
  }

  Future<void> _deleteSession(ReadingRecord rec) async {
    await HistoryStore.deleteById(rec.id);
    if (rec.id == _sessionId) {
      _startNewSession();
    }
    await _reloadHistory();
  }

  Future<void> _maybeAutoSaveMemory({
    required String question,
    required String content,
    TianfuHarnessTrace? trace,
  }) async {
    if (!AppSettings.instance.timelineAutoSave) {
      return;
    }
    final pid = _activeProfile?.id ?? '__default__';
    final parsed = TianfuReportParser.parse(
      turnLabel: '',
      question: question,
      content: content,
    );
    if (parsed.mainJudgments.isEmpty) return;
    final top = parsed.mainJudgments.first;
    final yr = (trace?.extractedYears.isNotEmpty ?? false)
        ? trace!.extractedYears.first
        : DateTime.now().year;
    final dateLabel = (trace?.extractedYears.isNotEmpty ?? false)
        ? '${trace!.extractedYears.first}年'
        : DateFormat('yyyy-MM-dd').format(DateTime.now());
    await MemoryStore.save(MemoryEvent(
      profileId: pid,
      dateLabel: dateLabel,
      year: yr,
      title: question.length > 24 ? '${question.substring(0, 24)}…' : question,
      detail: top.headline,
      source: 'prediction',
    ));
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

  Future<BirthProfile?> _showQuickProfileSheet({
    bool createOnly = false,
    bool switchActive = true,
  }) async {
    final created = await showModalBottomSheet<BirthProfile>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _QuickProfileSheet(
        profiles: _profiles,
        activeProfile: _activeProfile,
        createOnly: createOnly,
        onPickExisting: (p) => Navigator.of(ctx).pop(p),
      ),
    );
    if (created != null) {
      await ProfileStore.save(created);
      await _reloadProfiles();
      if (switchActive) await _selectProfile(created);
    }
    return created;
  }

  Future<void> _openCompatibility() async {
    final picked = await showCompatibilityDialog(
      context: context,
      allProfiles: _profiles,
      activeProfile: _activeProfile,
      currentPartner: _partner,
      onCreateNewProfile: () =>
          _showQuickProfileSheet(createOnly: true, switchActive: false),
    );
    if (!mounted) return;
    if (picked == null) return;
    setState(() {
      if (picked.name == '__CLEAR__') {
        _partner = null;
      } else {
        _partner = picked;
        _scenario = TianfuScenario.oneOnOne;
      }
    });
  }

  void _openChartDrawer({int? initialTab}) {
    final width = MediaQuery.of(context).size.width;
    if (initialTab != null) _chartInitialTab = initialTab;
    if (width >= 1080) {
      setState(() => _showChartPane = true);
      return;
    }

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          _modalSheetSetState = setSheetState;
          final pal = TianfuPalette.of(ctx);
          return SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.92,
            child: TianfuTriChartWidget(
              extras: _activeResult?.extras ?? const {},
              accent: pal.brandAmber,
              liveState: _liveChartState,
              reportEntries: _buildReportEntries(),
              steps: _chartSteps,
              activeStepIndex: _activeChartStepIndex,
              autoFollowChart: AppSettings.instance.autoFollowChart,
              isModalSheet: true,
              initialTab: _chartInitialTab,
              onClose: () => Navigator.of(ctx).pop(),
              onStepChanged: (idx) {
                setState(() {
                  _activeChartStepIndex = idx;
                  if (idx >= 0 && idx < _chartSteps.length) {
                    _liveChartState = _chartSteps[idx].liveState;
                  }
                });
                setSheetState(() {});
              },
              onSelectYear: _onManualSelectYear,
              onCastRealtimeQiMen: _onCastRealtimeQiMen,
            ),
          );
        },
      ),
    ).whenComplete(() => _modalSheetSetState = null);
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
      final choice = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('先连接模型或 HomeOS'),
          content: const Text(
            '绑定 HomeOS 账号即可免填 API Key 并与桌面端共享全部对话；也可以去「设置」手动填写自定义 LLM API Key。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'cancel'),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'settings'),
              child: const Text('手动配置 Key'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 'homeos'),
              child: const Text('绑定 HomeOS'),
            ),
          ],
        ),
      );
      if (choice == 'settings') {
        await _openSettings();
      } else if (choice == 'homeos') {
        await _showHomeOsLoginDialog();
      }
      return;
    }

    if (_scenario == TianfuScenario.oneOnOne && _partner == null) {
      await _openCompatibility();
      if (_partner == null) return;
    }

    final intent = RulePruner.extractQueryIntent(text);
    final isQiMen = _scenario == TianfuScenario.recentDecisions ||
        intent.isRealtimeQiMenDecision;
    if (_activeResult == null) {
      if (isQiMen) {
        _activeResult = QiMenEngine().perform(
          variantKey: 'oracle',
          inputs: {
            'question': text,
            if (_activeProfile?.gender != null)
              'gender': _activeProfile!.gender!,
          },
        );
      } else {
        final picked = await _showQuickProfileSheet();
        if (picked == null || _activeResult == null) return;
      }
    }

    if (presetText == null) _inputCtl.clear();
    if (_sessionTitle.isEmpty) _sessionTitle = text;
    if (_view != _HomeView.chat) setState(() => _view = _HomeView.chat);

    final memCtx = await MemoryStore.buildPromptContext(_activeProfile?.id);
    final customActive = PromptStore.instance.activeFor('tianfu');
    final mode = AppSettings.instance.tianfuMode;

    if (mode == TianfuInferenceMode.harness) {
      await _runHarnessTurn(
        question: text,
        customSystemPromptOverride: customActive?.body,
        memoryContext: memCtx,
      );
    } else {
      await _runDistilledTurn(
        question: text,
        customSystemPromptOverride: customActive?.body,
        memoryContext: memCtx,
      );
    }
  }

  Future<void> _runHarnessTurn({
    required String question,
    String? customSystemPromptOverride,
    String? memoryContext,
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
      _streamingStatus = '正在启动隔离多波次推演…';
      _streamingTrace = null;
      _error = null;
      if (AppSettings.instance.autoFollowChart &&
          MediaQuery.of(context).size.width >= 1080) {
        _showChartPane = true;
      }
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
        referenceDateTime: _customQimenTime,
        reasoningDepth: AppSettings.instance.reasoningDepth,
        scenario: _scenario,
        partner: _partner,
        memoryContext: memoryContext,
        proactiveQuestions: AppSettings.instance.proactiveQuestions,
        qimenLocationCity: (AppSettings.instance.qimenCity ?? '').trim().isNotEmpty
            ? AppSettings.instance.qimenCity
            : _activeProfile?.birthPlace,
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
                _syncTraceSteps(ev.trace);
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
      final finalContent = contentBuf.toString();
      setState(() {
        _messages.add(ChatMessage(
          role: 'assistant',
          content: finalContent,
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
      await _maybeAutoSaveMemory(
        question: question,
        content: finalContent,
        trace: latestTrace,
      );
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
    String? memoryContext,
  }) async {
    final liveStreaming = AppSettings.instance.streaming;
    final bundle = TianfuDistilledBuilder.build(
      result: _activeResult!,
      question: question,
      customSystemPromptOverride: customSystemPromptOverride,
      memoryContext: memoryContext,
      partner: _partner,
      scenario: _scenario,
      referenceDateTime: _customQimenTime,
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
      _syncTraceSteps(bundle.trace);
      _streaming = true;
      _streamingText = '';
      _streamingReasoning = '';
      _streamingStatus = '正在执行极速规则剪枝合参…';
      _streamingTrace = bundle.trace;
      _error = null;
    });
    _scrollToBottom();

    final contentBuf = StringBuffer();
    final reasoningBuf = StringBuffer();
    await LlmStreamService.start();
    final completer = Completer<void>();
    try {
      final stream = LLMClient.streamChat(
        _config,
        apiMessages,
        reasoningEffortOverride: AppSettings.instance.reasoningDepth == 'low'
            ? ReasoningEffort.low
            : _config.reasoningEffort,
      );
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
      final finalContent = contentBuf.toString();
      setState(() {
        _messages.add(ChatMessage(
          role: 'assistant',
          content: finalContent,
          reasoning: reasoningBuf.toString(),
          tianfuTrace: bundle.trace.toJson(),
        ));
        _streaming = false;
        _streamingText = '';
        _streamingReasoning = '';
        _streamingStatus = '';
        _streamingTrace = null;
      });
      _scrollToBottom();
      await _saveCurrentSession();
      await _maybeAutoSaveMemory(
        question: question,
        content: finalContent,
        trace: bundle.trace,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _streaming = false;
        _streamingText = '';
        _streamingReasoning = '';
        _streamingStatus = '';
        _streamingTrace = null;
        _error = e.toString();
      });
    } finally {
      _activeSub = null;
      await LlmStreamService.stop();
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollCtl.hasClients) return;
      _scrollCtl.animateTo(
        _scrollCtl.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  // ============================== 构建界面 ==============================

  @override
  Widget build(BuildContext context) {
    final pal = TianfuPalette.of(context);
    final width = MediaQuery.of(context).size.width;
    final showDesktopSidebar = width >= 900;
    final showDesktopChart =
        width >= 1080 && _showChartPane && _view == _HomeView.chat;

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: pal.screen,
      drawer: showDesktopSidebar
          ? null
          : Drawer(
              backgroundColor: pal.sidebar,
              width: 268,
              child: SafeArea(child: _buildSidebar(pal, isDrawer: true)),
            ),
      body: SafeArea(
        child: Row(
          children: [
            if (showDesktopSidebar && _showSidebar)
              Container(
                width: 260,
                decoration: BoxDecoration(
                  color: pal.sidebar,
                  border: Border(
                    right: BorderSide(color: pal.borderSubtle, width: 0.8),
                  ),
                ),
                child: _buildSidebar(pal, isDrawer: false),
              ),
            Expanded(
              child: Column(
                children: [
                  _buildTopBar(pal, showDesktopSidebar, showDesktopChart),
                  Expanded(
                    child: switch (_view) {
                      _HomeView.memory => TianfuMemoryView(
                          profile: _activeProfile,
                          onGoChat: () => setState(() => _view = _HomeView.chat),
                        ),
                      _HomeView.focus => TianfuFocusView(
                          profile: _activeProfile,
                          config: _config,
                          onAskFollowUp: (q) {
                            setState(() => _view = _HomeView.chat);
                            _sendPrompt(q);
                          },
                        ),
                      _HomeView.chat => _messages.isEmpty && !_streaming
                          ? _buildWelcomeStage(pal, showDesktopChart)
                          : _buildActiveChatStage(pal, showDesktopChart),
                    },
                  ),
                ],
              ),
            ),
            if (showDesktopChart)
              SizedBox(
                width: 458,
                child: TianfuTriChartWidget(
                  extras: _activeResult?.extras ?? const {},
                  accent: pal.brandAmber,
                  liveState: _liveChartState,
                  reportEntries: _buildReportEntries(),
                  steps: _chartSteps,
                  activeStepIndex: _activeChartStepIndex,
                  autoFollowChart: AppSettings.instance.autoFollowChart,
                  initialTab: _chartInitialTab,
                  onClose: () => setState(() => _showChartPane = false),
                  onStepChanged: (idx) {
                    setState(() {
                      _activeChartStepIndex = idx;
                      if (idx >= 0 && idx < _chartSteps.length) {
                        _liveChartState = _chartSteps[idx].liveState;
                      }
                    });
                  },
                  onSelectYear: _onManualSelectYear,
                  onCastRealtimeQiMen: _onCastRealtimeQiMen,
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ------------------------------ 左侧边栏 ------------------------------

  Widget _buildSidebar(TianfuPalette pal, {required bool isDrawer}) {
    final favorites = _history.where((h) => h.favorite).toList();
    final recents = _history.take(30).toList();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 品牌顶行
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.asset(
                  'assets/icon/app_icon.jpg',
                  width: 22,
                  height: 22,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) =>
                      DivineNodeMark(size: 20, color: pal.foreground),
                ),
              ),
              const SizedBox(width: 9),
              Text(
                '观象台',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: pal.foreground,
                  letterSpacing: 0.4,
                ),
              ),
              const Spacer(),
              IconButton(
                tooltip: '收起侧边栏',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.view_sidebar_outlined,
                  size: 18,
                  color: pal.mutedForeground,
                ),
                onPressed: () {
                  if (isDrawer) {
                    Navigator.of(context).pop();
                  } else {
                    setState(() => _showSidebar = false);
                  }
                },
              ),
            ],
          ),
        ),
        // HomeOS 云同步账号卡片 (多端共享 + 严格账号隔离)
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
          child: _buildHomeOsAccountCard(pal, isDrawer: isDrawer),
        ),
        // 当前生辰档案切换项
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: _sidebarNavItem(
            pal,
            icon: Icons.person_outline_rounded,
            label: _activeProfile?.name ?? '选择生辰档案',
            selected: false,
            onTap: () {
              if (isDrawer) Navigator.of(context).pop();
              _showQuickProfileSheet();
            },
          ),
        ),
        const SizedBox(height: 2),
        // 一级导航: 我的记忆 / 我的关注 / 新对话
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Column(
            children: [
              _sidebarNavItem(
                pal,
                icon: Icons.bookmark_border_rounded,
                label: '我的记忆',
                selected: _view == _HomeView.memory,
                onTap: () {
                  if (isDrawer) Navigator.of(context).pop();
                  setState(() => _view = _HomeView.memory);
                },
              ),
              _sidebarNavItem(
                pal,
                icon: Icons.calendar_today_outlined,
                label: '我的关注',
                selected: _view == _HomeView.focus,
                onTap: () {
                  if (isDrawer) Navigator.of(context).pop();
                  setState(() => _view = _HomeView.focus);
                },
              ),
              _sidebarNavItem(
                pal,
                icon: Icons.edit_square,
                label: '新对话',
                selected: _view == _HomeView.chat && _messages.isEmpty,
                onTap: () {
                  if (isDrawer) Navigator.of(context).pop();
                  _startNewSession();
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        // 可滚动分组: 收藏 / 历史
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            children: [
              _sectionToggle(
                pal,
                label: '收藏',
                open: _favoritesOpen,
                onTap: () => setState(() => _favoritesOpen = !_favoritesOpen),
              ),
              if (_favoritesOpen)
                if (favorites.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Center(
                      child: Text(
                        '暂无收藏',
                        style: TextStyle(fontSize: 12, color: pal.placeholder),
                      ),
                    ),
                  )
                else
                  for (final rec in favorites)
                    _historyItem(pal, rec, isDrawer: isDrawer),
              const SizedBox(height: 8),
              _sectionToggle(
                pal,
                label: '历史',
                open: _historyOpen,
                onTap: () => setState(() => _historyOpen = !_historyOpen),
              ),
              if (_historyOpen)
                if (recents.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Center(
                      child: Text(
                        '暂无历史对话',
                        style: TextStyle(fontSize: 12, color: pal.placeholder),
                      ),
                    ),
                  )
                else
                  for (final rec in recents)
                    _historyItem(pal, rec, isDrawer: isDrawer),
              const SizedBox(height: 10),
              Divider(height: 1, color: pal.borderSubtle),
              const SizedBox(height: 6),
              _sidebarNavItem(
                pal,
                icon: Icons.apps_rounded,
                label: '随手一占',
                selected: false,
                onTap: () {
                  if (isDrawer) Navigator.of(context).pop();
                  _openOtherDivinations();
                },
              ),
            ],
          ),
        ),
        // 底部工具栏: 主题切换 + 设置齿轮
        Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: pal.borderSubtle, width: 0.8),
            ),
          ),
          child: Row(
            children: [
              IconButton(
                tooltip: '设置',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.settings_outlined,
                  size: 19,
                  color: pal.mutedForeground,
                ),
                onPressed: () {
                  if (isDrawer) Navigator.of(context).pop();
                  _openSettings();
                },
              ),
              const Spacer(),
              IconButton(
                tooltip: isDark ? '切换宣纸浅白' : '切换极简炭黑',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                  size: 18,
                  color: pal.mutedForeground,
                ),
                onPressed: () => AppSettings.instance.setThemeMode(
                  isDark ? AppThemeMode.light : AppThemeMode.dark,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildHomeOsAccountCard(TianfuPalette pal, {required bool isDrawer}) {
    final svc = HomeOsSyncService.instance;
    final sess = svc.session;
    if (svc.isLinked && sess != null) {
      return InkWell(
        borderRadius: BorderRadius.circular(11),
        onTap: () {
          if (isDrawer) Navigator.of(context).pop();
          _showHomeOsAccountSheet();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: pal.surface,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: pal.borderSubtle),
          ),
          child: Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: svc.lastError != null
                      ? pal.brandAmber
                      : const Color(0xFF22C55E),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      sess.displayName.isNotEmpty
                          ? sess.displayName
                          : sess.username,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: pal.foreground,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      svc.syncing
                          ? '正在同步云端对话…'
                          : '@${sess.username} · HomeOS 云同步',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: pal.mutedForeground,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (svc.syncing)
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.6,
                    color: pal.mutedForeground,
                  ),
                )
              else
                IconButton(
                  tooltip: '立即同步',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  icon: Icon(
                    Icons.sync_rounded,
                    size: 16,
                    color: pal.mutedForeground,
                  ),
                  onPressed: () async {
                    final ok = await HomeOsSyncService.instance.syncAll();
                    if (!mounted) return;
                    if (ok) {
                      await _reloadAllFromDisk();
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('已同步 HomeOS 云端账号与对话')),
                      );
                    } else if (HomeOsSyncService.instance.lastError != null) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(HomeOsSyncService.instance.lastError!),
                        ),
                      );
                    }
                  },
                ),
            ],
          ),
        ),
      );
    }

    return InkWell(
      borderRadius: BorderRadius.circular(11),
      onTap: () {
        if (isDrawer) Navigator.of(context).pop();
        _showHomeOsLoginDialog();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: pal.surface,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: pal.borderSubtle),
        ),
        child: Row(
          children: [
            Icon(Icons.cloud_sync_outlined, size: 16, color: pal.brandAmber),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '连接 HomeOS 账号',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: pal.foreground,
                    ),
                  ),
                  Text(
                    '跨端同步对话 · 账号隔离 · 免填 Key',
                    style: TextStyle(fontSize: 10.5, color: pal.mutedForeground),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 16, color: pal.placeholder),
          ],
        ),
      ),
    );
  }

  Future<void> _showHomeOsAccountSheet() async {
    final svc = HomeOsSyncService.instance;
    final sess = svc.session;
    if (sess == null) {
      await _showHomeOsLoginDialog();
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      builder: (ctx) {
        final pal = TianfuPalette.of(ctx);
        final lastStr = svc.lastSyncAt != null
            ? DateFormat('MM-dd HH:mm:ss').format(svc.lastSyncAt!)
            : '尚未同步';
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.verified_user_outlined,
                      size: 20, color: pal.brandAmber),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${sess.displayName} (@${sess.username})',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: pal.foreground,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                '当前线路：${svc.activeBaseUrl}',
                style: TextStyle(fontSize: 12.5, color: pal.mutedForeground),
              ),
              const SizedBox(height: 4),
              Text(
                '最近同步：$lastStr（本账号对话、档案与记忆已与其他账号隔离）',
                style: TextStyle(fontSize: 12, color: pal.mutedForeground),
              ),
              if (svc.lastError != null) ...[
                const SizedBox(height: 6),
                Text(
                  svc.lastError!,
                  style: const TextStyle(fontSize: 12, color: Color(0xFFEF4444)),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.sync_rounded, size: 17),
                      label: const Text('立即同步'),
                      onPressed: () async {
                        Navigator.of(ctx).pop();
                        final ok = await HomeOsSyncService.instance.syncAll();
                        if (!mounted) return;
                        if (ok) await _reloadAllFromDisk();
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(ok
                                ? '云端同步完成'
                                : (HomeOsSyncService.instance.lastError ??
                                    '同步失败')),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.swap_horiz_rounded, size: 17),
                      label: const Text('切换账号'),
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        _showHomeOsLoginDialog();
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFFEF4444),
                ),
                icon: const Icon(Icons.logout_rounded, size: 17),
                label: const Text('退出并清空本机该账号缓存'),
                onPressed: () async {
                  Navigator.of(ctx).pop();
                  await HomeOsSyncService.instance
                      .unlinkAccount(clearLocalData: true);
                  if (!mounted) return;
                  await _reloadAllFromDisk();
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('已解绑 HomeOS 账号并清空本机缓存')),
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showHomeOsLoginDialog() async {
    final prev = HomeOsSyncService.instance.session;
    final serverCtl = TextEditingController(
      text: prev?.activeBaseUrl.isNotEmpty == true
          ? prev!.activeBaseUrl
          : (prev?.lanUrl ?? ''),
    );
    final wanCtl = TextEditingController(text: prev?.wanUrl ?? '');
    final userCtl = TextEditingController(text: prev?.username ?? '');
    final passCtl = TextEditingController();
    final totpCtl = TextEditingController();
    bool needTotp = false;
    bool busy = false;
    String? errMsg;

    await showDialog<void>(
      context: context,
      barrierDismissible: !busy,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final pal = TianfuPalette.of(ctx);
          return AlertDialog(
            backgroundColor: pal.surface,
            title: const Text('登录 HomeOS 同步账号'),
            content: SingleChildScrollView(
              child: SizedBox(
                width: 360,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '登录自己的 HomeOS 账号后，档案、历史对话、收藏、记忆与关注将与桌面端实时互通，且自动隔离家庭其他成员数据。',
                      style: TextStyle(
                        fontSize: 12,
                        color: pal.mutedForeground,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: serverCtl,
                      decoration: const InputDecoration(
                        labelText: 'HomeOS 服务器地址 *',
                        hintText: 'https://your-homeos-domain 或内网地址',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: wanCtl,
                      decoration: const InputDecoration(
                        labelText: '备用公网 / 内网地址（可选）',
                        hintText: '外出自动切换线路',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: userCtl,
                      decoration: const InputDecoration(
                        labelText: 'HomeOS 用户名 *',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: passCtl,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: '密码 *',
                      ),
                    ),
                    if (needTotp) ...[
                      const SizedBox(height: 8),
                      TextField(
                        controller: totpCtl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: '6 位 2FA 动态验证码 *',
                        ),
                      ),
                    ],
                    if (errMsg != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        errMsg!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFFEF4444),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: busy ? null : () => Navigator.of(ctx).pop(),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: busy
                    ? null
                    : () async {
                        setDlgState(() {
                          busy = true;
                          errMsg = null;
                        });
                        final res = await HomeOsSyncService.instance.login(
                          serverUrl: serverCtl.text,
                          wanUrl: wanCtl.text,
                          username: userCtl.text,
                          password: passCtl.text,
                          totpCode: totpCtl.text,
                        );
                        if (!ctx.mounted) return;
                        if (res.ok) {
                          Navigator.of(ctx).pop();
                          if (mounted) {
                            await _reloadAllFromDisk();
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(res.message)),
                              );
                            }
                          }
                        } else {
                          setDlgState(() {
                            busy = false;
                            if (res.requireTotp) needTotp = true;
                            errMsg = res.message;
                          });
                        }
                      },
                child: busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('登录并同步'),
              ),
            ],
          );
        },
      ),
    );
    serverCtl.dispose();
    wanCtl.dispose();
    userCtl.dispose();
    passCtl.dispose();
    totpCtl.dispose();
  }

  Widget _sidebarNavItem(
    TianfuPalette pal, {
    required IconData icon,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 1.5),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? pal.hover : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 17,
              color: selected ? pal.foreground : pal.mutedForeground,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
                  color: selected ? pal.foreground : pal.mutedForeground,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionToggle(
    TianfuPalette pal, {
    required String label,
    required bool open,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        child: Row(
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: pal.placeholder,
                fontWeight: FontWeight.w500,
              ),
            ),
            const Spacer(),
            Icon(
              open
                  ? Icons.keyboard_arrow_up_rounded
                  : Icons.keyboard_arrow_down_rounded,
              size: 15,
              color: pal.placeholder,
            ),
          ],
        ),
      ),
    );
  }

  Widget _historyItem(
    TianfuPalette pal,
    ReadingRecord rec, {
    required bool isDrawer,
  }) {
    final active = rec.id == _sessionId && _messages.isNotEmpty;
    final hhmm = DateFormat('HH:mm').format(rec.ts);
    return InkWell(
      borderRadius: BorderRadius.circular(9),
      onTap: () {
        if (isDrawer) Navigator.of(context).pop();
        _openSessionRecord(rec);
      },
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 1),
        padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
        decoration: BoxDecoration(
          color: active ? pal.hover : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                rec.question.isNotEmpty ? rec.question : rec.engineName,
                style: TextStyle(
                  fontSize: 13,
                  color: active ? pal.foreground : pal.foreground.withValues(alpha: 0.85),
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 4),
            Text(
              hhmm,
              style: TextStyle(fontSize: 11, color: pal.placeholder),
            ),
            PopupMenuButton<String>(
              padding: EdgeInsets.zero,
              iconSize: 15,
              icon: Icon(Icons.more_vert_rounded, color: pal.placeholder),
              color: pal.surface,
              onSelected: (v) {
                if (v == 'fav') _toggleSessionFavorite(rec);
                if (v == 'del') _deleteSession(rec);
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'fav',
                  child: Text(rec.favorite ? '取消收藏' : '收藏会话'),
                ),
                const PopupMenuItem(value: 'del', child: Text('删除')),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ------------------------------ 顶部极简栏 ------------------------------

  Widget _buildTopBar(
    TianfuPalette pal,
    bool showDesktopSidebar,
    bool showDesktopChart,
  ) {
    final profileText = _activeProfile == null
        ? '录入生辰档案'
        : '${_activeProfile!.name}'
            '${_activeProfile!.birthDate != null ? '  ${_activeProfile!.birthDate}' : ''}'
            '${_activeProfile!.birthTime != null ? ' ${_activeProfile!.birthTime}' : ''}';

    final connLabel = !_config.isReady
        ? '未配置模型'
        : (_config.isHomeOsProxy ? 'Proxy · 在线' : _config.model);

    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        children: [
          if (!showDesktopSidebar || !_showSidebar)
            IconButton(
              tooltip: '展开侧边栏',
              visualDensity: VisualDensity.compact,
              icon: Icon(
                showDesktopSidebar
                    ? Icons.view_sidebar_outlined
                    : Icons.menu_rounded,
                size: 20,
                color: pal.mutedForeground,
              ),
              onPressed: () {
                if (showDesktopSidebar) {
                  setState(() => _showSidebar = true);
                } else {
                  _scaffoldKey.currentState?.openDrawer();
                }
              },
            ),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => _showQuickProfileSheet(),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          profileText,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                            color: pal.foreground,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 16,
                        color: pal.mutedForeground,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: _openSettings,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: pal.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: pal.borderSubtle),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _config.isReady
                          ? const Color(0xFF22C55E)
                          : pal.brandAmber,
                    ),
                  ),
                  const SizedBox(width: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 110),
                    child: Text(
                      connLabel,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: pal.mutedForeground,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_view == _HomeView.chat && !showDesktopChart) ...[
            const SizedBox(width: 6),
            IconButton(
              tooltip: '展开命盘',
              visualDensity: VisualDensity.compact,
              icon: Icon(
                Icons.grid_view_rounded,
                size: 19,
                color: pal.foreground,
              ),
              onPressed: () => _openChartDrawer(),
            ),
          ],
        ],
      ),
    );
  }

  // ------------------------------ 新对话欢迎态 ------------------------------

  Widget _buildWelcomeStage(TianfuPalette pal, bool showDesktopChart) {
    final sets = _scenarioPrompts[_scenario]!;
    final currentExamples = sets[_promptSetIndex % sets.length];
    final latestStep =
        _chartSteps.isNotEmpty ? _chartSteps.last : null;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 660),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const SizedBox(height: 62),
              // 品牌 3D 浑仪徽标 + 标语
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.22),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Image.asset(
                    'assets/icon/app_icon.jpg',
                    width: 54,
                    height: 54,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) =>
                        DivineNodeMark(size: 38, color: pal.foreground),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                '知时、知势、知止',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w400,
                  color: pal.foreground,
                  letterSpacing: 1.2,
                ),
              ),
              const SizedBox(height: 28),
              // 标志性复合输入框（顶贴缩略命盘条）
              _buildCompositeComposer(
                pal,
                showMiniStrip: !showDesktopChart && _activeResult != null,
                miniStripLabel: latestStep?.title ?? '命盘初始化完成',
                miniStripCount: _chartSteps.length,
                placeholder: _scenario == TianfuScenario.oneOnOne
                    ? '先选择合盘对象，再描述你们的关系与近期处境'
                    : '描述正在发生的事、时间节点与你在纠结的问题',
              ),
              const SizedBox(height: 18),
              // 三大场景入口胶囊
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  _scenarioPill(
                    pal,
                    TianfuScenario.recentDecisions,
                    Icons.event_note_outlined,
                  ),
                  _scenarioPill(
                    pal,
                    TianfuScenario.lifeTracking,
                    Icons.timeline_rounded,
                  ),
                  _scenarioPill(
                    pal,
                    TianfuScenario.oneOnOne,
                    Icons.people_outline_rounded,
                  ),
                ],
              ),
              const SizedBox(height: 22),
              // 分类示例问题列表
              for (final ex in currentExamples)
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => _sendPrompt(ex.prompt),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 48,
                          child: Text(
                            ex.category,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: pal.foreground,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            ex.prompt,
                            style: TextStyle(
                              fontSize: 13,
                              color: pal.mutedForeground,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: pal.mutedForeground,
                  textStyle: const TextStyle(fontSize: 12.5),
                ),
                onPressed: () =>
                    setState(() => _promptSetIndex = _promptSetIndex + 1),
                icon: const Icon(Icons.refresh_rounded, size: 15),
                label: const Text('换一批问题'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _scenarioPill(
    TianfuPalette pal,
    TianfuScenario sc,
    IconData icon,
  ) {
    final selected = _scenario == sc;
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () => setState(() {
        _scenario = sc;
        _promptSetIndex = 0;
      }),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? pal.primaryPillBg : pal.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? pal.primaryPillBg : pal.borderSubtle,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 15,
              color: selected ? pal.primaryPillFg : pal.mutedForeground,
            ),
            const SizedBox(width: 6),
            Text(
              sc.labelZh,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? pal.primaryPillFg : pal.foreground,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ------------------------------ 对话进行态 ------------------------------

  Widget _buildActiveChatStage(TianfuPalette pal, bool showDesktopChart) {
    final latestStep =
        _chartSteps.isNotEmpty ? _chartSteps.last : null;
    final userCount = _messages.where((m) => m.role == 'user').length;

    return Column(
      children: [
        Expanded(
          child: Stack(
            children: [
              ListView(
                controller: _scrollCtl,
                padding: const EdgeInsets.fromLTRB(20, 12, 28, 24),
                children: [
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 720),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var i = 0; i < _messages.length; i++)
                            _buildMessageBlock(
                              pal,
                              _messages[i],
                              isLast: i == _messages.length - 1 && !_streaming,
                            ),
                          if (_streaming) _buildStreamingBlock(pal),
                          if (_error != null)
                            Container(
                              margin: const EdgeInsets.only(top: 10),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEF4444)
                                    .withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: const Color(0xFFEF4444)
                                      .withValues(alpha: 0.35),
                                ),
                              ),
                              child: Text(
                                _error!,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: Color(0xFFFCA5A5),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              // 右缘极简轮次 Minimap 指示条
              if (userCount > 1)
                Positioned(
                  right: 10,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < userCount && i < 12; i++)
                          Container(
                            width: i == userCount - 1 ? 14 : 9,
                            height: 2,
                            margin: const EdgeInsets.symmetric(vertical: 4),
                            decoration: BoxDecoration(
                              color: i == userCount - 1
                                  ? pal.foreground
                                  : pal.placeholder,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        // 底部复合输入区
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: _buildCompositeComposer(
                pal,
                showMiniStrip: !showDesktopChart && _activeResult != null,
                miniStripLabel: latestStep?.title ?? '命盘已就绪',
                miniStripCount: _chartSteps.length,
                placeholder: '继续追问，或记录一件正在发生的事…',
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            '内容由 AI 基于传统命理计算模型生成，仅供参考，请理性判断',
            style: TextStyle(fontSize: 10.5, color: pal.placeholder),
          ),
        ),
      ],
    );
  }

  Widget _buildMessageBlock(
    TianfuPalette pal,
    ChatMessage msg, {
    required bool isLast,
  }) {
    if (msg.role == 'user') {
      return Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 10),
        child: Align(
          alignment: Alignment.centerRight,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
              decoration: BoxDecoration(
                color: pal.userBubbleBg,
                borderRadius: BorderRadius.circular(16),
              ),
              child: SelectableText(
                msg.content,
                style: TextStyle(
                  fontSize: 14.5,
                  color: pal.foreground,
                  height: 1.5,
                ),
              ),
            ),
          ),
        ),
      );
    }

    final trace = msg.tianfuTrace != null
        ? TianfuHarnessTrace.fromJson(msg.tianfuTrace!)
        : null;

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (trace != null)
            TianfuTracePanel(
              trace: trace,
              accent: pal.brandAmber,
              onTapStep: _jumpToStepIndex,
            ),
          if (trace?.liveChartState != null || _liveChartState != null)
            _buildInlineChartSummaryCard(
              pal,
              trace?.liveChartState ?? _liveChartState!,
            ),
          _StructuredReplyText(text: msg.content),
          if (msg.interrupted)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '（输出已中断）',
                style: TextStyle(fontSize: 11.5, color: pal.brandAmber),
              ),
            ),
          const SizedBox(height: 8),
          // 轻操作栏
          Row(
            children: [
              _miniActionIcon(
                pal,
                Icons.copy_rounded,
                '复制',
                () => Clipboard.setData(ClipboardData(text: msg.content)),
              ),
              _miniActionIcon(
                pal,
                _sessionFavorite ? Icons.star_rounded : Icons.star_border_rounded,
                _sessionFavorite ? '取消收藏' : '收藏',
                () => _toggleSessionFavorite(),
                color: _sessionFavorite ? pal.brandAmber : null,
              ),
              _miniActionIcon(
                pal,
                Icons.analytics_outlined,
                '分析报告',
                () => _openChartDrawer(initialTab: 2),
              ),
            ],
          ),
          // 推荐追问
          if (isLast && trace != null && trace.followUpSuggestions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.auto_awesome_outlined,
                        size: 13.5,
                        color: pal.mutedForeground,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        '推荐追问',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: pal.mutedForeground,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  for (final s in trace.followUpSuggestions)
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => _sendPrompt(s),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: pal.borderSubtle,
                              width: 0.7,
                            ),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                s,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  color: pal.foreground,
                                ),
                              ),
                            ),
                            Icon(
                              Icons.north_east_rounded,
                              size: 14,
                              color: pal.placeholder,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildStreamingBlock(TianfuPalette pal) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_streamingTrace != null)
            TianfuTracePanel(
              trace: _streamingTrace!,
              accent: pal.brandAmber,
              live: true,
              initialExpanded: true,
              onTapStep: _jumpToStepIndex,
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: 13,
                    height: 13,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.6,
                      color: pal.mutedForeground,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _streamingStatus.isNotEmpty ? _streamingStatus : '推演中…',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: pal.mutedForeground,
                    ),
                  ),
                ],
              ),
            ),
          if (_streamingText.isNotEmpty)
            _StructuredReplyText(text: _streamingText),
        ],
      ),
    );
  }

  Widget _miniActionIcon(
    TianfuPalette pal,
    IconData icon,
    String tooltip,
    VoidCallback onTap, {
    Color? color,
  }) {
    return IconButton(
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      iconSize: 16,
      color: color ?? pal.mutedForeground,
      icon: Icon(icon),
      onPressed: onTap,
    );
  }

  Widget _buildInlineChartSummaryCard(
    TianfuPalette pal,
    TianfuLiveChartState st,
  ) {
    final parts = <String>[];
    if (st.liveQiMenChart != null) {
      final dun = (st.liveQiMenChart!['dunLabel'] as String?) ?? '';
      final qm = st.qimenUseGodName != null ? '用神:${st.qimenUseGodName}' : '';
      if (dun.isNotEmpty) parts.add(dun);
      if (qm.isNotEmpty) parts.add(qm);
    } else {
      final bazi = _activeResult != null
          ? TianfuDistilledBuilder.extractCharts(_activeResult!).bazi
          : null;
      final p = (bazi?['pillars'] as Map?)?.cast<String, dynamic>();
      if (p != null) {
        final fourP = [p['year'], p['month'], p['day'], p['hour']]
            .where((e) => e != null && e.toString().isNotEmpty)
            .join(' · ');
        if (fourP.isNotEmpty) parts.add(fourP);
      }
      if (st.activeYear != null) {
        final dy = st.activeDaYunGz != null ? '/${st.activeDaYunGz}运' : '';
        parts.add('${st.activeYear} ${st.activeLiuNianGz ?? ''}$dy'.trim());
      }
    }
    final summary = parts.isNotEmpty
        ? parts.join('  |  ')
        : (st.badgeLabel.isNotEmpty ? st.badgeLabel : '点击查看完整命盘');

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(11),
        onTap: () => _openChartDrawer(
          initialTab: _tabFromPref(st.preferredTab),
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: pal.surface,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: pal.borderSubtle),
          ),
          child: Row(
            children: [
              Icon(
                Icons.grid_view_rounded,
                size: 14,
                color: pal.brandAmber,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  summary,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: pal.foreground.withValues(alpha: 0.9),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '查看命盘',
                style: TextStyle(
                  fontSize: 11.5,
                  color: pal.brandAmber,
                  fontWeight: FontWeight.w500,
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 15,
                color: pal.brandAmber,
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ------------------------------ 复合输入框 ------------------------------

  Widget _buildCompositeComposer(
    TianfuPalette pal, {
    required bool showMiniStrip,
    required String miniStripLabel,
    required int miniStripCount,
    required String placeholder,
  }) {
    final settings = AppSettings.instance;
    final isDeep = settings.tianfuMode == TianfuInferenceMode.harness;
    final showPartnerPill =
        _scenario == TianfuScenario.oneOnOne || _partner != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showMiniStrip)
          TianfuMiniChartStrip(
            label: miniStripLabel,
            stepCount: miniStripCount,
            onTap: () => _openChartDrawer(),
          ),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 10, 8),
          decoration: BoxDecoration(
            color: pal.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: pal.border, width: 0.9),
          ),
          child: Column(
            children: [
              TextField(
                controller: _inputCtl,
                focusNode: _inputFocus,
                minLines: 2,
                maxLines: 5,
                style: TextStyle(fontSize: 14.5, color: pal.foreground),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 2,
                    vertical: 2,
                  ),
                  hintText: placeholder,
                  hintStyle: TextStyle(
                    fontSize: 14,
                    color: pal.placeholder,
                  ),
                ),
                onSubmitted: (_) => _sendPrompt(),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  // 推演设置按钮
                  IconButton(
                    tooltip: '推演设置',
                    visualDensity: VisualDensity.compact,
                    iconSize: 18,
                    color: (_customQimenTime != null ||
                            (settings.qimenCity ?? '').isNotEmpty)
                        ? pal.brandAmber
                        : pal.mutedForeground,
                    icon: const Icon(Icons.tune_rounded),
                    onPressed: () => showAdvancedSettingsPopover(
                      context: context,
                      customQimenTime: _customQimenTime,
                      onCustomQimenTimeChanged: (dt) =>
                          setState(() => _customQimenTime = dt),
                      profileBirthPlace: _activeProfile?.birthPlace,
                    ),
                  ),
                  // 双人合盘按钮 / 胶囊
                  if (showPartnerPill)
                    InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: _openCompatibility,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: _partner != null
                              ? pal.chipSelectedBg
                              : pal.primaryPillBg,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.people_outline_rounded,
                              size: 14,
                              color: _partner != null
                                  ? pal.foreground
                                  : pal.primaryPillFg,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              _partner != null
                                  ? _partner!.displayLabel
                                  : '选择合盘对象',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: _partner != null
                                    ? pal.foreground
                                    : pal.primaryPillFg,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    IconButton(
                      tooltip: '双人合盘',
                      visualDensity: VisualDensity.compact,
                      iconSize: 18,
                      color: pal.mutedForeground,
                      icon: const Icon(Icons.people_outline_rounded),
                      onPressed: _openCompatibility,
                    ),
                  const Spacer(),
                  // 极简两档切换：深度推演 / 快速问答
                  Container(
                    padding: const EdgeInsets.all(2.5),
                    decoration: BoxDecoration(
                      color: pal.hover,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: pal.borderSubtle),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _modeChip(
                          pal,
                          label: '深度推演',
                          selected: isDeep,
                          onTap: () {
                            settings.setTianfuMode(TianfuInferenceMode.harness);
                            HomeOsSyncService.instance
                                .pushSettings({'tianfuMode': 'harness'});
                          },
                        ),
                        _modeChip(
                          pal,
                          label: '快速问答',
                          selected: !isDeep,
                          onTap: () {
                            settings
                                .setTianfuMode(TianfuInferenceMode.distilled);
                            HomeOsSyncService.instance
                                .pushSettings({'tianfuMode': 'distilled'});
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  // 发送 / 停止圆按钮
                  InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: _streaming ? _stopStreaming : _sendPrompt,
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _streaming
                            ? pal.primaryPillBg
                            : pal.chipSelectedBg,
                      ),
                      child: Icon(
                        _streaming
                            ? Icons.stop_rounded
                            : Icons.arrow_upward_rounded,
                        size: 18,
                        color: _streaming ? pal.primaryPillFg : pal.foreground,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _modeChip(
    TianfuPalette pal, {
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(13),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? pal.primaryPillBg : Colors.transparent,
          borderRadius: BorderRadius.circular(13),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? pal.primaryPillFg : pal.mutedForeground,
          ),
        ),
      ),
    );
  }
}

// ============================== 结构化回复文本渲染 ==============================

class _StructuredReplyText extends StatelessWidget {
  const _StructuredReplyText({required this.text});
  final String text;

  static const Set<String> _sectionTitles = {
    '主判断',
    '备选判断',
    '行动方向',
    '综合建议',
  };

  @override
  Widget build(BuildContext context) {
    final pal = TianfuPalette.of(context);
    final baseStyle = TextStyle(
      fontSize: 14.5,
      height: 1.7,
      color: pal.foreground,
    );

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
            fontWeight: FontWeight.w700,
            color: pal.foreground,
            height: 2.0,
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
            fontWeight: FontWeight.w600,
            color: pal.foreground,
          ),
        ));
        spans.add(TextSpan(
          text: '${metaMatch.group(3)}$nl',
          style: baseStyle.copyWith(color: pal.foreground.withValues(alpha: 0.85)),
        ));
        continue;
      }

      spans.add(TextSpan(text: '$raw$nl', style: baseStyle));
    }

    return SelectableText.rich(TextSpan(children: spans));
  }
}

// ============================== 快捷新建/切换档案 ==============================

class _QuickProfileSheet extends StatefulWidget {
  const _QuickProfileSheet({
    required this.profiles,
    required this.activeProfile,
    required this.onPickExisting,
    this.createOnly = false,
  });

  final List<BirthProfile> profiles;
  final BirthProfile? activeProfile;
  final ValueChanged<BirthProfile> onPickExisting;
  final bool createOnly;

  @override
  State<_QuickProfileSheet> createState() => _QuickProfileSheetState();
}

class _QuickProfileSheetState extends State<_QuickProfileSheet> {
  late bool _creating = widget.createOnly || widget.profiles.isEmpty;
  final _nameCtl = TextEditingController();
  final _dateCtl = TextEditingController(text: '1996-09-01');
  final _timeCtl = TextEditingController(text: '04:00');
  final _placeCtl = TextEditingController();
  String _gender = '男';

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
    final name = _nameCtl.text.trim().isEmpty ? '我的档案' : _nameCtl.text.trim();
    final time = _timeCtl.text.trim();
    final place = _placeCtl.text.trim();
    Navigator.of(context).pop(BirthProfile(
      id: ProfileStore.newId(),
      name: name,
      gender: _gender,
      birthDate: date,
      birthTime: time.isEmpty ? null : time,
      birthPlace: place.isEmpty ? null : place,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final pal = TianfuPalette.of(context);
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(18, 16, 18, 18 + bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  _creating ? '新建生辰档案' : '切换生辰档案',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: pal.foreground,
                  ),
                ),
                const Spacer(),
                if (!_creating)
                  TextButton.icon(
                    onPressed: () => setState(() => _creating = true),
                    icon: const Icon(Icons.add, size: 17),
                    label: const Text('新建'),
                  )
                else if (widget.profiles.isNotEmpty && !widget.createOnly)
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
                    backgroundColor: pal.hover,
                    child: Text(
                      p.name.isNotEmpty ? p.name.characters.first : '命',
                      style: TextStyle(
                        color: pal.foreground,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  title: Text(
                    p.name,
                    style: TextStyle(
                      fontWeight: FontWeight.w500,
                      color: pal.foreground,
                    ),
                  ),
                  subtitle: Text(
                    p.summary(),
                    style: TextStyle(color: pal.mutedForeground),
                  ),
                  trailing: widget.activeProfile?.id == p.id
                      ? Icon(Icons.check_circle, color: pal.brandAmber)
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
                child: const Text('保存并排盘'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
