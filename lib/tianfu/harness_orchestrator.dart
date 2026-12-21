// 模式 1: 真·自主 Function Calling 多轮 ReAct 推演编排器 (纯 Dart, 零 Flutter 依赖).
//
// 核心运行态:
//   1) App 端实时对话 (`runStream`, 支持首轮原局、多轮流年追问与实时奇门决策):
//      - 不再由客户端用正则写死固定步骤；而是把 16 项确定性原子工具 Schema (`tools`)
//        直接交给大模型做真正的 OpenAI Function Calling 多轮 ReAct 循环（最多 8 轮）。
//      - 每轮由模型自主思考并决定调用哪些工具（支持单轮并发调用多个工具，或在看到工具返回
//        发现冲突/超界后继续追调下一个工具），本地 Dart 规则引擎 <2ms 确定性执行并返回
//        `role: "tool"` JSON 给模型继续推演。
//      - 每次真实工具调用都会即时驱动实时命盘联动（如模型调用 `bazi_query_liunian(2027)`
//        立刻展开 2027 丁未/己亥六列；调用 `qimen_cast_live_chart` 立刻切出实时奇门九宫）。
//      - 当模型认为证据充分不再调用工具时，直接流式输出最终结构化报告。
//   2) 评测选择题跑分 (`runComplete`, `benchmarkMode == true`):
//      八字专职 Sub-Agent + 紫微北派钦天专职 Sub-Agent + 跨派 Arbiter 终审裁决。

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/divination.dart';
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

class TianfuHarnessOrchestrator {
  static const int maxAgentRounds = 8;
  static const int maxToolCallsPerRound = 8;
  static const int maxSubAgentRounds = 2;
  static const int maxToolCallsPerSubAgent = 3;

  /// App 端实时流式入口: 真正的 OpenAI Function Calling ReAct 自主工具调用循环。
  static Stream<TianfuStreamEvent> runStream({
    required LLMConnectionOptions config,
    required DivinationResult result,
    required String question,
    String? customSystemPromptOverride,
    bool benchmarkMode = false,
    List<Map<String, String>> priorConversation = const [],
    DateTime? referenceDateTime,
    http.Client? httpClient,
  }) async* {
    final sw = Stopwatch()..start();
    final refDt = referenceDateTime ?? DateTime.now();
    yield TianfuStreamEvent.status('① 正在连接推演引擎并挂载本地确定性工具…');

    final charts = TianfuDistilledBuilder.extractCharts(result);
    final ex = result.extras;
    final gender = ((ex['gender'] as String?) ?? '').trim();
    final timeKnown = ((ex['birthtime'] as String?) ?? '').trim().isNotEmpty ||
        charts.ziwei != null ||
        result.engineId == 'qimen';
    final genderKnown = gender.isNotEmpty;

    final registry = TianfuToolRegistry(
      baziExtras: charts.bazi,
      ziweiExtras: charts.ziwei,
      qimenExtras: charts.qimen,
      gender: gender,
      referenceTime: refDt,
    );
    final agentTools = registry.toolsForAutonomousAgent();

    // 仅作轻量边界检查与元数据初始化，不替代模型决策工具链
    final pack = RulePruner.buildPrunedFeaturePack(
      question: question,
      baziExtras: charts.bazi,
      ziweiExtras: charts.ziwei,
      qimenExtras: charts.qimen,
      fallbackFocus: result.variantName,
      includeQiMen: false,
      referenceYear: refDt.year,
    );

    final stages = <TianfuThinkingStage>[];
    final calledYears = <int>{};
    int? activeLiveYear;
    Map<String, dynamic>? activeLiveQiMen;
    Map<String, dynamic>? activeQiMenDecision;
    var preferredTab = charts.bazi != null || charts.qimen != null
        ? 'bazi_qimen'
        : 'ziwei';

    TianfuLiveChartState currentLiveChartState() =>
        TianfuDistilledBuilder.buildLiveChartState(
          baziExtras: charts.bazi,
          ziweiExtras: charts.ziwei,
          liveQiMenChart: activeLiveQiMen,
          qimenDecision: activeQiMenDecision,
          activeYear: activeLiveYear,
          preferredTab: preferredTab,
        );

    TianfuHarnessTrace snapshotTrace() => _buildAgentTrace(
          pack: pack,
          stages: List<TianfuThinkingStage>.from(stages),
          calledYears: calledYears.toList()..sort(),
          charts: charts,
          hasLiveQiMen: activeLiveQiMen != null,
          timeKnown: timeKnown,
          genderKnown: genderKnown,
          elapsedMs: sw.elapsedMilliseconds,
          liveChartState: currentLiveChartState(),
        );

    // 推送初始盘面基线
    yield TianfuStreamEvent.trace(snapshotTrace());

    final sysPrompt = (customSystemPromptOverride != null &&
            customSystemPromptOverride.trim().isNotEmpty)
        ? customSystemPromptOverride
        : _buildAutonomousAgentSystemPrompt(
            hasBazi: charts.bazi != null,
            hasZiWei: charts.ziwei != null,
            hasPriorConversation: priorConversation.isNotEmpty,
          );

    final messages = <Map<String, dynamic>>[
      {'role': 'system', 'content': sysPrompt},
    ];

    // 保留真实多轮历史对话（不含旧轮内部思考链，符合 DeepSeek / OpenAI 官方协议）
    final recentPrior = priorConversation.length > 10
        ? priorConversation.sublist(priorConversation.length - 10)
        : priorConversation;
    for (final m in recentPrior) {
      final role = m['role'] ?? '';
      final content = (m['content'] ?? '').trim();
      if ((role == 'user' || role == 'assistant') && content.isNotEmpty) {
        messages.add({'role': role, 'content': content});
      }
    }

    messages.add({
      'role': 'user',
      'content': _buildAutonomousUserAnchor(
        question: question,
        result: result,
        charts: charts,
        referenceTime: refDt,
        boundaryWarning: pack.boundaryWarning,
        hasPriorConversation: recentPrior.isNotEmpty,
      ),
    });

    final maxTokens = config.maxTokens < 8192 ? 8192 : config.maxTokens;
    final turnEffort = config.reasoningEffort;

    for (var round = 0; round < maxAgentRounds; round++) {
      final isForceFinal = round == maxAgentRounds - 1;
      yield TianfuStreamEvent.status(
        round == 0
            ? '① Agent 正在审题并自主规划调用工具…'
            : (isForceFinal
                ? '③ 工具核查完成，正在综合输出最终报告…'
                : '② 第 ${round + 1} 轮 · Agent 结合工具结果继续思考与查证…'),
      );

      final stageIndex = stages.length;
      stages.add(TianfuThinkingStage(
        stageId: 'agent_round_${round + 1}',
        stageTitle: '第 ${round + 1} 轮自主推演',
        tools: const [],
        analysis: '',
        confidence: 0.82,
        isRunning: true,
      ));
      yield TianfuStreamEvent.trace(snapshotTrace());

      final roundReasoningBuf = StringBuffer();
      final roundContentBuf = StringBuffer();
      LLMTurnResponse? completedTurn;
      var lastEmitLen = 0;

      try {
        await for (final ev in LLMProtocol.streamChatTurn(
          config,
          messages,
          maxTokensOverride: maxTokens,
          temperatureOverride: 0.35,
          reasoningEffortOverride: turnEffort,
          tools: isForceFinal ? null : agentTools,
          toolChoice: isForceFinal ? null : 'auto',
          httpClient: httpClient,
        )) {
          if (ev.chunk != null) {
            final c = ev.chunk!;
            if (c.type == LLMChunkType.reasoning) {
              roundReasoningBuf.write(c.text);
              // 节流刷新思考过程到 UI（每 48 字符或换行刷新，兼顾流畅与 60fps）
              if (roundReasoningBuf.length - lastEmitLen >= 48 ||
                  c.text.contains('\n')) {
                lastEmitLen = roundReasoningBuf.length;
                stages[stageIndex] = stages[stageIndex].copyWith(
                  analysis: roundReasoningBuf.toString(),
                  isRunning: true,
                );
                yield TianfuStreamEvent.trace(snapshotTrace());
              }
            } else if (c.type == LLMChunkType.content) {
              roundContentBuf.write(c.text);
              yield TianfuStreamEvent.chunk(c);
            }
          } else if (ev.completedTurn != null) {
            completedTurn = ev.completedTurn;
          }
        }
      } on LLMException catch (e) {
        // 仅当第 0 轮且模型服务端明确拒绝 `tools`（如某些不支持 Function Calling 的本地模型 HTTP 400）时降级
        final msgLower = e.message.toLowerCase();
        final toolsUnsupported = round == 0 &&
            e.statusCode == 400 &&
            (msgLower.contains('tool') || msgLower.contains('function'));
        if (toolsUnsupported) {
          stages[stageIndex] = stages[stageIndex].copyWith(
            analysis: '当前模型接口不支持 Function Calling，已自动回退为本地预计算规则直出模式。',
            isRunning: false,
          );
          yield TianfuStreamEvent.trace(snapshotTrace());
          yield TianfuStreamEvent.resetDraft();

          final fallback = TianfuDistilledBuilder.build(
            result: result,
            question: question,
            customSystemPromptOverride: customSystemPromptOverride,
          );
          await for (final chunk in LLMProtocol.streamChat(
            config,
            [
              {'role': 'system', 'content': fallback.systemPrompt},
              {'role': 'user', 'content': fallback.userPrompt},
            ],
            maxTokensOverride: maxTokens,
            temperatureOverride: 0.35,
            reasoningEffortOverride: turnEffort,
          )) {
            yield TianfuStreamEvent.chunk(chunk);
          }
          sw.stop();
          yield TianfuStreamEvent.trace(snapshotTrace());
          return;
        }
        rethrow;
      }

      final turnResp = completedTurn ??
          LLMTurnResponse(
            content: roundContentBuf.toString(),
            reasoning: roundReasoningBuf.toString(),
          );

      // ====== 分支 A：模型自主发起了 1 个或多个真实 tool_calls ======
      if (turnResp.hasToolCalls && !isForceFinal) {
        // 若本轮模型在调用工具前顺带输出了简短过渡 prose，折叠进本轮思考记录并清空正文草稿气泡
        final preToolNotes = <String>[
          if (turnResp.reasoning.trim().isNotEmpty) turnResp.reasoning.trim(),
          if (turnResp.content.trim().isNotEmpty) turnResp.content.trim(),
        ].join('\n\n');

        if (turnResp.content.isNotEmpty) {
          yield TianfuStreamEvent.resetDraft();
        }

        final cappedCalls = turnResp.toolCalls.take(maxToolCallsPerRound).toList();
        final roundToolRecords = <TianfuToolCallRecord>[];
        final toolResultMessages = <Map<String, dynamic>>[];

        for (final call in cappedCalls) {
          final args = call.parsedArguments;
          final (badge, title) =
              TianfuToolRegistry.describeToolCall(call.name, args);
          yield TianfuStreamEvent.status('② 执行工具 · 【$badge】$title…');

          final tSw = Stopwatch()..start();
          final out = registry.execute(call.name, args);
          tSw.stop();

          // 依据真实调用的工具和参数实时驱动命盘联动刷新！
          final argYear = _extractYearFromArgs(args);
          if (argYear != null) {
            calledYears.add(argYear);
            activeLiveYear = argYear;
          }
          if (call.name == 'qimen_cast_live_chart' &&
              registry.castLiveQiMenChart != null) {
            activeLiveQiMen = registry.castLiveQiMenChart;
            preferredTab = 'bazi_qimen';
          } else if (call.name == 'qimen_decision_palaces' &&
              !out.containsKey('error')) {
            activeQiMenDecision = out;
            preferredTab = 'bazi_qimen';
          } else if (call.name.startsWith('ziwei_')) {
            preferredTab = activeLiveQiMen != null ? 'bazi_qimen' : 'ziwei';
          } else if (call.name.startsWith('bazi_')) {
            preferredTab = 'bazi_qimen';
          }

          roundToolRecords.add(TianfuToolCallRecord(
            agentId: _scopeOfTool(call.name),
            toolName: call.name,
            arguments: args,
            resultSummary: _summarizeToolOutput(out),
            durationMs: tSw.elapsedMilliseconds,
            categoryBadge: badge,
            displayTitle: title,
          ));

          toolResultMessages.add({
            'role': 'tool',
            'tool_call_id': call.id,
            'content': jsonEncode(out),
          });
        }

        stages[stageIndex] = stages[stageIndex].copyWith(
          tools: roundToolRecords,
          analysis: preToolNotes,
          isRunning: false,
        );
        // 立刻推送本轮工具记录 + 实时变动后的命盘状态
        yield TianfuStreamEvent.trace(snapshotTrace());

        // 严格遵循 OpenAI / DeepSeek 协议追加 assistant(reasoning + tool_calls) 与各条 role: "tool"
        messages.add(LLMTurnResponse(
          content: turnResp.content,
          reasoning: turnResp.reasoning,
          toolCalls: cappedCalls,
          finishReason: turnResp.finishReason,
        ).toAssistantMessage());
        messages.addAll(toolResultMessages);
        continue;
      }

      // ====== 分支 B：模型不再调用工具，已流式交付最终回答 ======
      final finalReasoning = turnResp.reasoning.trim();
      if (finalReasoning.isNotEmpty) {
        stages[stageIndex] = TianfuThinkingStage(
          stageId: 'agent_final_synthesis',
          stageTitle: '综合收束与报告生成',
          tools: const [],
          analysis: finalReasoning,
          confidence: 0.85,
          isRunning: false,
        );
      } else {
        stages.removeAt(stageIndex);
      }
      break;
    }

    sw.stop();
    yield TianfuStreamEvent.trace(snapshotTrace());
  }

  static String _scopeOfTool(String name) {
    if (name.startsWith('bazi_')) return 'bazi';
    if (name.startsWith('ziwei_')) return 'ziwei';
    if (name.startsWith('qimen_')) return 'qimen';
    return 'core';
  }

  static int? _extractYearFromArgs(Map<String, dynamic> args) {
    final raw = args['year'];
    if (raw is int && raw >= 1900 && raw <= 2100) return raw;
    if (raw is num) {
      final y = raw.toInt();
      if (y >= 1900 && y <= 2100) return y;
    }
    if (raw is String) {
      final y = int.tryParse(raw.trim());
      if (y != null && y >= 1900 && y <= 2100) return y;
    }
    return null;
  }

  static String _buildAutonomousAgentSystemPrompt({
    required bool hasBazi,
    required bool hasZiWei,
    required bool hasPriorConversation,
  }) {
    final buf = StringBuffer();
    buf.writeln(
      '你是 divine 自主工具调用命理推演 Agent，精通子平八字（气势流通、藏干暗战、病药调候）、北派钦天紫微斗数（生年四化、离心自化、向心四化与三代双向叠宫）与时家奇门遁甲（拆补转盘实时决策、定数与定应期）。',
    );
    buf.writeln();
    buf.writeln('【核心铁律：禁止心算，一切结论必须由真实工具查证】');
    buf.writeln(
      '1. 严禁自行心算任何干支刑冲合会、大运流年、紫微十二宫飞化叠宫、奇门九宫星门神干、定数或应期日期。你必须通过 Function Calling 主动调用系统提供的本地确定性工具获取事实。',
    );
    buf.writeln(
      '2. 你可以分多轮自主规划并调用工具，每轮可并发调用多个相关工具；拿到工具返回后认真检视细节，若发现冲合冲突、应期超界或需要跨流派印证，继续主动追调对应工具，直到证据闭合后再输出最终回答。',
    );
    buf.writeln();
    buf.writeln('【自主调用策略参考】');
    if (hasBazi) {
      buf.writeln(
        '- 看原局/性格/格局（如“看看我的八字”）：先调 `bazi_analyze_flow` 与 `bazi_list_natal_pairs`，拿回结果后针对关键干支组合按需追调 `bazi_pair_effect`，再调 `bazi_check_pattern_bingyao`；${hasZiWei ? '如有需要可合参 `ziwei_qintian_overview`。' : ''}',
      );
      buf.writeln(
        '- 问某年运势/流年（如“2027年如何”）：先调 `bazi_query_dayun(year)` 与 `bazi_query_liunian(year)`；${hasZiWei ? '拿到八字流年后，再并发调用 `ziwei_query_year_overlay(year, palace_role)` 分别核查「命宫」「官禄」「财帛」「夫妻」（涉及健康/家庭时加查对应宫位），完成八字与紫微跨派合参。' : ''}',
      );
    }
    buf.writeln(
      '- 问近期具体行动决策、几天/多久、何时/哪天合适（如“这周想休假，休几天，什么时候休假合适”、出行/谈判/求职/找物/择日）：必须先调用 `qimen_cast_live_chart` 起当前实时奇门盘，再调用 `qimen_inspect_full_chart` 与 `qimen_decision_palaces`（必要时查单宫 `qimen_palace_detail` / `qimen_palace_relation`）；问数量/天数时调用 `qimen_estimate_quantity`；问时间点/哪天时调用 `qimen_scan_timing_window`，若定应期落到目标范围之外须结合逐日逢冲/填实节点审慎收束。',
    );
    if (hasPriorConversation) {
      buf.writeln(
        '- 本次为连续对话追问：承接上文已确立的原局/前序判断，只针对新问题增量调用必要工具，不要机械重复已说过的原局基础内容。',
      );
    }
    buf.writeln();
    buf.writeln('【最终交付报告规范（停止调用工具后输出）】');
    buf.writeln('1. 全程使用平实、冷静、克制、有洞见的现代中文，绝不使用 emoji，绝不使用江湖宿命铁口（如“必发大财”“必离婚”“必有灾”）。');
    buf.writeln('2. 严格采信工具返回的干支、宫位、星曜、日期与星期，绝不篡改。');
    buf.writeln('3. 正文按以下纯文本结构交付（便于客户端「分析报告」标签自动解析为结构化卡片）：');
    buf.writeln('   - 开篇 1 句交代本次分析口径（原局 / 某流年 / 实时奇门决策）；');
    buf.writeln('   - 独立一行写「主判断」，下列 3~5 条核心判断，每条包含：');
    buf.writeln('     一句直白清晰的判断结论。');
    buf.writeln('     把握：较高（或 中等偏高 / 中等）。');
    buf.writeln('     盘面依据：简明列出来自工具的干支/宫位/四化/门星依据。');
    buf.writeln('     现实表现：对应到命主日常生活/工作/关系中的具体表现。');
    buf.writeln('     （涉及流年或具体决策时，补充「成立条件：」「分辨迹象：」）；');
    buf.writeln('   - 独立一行写「备选判断」，下列 2~3 条次要或条件分支判断（同上格式）；');
    buf.writeln('   - 独立一行写「行动方向」，给出务实、分维度或按时间节奏推进的建议，并明确说明尚未确定的现实边界。');
    return buf.toString();
  }

  static String _buildAutonomousUserAnchor({
    required String question,
    required DivinationResult result,
    required ({
      Map<String, dynamic>? bazi,
      Map<String, dynamic>? ziwei,
      Map<String, dynamic>? qimen,
    }) charts,
    required DateTime referenceTime,
    required String? boundaryWarning,
    required bool hasPriorConversation,
  }) {
    const weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    final wd = weekdays[(referenceTime.weekday - 1).clamp(0, 6)];
    String pad2(int n) => n.toString().padLeft(2, '0');
    final nowStr =
        '${referenceTime.year}-${pad2(referenceTime.month)}-${pad2(referenceTime.day)} ($wd) '
        '${pad2(referenceTime.hour)}:${pad2(referenceTime.minute)}';

    final buf = StringBuffer();
    buf.writeln('当前现实时间：$nowStr');
    if (!hasPriorConversation) {
      final bazi = charts.bazi;
      final ziwei = charts.ziwei;
      if (bazi != null) {
        final pillars = (bazi['pillars'] as Map?)?.cast<String, dynamic>();
        final fourP = pillars != null
            ? '${pillars['year']} ${pillars['month']} ${pillars['day']} ${pillars['hour']}'
            : '';
        final gender = (bazi['gender'] as String?) ?? '';
        final bd = (bazi['birthdate'] as String?) ?? '';
        final bt = (bazi['birthtime'] as String?) ?? '';
        buf.writeln(
          '命主档案：${bd.isNotEmpty ? '阳历 $bd' : ''}${bt.isNotEmpty ? ' $bt' : ''}'
          '${gender.isNotEmpty ? ' · $gender' : ''}'
          '${fourP.isNotEmpty ? ' · 四柱 $fourP' : ''}'
          '${ziwei != null ? ' · 紫微${ziwei['bureau'] ?? ''}' : '（未填时辰，无紫微盘）'}',
        );
      } else {
        buf.writeln('命主档案：未录入生辰（可直接使用实时奇门工具起局问事）');
      }
      if (boundaryWarning != null && boundaryWarning.isNotEmpty) {
        buf.writeln('时辰交界提醒：$boundaryWarning');
      }
    }
    buf.writeln();
    buf.writeln(
      question.trim().isNotEmpty
          ? '用户提问：${question.trim()}'
          : '用户提问：请帮我看看我的八字原局。',
    );
    return buf.toString();
  }

  static TianfuHarnessTrace _buildAgentTrace({
    required PrunedFeaturePack pack,
    required List<TianfuThinkingStage> stages,
    required List<int> calledYears,
    required ({
      Map<String, dynamic>? bazi,
      Map<String, dynamic>? ziwei,
      Map<String, dynamic>? qimen,
    }) charts,
    required bool hasLiveQiMen,
    required bool timeKnown,
    required bool genderKnown,
    required int elapsedMs,
    TianfuLiveChartState? liveChartState,
  }) {
    final years = calledYears.isNotEmpty ? calledYears : pack.intent.targetYears;
    final allStageTools = stages.expand((s) => s.tools).toList();
    final totalTools = allStageTools.length;

    final baseConf = ConfidenceQuantifier.quantifyDistilled(
      hasBazi: charts.bazi != null,
      hasZiWei: charts.ziwei != null,
      hasQiMen: hasLiveQiMen || charts.qimen != null,
      timeKnown: timeKnown,
      genderKnown: genderKnown,
      boundaryPenalty: pack.boundaryPenalty,
      targetYearsCount: years.length,
      prunedRulesCount: totalTools,
    );

    final toolBoost = totalTools >= 6 ? 0.06 : (totalTools >= 2 ? 0.03 : 0.0);
    final overall = (baseConf.overallConfidence + toolBoost).clamp(0.35, 0.94);

    return TianfuHarnessTrace(
      mode: TianfuInferenceMode.harness,
      topic: pack.intent.topic,
      extractedYears: years,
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
          '自主 Function Calling ${stages.length} 轮 · 真实调用 $totalTools 项确定性原子工具',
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
        ? '你是【子平八字专职推演器】，精通通根虚实、从格/专旺/调候/正格辨析、藏干刑冲合会与岁运应期。'
            '上方客观事实中的「强弱与格局候选参考」仅作非确定性参考，请结合天干通根与月令独立甄别从格/调候与喜忌。'
            '按需最多调用 1~3 个关键工具核查（优先 bazi_query_liunian / bazi_compare_candidate_years / bazi_six_relatives），'
            '完毕后只输出合法 JSON: {"summary":"...","key_findings":["..."],"preferred_option":"A/B/C/D","confidence":0.75,"caveats":["..."]}。'
        : '你是【紫微北派钦天专职推演器】，精通十二宫星曜庙旺、生年四化、离心自化↑、向心四化↓与三代双向叠宫。'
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
        '你是 divine 三式合参终审裁决引擎，专责结合子平八字（通根虚实/从正辨析/藏干刑冲/大运流年）与北派钦天紫微斗数（384宫零误差星曜庙旺/生年离心向心四化/三代双向叠宫）裁决专业术数选择题。\n'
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
    if (obj.containsKey('dunLabel') && obj.containsKey('zhiFuStar')) {
      return '${obj['dunLabel']} · ${obj['pillars'] ?? ''} · 值符${obj['zhiFuStar']} 值使${obj['zhiShiDoor']}';
    }
    if (obj.containsKey('overallTone')) {
      return obj['overallTone'].toString();
    }
    if (obj.containsKey('useGodName') && obj['comparison'] is Map) {
      final cmp = obj['comparison'] as Map;
      return '${obj['useGodName']}与日干对照 · ${cmp['relationSummary'] ?? ''}';
    }
    if (obj.containsKey('recommendedNumbers')) {
      return '参考数 ${obj['recommendedNumbers']} · ${obj['basis'] ?? ''}';
    }
    if (obj.containsKey('timingDays') && obj.containsKey('hits')) {
      final hits = (obj['hits'] as List?) ?? const [];
      return '定应期 ${obj['timingDays']} · 7日命中 ${hits.length} 个节点';
    }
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
