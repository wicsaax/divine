// 模式 1: 天府大师模块化渐进「推理即工具」编排器 (纯 Dart, 零 Flutter 依赖).
//
// 1:1 复刻 Tianfu Agent 的两大核心运行态 (对齐 MingLi-Bench 技术报告与真实推演轨迹):
//   1) App 实时推演 (`runStream`, 支持首轮原局与多轮追问):
//      把复杂命理推理拆解为彼此上下文隔离的「渐进式推理阶段 (TianfuThinkingStage)」:
//      - 原局基础链: [分析流通] → [排布命盘(逐对干支)] → [检查命盘(清浊与病药喜忌)] (→ [紫微本命钦天])
//      - 岁运/流年链 (追问若已有原局基线则直入本链):
//        [查询大运(干支十神+原局合会害)] → [查询流年(干支十神+刑冲拱合)] → [查询星曜(流年命/官/财/夫三代叠宫)]
//      每层先 <2ms 确定性执行该层全部细粒度原子工具、推送语义胶囊，再在隔离上下文中用专属领域规则流式推演本层结论,
//      杜绝杂乱原始思考草稿污染视图与长链上下文过载，最后由合参终审输出克制、带认识论边界的正文.
//   2) MingLi-Bench 选择题跑分 (`runComplete`, `benchmarkMode == true`):
//      八字专职 Sub-Agent + 紫微北派钦天专职 Sub-Agent (关闭奇门干扰, 仅基于客观确定性拓扑事实, 绝不以武断分数锁死从格/调候)
//      + 跨派 Arbiter 终审裁决 (`maxTokens: 8192`).

import 'dart:async';
import 'dart:convert';

import '../core/bazi_rules.dart';
import '../core/divination.dart';
import '../core/qimen.dart';
import '../core/ziwei_rules.dart';
import '../llm/protocol.dart';
import 'atomic_tools.dart';
import 'confidence.dart';
import 'distilled_prompt.dart';
import 'models.dart';
import 'rule_pruner.dart';

class TianfuHarnessResult {
  final String content;
  final String reasoning;
  final TianfuHarnessTrace trace;

  const TianfuHarnessResult({
    required this.content,
    required this.reasoning,
    required this.trace,
  });
}

class _StageBlueprint {
  final String stageId;
  final String stageTitle;
  final String statusLabel;
  final List<TianfuToolCallRecord> tools;
  final Map<String, dynamic> payload;
  final double baseConfidence;
  final String systemPrompt;
  final String Function(
    String priorThesis,
    Map<String, String> completedAnalyses,
  ) buildUserPrompt;

  const _StageBlueprint({
    required this.stageId,
    required this.stageTitle,
    required this.statusLabel,
    required this.tools,
    required this.payload,
    required this.baseConfidence,
    required this.systemPrompt,
    required this.buildUserPrompt,
  });
}

class TianfuHarnessOrchestrator {
  static const int maxSubAgentRounds = 2;
  static const int maxToolCallsPerSubAgent = 3;

  /// App 端流式入口: 1:1 复刻 Tianfu Agent 的模块化渐进「推理即工具」体验, 完整支持首轮原局、岁运流年追问与实时奇门决策.
  static Stream<TianfuStreamEvent> runStream({
    required LLMConnectionOptions config,
    required DivinationResult result,
    required String question,
    String? customSystemPromptOverride,
    bool benchmarkMode = false,
    List<Map<String, String>> priorConversation = const [],
    DateTime? referenceDateTime,
  }) async* {
    final sw = Stopwatch()..start();
    final refDt = referenceDateTime ?? DateTime.now();
    yield TianfuStreamEvent.status('① 排定确定性命盘底盘，规划渐进推演阶段…');

    final charts = TianfuDistilledBuilder.extractCharts(result);
    final pack = RulePruner.buildPrunedFeaturePack(
      question: question,
      baziExtras: charts.bazi,
      ziweiExtras: charts.ziwei,
      qimenExtras: charts.qimen,
      fallbackFocus: result.variantName,
      includeQiMen: !benchmarkMode,
      referenceYear: refDt.year,
    );

    final ex = result.extras;
    final timeKnown = ((ex['birthtime'] as String?) ?? '').trim().isNotEmpty ||
        charts.ziwei != null ||
        result.engineId == 'qimen';
    final genderKnown = ((ex['gender'] as String?) ?? '').trim().isNotEmpty;

    final assistantTurns = priorConversation
        .where((m) =>
            m['role'] == 'assistant' && (m['content'] ?? '').trim().length > 120)
        .map((m) => (m['content'] ?? '').trim())
        .toList();
    final hasPriorNatalBaseline = assistantTurns.isNotEmpty;
    final priorThesis = _summarizePriorThesis(assistantTurns);

    final isRealtimeQiMen = !benchmarkMode &&
        (pack.intent.isRealtimeQiMenDecision ||
            (result.engineId == 'qimen' && result.variantKey == 'oracle'));

    Map<String, dynamic>? liveQiMenChart;
    Map<String, dynamic>? liveQiMenDecision;
    if (isRealtimeQiMen) {
      liveQiMenChart = (result.engineId == 'qimen' &&
              !hasPriorNatalBaseline &&
              charts.qimen != null)
          ? charts.qimen
          : QiMenRuleEngine.buildChart(
              dateTime: refDt,
              gender: (ex['gender'] as String?) ?? '',
              isDestinyChart: false,
            );
      liveQiMenDecision =
          QiMenRuleEngine.analyzeDecisionPalaces(liveQiMenChart!, question);
    }

    final includeQiMen = !benchmarkMode &&
        (isRealtimeQiMen ||
            (charts.qimen != null &&
                (result.engineId == 'qimen' ||
                    question.contains('奇门') ||
                    question.contains('方位') ||
                    question.contains('择吉'))));

    final liveChartState = TianfuDistilledBuilder.buildLiveChartState(
      baziExtras: charts.bazi,
      ziweiExtras: charts.ziwei,
      liveQiMenChart: liveQiMenChart,
      qimenDecision: liveQiMenDecision,
      activeYear: (!isRealtimeQiMen && pack.intent.targetYears.isNotEmpty)
          ? pack.intent.targetYears.first
          : null,
      preferredTab: 'bazi_qimen',
    );

    final blueprints = isRealtimeQiMen && liveQiMenChart != null
        ? _buildQiMenDecisionPlan(
            qimen: liveQiMenChart,
            decision: liveQiMenDecision!,
            question: question,
            referenceTime: refDt,
          )
        : _buildStagePlan(
            result: result,
            charts: charts,
            pack: pack,
            question: question,
            hasPriorNatalBaseline: hasPriorNatalBaseline,
            includeQiMen: includeQiMen,
          );

    final stages = <TianfuThinkingStage>[];
    final completedAnalyses = <String, String>{};
    final stageConfidences = <double>[];

    TianfuHarnessTrace snapshotTrace() => _buildStagedTrace(
          pack: pack,
          stages: List<TianfuThinkingStage>.from(stages),
          stageConfidences: stageConfidences,
          charts: charts,
          includeQiMen: includeQiMen,
          timeKnown: timeKnown,
          genderKnown: genderKnown,
          elapsedMs: sw.elapsedMilliseconds,
          liveChartState: liveChartState,
        );

    // 立即推送首帧实时命盘状态 (前端流年/大运列或实时奇门九宫盘即刻联动刷新)
    yield TianfuStreamEvent.trace(snapshotTrace());

    // 逐阶段执行隔离上下文的「推理即工具」流式推演
    for (var i = 0; i < blueprints.length; i++) {
      final bp = blueprints[i];
      yield TianfuStreamEvent.status(
        '② [${i + 1}/${blueprints.length}] ${bp.statusLabel}',
      );

      final stageIndex = stages.length;
      stages.add(TianfuThinkingStage(
        stageId: bp.stageId,
        stageTitle: bp.stageTitle,
        tools: bp.tools,
        analysis: '',
        confidence: bp.baseConfidence,
        isRunning: true,
      ));
      yield TianfuStreamEvent.trace(snapshotTrace());

      // 同步写入纯文本 reasoning 镜像 (兼容复制/导出与 CLI 校验)
      final pillMirror = StringBuffer();
      if (i > 0) pillMirror.writeln('\n');
      for (final t in bp.tools) {
        pillMirror.writeln('▸ 【${t.categoryBadge}】${t.displayTitle}');
      }
      yield TianfuStreamEvent.chunk(
        LLMChunk(LLMChunkType.reasoning, pillMirror.toString()),
      );

      final stageBuf = StringBuffer();
      try {
        final userPrompt = bp.buildUserPrompt(priorThesis, completedAnalyses);
        await for (final chunk in LLMProtocol.streamChat(
          config,
          [
            {'role': 'system', 'content': bp.systemPrompt},
            {'role': 'user', 'content': userPrompt},
          ],
          maxTokensOverride: 2048,
          temperatureOverride: 0.3,
          reasoningEffortOverride: ReasoningEffort.off,
        )) {
          if (chunk.type == LLMChunkType.content && chunk.text.isNotEmpty) {
            stageBuf.write(chunk.text);
            stages[stageIndex] = stages[stageIndex].copyWith(
              analysis: stageBuf.toString(),
              isRunning: true,
            );
            yield TianfuStreamEvent.trace(snapshotTrace());
            yield TianfuStreamEvent.chunk(
              LLMChunk(LLMChunkType.reasoning, chunk.text),
            );
          }
        }
      } catch (e) {
        if (stageBuf.isEmpty) {
          stageBuf.write(
            '本层工具已返回确定性排盘事实（${bp.tools.map((t) => t.displayTitle).join('、')}），模型推演临时受限，转入综合层直接采信原始事实。',
          );
        }
      }

      final cleanAnalysis = stageBuf.toString().trim();
      completedAnalyses[bp.stageId] = cleanAnalysis;
      stageConfidences.add(bp.baseConfidence);
      stages[stageIndex] = stages[stageIndex].copyWith(
        analysis: cleanAnalysis,
        isRunning: false,
      );
      yield TianfuStreamEvent.trace(snapshotTrace());
    }

    // 最终阶段: 面向用户的跨派合参综合交付 (完整流式输出到聊天气泡)
    yield TianfuStreamEvent.status('③ 已完成全部渐进推演，正在合参收束并生成最终解读…');

    final finalTracePre = snapshotTrace();
    yield TianfuStreamEvent.trace(finalTracePre);

    final finalSys = (customSystemPromptOverride != null &&
            customSystemPromptOverride.trim().isNotEmpty)
        ? customSystemPromptOverride
        : _buildFinalSynthesisSystemPrompt(
            hasTargetYears: !isRealtimeQiMen && pack.intent.targetYears.isNotEmpty,
            hasBazi: charts.bazi != null,
            hasZiWei: charts.ziwei != null,
            hasPriorNatalBaseline: hasPriorNatalBaseline,
            isRealtimeQiMen: isRealtimeQiMen,
          );
    final finalUser = _buildFinalSynthesisUserPrompt(
      result: result,
      pack: pack,
      question: question,
      priorThesis: priorThesis,
      stages: stages,
      trace: finalTracePre,
    );

    final finalEffort = config.reasoningEffort == ReasoningEffort.off
        ? ReasoningEffort.off
        : ReasoningEffort.low;

    await for (final chunk in LLMProtocol.streamChat(
      config,
      [
        {'role': 'system', 'content': finalSys},
        {'role': 'user', 'content': finalUser},
      ],
      maxTokensOverride: config.maxTokens < 8192 ? 8192 : config.maxTokens,
      temperatureOverride: 0.35,
      reasoningEffortOverride: finalEffort,
    )) {
      if (chunk.type == LLMChunkType.content && chunk.text.isNotEmpty) {
        yield TianfuStreamEvent.chunk(chunk);
      }
    }

    sw.stop();
    yield TianfuStreamEvent.trace(snapshotTrace());
  }

  /// 1:1 复刻 Tianfu Agent 实时奇门遁甲决策推理链:
  ///   Stage 1 [排布命盘] 获取奇门盘 (取用思路)
  ///   Stage 2 [查看全盘] + [查询宫位(用神)] + [查询宫位(命主日干)] + [对照宫位(生克关系)]
  ///   Stage 3 [查询工具] 定数工具 (问几天/多少/多久时触发)
  ///   Stage 4 [查询工具] 定应期工具 + [查询时段] 应期范围 (逐日扫描逢冲/填实/马星)
  static List<_StageBlueprint> _buildQiMenDecisionPlan({
    required Map<String, dynamic> qimen,
    required Map<String, dynamic> decision,
    required String question,
    required DateTime referenceTime,
  }) {
    final plan = <_StageBlueprint>[];
    final full = QiMenRuleEngine.inspectFullChart(qimen);
    final matterLabel = (decision['matterLabel'] as String?) ?? '所问之事';
    final useGodName = (decision['useGodName'] as String?) ?? '时干';
    final dayGan = (decision['selfDayGan'] as String?) ?? '戊';
    final needsQuantity =
        RegExp(r'(几天|多少|几次|多久|几周|几个月|休假|请假|放假)').hasMatch(question);
    final needsTiming = RegExp(
      r'(什么时候|何时|哪天|哪一天|这周|本周|下周|今天|明天|最近|近期|合适|选哪天|应期)',
    ).hasMatch(question);

    // Stage 1: 获取奇门盘 + 取用神思路
    plan.add(_StageBlueprint(
      stageId: 'qimen_cast',
      stageTitle: '获取奇门盘与取用思路',
      statusLabel: '排布命盘 · 实时起时家拆补奇门盘（${qimen['dunLabel']}）…',
      tools: [
        TianfuToolCallRecord(
          agentId: 'qimen',
          toolName: 'qimen_cast_live_chart',
          arguments: {'effectiveDateTime': qimen['effectiveDateTime']},
          resultSummary:
              '${qimen['effectiveDateTime']} · ${qimen['dunLabel']} · ${qimen['yearGz']} ${qimen['monthGz']} ${qimen['dayGz']} ${qimen['hourGz']}',
          categoryBadge: '排布命盘',
          displayTitle: '获取奇门盘',
        ),
      ],
      payload: {'full': full, 'strategy': decision['useGodStrategy']},
      baseConfidence: 0.85,
      systemPrompt:
          '你是【时家奇门遁甲·取用规划器】。刚起好实时奇门盘，本阶段只做一件事：用冷静、克制、清晰的现代汉语交代「取用思路」（约 140~220 字，2~3 段，不用标题、不用列表、不用 emoji）。\n'
          '讲清：1）事项本身取哪个用神（如休假取休门/工作取开门/求财取生门）及看它的理由；2）命主本人取日干，看当前状态及日干与用神的关系；3）如果涉及数量或时间点，交代先取象定性再走定数与定应期。',
      buildUserPrompt: (_, __) =>
          '用户提问：$question\n'
          '起局信息：${jsonEncode(full)}\n'
          '确定性取用策略：${decision['useGodStrategy']}\n'
          '是否涉及定数：$needsQuantity · 是否涉及定应期：$needsTiming\n'
          '请输出本阶段「取用思路」：',
    ));

    // Stage 2: 查看全盘 + 查询用神宫 + 查询命主日干宫 + 对照两宫生克
    final ugPalace = decision['useGodPalace'] as Map<String, dynamic>?;
    final selfPalace = decision['selfPalace'] as Map<String, dynamic>?;
    final cmp = (decision['comparison'] as Map).cast<String, dynamic>();
    plan.add(_StageBlueprint(
      stageId: 'qimen_palaces',
      stageTitle: '全盘大势与用神日干对照',
      statusLabel: '查看全盘 · 拆解$useGodName宫、日干$dayGan宫及两宫生克…',
      tools: [
        TianfuToolCallRecord(
          agentId: 'qimen',
          toolName: 'qimen_inspect_full_chart',
          arguments: const {},
          resultSummary: (full['overallTone'] as String?) ?? '',
          categoryBadge: '查看全盘',
          displayTitle: '当前整体气场是否支持推进或暂停调整',
        ),
        TianfuToolCallRecord(
          agentId: 'qimen',
          toolName: 'qimen_decision_palaces',
          arguments: {'role': useGodName},
          resultSummary: ugPalace == null
              ? '未定位用神宫'
              : '$useGodName落${ugPalace['palaceName']}(${ugPalace['doorState']}·${ugPalace['deity']}·${ugPalace['star']})',
          categoryBadge: '查询宫位',
          displayTitle: '$matterLabel本身状态：$useGodName落宫顺畅度与牵制',
        ),
        TianfuToolCallRecord(
          agentId: 'qimen',
          toolName: 'qimen_decision_palaces',
          arguments: {'role': '日干$dayGan'},
          resultSummary: selfPalace == null
              ? '未定位日干宫'
              : '日干$dayGan落${selfPalace['palaceName']}(${selfPalace['deity']}·${selfPalace['star']}·${selfPalace['door']})',
          categoryBadge: '查询宫位',
          displayTitle: '命主当前状态：精力、心态与条件是否允许',
        ),
        TianfuToolCallRecord(
          agentId: 'qimen',
          toolName: 'qimen_palace_relation',
          arguments: {
            'self': selfPalace?['palaceNumber'],
            'useGod': ugPalace?['palaceNumber'],
          },
          resultSummary: (cmp['relationSummary'] as String?) ?? '',
          categoryBadge: '对照宫位',
          displayTitle: '命主与$matterLabel生克对照：顺畅滋养还是自我卡顿',
        ),
      ],
      payload: {'full': full, 'decision': decision},
      baseConfidence: 0.84,
      systemPrompt:
          '你是【时家奇门遁甲·宫位定性推演器】。严格基于下方确定性工具返回的全局伏吟反吟、事项用神宫（门宫生克、八神、九星、十干克应、宫位象意如兑主口）、命主日干宫（旺衰、八神九星、门制门迫、十干克应）以及两宫生克对照，写 4~5 段平实、精准、入微的简体中文推演（共约 450~620 字，不用标题、不用列表、不用 emoji）。\n'
          '按「全盘大势 → 事项用神宫细节 → 命主日干宫状态 → 日干与用神生克关系（点破是外部阻拦还是自己卡自己）→ 综合定性收束」展开。绝不臆造盘中没有的星门神干。',
      buildUserPrompt: (_, prev) =>
          '用户提问：$question\n'
          '【前一步取用思路】\n${prev['qimen_cast'] ?? ''}\n\n'
          '【确定性奇门全盘与宫位明细】\n${jsonEncode({'full': full, 'decision': decision})}\n\n'
          '请输出本阶段「全盘与宫位定性推演」：',
    ));

    // Stage 3: 定数工具 (若问题涉及几天/多少/多久)
    if (needsQuantity) {
      final qty = QiMenRuleEngine.estimateQuantity(qimen, question: question);
      plan.add(_StageBlueprint(
        stageId: 'qimen_quantity',
        stageTitle: '奇门定数分析',
        statusLabel: '查询工具 · 依据值使门内外盘与旺衰定数…',
        tools: [
          TianfuToolCallRecord(
            agentId: 'qimen',
            toolName: 'qimen_estimate_quantity',
            arguments: {'question': question},
            resultSummary:
                '${qty['zhiShiDoor']}落${qty['zhiShiPalaceName']}(${qty['diskPosition']}·${qty['seasonState']}) 参考数${qty['referenceNumbers']}',
            categoryBadge: '查询工具',
            displayTitle: '定数工具：值使${qty['zhiShiDoor']}落${qty['zhiShiPalaceName']}取数区间',
          ),
        ],
        payload: qty,
        baseConfidence: 0.80,
        systemPrompt:
            '你是【时家奇门遁甲·定数推演器】。结合工具返回的值使门落宫、内外盘、月令旺衰与参考数，再联系前一步宫位定性（如天任迟缓承担、玄武模糊、日干克用神压短时长），写一段清晰克制的简体中文定数分析（约 180~260 字，单段，不用标题、不用列表、不用 emoji），说明合理数值区间、最倾向的稳妥数字及超出上限时的心理/现实阻力。',
        buildUserPrompt: (_, prev) =>
            '用户提问：$question\n'
            '【前一步宫位定性】\n${prev['qimen_palaces'] ?? ''}\n\n'
            '【确定性定数工具返回】\n${jsonEncode(qty)}\n\n'
            '请输出本阶段「定数分析」：',
      ));
    }

    // Stage 4: 定应期 + 逐日应期范围扫描
    if (needsTiming) {
      final timing = QiMenRuleEngine.estimateTimingAndScanWindow(
        qimen,
        referenceTime: referenceTime,
        question: question,
      );
      final hitCount = ((timing['hitDays'] as List?) ?? const []).length;
      plan.add(_StageBlueprint(
        stageId: 'qimen_timing',
        stageTitle: '定应期与时段逐日扫描',
        statusLabel: '查询时段 · 扫描${timing['windowLabel']}逢冲与填实节点…',
        tools: [
          TianfuToolCallRecord(
            agentId: 'qimen',
            toolName: 'qimen_scan_timing_window',
            arguments: {'reference_time': referenceTime.toIso8601String()},
            resultSummary:
                '${timing['windowLabel']} 共命中 $hitCount 个关键应期日（自然应期${timing['naturalTimingDays']}天）',
            categoryBadge: '查询时段',
            displayTitle: '应期范围：${timing['windowLabel']}马星逢冲与空亡填实扫描',
          ),
        ],
        payload: timing,
        baseConfidence: 0.82,
        systemPrompt:
            '你是【时家奇门遁甲·定应期与时段落点推演器】。严格采信工具返回的精确公历日期、星期几、每日干支、马星逢冲、时空填实与日空填实（严禁算错日期和星期！），写 3~4 段平实清晰的简体中文应期分析（共约 360~500 字，不用标题、不用列表、不用 emoji）。\n'
            '要点：1）说明盘面自然节奏与用户限定窗口的对照（例如今天刚起局需要 1~2 天沟通交接缓冲）；2）逐一剖析命中的「逢冲日（外力打破僵局、突然促成）」与「填实日（能量稳定、彻底落地）」及其优先级差异；3）与前一步定数区间合参，并坦诚交代尚不能定论的现实条件（如双休 vs 单休/大小周或外部流程）。',
        buildUserPrompt: (_, prev) =>
            '用户提问：$question\n'
            '【前序宫位定性】\n${prev['qimen_palaces'] ?? ''}\n'
            '${prev.containsKey('qimen_quantity') ? '\n【前序定数结论】\n${prev['qimen_quantity']}\n' : ''}'
            '\n【确定性定应期与逐日扫描明细】\n${jsonEncode(timing)}\n\n'
            '请输出本阶段「应期落点分析」：',
      ));
    }

    return plan;
  }

  static String _summarizePriorThesis(List<String> assistantTurns) {
    if (assistantTurns.isEmpty) return '';
    String clip(String s, int maxLen) =>
        s.length <= maxLen ? s : '${s.substring(0, maxLen)}…';
    if (assistantTurns.length == 1) {
      return clip(assistantTurns.first, 1200);
    }
    return '【首轮原局结论】\n${clip(assistantTurns.first, 1000)}\n\n'
        '【最近一轮结论】\n${clip(assistantTurns.last, 700)}';
  }

  static List<_StageBlueprint> _buildStagePlan({
    required DivinationResult result,
    required ({
      Map<String, dynamic>? bazi,
      Map<String, dynamic>? ziwei,
      Map<String, dynamic>? qimen,
    }) charts,
    required PrunedFeaturePack pack,
    required String question,
    required bool hasPriorNatalBaseline,
    required bool includeQiMen,
  }) {
    final plan = <_StageBlueprint>[];
    final targetYears = pack.intent.targetYears;
    final hasTargetYears = targetYears.isNotEmpty;
    final bazi = charts.bazi;
    final ziwei = charts.ziwei;
    final qimen = charts.qimen;

    final baziPillarsLine = bazi == null
        ? ''
        : () {
            final p = (bazi['pillars'] as Map).cast<String, dynamic>();
            return '${p['year']} ${p['month']} ${p['day']} ${(p['hour'] as String).isEmpty ? '时未知' : p['hour']} (日主:${bazi['dayMaster']} · ${bazi['gender']})';
          }();

    // -------- Group 1: 原局基础推演链 (若本会话尚无原局基线则先立原局) --------
    if (!hasPriorNatalBaseline) {
      if (bazi != null) {
        final flow = BaziRuleEngine.analyzeFlow(bazi);
        plan.add(_StageBlueprint(
          stageId: 'bazi_flow',
          stageTitle: '原局气势流通',
          statusLabel: '分析流通 · 命主八字原局流通关系…',
          tools: [
            TianfuToolCallRecord(
              agentId: 'bazi',
              toolName: 'bazi_analyze_flow',
              arguments: const {},
              resultSummary: (flow['flowChain'] as String?) ?? '完成原局气势与通根分析',
              categoryBadge: '分析流通',
              displayTitle: '命主八字原局流通关系',
            ),
          ],
          payload: flow,
          baseConfidence: 0.86,
          systemPrompt:
              '你是子平八字【原局气势流通专职推演器】。你只负责这一步：依据工具返回的月令旺相休囚死、干支透藏、天干通根、单柱盖头截脚、湿燥土与寒暖燥湿数据，写一段平实、严谨、连贯的简体中文分析（约 180~280 字，单自然段，不用标题、不用列表、不用 emoji）。\n'
              '要点：交代月令主线→哪行旺而往哪行生泄→哪些五行藏而不透或根气受损/被盖头截脚→湿燥土与寒暖底色→最后一句点明理解此局与后续行运改善流通的关键着力点。严禁跳步断具体年份或写大段泛泛人生建议。',
          buildUserPrompt: (_, __) =>
              '八字四柱：$baziPillarsLine\n十神：${bazi['shiShen']}\n'
              '确定性流通与通根工具返回：\n${jsonEncode(flow)}\n\n'
              '请输出本阶段「原局流通关系」推演段落：',
        ));

        final pairs = BaziRuleEngine.enumeratePairInteractions(bazi);
        final pairTools = pairs.isNotEmpty
            ? [
                for (final p in pairs)
                  TianfuToolCallRecord(
                    agentId: 'bazi',
                    toolName: 'bazi_pair_effect',
                    arguments: {'pair': p['pairKey']},
                    resultSummary: (p['effect'] as String?) ?? '',
                    categoryBadge: '排布命盘',
                    displayTitle: '${p['pairKey']}对原局的影响',
                  ),
              ]
            : const [
                TianfuToolCallRecord(
                  agentId: 'bazi',
                  toolName: 'bazi_list_natal_pairs',
                  arguments: {},
                  resultSummary: '原局四柱干支平和，无剧烈刑冲争合',
                  categoryBadge: '排布命盘',
                  displayTitle: '原局四柱干支刑冲合会排布',
                ),
              ];
        plan.add(_StageBlueprint(
          stageId: 'bazi_pairs',
          stageTitle: '原局刑冲合会排布',
          statusLabel: '排布命盘 · 逐项拆解 ${pairTools.length} 组原局干支作用…',
          tools: pairTools,
          payload: {'pairs': pairs},
          baseConfidence: 0.85,
          systemPrompt:
              '你是子平八字【原局刑冲合会专职推演器】。你只负责这一步：承接前一步原局气势，结合工具返回的每一组原局天干争合/五合、地支六冲与藏干交战、半刑、月令偏向六合、半合半会，写一段严谨连贯的简体中文因果分析（约 180~280 字，单自然段，不用标题、不用列表、不用 emoji）。\n'
              '要点：讲清争合是否合绊不化、冲刑伤及哪一藏干之根、六合/半合/半会如何改变湿燥与能量流向，最后收束为整体流通被强化或受压的格局。',
          buildUserPrompt: (_, prev) =>
              '八字四柱：$baziPillarsLine\n'
              '【前一步·原局流通结论】\n${prev['bazi_flow'] ?? ''}\n\n'
              '【本步原子工具返回的原局干支作用明细】\n${jsonEncode(pairs)}\n\n'
              '请输出本阶段「刑冲合会对原局的影响」推演段落：',
        ));

        final su = BaziRuleEngine.evaluateStrengthWithUncertainty(bazi);
        final by = BaziRuleEngine.checkPatternAndBingYao(bazi);
        final toolConf = ((su['toolConfidence'] as num?) ?? 0.78).toDouble();
        plan.add(_StageBlueprint(
          stageId: 'bazi_bingyao',
          stageTitle: '格局清浊与病药喜忌',
          statusLabel: '检查命盘 · 格局清浊度与喜忌病药核查…',
          tools: [
            TianfuToolCallRecord(
              agentId: 'bazi',
              toolName: 'bazi_check_pattern_bingyao',
              arguments: const {},
              resultSummary:
                  '候选态势:${su['regime']} (工具置信${(toolConf * 100).round()}%) · ${by['purity']}',
              categoryBadge: '检查命盘',
              displayTitle: '格局与喜忌分析',
            ),
          ],
          payload: {'strengthUncertainty': su, 'patternBingYao': by},
          baseConfidence: toolConf,
          systemPrompt:
              '你是子平八字【格局病药与喜忌核查专职推演器】。承接前两步（原局气势+刑冲合会），写 2~3 段严谨、克制的简体中文格局与喜忌分析（共约 320~480 字，不用标题、不用列表、不用 emoji）。\n'
              '要点：\n'
              '1. 辨析格局清浊度（若是特殊从势/专旺或中和调候临界，须基于通根与流通自主判断，绝不盲从机械扶抑分）；\n'
              '2. 明确全局第一用神、通关/调候喜神与忌神，并交代清楚「过旺或无通关时的边界条件」（例如用神虽可用但寒湿需火暖、调候火过旺无木通关反成伤官见官、燥土仅可条件性制湿不宜伤用神）；\n'
              '3. 总结取用核心策略。',
          buildUserPrompt: (_, prev) =>
              '八字四柱：$baziPillarsLine\n'
              '【前序·原局流通】\n${prev['bazi_flow'] ?? ''}\n\n'
              '【前序·刑冲合会】\n${prev['bazi_pairs'] ?? ''}\n\n'
              '【本步·强弱不确定性与病药参考数据】\n${jsonEncode({'strengthUncertainty': su, 'patternBingYao': by})}\n\n'
              '请输出本阶段「格局与喜忌分析」推演段落：',
        ));
      }

      // 若是原局解读且含紫微盘 (未指定具体流年时), 补一层本命钦天四化结构
      if (ziwei != null && !hasTargetYears) {
        final qt = ZiWeiRuleEngine.computeQinTianMatrix(ziwei);
        final focusRole = _topicToZiweiRole(pack.intent.topic);
        final sf = ZiWeiRuleEngine.getSanFangSiZheng(ziwei, focusRole);
        final fly = ZiWeiRuleEngine.computeFlyingSiHua(ziwei, '命宫');
        plan.add(_StageBlueprint(
          stageId: 'ziwei_natal',
          stageTitle: '紫微本命钦天结构',
          statusLabel: '查询星曜 · 核查本命十二宫钦天四化与三方四正…',
          tools: [
            TianfuToolCallRecord(
              agentId: 'ziwei',
              toolName: 'ziwei_qintian_overview',
              arguments: const {},
              resultSummary:
                  '命宫${ziwei['mingPalace']} · ${ziwei['bureau']} · 生年四化${ziwei['siHua']}',
              categoryBadge: '查询星曜',
              displayTitle: '本命十二宫星曜与钦天四化结构',
            ),
            TianfuToolCallRecord(
              agentId: 'ziwei',
              toolName: 'ziwei_sanfang_sizheng',
              arguments: {'palace': focusRole},
              resultSummary: '已提取$focusRole三方四正亮度与命宫飞化',
              categoryBadge: '查询星曜',
              displayTitle: '$focusRole三方四正与命宫宫干飞化',
            ),
          ],
          payload: {'qintian': qt, 'sanFang': sf, 'mingFlying': fly},
          baseConfidence: 0.84,
          systemPrompt:
              '你是紫微斗数【北派钦天四化本命专职推演器】。基于本命十二宫星曜庙旺、生年四化（先天执着点与资源底盘）、离心自化（外放/偶发/不持久）、向心四化（外部协调汇入）与命宫宫干飞化，写 1~2 段平实、克制的简体中文推演（约 220~340 字，不用标题、不用列表、不用 emoji），并与八字原局主线做对照印证。',
          buildUserPrompt: (_, prev) =>
              '紫微底盘：命宫 ${ziwei['mingPalace']} · 身宫支 ${ziwei['shenPalaceZhi']} · ${ziwei['bureau']}\n'
              '${prev.containsKey('bazi_bingyao') ? '【前序·八字格局喜忌结论】\n${prev['bazi_bingyao']}\n\n' : ''}'
              '【本步·紫微钦天四化与三方四正数据】\n${jsonEncode({'qintian': qt, 'sanFang': sf, 'mingFlying': fly})}\n\n'
              '请输出本阶段「紫微本命结构合参」推演段落：',
        ));
      }
    }

    // -------- Group 2: 大运 → 流年 → 紫微流年三代叠宫渐进链 --------
    if (hasTargetYears) {
      final focusYears = targetYears.take(2).toList();
      final yearLabel = focusYears.join('/');

      if (bazi != null) {
        // Stage A: 查询大运 (细粒度原子胶囊)
        final dyRawCalls =
            BaziRuleEngine.decomposeDaYunAtomicCalls(bazi, focusYears.first);
        if (dyRawCalls.isNotEmpty) {
          final dyTools = [
            for (final c in dyRawCalls)
              TianfuToolCallRecord(
                agentId: 'bazi',
                toolName: c['toolName'] as String,
                arguments: (c['args'] as Map).cast<String, dynamic>(),
                resultSummary: _summarizeToolOutput(
                    (c['output'] as Map).cast<String, dynamic>()),
                categoryBadge: c['badge'] as String,
                displayTitle: c['title'] as String,
              ),
          ];
          final dyPayload = {
            'targetYear': focusYears.first,
            'atomicCalls': dyRawCalls,
          };
          plan.add(_StageBlueprint(
            stageId: 'bazi_dayun',
            stageTitle: '大运底色推演',
            statusLabel: '查询大运 · 拆解 ${focusYears.first} 年所在大运与原局作用…',
            tools: dyTools,
            payload: dyPayload,
            baseConfidence: 0.85,
            systemPrompt:
                '你是子平八字【大运底色专职推演器】。请基于工具返回的大运干支十神配置、运干盖头/截脚制约、运支与原局三会/三合/六合缓冲/冲害数据，写 3~4 段平实、克制、逻辑严密的简体中文大运推演（共约 380~520 字，不用标题、不用列表、不用 emoji）。\n'
                '必须包含：\n'
                '1. 先交代目标年份落在哪步大运、这步运放大了原局哪条主线；\n'
                '2. 分析运干与运支的拉扯（如运干盖头克坐支藏干形成的偏印制伤/比劫夺财等）及对寒暖燥湿的影响；\n'
                '3. 分析运支与原局合会解冲或相害带来的现实机会入口与限制；\n'
                '4. 明确对照前面原局判断（说明这步运没有推翻原局主线而是把它具体化了）；\n'
                '5. 末句必须明确过渡：现在还不能直接定目标年份本身，因为具体流年干支进入这步大运后会改变局势，需要继续看流年结构。',
            buildUserPrompt: (prior, prev) {
              final natalRef = prev.isNotEmpty
                  ? '【原局流通】${prev['bazi_flow'] ?? ''}\n【原局格局喜忌】${prev['bazi_bingyao'] ?? ''}'
                  : prior;
              return '八字四柱：$baziPillarsLine · 问询年份：$yearLabel · 主题：${pack.intent.topic}\n'
                  '${natalRef.isNotEmpty ? '【前序原局判断】\n$natalRef\n\n' : ''}'
                  '【本步·大运原子工具返回明细】\n${jsonEncode(dyPayload)}\n\n'
                  '请输出本阶段「大运底色」推演段落：';
            },
          ));
        }

        // Stage B: 查询流年 (细粒度原子胶囊)
        final lnRawCalls = <Map<String, dynamic>>[];
        for (final y in focusYears) {
          lnRawCalls.addAll(BaziRuleEngine.decomposeLiuNianAtomicCalls(bazi, y));
        }
        final lnTools = [
          for (final c in lnRawCalls)
            TianfuToolCallRecord(
              agentId: 'bazi',
              toolName: c['toolName'] as String,
              arguments: (c['args'] as Map).cast<String, dynamic>(),
              resultSummary: _summarizeToolOutput(
                  (c['output'] as Map).cast<String, dynamic>()),
              categoryBadge: c['badge'] as String,
              displayTitle: c['title'] as String,
            ),
        ];
        final lnPayload = {
          'years': focusYears,
          'atomicCalls': lnRawCalls,
        };
        plan.add(_StageBlueprint(
          stageId: 'bazi_liunian',
          stageTitle: '流年干支动象推演',
          statusLabel: '查询流年 · 拆解 $yearLabel 年流年干支十神与刑冲合会…',
          tools: lnTools,
          payload: lnPayload,
          baseConfidence: 0.84,
          systemPrompt:
              '你是子平八字【流年动象专职推演器】。基于流年原子工具返回的干支十神配置、官杀并见/伤官见官/生助运干加固制约、燥湿调候、日支或六亲宫冲合与拱合财星数据，写 4~5 段平实、克制、有层次的简体中文流年推演（共约 460~620 字，不用标题、不用列表、不用 emoji）。\n'
              '必须覆盖：\n'
              '1. 岁干透出给命主带来的直接外部压力/评价/规则要求；\n'
              '2. 岁支燥湿调候与运干联动（是释放表达还是加固制约）；\n'
              '3. 若冲动日支或六亲宫，审慎分析内在根基/住所/关系“动象”（绝不机械铁口断分手或结婚）；\n'
              '4. 区分机会性收入与稳定厚财，提示合作边界；\n'
              '5. 对照原局与大运定出流年总性质；'
              '${ziwei != null ? '末句自然收束并过渡：为了把$yearLabel年的整体趋势再合参一层，我继续看紫微流年。' : ''}',
          buildUserPrompt: (prior, prev) {
            final natalRef = prev.containsKey('bazi_bingyao')
                ? prev['bazi_bingyao']!
                : prior;
            return '八字四柱：$baziPillarsLine · 问询年份：$yearLabel · 主题：${pack.intent.topic}\n'
                '${natalRef.isNotEmpty ? '【原局主线】\n$natalRef\n\n' : ''}'
                '${prev.containsKey('bazi_dayun') ? '【前一步·大运底色结论】\n${prev['bazi_dayun']}\n\n' : ''}'
                '【本步·流年原子工具返回明细】\n${jsonEncode(lnPayload)}\n\n'
                '请输出本阶段「流年干支结构」推演段落：';
          },
        ));
      }

      // Stage C: 查询紫微流年三代双向叠宫 (命宫/官禄宫/财帛宫/夫妻宫 + 主题补充宫位)
      if (ziwei != null) {
        final roles = <String>['命宫', '官禄', '财帛', '夫妻'];
        final extraRole = switch (pack.intent.topic) {
          '健康' || '灾劫' => '疾厄',
          '家庭' => '父母',
          '子女' => '子女',
          _ => null,
        };
        if (extraRole != null && !roles.contains(extraRole)) {
          roles.add(extraRole);
        }

        final zwTools = <TianfuToolCallRecord>[];
        final zwOverlays = <Map<String, dynamic>>[];
        for (final y in focusYears) {
          for (final role in roles) {
            final ov = ZiWeiRuleEngine.queryYearPalaceOverlay(ziwei, y, role);
            zwOverlays.add(ov);
            final roleWithGong = role.endsWith('宫') ? role : '$role宫';
            zwTools.add(TianfuToolCallRecord(
              agentId: 'ziwei',
              toolName: 'ziwei_query_year_overlay',
              arguments: {'year': y, 'palace_role': role},
              resultSummary: _summarizeToolOutput(ov),
              categoryBadge: '查询星曜',
              displayTitle: '$y流年$roleWithGong星曜及大限层级',
            ));
          }
        }
        final zwPayload = {
          'mingPalace': ziwei['mingPalace'],
          'bureau': ziwei['bureau'],
          'siHua': ziwei['siHua'],
          'overlays': zwOverlays,
        };
        plan.add(_StageBlueprint(
          stageId: 'ziwei_liunian',
          stageTitle: '紫微流年三代叠宫合参',
          statusLabel: '查询星曜 · 核查 $yearLabel 年流年四核心宫位三代叠宫与钦天飞化…',
          tools: zwTools,
          payload: zwPayload,
          baseConfidence: 0.85,
          systemPrompt:
              '你是紫微斗数【北派钦天四化流年三代叠宫专职推演器】。基于工具返回的每个流年宫位正向叠宫（流年X落本命Y×大限Z）、反向归位（本命X成流年Y）、生年四化、离心自化↑（偶发外放不持久）、向心四化↓（外部协调赋予）、权忌同宫交战、流年宫飞忌直撞本命生年忌以及大限宫飞禄权引动生年忌，写 4~5 段平实、精准的简体中文紫微流年推演（共约 460~620 字，不用标题、不用列表、不用 emoji）。\n'
              '按「流年命宫/内在安全感与家宅执着点 → 事业宫位重叠与被检验方式 → 财帛落宫与离心禄/阶段性收入 → 夫妻宫位重叠与权忌心理拉扯」顺序展开，并顺带点出与八字流年的呼应处（绝不铁口断婚变或发大财）。',
          buildUserPrompt: (_, prev) =>
              '目标年份：$yearLabel · 主题：${pack.intent.topic}\n'
              '${prev.containsKey('bazi_liunian') ? '【前一步·八字流年推演结论】\n${prev['bazi_liunian']}\n\n' : ''}'
              '【本步·紫微三代双向叠宫原子工具返回明细】\n${jsonEncode(zwPayload)}\n\n'
              '请输出本阶段「紫微流年叠宫」推演段落：',
        ));
      }
    } else if (hasPriorNatalBaseline) {
      // 多轮追问但未提及具体年份 (例如追问“我适合创业/合伙吗？”或“感情怎么相处？”)
      final topic = pack.intent.topic;
      final followTools = <TianfuToolCallRecord>[];
      final followPayload = <String, dynamic>{'topic': topic};

      if (bazi != null) {
        final su = BaziRuleEngine.evaluateStrengthWithUncertainty(bazi);
        final by = BaziRuleEngine.checkPatternAndBingYao(bazi);
        followPayload['baziPattern'] = {'strengthUncertainty': su, 'patternBingYao': by};
        followTools.add(TianfuToolCallRecord(
          agentId: 'bazi',
          toolName: 'bazi_check_pattern_bingyao',
          arguments: {'topic': topic},
          resultSummary: '围绕「$topic」复核原局喜忌与十神边界',
          categoryBadge: '检查命盘',
          displayTitle: '$topic议题八字十神与喜忌边界复核',
        ));
      }
      if (ziwei != null) {
        final role = _topicToZiweiRole(topic);
        final sf = ZiWeiRuleEngine.getSanFangSiZheng(ziwei, role);
        final fly = ZiWeiRuleEngine.computeFlyingSiHua(ziwei, role);
        followPayload['ziweiTopic'] = {'role': role, 'sanFang': sf, 'flying': fly};
        followTools.add(TianfuToolCallRecord(
          agentId: 'ziwei',
          toolName: 'ziwei_flying_sihua',
          arguments: {'from_palace': role},
          resultSummary: '已提取$role三方四正亮度与宫干四化飞宫',
          categoryBadge: '查询星曜',
          displayTitle: '$role三方四正与宫干飞化结构',
        ));
      }

      plan.add(_StageBlueprint(
        stageId: 'followup_topic',
        stageTitle: '$topic专题复核',
        statusLabel: '专题核查 · 针对「$topic」调用双核宫位与飞化工具…',
        tools: followTools,
        payload: followPayload,
        baseConfidence: 0.82,
        systemPrompt:
            '你是天府【专题深化推演器】。承接前序对话已确立的原局判断，围绕用户新追问的「$topic」专题，结合八字十神边界与紫微对应宫位三方四正及宫干飞化，写 2~3 段平实克制的简体中文专项分析（约 300~420 字，不用标题、不用列表、不用 emoji）。',
        buildUserPrompt: (prior, _) =>
            '用户追问：$question\n【前序已确立结论】\n$prior\n\n'
            '【本步·专题工具返回】\n${jsonEncode(followPayload)}\n\n'
            '请输出本阶段专题推演段落：',
      ));
    }

    // -------- Group 3: 奇门遁甲辅证 (仅奇门引擎或明确涉及奇门/方位/择吉) --------
    if (includeQiMen && qimen != null) {
      final ys = QiMenRuleEngine.analyzeYongShen(qimen, pack.intent.topic);
      plan.add(_StageBlueprint(
        stageId: 'qimen_spatial',
        stageTitle: '时家奇门空间与阻力辅证',
        statusLabel: '奇门用神 · 核查时家奇门九宫用神生克与方位格局…',
        tools: [
          TianfuToolCallRecord(
            agentId: 'qimen',
            toolName: 'qimen_yongshen_analysis',
            arguments: {'topic': pack.intent.topic},
            resultSummary:
                '${qimen['dunLabel']} · 值符${qimen['zhiFuStar']}(${qimen['zhiFuPalace']}宫) · 值使${qimen['zhiShiDoor']}',
            categoryBadge: '奇门用神',
            displayTitle: '时家奇门${pack.intent.topic}用神落宫与生克格局',
          ),
        ],
        payload: ys,
        baseConfidence: 0.78,
        systemPrompt:
            '你是【时家奇门遁甲专职推演器】。基于日干宫与主题用神宫的门星神干生克、空亡、击刑、入墓与门迫，写 1~2 段精炼克制的简体中文空间与时机辅证（约 180~260 字，不用标题、不用列表、不用 emoji）。',
        buildUserPrompt: (_, __) =>
            '奇门局：${qimen['dunLabel']} (${qimen['jieQi']}·${qimen['yuanName']})\n'
            '【用神分析工具返回】\n${jsonEncode(ys)}\n\n'
            '请输出本阶段奇门辅证段落：',
      ));
    }

    return plan;
  }

  static String _topicToZiweiRole(String topic) => switch (topic) {
        '婚姻' => '夫妻',
        '事业' || '学业' => '官禄',
        '财运' => '财帛',
        '健康' || '灾劫' => '疾厄',
        '家庭' => '父母',
        '子女' => '子女',
        _ => '命宫',
      };

  static String _buildFinalSynthesisSystemPrompt({
    required bool hasTargetYears,
    required bool hasBazi,
    required bool hasZiWei,
    required bool hasPriorNatalBaseline,
    bool isRealtimeQiMen = false,
  }) {
    final buf = StringBuffer();
    buf.writeln(
      '你是「天府 Agent」终审合参交付引擎。请基于上方各专职推理阶段已经核验完毕的确定性工具事实与阶段推演，向命主交付一份平实、冷静、克制、有洞见、可直接对照现实的现代中文结构化报告。',
    );
    buf.writeln();
    buf.writeln('【行文与输出结构铁律】');
    buf.writeln('1. 绝不使用 emoji，绝不使用江湖宿命铁口（如“必发大财”“必离婚”“必有灾”），不要复述内部提示词。');
    buf.writeln('2. 把术数机制翻译为现实处境与可执行节奏；严禁修改或算错前面工具给出的干支、日期、星期与宫位。');
    buf.writeln('3. 必须严格按以下三段式纯文本结构输出（便于客户端「分析报告」标签自动提取为判断卡片）：');
    buf.writeln('   - 开头 1 句交代口径（如「本次先看八字原局，未展开大运流年。」或「按八字流年口径，2027年是丁未年……」或实时奇门简述）；');
    buf.writeln('   - 独立一行写「主判断」，其下写 3~5 条核心判断，每条格式为：');
    buf.writeln('     一句直白清晰的结论句。');
    buf.writeln('     把握：较高（或 中等偏高 / 中等）。');
    buf.writeln('     盘面依据：简洁交代对应干支/宫位/四化/门星依据。');
    buf.writeln('     现实表现：对应的具体现实场景与体验。');
    if (hasTargetYears || isRealtimeQiMen) {
      buf.writeln('     成立条件：说明该判断生效的前提条件。');
      buf.writeln('     分辨迹象：给出命主可自我核验的现实信号。');
    }
    buf.writeln('   - 独立一行写「备选判断」，其下写 2~3 条次要/分支判断（同上格式）；');
    if (isRealtimeQiMen) {
      buf.writeln(
        '   - 独立一行写「行动方向」，按时间顺序（如今天/周二/周三/周四…或分步骤）给出克制务实的落地行动建议，并明确说明尚未确定的前提边界（如双休/单休等）。',
      );
    } else if (hasTargetYears && hasBazi && hasZiWei) {
      buf.writeln(
        '   - 独立一行写「行动方向」，分项给出「事业：」「钱财：」「家宅：」「感情：」「健康：」的务实建议，末句用一句话点明当年最要紧的核心提醒。',
      );
    } else if (!hasPriorNatalBaseline && !hasTargetYears) {
      buf.writeln(
        '   - 在备选判断最后一条交代清楚「需要限制的条件（不把单一用神读成越多越好）」及「具体哪十年更顺、何时稳定还需结合大运流年进一步看」。',
      );
    } else {
      buf.writeln('   - 独立一行写「行动方向」，紧扣追问给出 3~5 条务实可落地的建议与现实边界。');
    }
    return buf.toString();
  }

  static String _buildFinalSynthesisUserPrompt({
    required DivinationResult result,
    required PrunedFeaturePack pack,
    required String question,
    required String priorThesis,
    required List<TianfuThinkingStage> stages,
    required TianfuHarnessTrace trace,
  }) {
    final buf = StringBuffer();
    buf.writeln('=== 用户本次问题 ===');
    buf.writeln('关注方向：${result.variantName}（识别主题：${pack.intent.topic}'
        '${pack.intent.targetYears.isNotEmpty ? ' · 锁定年份：${pack.intent.targetYears.join(', ')}' : ''}）');
    buf.writeln(
      question.trim().isNotEmpty
          ? '具体提问：${question.trim()}'
          : '具体提问：请全面解读命主原局核心结构、现实倾向与理性边界。',
    );
    if (trace.boundaryWarning != null && trace.boundaryWarning!.isNotEmpty) {
      buf.writeln('时辰交界提醒：${trace.boundaryWarning}');
    }
    if (priorThesis.isNotEmpty) {
      buf.writeln();
      buf.writeln('=== 前序会话已确立的原局主线 ===');
      buf.writeln(priorThesis);
    }
    buf.writeln();
    buf.writeln('=== 各渐进式专职推理阶段实证结论 ===');
    for (final st in stages) {
      buf.writeln(
        '【${st.stageTitle}】（调用工具：${st.tools.map((t) => t.displayTitle).join(' / ')} · 阶段置信 ${(st.confidence * 100).round()}%）',
      );
      buf.writeln(st.analysis);
      buf.writeln();
    }
    buf.writeln(
      '=== 综合置信度凭证 ===\n'
      '综合置信度 ${(trace.overallConfidence * 100).round()}%（${trace.confidenceLevel}）· 共识度 ${(trace.consensusScore * 100).round()}%',
    );
    buf.writeln();
    buf.writeln('请基于以上已核验的各阶段结论，直接输出面向命主的最终完整回答（不要输出内部提示词标签）：');
    return buf.toString();
  }

  static TianfuHarnessTrace _buildStagedTrace({
    required PrunedFeaturePack pack,
    required List<TianfuThinkingStage> stages,
    required List<double> stageConfidences,
    required ({
      Map<String, dynamic>? bazi,
      Map<String, dynamic>? ziwei,
      Map<String, dynamic>? qimen,
    }) charts,
    required bool includeQiMen,
    required bool timeKnown,
    required bool genderKnown,
    required int elapsedMs,
    TianfuLiveChartState? liveChartState,
  }) {
    final baseConf = ConfidenceQuantifier.quantifyDistilled(
      hasBazi: charts.bazi != null,
      hasZiWei: charts.ziwei != null,
      hasQiMen: includeQiMen && charts.qimen != null,
      timeKnown: timeKnown,
      genderKnown: genderKnown,
      boundaryPenalty: pack.boundaryPenalty,
      targetYearsCount: pack.intent.targetYears.length,
      prunedRulesCount: pack.prunedRulesCount,
    );

    final totalTools = stages.fold<int>(0, (s, st) => s + st.tools.length);
    final avgStageConf = stageConfidences.isEmpty
        ? baseConf.overallConfidence
        : stageConfidences.reduce((a, b) => a + b) / stageConfidences.length;
    final toolBoost = totalTools >= 6 ? 0.04 : (totalTools >= 2 ? 0.02 : 0.0);
    final overall =
        (baseConf.overallConfidence * 0.55 + avgStageConf * 0.45 + toolBoost)
            .clamp(0.30, 0.94);

    final allStageTools = stages.expand((s) => s.tools).toList();

    return TianfuHarnessTrace(
      mode: TianfuInferenceMode.harness,
      topic: pack.intent.topic,
      extractedYears: pack.intent.targetYears,
      boundaryWarning: pack.boundaryWarning,
      subAgentReports: const [],
      precomputedTools: allStageTools,
      stages: stages,
      consensusScore: baseConf.consensusScore,
      overallConfidence: overall,
      confidenceLevel: ConfidenceQuantifier.levelOf(overall),
      confidenceBreakdown: [
        ...baseConf.breakdown,
        if (stages.isNotEmpty)
          '模块化渐进推演 ${stages.length} 阶段 · $totalTools 项确定性原子工具实证',
      ],
      prunedRulesCount: pack.prunedRulesCount,
      prunedRulesNotes: pack.prunedRulesNotes,
      totalDurationMs: elapsedMs,
      thinkingSeconds: (elapsedMs / 1000).round(),
      liveChartState: liveChartState,
    );
  }

  // ==================== MingLi-Bench 评测专用双主核编排 (对齐官方关闭奇门公平设置) ====================

  /// 非流式完整执行 (供 MingLi-Bench CLI 评测器并发跑分: 八字 + 紫微北派钦天双主核, 客观拓扑零启发式污染).
  static Future<TianfuHarnessResult> runComplete({
    required LLMConnectionOptions config,
    required DivinationResult result,
    required String question,
    bool benchmarkMode = true,
    double temperatureOverride = 0.0,
    int? referenceYear,
  }) async {
    final sw = Stopwatch()..start();
    final charts = TianfuDistilledBuilder.extractCharts(result);
    final registry = TianfuToolRegistry(
      baziExtras: charts.bazi,
      ziweiExtras: charts.ziwei,
      qimenExtras: benchmarkMode ? null : charts.qimen,
    );
    final pack = RulePruner.buildPrunedFeaturePack(
      question: question,
      baziExtras: charts.bazi,
      ziweiExtras: charts.ziwei,
      qimenExtras: benchmarkMode ? null : charts.qimen,
      fallbackFocus: result.variantName,
      includeQiMen: !benchmarkMode,
      benchmarkMode: benchmarkMode,
      referenceYear: referenceYear,
    );
    final activeScopes = <String>[
      if (charts.bazi != null) 'bazi',
      if (charts.ziwei != null) 'ziwei',
      if (!benchmarkMode && charts.qimen != null) 'qimen',
    ];

    final reports = await Future.wait([
      for (final scope in activeScopes)
        _runBenchmarkSubAgent(
          config: config,
          scope: scope,
          registry: registry,
          pack: pack,
          question: question,
          temperatureOverride: temperatureOverride,
        ),
    ]);

    final ex = result.extras;
    final timeKnown = ((ex['birthtime'] as String?) ?? '').trim().isNotEmpty ||
        charts.ziwei != null;
    final genderKnown = ((ex['gender'] as String?) ?? '').trim().isNotEmpty;

    final conf = ConfidenceQuantifier.quantifyHarness(
      reports: reports,
      timeKnown: timeKnown,
      genderKnown: genderKnown,
      boundaryPenalty: pack.boundaryPenalty,
    );

    final arbiterMessages = _buildBenchmarkArbiterMessages(
      question: question,
      pack: pack,
      reports: reports,
      conf: conf,
    );

    final resp = await LLMProtocol.completeChat(
      config,
      arbiterMessages,
      maxTokensOverride: config.maxTokens < 8192 ? 8192 : config.maxTokens,
      temperatureOverride: temperatureOverride,
      reasoningEffortOverride: config.reasoningEffort,
      timeout: const Duration(seconds: 150),
    );
    sw.stop();

    final trace = TianfuHarnessTrace(
      mode: TianfuInferenceMode.harness,
      topic: pack.intent.topic,
      extractedYears: pack.intent.targetYears,
      boundaryWarning: pack.boundaryWarning,
      subAgentReports: reports,
      precomputedTools: pack.executedTools,
      consensusScore: conf.consensusScore,
      overallConfidence: conf.overallConfidence,
      confidenceLevel: conf.levelLabel,
      confidenceBreakdown: conf.breakdown,
      conflictsResolved: conf.conflictsResolved,
      prunedRulesCount: pack.prunedRulesCount,
      prunedRulesNotes: pack.prunedRulesNotes,
      totalDurationMs: sw.elapsedMilliseconds,
      thinkingSeconds: (sw.elapsedMilliseconds / 1000).round(),
    );

    return TianfuHarnessResult(
      content: resp.content,
      reasoning: resp.reasoning,
      trace: trace,
    );
  }

  static Future<SubAgentReport> _runBenchmarkSubAgent({
    required LLMConnectionOptions config,
    required String scope,
    required TianfuToolRegistry registry,
    required PrunedFeaturePack pack,
    required String question,
    required double temperatureOverride,
  }) async {
    final label = scope == 'bazi' ? '子平八字 Agent' : '紫微钦天 Agent';
    final scopedTools = scope == 'bazi'
        ? registry.toolsForScope('bazi').take(8).toList()
        : registry.toolsForScope('ziwei').take(6).toList();
    final toolRecords = <TianfuToolCallRecord>[];

    final sysPrompt = scope == 'bazi'
        ? '你是天府【子平八字专职 Sub-Agent】，精通通根虚实、从格/专旺/调候/正格辨析、藏干刑冲合会与岁运应期。'
            '上方客观事实中的「强弱与格局候选参考」仅作非确定性参考，请结合天干通根与月令独立甄别从格/调候与喜忌。'
            '按需最多调用 1~3 个关键工具核查（优先 bazi_query_liunian / bazi_compare_candidate_years / bazi_six_relatives），'
            '完毕后只输出合法 JSON: {"summary":"...","key_findings":["..."],"preferred_option":"A/B/C/D","confidence":0.75,"caveats":["..."]}。'
        : '你是天府【紫微北派钦天专职 Sub-Agent】，精通十二宫星曜庙旺、生年四化、离心自化↑、向心四化↓与三代双向叠宫。'
            '按需最多调用 1~3 个关键工具核查（优先 ziwei_query_year_overlay / ziwei_compare_candidate_years / ziwei_flying_sihua），'
            '完毕后只输出合法 JSON: {"summary":"...","key_findings":["..."],"preferred_option":"A/B/C/D","confidence":0.75,"caveats":["..."]}。';

    final years = pack.intent.targetYears;
    final factSnippet = _compactScopeFactsForSubAgent(scope, pack);
    final userPrompt = '主题: ${pack.intent.topic}\n'
        '${years.isNotEmpty ? '锁定候选年份: $years\n' : ''}'
        '题目:\n${question.trim()}\n\n'
        '$factSnippet';

    final messages = <Map<String, dynamic>>[
      {'role': 'system', 'content': sysPrompt},
      {'role': 'user', 'content': userPrompt},
    ];

    String finalRawText = '';
    bool usedFallback = false;

    try {
      for (var round = 0; round < maxSubAgentRounds; round++) {
        final isLast = round == maxSubAgentRounds - 1;
        final resp = await LLMProtocol.completeChat(
          config,
          messages,
          maxTokensOverride: 4096,
          temperatureOverride: temperatureOverride,
          reasoningEffortOverride: config.reasoningEffort,
          tools: isLast ? null : scopedTools,
          toolChoice: isLast ? null : 'auto',
          timeout: const Duration(seconds: 90),
        );
        if (resp.hasToolCalls && !isLast) {
          final capped = resp.toolCalls.take(maxToolCallsPerSubAgent).toList();
          messages.add(LLMTurnResponse(
            content: resp.content,
            reasoning: resp.reasoning,
            toolCalls: capped,
            finishReason: resp.finishReason,
          ).toAssistantMessage());
          for (final call in capped) {
            final out = registry.execute(call.name, call.parsedArguments);
            final (badge, title) = TianfuToolRegistry.describeToolCall(
              call.name,
              call.parsedArguments,
            );
            toolRecords.add(TianfuToolCallRecord(
              agentId: scope,
              toolName: call.name,
              arguments: call.parsedArguments,
              resultSummary: _summarizeToolOutput(out),
              categoryBadge: badge,
              displayTitle: title,
            ));
            messages.add({
              'role': 'tool',
              'tool_call_id': call.id,
              'content': jsonEncode(out),
            });
          }
          continue;
        }
        finalRawText = resp.content;
        break;
      }
    } catch (e) {
      usedFallback = true;
      return SubAgentReport(
        agentId: scope,
        agentLabel: label,
        summary: '$label 调用降级: $e',
        confidence: 0.45,
        toolCalls: toolRecords,
        usedFallback: true,
      );
    }

    return _parseSubAgentReport(
      scope: scope,
      label: label,
      rawText: finalRawText,
      toolCalls: toolRecords,
      usedFallback: usedFallback,
    );
  }

  /// 为每个专职 Sub-Agent 仅注入其本流派的紧凑客观事实 (严格上下文隔离，防跨派污染与长散文噪音).
  static String _compactScopeFactsForSubAgent(
    String scope,
    PrunedFeaturePack pack,
  ) {
    final buf = StringBuffer();
    if (scope == 'bazi') {
      final b = pack.baziDigest;
      buf.writeln('=== 子平八字客观事实 ===');
      buf.writeln('四柱: ${b['pillars']} · 日主: ${b['dayMaster']} · 性别: ${b['gender']}');
      buf.writeln('十神: ${b['shiShen']}');
      final flow = b['flow'] as Map?;
      if (flow != null) {
        buf.writeln('月令: ${flow['monthCommand']} · ${flow['dayMasterState']} · 寒暖:${flow['climateBalance']}');
        final roots = ((flow['stemRoots'] as List?) ?? const []).cast<Map>();
        if (roots.isNotEmpty) {
          buf.writeln('通根: ${roots.map((r) => '${r['pillar']}${r['stem']}[${r['rootStatus']}]').join(' | ')}');
        }
      }
      final su = b['strengthUncertainty'] as Map?;
      if (su != null) {
        buf.writeln('强弱参考(置信${(((su['toolConfidence'] as num?) ?? 0.7) * 100).round()}%): ${su['regime']}(${su['supportScore']}/100) — ${su['uncertaintyNote']}');
      }
      final pairs = ((b['natalPairs'] as List?) ?? const []).cast<Map>();
      if (pairs.isNotEmpty) {
        buf.writeln('原局作用: ${pairs.map((p) => p['pairKey']).join('、')}');
      }
      buf.writeln('大运: ${b['daYunSummary']}');
      final perYear = ((pack.yearComparison['perYear'] as List?) ?? const []).cast<Map>();
      for (final row in perYear) {
        if (row['bazi'] != null) {
          buf.writeln('▸ ${row['year']}年(${row['liuNianGz']} 虚岁${row['nominalAge']}): ${row['bazi']}');
        }
      }
    } else {
      final z = pack.ziweiDigest;
      buf.writeln('=== 紫微斗数北派钦天客观事实 ===');
      buf.writeln('命宫: ${z['mingPalace']} · 身宫支: ${z['shenPalaceZhi']} · ${z['bureau']} · 生年四化: ${z['siHua']}');
      final allPalaces = ((z['allPalaces'] as List?) ?? const []).cast<String>();
      for (final line in allPalaces) {
        buf.writeln('  $line');
      }
      final flights = ((z['keyFlights'] as List?) ?? const []).cast<String>();
      if (flights.isNotEmpty) buf.writeln('核心飞化: ${flights.join('；')}');
      final perYear = ((pack.yearComparison['perYear'] as List?) ?? const []).cast<Map>();
      for (final row in perYear) {
        if (row['ziwei'] != null) {
          buf.writeln('▸ ${row['year']}年(${row['liuNianGz']} 虚岁${row['nominalAge']}): ${row['ziwei']}');
          for (final ov in ((row['ziweiOverlays'] as List?) ?? const []).cast<String>()) {
            buf.writeln('    $ov');
          }
        }
      }
    }
    return buf.toString();
  }

  static SubAgentReport _parseSubAgentReport({
    required String scope,
    required String label,
    required String rawText,
    required List<TianfuToolCallRecord> toolCalls,
    required bool usedFallback,
  }) {
    final cleaned = rawText.trim();
    Map<String, dynamic>? obj;
    final match = RegExp(r'\{[\s\S]*\}').firstMatch(cleaned);
    if (match != null) {
      try {
        final decoded = jsonDecode(match.group(0)!);
        if (decoded is Map<String, dynamic>) obj = decoded;
      } catch (_) {}
    }

    if (obj != null) {
      final summary = (obj['summary']?.toString() ?? '').trim();
      final findings = ((obj['key_findings'] ?? obj['keyFindings']) as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const <String>[];
      final rawOpt =
          (obj['preferred_option'] ?? obj['preferredOption'])?.toString().trim();
      final optMatch =
          rawOpt != null ? RegExp(r'^[A-Da-d]$').firstMatch(rawOpt) : null;
      final conf =
          ((obj['confidence'] as num?) ?? 0.65).toDouble().clamp(0.25, 0.95);
      final caveats =
          ((obj['caveats']) as List?)?.map((e) => e.toString()).toList() ??
              const <String>[];

      return SubAgentReport(
        agentId: scope,
        agentLabel: label,
        summary: summary.isNotEmpty ? summary : cleaned,
        keyFindings: findings,
        preferredOption: optMatch?.group(0)?.toUpperCase(),
        confidence: conf,
        caveats: caveats,
        toolCalls: toolCalls,
        usedFallback: usedFallback,
      );
    }

    return SubAgentReport(
      agentId: scope,
      agentLabel: label,
      summary: cleaned.isEmpty ? '$label 完成独立查证。' : cleaned,
      confidence: 0.62,
      toolCalls: toolCalls,
      usedFallback: usedFallback,
    );
  }

  static List<Map<String, dynamic>> _buildBenchmarkArbiterMessages({
    required String question,
    required PrunedFeaturePack pack,
    required List<SubAgentReport> reports,
    required ConfidenceReport conf,
  }) {
    const sys =
        '你是「天府 Agent 终审裁决引擎 (Arbiter)」，专责结合子平八字（通根虚实/从正辨析/藏干刑冲/大运流年）与北派钦天紫微斗数（384宫零误差星曜庙旺/生年离心向心四化/三代双向叠宫）裁决全球算命师大赛专业选择题。\n'
        '裁决规则:\n'
        '1. 严格采信确定性拓扑事实，对「强弱与格局候选参考」结合通根与月令独立复核，谨防把从格误判为身弱。\n'
        '2. 当八字与紫微 Sub-Agent 指向一致时高置信采纳；产生分歧时优先采信具备硬核结构应期（天克地冲、夫妻/父母/疾厄宫双向叠宫、双代飞忌直撞生年忌）且局部置信度更高的一方。\n'
        '3. 逐项比对四个选项，果断淘汰无主干命理支撑的干扰项。\n'
        '4. 推理过程力求精炼（正文控制在 600 字以内），最后一行必须严格输出：答案：X（X 为 A、B、C 或 D）。';

    final buf = StringBuffer();
    buf.writeln(pack.toCompactContext());
    buf.writeln();
    buf.writeln('=== 八字 × 紫微双核 Sub-Agent 实证报告 ===');
    for (final r in reports) {
      buf.writeln(
        '【${r.agentLabel}】(置信 ${(r.confidence * 100).round()}% · 工具 ${r.toolCalls.length} 次'
        '${r.preferredOption != null ? ' · 倾向:${r.preferredOption}' : ''})',
      );
      buf.writeln('  结论: ${r.summary}');
      if (r.keyFindings.isNotEmpty) {
        buf.writeln('  主干证据: ${r.keyFindings.join('；')}');
      }
    }
    buf.writeln();
    buf.writeln(
      '共识度: ${(conf.consensusScore * 100).round()}% · 综合置信度: ${(conf.overallConfidence * 100).round()}%',
    );
    buf.writeln();
    buf.writeln('=== 评测原题 ===');
    buf.writeln(question.trim());
    buf.writeln();
    buf.writeln('请完成八字与紫微的交叉验证与选项排除，最后一行严格输出：答案：X。');

    return [
      {'role': 'system', 'content': sys},
      {'role': 'user', 'content': buf.toString()},
    ];
  }

  static String _summarizeToolOutput(Map<String, dynamic> obj) {
    if (obj.containsKey('error')) return '错误: ${obj['error']}';
    if (obj.containsKey('relation')) return obj['relation'].toString();
    if (obj.containsKey('clash')) return obj['clash'].toString();
    if (obj.containsKey('combine')) return obj['combine'].toString();
    if (obj.containsKey('flowChain')) return obj['flowChain'].toString();
    if (obj.containsKey('mainPattern')) {
      return '${obj['mainPattern']} · ${obj['purity']}';
    }
    if (obj.containsKey('pairKey') && obj.containsKey('effect')) {
      return '${obj['pairKey']}: ${obj['effect']}';
    }
    if (obj.containsKey('daYunGz')) {
      return '${obj['daYunGz']}大运 · ${obj['verticalMechanism'] ?? obj['ganShiShen'] ?? ''}';
    }
    if (obj.containsKey('queriedRole') &&
        obj.containsKey('forwardLiuNianPalace')) {
      final fp = obj['forwardLiuNianPalace'] as Map;
      return '流年${obj['queriedRole']}落本命${fp['natalPalace']}(大限${fp['daXianPalace']})';
    }
    if (obj.containsKey('year') && obj.containsKey('liuNian')) {
      return '${obj['year']}年(${obj['liuNian']}) 大运${obj['daYun']}';
    }
    final raw = jsonEncode(obj);
    return raw.length > 90 ? '${raw.substring(0, 90)}…' : raw;
  }
}
