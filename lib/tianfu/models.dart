// 天府 Agent 双模蒸馏核心数据模型 (纯 Dart, 零 Flutter 依赖).

import '../llm/protocol.dart';

/// 天府推演模式:
/// - distilled: 模式 2 (单次调用蒸馏 / Agent-to-Prompt): 预计算剪枝特征 + 候选年份扫描 + 单次三阶互证 CoT 流式输出.
/// - harness:   模式 1 (天府大师多核 Harness): 八字/紫微/奇门多 Sub-Agent 并行调用 35 个原子工具 + 冲突裁决 + 置信度量化.
enum TianfuInferenceMode {
  distilled('distilled', '极速合参', 'Fast Synthesis', '单次规则剪枝互证 · 省 Token 秒开'),
  harness('harness', '深度推演', 'Deep Reasoning', '分阶段排盘与原子工具链 · 跨派互证');

  const TianfuInferenceMode(
    this.storageKey,
    this.labelZh,
    this.labelEn,
    this.subtitleZh,
  );

  final String storageKey;
  final String labelZh;
  final String labelEn;
  final String subtitleZh;

  static TianfuInferenceMode fromStorage(String? raw) {
    for (final m in TianfuInferenceMode.values) {
      if (m.storageKey == raw || m.name == raw) return m;
    }
    return TianfuInferenceMode.distilled;
  }
}

/// 支持天府双模推演的引擎 ID 集合.
const Set<String> kTianfuSupportedEngineIds = {
  'tianfu',
  'bazi',
  'ziwei',
  'qimen',
};

bool supportsTianfuMode(String engineId) =>
    kTianfuSupportedEngineIds.contains(engineId);

/// 对话场景入口（对齐三枚场景胶囊：近期决策 / 命途推演 / 双人合盘）.
enum TianfuScenario {
  recentDecisions('recent_decisions', '近期决策', 'Recent Decisions'),
  lifeTracking('life_tracking', '命途推演', 'Life Tracking'),
  oneOnOne('one_on_one', '双人合盘', 'One-on-One');

  const TianfuScenario(this.storageKey, this.labelZh, this.labelEn);

  final String storageKey;
  final String labelZh;
  final String labelEn;

  static TianfuScenario fromStorage(String? raw) {
    for (final s in TianfuScenario.values) {
      if (s.storageKey == raw || s.name == raw) return s;
    }
    return TianfuScenario.lifeTracking;
  }
}

/// 双人合盘对象规格（支持完整档案或仅填出生年）.
class PartnerSpec {
  final String name;
  final String? birthDate;
  final String? birthTime;
  final String? gender;
  final String? birthPlace;
  final int? birthYearOnly;
  final String relation; // 恋人 / 配偶 / 亲子 / 朋友 / 商业 / 其他

  const PartnerSpec({
    required this.name,
    this.birthDate,
    this.birthTime,
    this.gender,
    this.birthPlace,
    this.birthYearOnly,
    this.relation = '恋人',
  });

  String get displayLabel {
    final who = name.trim().isNotEmpty
        ? name.trim()
        : (birthYearOnly != null ? '$birthYearOnly年生' : '对方');
    return relation.trim().isNotEmpty ? '$who · $relation' : who;
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        if (birthDate != null && birthDate!.isNotEmpty) 'birthDate': birthDate,
        if (birthTime != null && birthTime!.isNotEmpty) 'birthTime': birthTime,
        if (gender != null && gender!.isNotEmpty) 'gender': gender,
        if (birthPlace != null && birthPlace!.isNotEmpty)
          'birthPlace': birthPlace,
        if (birthYearOnly != null) 'birthYearOnly': birthYearOnly,
        'relation': relation,
      };

  factory PartnerSpec.fromJson(Map<String, dynamic> j) => PartnerSpec(
        name: (j['name'] as String?) ?? '',
        birthDate: j['birthDate'] as String?,
        birthTime: j['birthTime'] as String?,
        gender: j['gender'] as String?,
        birthPlace: j['birthPlace'] as String?,
        birthYearOnly: j['birthYearOnly'] as int?,
        relation: (j['relation'] as String?) ?? '恋人',
      );
}

/// 八字六柱表上动态绘制的干支刑冲合会弧线叠加层.
class BaziRelationOverlay {
  final String row; // 'gan' | 'zhi'
  final String colA; // 'liunian' | 'dayun' | 'year' | 'month' | 'day' | 'hour'
  final String colB;
  final String label; // '冲' | '合' | '刑' | '会' | '害' | '克'

  const BaziRelationOverlay({
    required this.row,
    required this.colA,
    required this.colB,
    required this.label,
  });

  Map<String, dynamic> toJson() => {
        'row': row,
        'colA': colA,
        'colB': colB,
        'label': label,
      };

  factory BaziRelationOverlay.fromJson(Map<String, dynamic> j) =>
      BaziRelationOverlay(
        row: (j['row'] as String?) ?? 'zhi',
        colA: (j['colA'] as String?) ?? 'month',
        colB: (j['colB'] as String?) ?? 'hour',
        label: (j['label'] as String?) ?? '合',
      );
}

/// 单次确定性原子工具调用记录.
class TianfuToolCallRecord {
  final String agentId;
  final String toolName;
  final Map<String, dynamic> arguments;
  final String resultSummary;
  final int durationMs;
  /// 语义化工具徽标 (如 '分析流通' / '排布命盘' / '检查命盘' / '查询大运' / '查询流年' / '查询星曜').
  final String categoryBadge;
  /// 面向用户的中文工具标题 (如 '命主八字原局流通关系' / '2027流年命宫星曜及大限层级').
  final String displayTitle;
  /// 关联的右侧命盘步骤快照序号 (1-based, 点击工具条可跳转到该帧盘面).
  final int? chartStepIndex;

  const TianfuToolCallRecord({
    required this.agentId,
    required this.toolName,
    required this.arguments,
    required this.resultSummary,
    this.durationMs = 0,
    this.categoryBadge = '',
    this.displayTitle = '',
    this.chartStepIndex,
  });

  TianfuToolCallRecord copyWith({int? chartStepIndex}) => TianfuToolCallRecord(
        agentId: agentId,
        toolName: toolName,
        arguments: arguments,
        resultSummary: resultSummary,
        durationMs: durationMs,
        categoryBadge: categoryBadge,
        displayTitle: displayTitle,
        chartStepIndex: chartStepIndex ?? this.chartStepIndex,
      );

  Map<String, dynamic> toJson() => {
        'agentId': agentId,
        'toolName': toolName,
        'arguments': arguments,
        'resultSummary': resultSummary,
        'durationMs': durationMs,
        if (categoryBadge.isNotEmpty) 'categoryBadge': categoryBadge,
        if (displayTitle.isNotEmpty) 'displayTitle': displayTitle,
        if (chartStepIndex != null) 'chartStepIndex': chartStepIndex,
      };

  factory TianfuToolCallRecord.fromJson(Map<String, dynamic> j) =>
      TianfuToolCallRecord(
        agentId: (j['agentId'] as String?) ?? '',
        toolName: (j['toolName'] as String?) ?? '',
        arguments:
            ((j['arguments'] as Map?) ?? const {}).cast<String, dynamic>(),
        resultSummary: (j['resultSummary'] as String?) ?? '',
        durationMs: (j['durationMs'] as int?) ?? 0,
        categoryBadge: (j['categoryBadge'] as String?) ?? '',
        displayTitle: (j['displayTitle'] as String?) ?? '',
        chartStepIndex: j['chartStepIndex'] as int?,
      );
}

/// 单个专职流派 Sub-Agent 的结构化研判报告.
class SubAgentReport {
  final String agentId; // 'bazi' | 'ziwei' | 'qimen'
  final String agentLabel;
  final String summary;
  final List<String> keyFindings;
  final Map<String, String> targetYearSignals;
  final String? preferredOption; // 评测选择题时可选输出 'A'|'B'|'C'|'D'
  final double confidence; // 0.0..1.0
  final List<String> caveats;
  final List<TianfuToolCallRecord> toolCalls;
  final bool usedFallback;

  const SubAgentReport({
    required this.agentId,
    required this.agentLabel,
    required this.summary,
    this.keyFindings = const [],
    this.targetYearSignals = const {},
    this.preferredOption,
    required this.confidence,
    this.caveats = const [],
    this.toolCalls = const [],
    this.usedFallback = false,
  });

  Map<String, dynamic> toJson() => {
        'agentId': agentId,
        'agentLabel': agentLabel,
        'summary': summary,
        'keyFindings': keyFindings,
        if (targetYearSignals.isNotEmpty)
          'targetYearSignals': targetYearSignals,
        if (preferredOption != null) 'preferredOption': preferredOption,
        'confidence': confidence,
        if (caveats.isNotEmpty) 'caveats': caveats,
        'toolCalls': toolCalls.map((t) => t.toJson()).toList(),
        if (usedFallback) 'usedFallback': true,
      };

  factory SubAgentReport.fromJson(Map<String, dynamic> j) => SubAgentReport(
        agentId: (j['agentId'] as String?) ?? '',
        agentLabel: (j['agentLabel'] as String?) ?? '',
        summary: (j['summary'] as String?) ?? '',
        keyFindings: ((j['keyFindings'] as List?) ?? const []).cast<String>(),
        targetYearSignals:
            ((j['targetYearSignals'] as Map?) ?? const {}).map(
          (k, v) => MapEntry(k.toString(), v.toString()),
        ),
        preferredOption: j['preferredOption'] as String?,
        confidence: ((j['confidence'] as num?) ?? 0.6).toDouble(),
        caveats: ((j['caveats'] as List?) ?? const []).cast<String>(),
        toolCalls: ((j['toolCalls'] as List?) ?? const [])
            .map((e) =>
                TianfuToolCallRecord.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        usedFallback: (j['usedFallback'] as bool?) ?? false,
      );
}

/// 单个渐进式推理阶段 (1:1 复刻 Tianfu Agent 的「推理即工具」独立阶段块):
/// 包含本阶段触发的细粒度确定性原子工具胶囊 + 本阶段独立上下文输出的中文专业推演段落.
class TianfuThinkingStage {
  final String stageId;
  final String stageTitle;
  final List<TianfuToolCallRecord> tools;
  final String analysis;
  final double confidence;
  final bool isRunning;

  const TianfuThinkingStage({
    required this.stageId,
    required this.stageTitle,
    this.tools = const [],
    this.analysis = '',
    this.confidence = 0.78,
    this.isRunning = false,
  });

  TianfuThinkingStage copyWith({
    List<TianfuToolCallRecord>? tools,
    String? analysis,
    double? confidence,
    bool? isRunning,
  }) =>
      TianfuThinkingStage(
        stageId: stageId,
        stageTitle: stageTitle,
        tools: tools ?? this.tools,
        analysis: analysis ?? this.analysis,
        confidence: confidence ?? this.confidence,
        isRunning: isRunning ?? this.isRunning,
      );

  Map<String, dynamic> toJson() => {
        'stageId': stageId,
        'stageTitle': stageTitle,
        'tools': tools.map((t) => t.toJson()).toList(),
        'analysis': analysis,
        'confidence': confidence,
      };

  factory TianfuThinkingStage.fromJson(Map<String, dynamic> j) =>
      TianfuThinkingStage(
        stageId: (j['stageId'] as String?) ?? '',
        stageTitle: (j['stageTitle'] as String?) ?? '',
        tools: ((j['tools'] as List?) ?? const [])
            .map((e) => TianfuToolCallRecord.fromJson(
                Map<String, dynamic>.from(e as Map)))
            .toList(),
        analysis: (j['analysis'] as String?) ?? '',
        confidence: ((j['confidence'] as num?) ?? 0.75).toDouble(),
      );
}

/// 实时动态命盘状态快照 (随多轮对话实时联动更新: 原局 → 岁运流年增列 → 实时奇门起局).
class TianfuLiveChartState {
  final int? activeYear;
  final String? activeDaYunGz;
  final String? activeDaYunShiShen;
  final List<Map<String, String>> activeDaYunHidden;
  final String? activeLiuNianGz;
  final String? activeLiuNianShiShen;
  final List<Map<String, String>> activeLiuNianHidden;
  final String? activeZiWeiDaXianZhi;
  final String? activeZiWeiLiuNianZhi;
  final List<String> activeZiWeiHighlightZhis;
  /// 当前查询的紫微宫位角色 (如 '命宫' / '官禄' / '财帛' / '夫妻').
  final String? activeZiWeiQueriedRole;
  /// 八字六柱表动态虚线圈与刑冲合会弧线叠加层.
  final List<BaziRelationOverlay> baziHighlights;
  final Map<String, dynamic>? liveQiMenChart;
  final String? qimenQueryLabel;
  final int? qimenSelfPalace;
  final int? qimenUseGodPalace;
  final String? qimenUseGodName;
  /// 推荐聚焦标签: 'ziwei' | 'bazi_qimen' | 'report'
  final String preferredTab;
  /// 顶部动态状态徽标 (如 '原局' / '2027 丁未 · 己亥' / '实时奇门 · 休假/暂停恢复')
  final String badgeLabel;
  final int updatedAtMs;

  const TianfuLiveChartState({
    this.activeYear,
    this.activeDaYunGz,
    this.activeDaYunShiShen,
    this.activeDaYunHidden = const [],
    this.activeLiuNianGz,
    this.activeLiuNianShiShen,
    this.activeLiuNianHidden = const [],
    this.activeZiWeiDaXianZhi,
    this.activeZiWeiLiuNianZhi,
    this.activeZiWeiHighlightZhis = const [],
    this.activeZiWeiQueriedRole,
    this.baziHighlights = const [],
    this.liveQiMenChart,
    this.qimenQueryLabel,
    this.qimenSelfPalace,
    this.qimenUseGodPalace,
    this.qimenUseGodName,
    this.preferredTab = 'bazi_qimen',
    this.badgeLabel = '原局',
    this.updatedAtMs = 0,
  });

  /// 跨轮次累积合并: 例如第 2 轮激活了 2027 流年/大运, 第 3 轮触发实时奇门起局时,
  /// 保留第 2 轮已展开的流年/大运列，同时实时刷新下方奇门九宫盘.
  TianfuLiveChartState mergeWith(TianfuLiveChartState? next) {
    if (next == null) return this;
    final hasNextYear = next.activeYear != null || next.activeLiuNianGz != null;
    final hasNextQiMen = next.liveQiMenChart != null;
    return TianfuLiveChartState(
      activeYear: hasNextYear ? next.activeYear : activeYear,
      activeDaYunGz: hasNextYear ? (next.activeDaYunGz ?? activeDaYunGz) : activeDaYunGz,
      activeDaYunShiShen: hasNextYear
          ? (next.activeDaYunShiShen ?? activeDaYunShiShen)
          : activeDaYunShiShen,
      activeDaYunHidden: hasNextYear && next.activeDaYunHidden.isNotEmpty
          ? next.activeDaYunHidden
          : activeDaYunHidden,
      activeLiuNianGz: hasNextYear ? next.activeLiuNianGz : activeLiuNianGz,
      activeLiuNianShiShen:
          hasNextYear ? next.activeLiuNianShiShen : activeLiuNianShiShen,
      activeLiuNianHidden: hasNextYear && next.activeLiuNianHidden.isNotEmpty
          ? next.activeLiuNianHidden
          : activeLiuNianHidden,
      activeZiWeiDaXianZhi:
          hasNextYear ? (next.activeZiWeiDaXianZhi ?? activeZiWeiDaXianZhi) : activeZiWeiDaXianZhi,
      activeZiWeiLiuNianZhi:
          hasNextYear ? (next.activeZiWeiLiuNianZhi ?? activeZiWeiLiuNianZhi) : activeZiWeiLiuNianZhi,
      activeZiWeiHighlightZhis: next.activeZiWeiHighlightZhis.isNotEmpty
          ? next.activeZiWeiHighlightZhis
          : activeZiWeiHighlightZhis,
      activeZiWeiQueriedRole:
          next.activeZiWeiQueriedRole ?? activeZiWeiQueriedRole,
      baziHighlights: next.baziHighlights.isNotEmpty
          ? next.baziHighlights
          : baziHighlights,
      liveQiMenChart: hasNextQiMen ? next.liveQiMenChart : liveQiMenChart,
      qimenQueryLabel: hasNextQiMen ? next.qimenQueryLabel : qimenQueryLabel,
      qimenSelfPalace: hasNextQiMen ? next.qimenSelfPalace : qimenSelfPalace,
      qimenUseGodPalace:
          hasNextQiMen ? next.qimenUseGodPalace : qimenUseGodPalace,
      qimenUseGodName: hasNextQiMen ? next.qimenUseGodName : qimenUseGodName,
      preferredTab: next.preferredTab,
      badgeLabel: next.badgeLabel.isNotEmpty ? next.badgeLabel : badgeLabel,
      updatedAtMs: next.updatedAtMs > 0 ? next.updatedAtMs : updatedAtMs,
    );
  }

  Map<String, dynamic> toJson() => {
        if (activeYear != null) 'activeYear': activeYear,
        if (activeDaYunGz != null) 'activeDaYunGz': activeDaYunGz,
        if (activeDaYunShiShen != null) 'activeDaYunShiShen': activeDaYunShiShen,
        if (activeDaYunHidden.isNotEmpty) 'activeDaYunHidden': activeDaYunHidden,
        if (activeLiuNianGz != null) 'activeLiuNianGz': activeLiuNianGz,
        if (activeLiuNianShiShen != null)
          'activeLiuNianShiShen': activeLiuNianShiShen,
        if (activeLiuNianHidden.isNotEmpty)
          'activeLiuNianHidden': activeLiuNianHidden,
        if (activeZiWeiDaXianZhi != null)
          'activeZiWeiDaXianZhi': activeZiWeiDaXianZhi,
        if (activeZiWeiLiuNianZhi != null)
          'activeZiWeiLiuNianZhi': activeZiWeiLiuNianZhi,
        if (activeZiWeiHighlightZhis.isNotEmpty)
          'activeZiWeiHighlightZhis': activeZiWeiHighlightZhis,
        if (activeZiWeiQueriedRole != null &&
            activeZiWeiQueriedRole!.isNotEmpty)
          'activeZiWeiQueriedRole': activeZiWeiQueriedRole,
        if (baziHighlights.isNotEmpty)
          'baziHighlights': baziHighlights.map((e) => e.toJson()).toList(),
        if (liveQiMenChart != null) 'liveQiMenChart': liveQiMenChart,
        if (qimenQueryLabel != null) 'qimenQueryLabel': qimenQueryLabel,
        if (qimenSelfPalace != null) 'qimenSelfPalace': qimenSelfPalace,
        if (qimenUseGodPalace != null) 'qimenUseGodPalace': qimenUseGodPalace,
        if (qimenUseGodName != null) 'qimenUseGodName': qimenUseGodName,
        'preferredTab': preferredTab,
        'badgeLabel': badgeLabel,
        if (updatedAtMs > 0) 'updatedAtMs': updatedAtMs,
      };

  static List<Map<String, String>> _decodeHidden(dynamic raw) {
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((m) => m.map((k, v) => MapEntry(k.toString(), v.toString())))
        .toList();
  }

  factory TianfuLiveChartState.fromJson(Map<String, dynamic> j) =>
      TianfuLiveChartState(
        activeYear: j['activeYear'] as int?,
        activeDaYunGz: j['activeDaYunGz'] as String?,
        activeDaYunShiShen: j['activeDaYunShiShen'] as String?,
        activeDaYunHidden: _decodeHidden(j['activeDaYunHidden']),
        activeLiuNianGz: j['activeLiuNianGz'] as String?,
        activeLiuNianShiShen: j['activeLiuNianShiShen'] as String?,
        activeLiuNianHidden: _decodeHidden(j['activeLiuNianHidden']),
        activeZiWeiDaXianZhi: j['activeZiWeiDaXianZhi'] as String?,
        activeZiWeiLiuNianZhi: j['activeZiWeiLiuNianZhi'] as String?,
        activeZiWeiHighlightZhis:
            ((j['activeZiWeiHighlightZhis'] as List?) ?? const []).cast<String>(),
        activeZiWeiQueriedRole: j['activeZiWeiQueriedRole'] as String?,
        baziHighlights: ((j['baziHighlights'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) =>
                BaziRelationOverlay.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        liveQiMenChart:
            (j['liveQiMenChart'] as Map?)?.cast<String, dynamic>(),
        qimenQueryLabel: j['qimenQueryLabel'] as String?,
        qimenSelfPalace: j['qimenSelfPalace'] as int?,
        qimenUseGodPalace: j['qimenUseGodPalace'] as int?,
        qimenUseGodName: j['qimenUseGodName'] as String?,
        preferredTab: (j['preferredTab'] as String?) ?? 'bazi_qimen',
        badgeLabel: (j['badgeLabel'] as String?) ?? '原局',
        updatedAtMs: (j['updatedAtMs'] as int?) ?? 0,
      );
}

/// 单帧实时命盘步进快照（绑定底部 Step X/N 滑块回放与左侧工具点击联动）.
class ChartStepSnapshot {
  final int stepIndex; // 1-based
  final String categoryTag; // 'Ziwei' | 'BaZi' | 'BaZi Qimen' | 'Report'
  final String title;
  final String toolName;
  final TianfuLiveChartState liveState;

  const ChartStepSnapshot({
    required this.stepIndex,
    required this.categoryTag,
    required this.title,
    this.toolName = '',
    required this.liveState,
  });

  Map<String, dynamic> toJson() => {
        'stepIndex': stepIndex,
        'categoryTag': categoryTag,
        'title': title,
        if (toolName.isNotEmpty) 'toolName': toolName,
        'liveState': liveState.toJson(),
      };

  factory ChartStepSnapshot.fromJson(Map<String, dynamic> j) =>
      ChartStepSnapshot(
        stepIndex: (j['stepIndex'] as int?) ?? 1,
        categoryTag: (j['categoryTag'] as String?) ?? 'BaZi Qimen',
        title: (j['title'] as String?) ?? '',
        toolName: (j['toolName'] as String?) ?? '',
        liveState: j['liveState'] is Map
            ? TianfuLiveChartState.fromJson(
                Map<String, dynamic>.from(j['liveState'] as Map),
              )
            : const TianfuLiveChartState(),
      );
}

/// 单条结构化命理判断卡片 (供「分析报告」Tab 实时渲染).
class TianfuJudgmentItem {
  final String headline;
  final String confidence; // 较高 / 中等偏高 / 中等
  final String basis; // 盘面依据
  final String manifestation; // 现实表现
  final String condition; // 成立条件
  final String distinction; // 分辨迹象

  const TianfuJudgmentItem({
    required this.headline,
    this.confidence = '',
    this.basis = '',
    this.manifestation = '',
    this.condition = '',
    this.distinction = '',
  });
}

/// 单轮对话提取出的结构化分析报告节 (主判断 / 备选判断 / 行动方向).
class TianfuReportEntry {
  final String turnLabel;
  final String question;
  final String preamble;
  final List<TianfuJudgmentItem> mainJudgments;
  final List<TianfuJudgmentItem> altJudgments;
  final List<String> actionDirections;

  const TianfuReportEntry({
    required this.turnLabel,
    required this.question,
    this.preamble = '',
    this.mainJudgments = const [],
    this.altJudgments = const [],
    this.actionDirections = const [],
  });

  bool get isEmpty =>
      mainJudgments.isEmpty &&
      altJudgments.isEmpty &&
      actionDirections.isEmpty &&
      preamble.isEmpty;
}

/// 将天府正文 Markdown/纯文本解析为结构化报告 (兼容有标题、无标题与历史记录).
class TianfuReportParser {
  static String _stripDecor(String s) => s
      .replaceAll(RegExp(r'^#{1,6}\s*'), '')
      .replaceAll(RegExp(r'^\*{1,2}|\*{1,2}$'), '')
      .replaceAll('**', '')
      .trim();

  static TianfuReportEntry parse({
    required String content,
    required String turnLabel,
    required String question,
  }) {
    final lines = content.replaceAll('\r\n', '\n').split('\n');
    String section = 'pre'; // pre | main | alt | action
    final preLines = <String>[];
    final mainItems = <TianfuJudgmentItem>[];
    final altItems = <TianfuJudgmentItem>[];
    final actions = <String>[];

    String curHeadline = '';
    String curConf = '';
    String curBasis = '';
    String curManif = '';
    String curCond = '';
    String curDist = '';

    void flushItem() {
      if (curHeadline.isEmpty &&
          curBasis.isEmpty &&
          curManif.isEmpty &&
          curConf.isEmpty) {
        return;
      }
      final item = TianfuJudgmentItem(
        headline: curHeadline.isNotEmpty ? curHeadline : curManif,
        confidence: curConf,
        basis: curBasis,
        manifestation: curManif,
        condition: curCond,
        distinction: curDist,
      );
      if (section == 'main') {
        mainItems.add(item);
      } else if (section == 'alt') {
        altItems.add(item);
      }
      curHeadline = '';
      curConf = '';
      curBasis = '';
      curManif = '';
      curCond = '';
      curDist = '';
    }

    for (final raw in lines) {
      final line = raw.trim();
      if (line.isEmpty) {
        if (section == 'main' || section == 'alt') {
          if (curBasis.isNotEmpty || curManif.isNotEmpty || curConf.isNotEmpty) {
            flushItem();
          }
        }
        continue;
      }
      final clean = _stripDecor(line);
      if (RegExp(r'^主判断(?:[:：]?)$').hasMatch(clean) ||
          RegExp(r'^[一二三四五1-9][、.\s]*主判断').hasMatch(clean)) {
        flushItem();
        section = 'main';
        continue;
      }
      if (RegExp(r'^备选判断(?:[:：]?)$').hasMatch(clean) ||
          RegExp(r'^[一二三四五1-9][、.\s]*备选判断').hasMatch(clean)) {
        flushItem();
        section = 'alt';
        continue;
      }
      if (RegExp(r'^(?:\d{4}年)?行动方向(?:[:：]?)$').hasMatch(clean) ||
          RegExp(r'^[一二三四五1-9][、.\s]*(?:\d{4}年)?行动方向').hasMatch(clean) ||
          clean == '行动建议') {
        flushItem();
        section = 'action';
        continue;
      }

      if (section == 'pre') {
        preLines.add(clean);
        continue;
      }
      if (section == 'action') {
        final bullet = clean.replaceFirst(RegExp(r'^[-•*]\s*'), '');
        if (bullet.isNotEmpty) actions.add(bullet);
        continue;
      }

      // 在主判断 / 备选判断块内解析结构化字段
      final confM = RegExp(r'^把握[:：]\s*(.+)$').firstMatch(clean);
      if (confM != null) {
        curConf = confM.group(1)!.replaceAll(RegExp(r'[。\.]$'), '').trim();
        continue;
      }
      final basisM = RegExp(r'^盘面依据[:：]\s*(.+)$').firstMatch(clean);
      if (basisM != null) {
        curBasis = basisM.group(1)!.trim();
        continue;
      }
      final manifM = RegExp(r'^现实表现[:：]\s*(.+)$').firstMatch(clean);
      if (manifM != null) {
        curManif = manifM.group(1)!.trim();
        continue;
      }
      final condM = RegExp(r'^成立条件[:：]\s*(.+)$').firstMatch(clean);
      if (condM != null) {
        curCond = condM.group(1)!.trim();
        continue;
      }
      final distM = RegExp(r'^分辨迹象[:：]\s*(.+)$').firstMatch(clean);
      if (distM != null) {
        curDist = distM.group(1)!.trim();
        continue;
      }

      // 新判断标题行
      if (curHeadline.isNotEmpty &&
          (curConf.isNotEmpty || curBasis.isNotEmpty || curManif.isNotEmpty)) {
        flushItem();
      }
      final headlineText = clean.replaceFirst(RegExp(r'^[-•*\d+\.、\s]+'), '');
      if (curHeadline.isEmpty) {
        curHeadline = headlineText;
      } else {
        curHeadline = '$curHeadline $headlineText';
      }
    }
    flushItem();

    // 兜底: 若旧历史消息未采用「主判断/备选判断」格式，按自然段提取前 4 段要点
    if (mainItems.isEmpty && altItems.isEmpty && actions.isEmpty) {
      final paras = content
          .split(RegExp(r'\n\s*\n'))
          .map((p) => _stripDecor(p.replaceAll('\n', ' ')))
          .where((p) => p.length > 20)
          .toList();
      for (var i = 0; i < paras.length && i < 4; i++) {
        final p = paras[i];
        final splitIdx = p.indexOf('。');
        final title = (splitIdx > 8 && splitIdx < 60)
            ? p.substring(0, splitIdx + 1)
            : (p.length > 48 ? '${p.substring(0, 48)}…' : p);
        mainItems.add(TianfuJudgmentItem(
          headline: title,
          manifestation: p,
        ));
      }
    }

    return TianfuReportEntry(
      turnLabel: turnLabel,
      question: question,
      preamble: preLines.join('\n').trim(),
      mainJudgments: mainItems,
      altJudgments: altItems,
      actionDirections: actions,
    );
  }
}

/// 一次天府推演的全链路工程追踪与置信度凭证 (可持久化到 ChatMessage).
class TianfuHarnessTrace {
  final TianfuInferenceMode mode;
  final String topic;
  final List<int> extractedYears;
  final String? boundaryWarning;
  final List<SubAgentReport> subAgentReports;
  final List<TianfuToolCallRecord> precomputedTools;
  final List<TianfuThinkingStage> stages;
  final double consensusScore; // 0.0..1.0
  final double overallConfidence; // 0.0..1.0
  final String confidenceLevel; // 高置信度 | 中等置信度 | 审慎参考
  final List<String> confidenceBreakdown;
  final List<String> conflictsResolved;
  final int prunedRulesCount;
  final List<String> prunedRulesNotes;
  final int totalDurationMs;
  final int thinkingSeconds;
  final TianfuLiveChartState? liveChartState;
  final List<ChartStepSnapshot> chartSteps;
  final List<String> followUpSuggestions;

  const TianfuHarnessTrace({
    required this.mode,
    required this.topic,
    this.extractedYears = const [],
    this.boundaryWarning,
    this.subAgentReports = const [],
    this.precomputedTools = const [],
    this.stages = const [],
    required this.consensusScore,
    required this.overallConfidence,
    required this.confidenceLevel,
    this.confidenceBreakdown = const [],
    this.conflictsResolved = const [],
    this.prunedRulesCount = 0,
    this.prunedRulesNotes = const [],
    this.totalDurationMs = 0,
    this.thinkingSeconds = 0,
    this.liveChartState,
    this.chartSteps = const [],
    this.followUpSuggestions = const [],
  });

  String get formattedThinkingDuration {
    final s = thinkingSeconds > 0 ? thinkingSeconds : (totalDurationMs / 1000).round();
    if (s <= 0) return '';
    if (s < 60) return '$s 秒';
    final mins = s ~/ 60;
    final rem = s % 60;
    return rem == 0 ? '$mins 分' : '$mins 分 $rem 秒';
  }

  int get totalToolCalls {
    final subCount = subAgentReports.fold<int>(0, (s, r) => s + r.toolCalls.length);
    if (stages.isNotEmpty) {
      return stages.fold<int>(0, (s, st) => s + st.tools.length) + subCount;
    }
    return precomputedTools.length + subCount;
  }

  Map<String, dynamic> toJson() => {
        'mode': mode.storageKey,
        'topic': topic,
        'extractedYears': extractedYears,
        if (boundaryWarning != null && boundaryWarning!.isNotEmpty)
          'boundaryWarning': boundaryWarning,
        'subAgentReports': subAgentReports.map((r) => r.toJson()).toList(),
        'precomputedTools': precomputedTools.map((t) => t.toJson()).toList(),
        if (stages.isNotEmpty) 'stages': stages.map((s) => s.toJson()).toList(),
        'consensusScore': consensusScore,
        'overallConfidence': overallConfidence,
        'confidenceLevel': confidenceLevel,
        'confidenceBreakdown': confidenceBreakdown,
        'conflictsResolved': conflictsResolved,
        'prunedRulesCount': prunedRulesCount,
        'prunedRulesNotes': prunedRulesNotes,
        'totalDurationMs': totalDurationMs,
        if (thinkingSeconds > 0) 'thinkingSeconds': thinkingSeconds,
        if (liveChartState != null) 'liveChartState': liveChartState!.toJson(),
        if (chartSteps.isNotEmpty)
          'chartSteps': chartSteps.map((s) => s.toJson()).toList(),
        if (followUpSuggestions.isNotEmpty)
          'followUpSuggestions': followUpSuggestions,
      };

  factory TianfuHarnessTrace.fromJson(Map<String, dynamic> j) =>
      TianfuHarnessTrace(
        mode: TianfuInferenceMode.fromStorage(j['mode'] as String?),
        topic: (j['topic'] as String?) ?? '综合',
        extractedYears:
            ((j['extractedYears'] as List?) ?? const []).cast<int>(),
        boundaryWarning: j['boundaryWarning'] as String?,
        subAgentReports: ((j['subAgentReports'] as List?) ?? const [])
            .map((e) =>
                SubAgentReport.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        precomputedTools: ((j['precomputedTools'] as List?) ?? const [])
            .map((e) => TianfuToolCallRecord.fromJson(
                Map<String, dynamic>.from(e as Map)))
            .toList(),
        stages: ((j['stages'] as List?) ?? const [])
            .map((e) => TianfuThinkingStage.fromJson(
                Map<String, dynamic>.from(e as Map)))
            .toList(),
        consensusScore: ((j['consensusScore'] as num?) ?? 0.65).toDouble(),
        overallConfidence:
            ((j['overallConfidence'] as num?) ?? 0.65).toDouble(),
        confidenceLevel: (j['confidenceLevel'] as String?) ?? '中等置信度',
        confidenceBreakdown:
            ((j['confidenceBreakdown'] as List?) ?? const []).cast<String>(),
        conflictsResolved:
            ((j['conflictsResolved'] as List?) ?? const []).cast<String>(),
        prunedRulesCount: (j['prunedRulesCount'] as int?) ?? 0,
        prunedRulesNotes:
            ((j['prunedRulesNotes'] as List?) ?? const []).cast<String>(),
        totalDurationMs: (j['totalDurationMs'] as int?) ?? 0,
        thinkingSeconds: (j['thinkingSeconds'] as int?) ?? 0,
        liveChartState: j['liveChartState'] is Map
            ? TianfuLiveChartState.fromJson(
                Map<String, dynamic>.from(j['liveChartState'] as Map),
              )
            : null,
        chartSteps: ((j['chartSteps'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => ChartStepSnapshot.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        followUpSuggestions:
            ((j['followUpSuggestions'] as List?) ?? const []).cast<String>(),
      );
}

enum TianfuEventKind { status, trace, chunk, resetDraft }

/// 流式编排事件: 阶段进度文案、工程 Trace 快照、LLM 增量输出 chunk 以及工具回合前清空正文草稿信号.
class TianfuStreamEvent {
  final TianfuEventKind kind;
  final String? statusText;
  final TianfuHarnessTrace? trace;
  final LLMChunk? chunk;

  const TianfuStreamEvent._({
    required this.kind,
    this.statusText,
    this.trace,
    this.chunk,
  });

  factory TianfuStreamEvent.status(String text) =>
      TianfuStreamEvent._(kind: TianfuEventKind.status, statusText: text);

  factory TianfuStreamEvent.trace(TianfuHarnessTrace trace) =>
      TianfuStreamEvent._(kind: TianfuEventKind.trace, trace: trace);

  factory TianfuStreamEvent.chunk(LLMChunk chunk) =>
      TianfuStreamEvent._(kind: TianfuEventKind.chunk, chunk: chunk);

  factory TianfuStreamEvent.resetDraft() =>
      const TianfuStreamEvent._(kind: TianfuEventKind.resetDraft);
}
