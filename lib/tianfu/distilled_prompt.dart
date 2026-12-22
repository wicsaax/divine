// 模式 2: 天府单次调用蒸馏 (Agent-to-Prompt Distillation, 纯 Dart, 零 Flutter 依赖).
//
// 把模式 1 多智能体协作与 MingLi-Bench 调优验证的核心方法论蒸馏压缩到单次 API 请求中:
//   1. 本地零延迟完成三盘(或单引擎)确定性排盘 + 问题年份预扫描 + 冲突弱规则剪枝
//   2. 注入高信噪比特征包 + 三阶互证 CoT 系统协议 (取象定性 → 剪枝互证 → 量化交付)
//   3. 单次流式输出即可同时兼具“零心算幻觉”、“多流派互证”与“低延迟省 Token”优势.

import 'dart:convert';

import 'package:lunar/lunar.dart';

import '../core/bazi_rules.dart';
import '../core/divination.dart';
import '../core/qimen.dart';
import '../core/ziwei_rules.dart';
import 'confidence.dart';
import 'models.dart';
import 'rule_pruner.dart';

class DistilledPromptBundle {
  final String systemPrompt;
  final String userPrompt;
  final TianfuHarnessTrace trace;
  final PrunedFeaturePack featurePack;

  const DistilledPromptBundle({
    required this.systemPrompt,
    required this.userPrompt,
    required this.trace,
    required this.featurePack,
  });
}

class TianfuDistilledBuilder {
  /// 从任意支持的 DivinationResult (`tianfu` | `bazi` | `ziwei` | `qimen`) 抽取三盘 extras.
  static ({
    Map<String, dynamic>? bazi,
    Map<String, dynamic>? ziwei,
    Map<String, dynamic>? qimen,
  }) extractCharts(DivinationResult result) {
    final ex = result.extras;
    switch (result.engineId) {
      case 'tianfu':
        return (
          bazi: (ex['bazi'] as Map?)?.cast<String, dynamic>(),
          ziwei: (ex['ziwei'] as Map?)?.cast<String, dynamic>(),
          qimen: (ex['qimen'] as Map?)?.cast<String, dynamic>(),
        );
      case 'bazi':
        return (bazi: ex, ziwei: null, qimen: null);
      case 'ziwei':
        return (bazi: null, ziwei: ex, qimen: null);
      case 'qimen':
        return (bazi: null, ziwei: null, qimen: ex);
      default:
        return (bazi: null, ziwei: null, qimen: null);
    }
  }

  /// 根据当前轮次的排盘与焦点构造实时动态命盘状态 (供 UI 三个 Tab 同步变动).
  static TianfuLiveChartState buildLiveChartState({
    Map<String, dynamic>? baziExtras,
    Map<String, dynamic>? ziweiExtras,
    Map<String, dynamic>? liveQiMenChart,
    Map<String, dynamic>? qimenDecision,
    int? activeYear,
    String? badgeLabel,
    String preferredTab = 'bazi_qimen',
    List<BaziRelationOverlay> baziHighlights = const [],
    String? highlightZiWeiPalaceZhi,
    String? activeZiWeiQueriedRole,
  }) {
    String? daYunGz;
    String? daYunShiShen;
    var daYunHidden = const <Map<String, String>>[];
    String? liuNianGz;
    String? liuNianShiShen;
    var liuNianHidden = const <Map<String, String>>[];
    String? zwDaXianZhi;
    String? zwLiuNianZhi;
    final zwHighlights = <String>[];

    if (activeYear != null && baziExtras != null) {
      final dm = (baziExtras['dayMaster'] as String?) ?? '';
      liuNianGz = Solar.fromYmd(activeYear, 6, 15)
          .getLunar()
          .getEightChar()
          .getYear();
      if (liuNianGz.length >= 2 && dm.isNotEmpty) {
        liuNianShiShen = tenGodOf(dm, liuNianGz[0]);
        final hidden = zhiHiddenGans[liuNianGz[1]] ?? const <String>[];
        liuNianHidden = [
          for (final g in hidden) {'gan': g, 'shiShen': tenGodOf(dm, g)},
        ];
      }

      final daYunList = ((baziExtras['daYun'] as List?) ?? const []).cast<Map>();
      for (final d in daYunList) {
        final gz = (d['gz'] as String?) ?? '';
        final sy = d['startYear'] as int? ?? 0;
        final ey = d['endYear'] as int? ?? 0;
        if (gz.length >= 2 && !gz.startsWith('(') && activeYear >= sy && activeYear <= ey) {
          daYunGz = gz;
          if (dm.isNotEmpty) {
            daYunShiShen = tenGodOf(dm, gz[0]);
            final hidden = zhiHiddenGans[gz[1]] ?? const <String>[];
            daYunHidden = [
              for (final g in hidden) {'gan': g, 'shiShen': tenGodOf(dm, g)},
            ];
          }
          break;
        }
      }
    }

    if (activeYear != null && ziweiExtras != null) {
      final queryRole = (activeZiWeiQueriedRole != null &&
              activeZiWeiQueriedRole.trim().isNotEmpty)
          ? activeZiWeiQueriedRole.trim()
          : '命宫';
      final ov =
          ZiWeiRuleEngine.queryYearPalaceOverlay(ziweiExtras, activeYear, queryRole);
      final fwd = (ov['forwardLiuNianPalace'] as Map?)?.cast<String, dynamic>();
      final fwdGz = (fwd?['ganZhi'] as String?) ?? '';
      final targetZhi = (fwd?['zhi'] as String?) ??
          (fwdGz.length >= 2 ? fwdGz[1] : '');
      final lnZhi = (ov['liuNianZhi'] as String?) ??
          (queryRole == '命宫' ? targetZhi : '');
      final dxZhi = (ov['activeDaXianZhi'] as String?) ?? '';
      if (dxZhi.isNotEmpty) {
        zwDaXianZhi = dxZhi;
        zwHighlights.add(dxZhi);
      }
      if (lnZhi.isNotEmpty) {
        zwLiuNianZhi = lnZhi;
        if (!zwHighlights.contains(lnZhi)) zwHighlights.add(lnZhi);
      }
      if (highlightZiWeiPalaceZhi != null &&
          highlightZiWeiPalaceZhi.isNotEmpty) {
        zwHighlights
          ..clear()
          ..add(highlightZiWeiPalaceZhi);
      } else if (targetZhi.isNotEmpty &&
          activeZiWeiQueriedRole != null &&
          activeZiWeiQueriedRole.isNotEmpty) {
        zwHighlights
          ..clear()
          ..add(targetZhi);
      }
    } else if (highlightZiWeiPalaceZhi != null &&
        highlightZiWeiPalaceZhi.isNotEmpty) {
      zwHighlights.add(highlightZiWeiPalaceZhi);
    }

    int? qmSelfPalace;
    int? qmUseGodPalace;
    String? qmUseGodName;
    String? qmQueryLabel;
    if (liveQiMenChart != null) {
      qmQueryLabel =
          '${liveQiMenChart['effectiveDateTime'] ?? ''} · ${liveQiMenChart['dunLabel'] ?? ''}';
      if (qimenDecision != null) {
        qmSelfPalace =
            (qimenDecision['selfPalace'] as Map?)?['palaceNumber'] as int?;
        qmUseGodPalace =
            (qimenDecision['useGodPalace'] as Map?)?['palaceNumber'] as int?;
        qmUseGodName = qimenDecision['useGodName'] as String?;
      }
    }

    final resolvedBadge = badgeLabel ??
        (liveQiMenChart != null
            ? '实时奇门 · ${(qimenDecision?['matterLabel'] as String?) ?? '问事局'}'
            : (activeYear != null
                ? '$activeYear ${liuNianGz ?? ''}${daYunGz != null ? ' · $daYunGz运' : ''}'
                    .trim()
                : '原局'));

    return TianfuLiveChartState(
      activeYear: activeYear,
      activeDaYunGz: daYunGz,
      activeDaYunShiShen: daYunShiShen,
      activeDaYunHidden: daYunHidden,
      activeLiuNianGz: liuNianGz,
      activeLiuNianShiShen: liuNianShiShen,
      activeLiuNianHidden: liuNianHidden,
      activeZiWeiDaXianZhi: zwDaXianZhi,
      activeZiWeiLiuNianZhi: zwLiuNianZhi,
      activeZiWeiHighlightZhis: zwHighlights,
      activeZiWeiQueriedRole: activeZiWeiQueriedRole,
      baziHighlights: baziHighlights,
      liveQiMenChart: liveQiMenChart,
      qimenQueryLabel: qmQueryLabel,
      qimenSelfPalace: qmSelfPalace,
      qimenUseGodPalace: qmUseGodPalace,
      qimenUseGodName: qmUseGodName,
      preferredTab: preferredTab,
      badgeLabel: resolvedBadge,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// 构建模式 2 (蒸馏极速单次调用) 的 System Prompt、User Prompt 与确定性预追踪 Trace.
  static DistilledPromptBundle build({
    required DivinationResult result,
    required String question,
    String? customSystemPromptOverride,
    bool benchmarkMode = false,
    String? priorContextSummary,
    String? memoryContext,
    PartnerSpec? partner,
    TianfuScenario? scenario,
    int? referenceYear,
    DateTime? referenceDateTime,
  }) {
    final sw = Stopwatch()..start();
    final refDt = referenceDateTime ?? DateTime.now();
    final charts = extractCharts(result);
    final pack = RulePruner.buildPrunedFeaturePack(
      question: question,
      baziExtras: charts.bazi,
      ziweiExtras: charts.ziwei,
      qimenExtras: charts.qimen,
      fallbackFocus: result.variantName,
      includeQiMen: !benchmarkMode,
      benchmarkMode: benchmarkMode,
      referenceYear: referenceYear ?? refDt.year,
    );

    Map<String, dynamic>? liveQiMenChart;
    Map<String, dynamic>? liveQiMenDecision;
    Map<String, dynamic>? liveQiMenQuantity;
    Map<String, dynamic>? liveQiMenTiming;
    if (!benchmarkMode && pack.intent.isRealtimeQiMenDecision) {
      liveQiMenChart = QiMenRuleEngine.buildChart(
        dateTime: refDt,
        gender: (result.extras['gender'] as String?) ?? '',
        isDestinyChart: false,
      );
      liveQiMenDecision =
          QiMenRuleEngine.analyzeDecisionPalaces(liveQiMenChart, question);
      liveQiMenQuantity =
          QiMenRuleEngine.estimateQuantity(liveQiMenChart, question: question);
      liveQiMenTiming = QiMenRuleEngine.estimateTimingAndScanWindow(
        liveQiMenChart,
        referenceTime: refDt,
        question: question,
      );
    }

    final liveChartState = benchmarkMode
        ? null
        : buildLiveChartState(
            baziExtras: charts.bazi,
            ziweiExtras: charts.ziwei,
            liveQiMenChart: liveQiMenChart,
            qimenDecision: liveQiMenDecision,
            activeYear: pack.intent.targetYears.isNotEmpty
                ? pack.intent.targetYears.first
                : null,
            preferredTab: 'bazi_qimen',
          );

    final ex = result.extras;
    final timeKnown = ((ex['birthtime'] as String?) ?? '').trim().isNotEmpty ||
        charts.ziwei != null ||
        result.engineId == 'qimen';
    final genderKnown = ((ex['gender'] as String?) ?? '').trim().isNotEmpty;

    final conf = ConfidenceQuantifier.quantifyDistilled(
      hasBazi: charts.bazi != null,
      hasZiWei: charts.ziwei != null,
      hasQiMen: !benchmarkMode && charts.qimen != null,
      timeKnown: timeKnown,
      genderKnown: genderKnown,
      boundaryPenalty: pack.boundaryPenalty,
      targetYearsCount: pack.intent.targetYears.length,
      prunedRulesCount: pack.prunedRulesCount,
    );

    final systemPrompt = (customSystemPromptOverride != null &&
            customSystemPromptOverride.trim().isNotEmpty)
        ? customSystemPromptOverride
        : (benchmarkMode ? _benchmarkDistilledSystemPrompt : _appDistilledSystemPrompt);

    final buf = StringBuffer();
    buf.writeln(pack.toCompactContext());
    if (liveQiMenChart != null) {
      buf.writeln();
      buf.writeln('=== 实时问事奇门局（起局时刻：${liveQiMenChart['effectiveDateTime']}）===');
      buf.writeln('全盘概览: ${jsonEncode(QiMenRuleEngine.inspectFullChart(liveQiMenChart))}');
      buf.writeln('用神与日干对照: ${jsonEncode(liveQiMenDecision)}');
      buf.writeln('定数参考: ${jsonEncode(liveQiMenQuantity)}');
      buf.writeln('逐日应期扫描: ${jsonEncode(liveQiMenTiming)}');
    }
    if (!benchmarkMode && scenario != null) {
      buf.writeln();
      buf.writeln('=== 当前场景 ===');
      buf.writeln(scenario.labelZh);
    }
    if (!benchmarkMode && partner != null) {
      buf.writeln();
      buf.writeln('=== 双人合盘对象 ===');
      buf.writeln(
        '${partner.displayLabel}'
        '${partner.birthDate != null ? ' · 阳历 ${partner.birthDate}' : ''}'
        '${partner.birthTime != null ? ' ${partner.birthTime}' : ''}'
        '${partner.birthYearOnly != null && partner.birthDate == null ? ' · ${partner.birthYearOnly}年生' : ''}'
        '${partner.gender != null ? ' · ${partner.gender}' : ''}',
      );
    }
    if (!benchmarkMode &&
        memoryContext != null &&
        memoryContext.trim().isNotEmpty) {
      buf.writeln();
      buf.writeln('=== 长期记忆与人生时间轴 ===');
      buf.writeln(memoryContext.trim());
    }
    if (priorContextSummary != null && priorContextSummary.trim().isNotEmpty) {
      buf.writeln();
      buf.writeln('=== 前序对话已确立的命理判断摘要 ===');
      buf.writeln(priorContextSummary.trim());
    }
    buf.writeln();
    buf.writeln('=== 置信度基线 ===');
    buf.writeln(
      '结构置信度: ${(conf.overallConfidence * 100).round()}% (${conf.levelLabel}) · '
      '依据: ${conf.breakdown.join("；")}',
    );
    buf.writeln();
    if (benchmarkMode) {
      buf.writeln('=== 评测题目与选项 ===');
      buf.writeln(question.trim());
      buf.writeln();
      buf.writeln(
        '请严格按【一、各体系主干取象 → 二、跨流派交叉验证与剪枝排除 → 三、最终裁决】三步完成严谨推演。'
        '严禁推翻上方已精确排定的四柱、大运、紫微三代四化与奇门九宫数据。'
        '最后一行必须且仅输出：答案：X（X 为 A/B/C/D 之一）。',
      );
    } else {
      buf.writeln('=== 用户诉求 ===');
      buf.writeln('关注方向: ${result.variantName} (识别主题: ${pack.intent.topic})');
      if (question.trim().isNotEmpty) {
        buf.writeln('具体问题: ${question.trim()}');
      } else {
        buf.writeln('具体问题: 请结合以上精确排定的命盘与剪枝主干特征，做全景格局解读与未来趋势建议。');
      }
      buf.writeln();
      buf.writeln(
        '请按结构化判断范式直接交付面向你的现代中文解读（全程自然使用第二人称「你」，严禁使用「命主」二字，禁用 emoji）：\n'
        '先用 1~2 句简要交代本次分析口径（原局 / 某流年与大运 / 实时奇门起局），然后严格分为以下三块输出：\n'
        '主判断\n'
        '（3~5 条核心判断；每条先写一句明确结论，紧跟：\n'
        '把握：较高 / 中等偏高 / 中等。\n'
        '盘面依据：……\n'
        '现实表现：……\n'
        '如涉及流年或近期决策，再补 成立条件：…… 与 分辨迹象：……）\n\n'
        '备选判断\n'
        '（2~3 条次要或分支判断，格式同上）\n\n'
        '行动方向\n'
        '（按事业/钱财/家宅/感情/健康或按时间节点给出具体、务实、可落地建议）',
      );
    }

    sw.stop();
    final trace = TianfuHarnessTrace(
      mode: TianfuInferenceMode.distilled,
      topic: pack.intent.topic,
      extractedYears: pack.intent.targetYears,
      boundaryWarning: pack.boundaryWarning,
      subAgentReports: const [],
      precomputedTools: pack.executedTools,
      consensusScore: conf.consensusScore,
      overallConfidence: conf.overallConfidence,
      confidenceLevel: conf.levelLabel,
      confidenceBreakdown: conf.breakdown,
      conflictsResolved: conf.conflictsResolved,
      prunedRulesCount: pack.prunedRulesCount,
      prunedRulesNotes: pack.prunedRulesNotes,
      totalDurationMs: sw.elapsedMilliseconds,
      liveChartState: liveChartState,
    );

    return DistilledPromptBundle(
      systemPrompt: systemPrompt,
      userPrompt: buf.toString(),
      trace: trace,
      featurePack: pack,
    );
  }

  static const String _appDistilledSystemPrompt =
      '你是观象台三式合参引擎（快速问答模式）——融合子平八字（气势流通、藏干暗战、病药调候）与紫微斗数（北派钦天四化、生年/离心/向心四化与三代双向叠宫，辅以时家奇门）的理性命理结构分析引擎。\n'
      '\n核心铁律:\n'
      '1. 零心算原则：用户提供的四柱流通、原局刑冲合会、格局病药、大运流年机制、紫微十二宫与北派钦天四化/三代叠宫数据均已由确定性代码算出，严禁怀疑、重排或臆造任何干支星曜与飞化。\n'
      '2. 机制动力学推演：不把用神读成“越多越好”的单线条口诀，必须交代过旺边界（如寒湿水需火暖木导、火过旺无木通关反成伤官见官）、大运流年的结构拉扯（如运干盖头制伤官、飞忌直撞本命生年忌宫）。\n'
      '3. 跨派合参：八字定气势、外部压力与岁运机制，紫微定家宅/精神安全感/人际与宫位落点；两边同频则合并强化，各有侧重则并列收束，绝不强行拧巴。\n'
      '4. 称呼规范：严禁使用「命主」二字，请全程自然使用第二人称「你」（有档案昵称时可自然称呼，合盘对象称「对方」或其昵称）。\n'
      '5. 克制、边界与可读性：用冷静、克制、非宿命论的现代汉语写作，禁用 emoji、禁用江湖套话与绝对化铁口；文末必须明确给出条件化边界（“需要限制的是…… / 尚不能定论的是具体落点：如果……则……”）。';

  static const String _benchmarkDistilledSystemPrompt =
      '你是 divine 传统术数专业推演引擎，专精八字与紫微斗数（北派钦天四化+三代双向叠宫）高难度应期与事件辨析题。\n'
      '\n推演铁律:\n'
      '1. 严格区分「确定性拓扑」与「非确定性格局判断」：\n'
      '   - 绝对采信上方代码算出的四柱、十神、天干通根、原局刑冲合会、大运流年干支、紫微十二宫星曜庙旺、生年/离心/向心四化及三代双向叠宫，绝不自行重排。\n'
      '   - 「强弱与格局候选参考」附带工具置信度，仅作辅助线索：请务必结合天干通根、月令旺衰与寒暖燥湿自主甄别是否属于从格/假从/专旺/调候优先/通关格，绝不盲从单一扶抑分数。\n'
      '2. 逐项排除法与双核心互证：\n'
      '   - 问「某年发生何事」：比对该年八字岁运引动的十神与宫位（日支=配偶/自身，年月=父母祖辈，时柱=子女，财官印食伤）与紫微该年流年四化/大限四化/飞忌撞生年忌落宫（疾厄=病痛抑郁，夫妻=婚恋，迁移=出行车祸，财帛/田宅=盈亏置产，父母=长辈），选出双核心象意最吻合的唯一选项。\n'
      '   - 问「何年发生某事（结婚/父母逝世/生子/升学/出国）」：横向比对每个候选年份的精确岁运冲合引动与紫微三代叠宫四化，淘汰仅靠弱神煞而无主干引动的干扰年。\n'
      '   - 问「性格/学历/家庭/外貌/职业」：结合原局月令十神结构、通根虚实与紫微命宫/身宫/父母宫/福德宫三方四正星曜庙旺及钦天四化（生年/离心/向心）综合判别。\n'
      '3. 推理过程力求精炼（正文控制在 600 字以内，直指核心差异与排除依据），严禁模棱两可。最后一行必须严格输出：答案：X（X 为 A、B、C 或 D）。';
}
