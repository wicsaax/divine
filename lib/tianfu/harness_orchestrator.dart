// 模式 1: 真·多波次隔离 Multi-Sub-Agent 编排器 (纯 Dart, 零 Flutter 依赖).
//
// 核心运行态:
//   1) App 端实时对话 (`runStream`):
//      - `low`: 单 Agent 自主 Function Calling 循环 (最多 4 轮) + 盘面步进快照。
//      - `medium` / `high` (Pro 默认): 真正的三波次上下文隔离 Multi-Sub-Agent:
//        · Wave 1 (Sub-Agent A): 仅见本流派工具 (`bazi_*`+合盘 或 `qimen_*`)，独立查盘并产出 Reasoning 卡片
//        · Wave 2 (Sub-Agent B): 仅见 `ziwei_*` 工具（或 high 奇门下补查 `bazi_*` 底色），独立查盘并产出 Reasoning 卡片
//        · Wave 3 (Arbiter/Merge): 跨派一致/分歧矩阵裁决，流式输出「主判断 / 备选判断 / 行动方向」+ 推荐追问
//      - 每次真实工具调用都会即时驱动并记录一帧 `ChartStepSnapshot`（含八字刑冲合会弧线、紫微大限/流年叠宫与高亮宫位、奇门实时盘），
//        绑定 `TianfuToolCallRecord.chartStepIndex`，支持点击左栏工具条或拖动右侧 `Step X/N` 滑块逐步回放！
//   2) 评测选择题跑分 (`runComplete`, `benchmarkMode == true`): 保持不变。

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

  /// App 端实时流式入口: 支持 `low` 单 Agent 与 `medium/high` 三波次隔离 Multi-Sub-Agent.
  static Stream<TianfuStreamEvent> runStream({
    required LLMConnectionOptions config,
    required DivinationResult result,
    required String question,
    String? customSystemPromptOverride,
    bool benchmarkMode = false,
    List<Map<String, String>> priorConversation = const [],
    DateTime? referenceDateTime,
    String reasoningDepth = 'medium',
    TianfuScenario? scenario,
    PartnerSpec? partner,
    String? memoryContext,
    bool proactiveQuestions = true,
    String? qimenLocationCity,
    http.Client? httpClient,
  }) async* {
    final sw = Stopwatch()..start();
    final refDt = referenceDateTime ?? DateTime.now();
    final normDepth = reasoningDepth.trim().toLowerCase();
    final useIsolatedWaves = normDepth != 'low' &&
        (customSystemPromptOverride == null ||
            customSystemPromptOverride.trim().isEmpty);

    yield TianfuStreamEvent.status('正在排盘…');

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
      partner: partner,
    );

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
    final chartSteps = <ChartStepSnapshot>[];
    final calledYears = <int>{};
    int? activeLiveYear;
    Map<String, dynamic>? activeLiveQiMen;
    Map<String, dynamic>? activeQiMenDecision;
    var activeBaziHighlights = const <BaziRelationOverlay>[];
    String? activeZiWeiQueriedRole;
    var preferredTab = charts.bazi != null || charts.qimen != null
        ? 'bazi_qimen'
        : 'ziwei';

    TianfuLiveChartState buildSnapshotState({
      int? yearOverride,
      bool clearYear = false,
      List<BaziRelationOverlay>? baziHighlightsOverride,
      String? ziweiRoleOverride,
      String? preferredTabOverride,
      String? badgeOverride,
    }) {
      final y = clearYear ? null : (yearOverride ?? activeLiveYear);
      return TianfuDistilledBuilder.buildLiveChartState(
        baziExtras: charts.bazi,
        ziweiExtras: charts.ziwei,
        liveQiMenChart: activeLiveQiMen,
        qimenDecision: activeQiMenDecision,
        activeYear: y,
        baziHighlights: baziHighlightsOverride ?? activeBaziHighlights,
        activeZiWeiQueriedRole: ziweiRoleOverride ?? activeZiWeiQueriedRole,
        preferredTab: preferredTabOverride ?? preferredTab,
        badgeLabel: badgeOverride,
      );
    }

    int recordStep({
      required String categoryTag,
      required String title,
      required String toolName,
      required TianfuLiveChartState state,
    }) {
      final idx = chartSteps.length + 1;
      chartSteps.add(ChartStepSnapshot(
        stepIndex: idx,
        categoryTag: categoryTag,
        title: title,
        toolName: toolName,
        liveState: state,
      ));
      return idx;
    }

    // Step 1: 命盘初始化完成（基线原局快照）
    final initialState = buildSnapshotState(
      clearYear: true,
      baziHighlightsOverride: const [],
      preferredTabOverride:
          charts.ziwei != null ? 'ziwei' : 'bazi_qimen',
      badgeOverride: '原局',
    );
    recordStep(
      categoryTag: charts.ziwei != null ? 'Ziwei' : 'BaZi Qimen',
      title: '命盘初始化完成',
      toolName: 'init',
      state: initialState,
    );

    List<String> followUps = const [];

    TianfuHarnessTrace snapshotTrace() => _buildAgentTrace(
          pack: pack,
          stages: List<TianfuThinkingStage>.from(stages),
          chartSteps: List<ChartStepSnapshot>.from(chartSteps),
          followUpSuggestions: followUps,
          calledYears: calledYears.toList()..sort(),
          charts: charts,
          hasLiveQiMen: activeLiveQiMen != null,
          timeKnown: timeKnown,
          genderKnown: genderKnown,
          elapsedMs: sw.elapsedMilliseconds,
          liveChartState: chartSteps.isNotEmpty
              ? chartSteps.last.liveState
              : initialState,
        );

    // 推送初始盘面基线
    yield TianfuStreamEvent.trace(snapshotTrace());

    TianfuToolCallRecord executeAndRecordTool({
      required String scope,
      required String toolName,
      required Map<String, dynamic> args,
      required void Function(Map<String, dynamic> out) onOut,
    }) {
      final (badge, title) =
          TianfuToolRegistry.describeToolCall(toolName, args);
      final tSw = Stopwatch()..start();
      final out = registry.execute(toolName, args);
      tSw.stop();
      onOut(out);

      final argYear = _extractYearFromArgs(args);
      if (argYear != null) {
        calledYears.add(argYear);
        activeLiveYear = argYear;
      }

      String categoryTag = 'BaZi Qimen';
      TianfuLiveChartState stepState;

      if (toolName == 'qimen_cast_live_chart' &&
          registry.castLiveQiMenChart != null) {
        activeLiveQiMen = registry.castLiveQiMenChart;
        preferredTab = 'bazi_qimen';
        activeBaziHighlights = const [];
        categoryTag = 'BaZi Qimen';
        stepState = buildSnapshotState(
          baziHighlightsOverride: const [],
          preferredTabOverride: 'bazi_qimen',
        );
      } else if (toolName.startsWith('qimen_')) {
        if (toolName == 'qimen_decision_palaces' && !out.containsKey('error')) {
          activeQiMenDecision = out;
        }
        preferredTab = 'bazi_qimen';
        categoryTag = 'BaZi Qimen';
        stepState = buildSnapshotState(
          baziHighlightsOverride: const [],
          preferredTabOverride: 'bazi_qimen',
        );
      } else if (toolName.startsWith('ziwei_')) {
        final role = (args['palace_role']?.toString() ??
                args['from_palace']?.toString() ??
                '')
            .trim();
        activeZiWeiQueriedRole = role.isNotEmpty ? role : '命宫';
        preferredTab = 'ziwei';
        categoryTag = 'Ziwei';
        String? targetZhi;
        final fwd = out['forwardLiuNianPalace'];
        if (fwd is Map && fwd['zhi'] is String) {
          targetZhi = fwd['zhi'] as String;
        } else if (out['fromPalace'] is Map &&
            (out['fromPalace'] as Map)['zhi'] is String) {
          targetZhi = (out['fromPalace'] as Map)['zhi'] as String;
        }
        stepState = TianfuDistilledBuilder.buildLiveChartState(
          baziExtras: charts.bazi,
          ziweiExtras: charts.ziwei,
          liveQiMenChart: activeLiveQiMen,
          qimenDecision: activeQiMenDecision,
          activeYear: argYear ?? activeLiveYear,
          highlightZiWeiPalaceZhi: targetZhi,
          activeZiWeiQueriedRole: activeZiWeiQueriedRole,
          preferredTab: 'ziwei',
        );
      } else {
        // 八字工具：按当前工具动态计算干支刑冲合会虚线弧
        final isNatalTool = toolName == 'bazi_analyze_flow' ||
            toolName == 'bazi_list_natal_pairs' ||
            toolName == 'bazi_pair_effect' ||
            toolName == 'bazi_check_pattern_bingyao' ||
            toolName == 'bazi_strength_uncertainty';
        final tempState = TianfuDistilledBuilder.buildLiveChartState(
          baziExtras: charts.bazi,
          ziweiExtras: charts.ziwei,
          liveQiMenChart: activeLiveQiMen,
          qimenDecision: activeQiMenDecision,
          activeYear: isNatalTool ? null : (argYear ?? activeLiveYear),
          preferredTab: 'bazi_qimen',
        );
        final overlays = TianfuToolRegistry.extractBaziRelationOverlays(
          toolName: toolName,
          args: args,
          baziExtras: charts.bazi,
          daYunGz: tempState.activeDaYunGz,
          liuNianGz: tempState.activeLiuNianGz,
        );
        activeBaziHighlights = overlays;
        preferredTab = 'bazi_qimen';
        categoryTag = isNatalTool ? 'BaZi' : 'BaZi Qimen';
        stepState = buildSnapshotState(
          yearOverride: isNatalTool ? null : (argYear ?? activeLiveYear),
          clearYear: isNatalTool,
          baziHighlightsOverride: overlays,
          preferredTabOverride: 'bazi_qimen',
        );
      }

      final stepIdx = recordStep(
        categoryTag: categoryTag,
        title: title,
        toolName: toolName,
        state: stepState,
      );

      return TianfuToolCallRecord(
        agentId: scope,
        toolName: toolName,
        arguments: args,
        resultSummary: _summarizeToolOutput(out),
        durationMs: tSw.elapsedMilliseconds,
        categoryBadge: badge,
        displayTitle: title,
        chartStepIndex: stepIdx,
      );
    }

    // ==================== 模式 A: 三波次隔离 Multi-Sub-Agent (Pro · Medium/High) ====================
    if (useIsolatedWaves) {
      final isQiMenDecision = !benchmarkMode &&
          (scenario == TianfuScenario.recentDecisions ||
              pack.intent.isRealtimeQiMenDecision);
      final maxWaveRounds = normDepth == 'high' ? 4 : 3;

      final wavePlan = <(String scope, String title, int rounds)>[];
      if (isQiMenDecision) {
        wavePlan.add(('qimen', '奇门查盘与应期', maxWaveRounds));
        if (normDepth == 'high' && charts.bazi != null) {
          wavePlan.add(('bazi', '八字流年背景', 2));
        }
      } else {
        if (charts.bazi != null) {
          wavePlan.add(('bazi', '八字流通与岁运', maxWaveRounds));
        }
        if (charts.ziwei != null) {
          wavePlan.add(('ziwei', '紫微四化与叠宫', maxWaveRounds));
        }
        if (wavePlan.isEmpty) {
          wavePlan.add(('qimen', '奇门起局', maxWaveRounds));
        }
      }

      final waveSummaries = <String>[];
      final waveToolEvidences = <String>[];
      bool fallbackToSingle = false;

      for (var w = 0; w < wavePlan.length; w++) {
        final (scope, waveTitle, waveRounds) = wavePlan[w];
        final scopedTools = registry.toolsForIsolatedSubAgent(scope);
        if (scopedTools.isEmpty) continue;

        yield TianfuStreamEvent.status('正在分析$waveTitle…');

        final stageIdx = stages.length;
        stages.add(TianfuThinkingStage(
          stageId: 'wave_${w + 1}_$scope',
          stageTitle: waveTitle,
          tools: const [],
          analysis: '',
          confidence: 0.80,
          isRunning: true,
        ));
        yield TianfuStreamEvent.trace(snapshotTrace());

        final waveMessages = <Map<String, dynamic>>[
          {
            'role': 'system',
            'content': _buildWaveSystemPrompt(
              scope: scope,
              hasPartner: partner != null,
              hasMemory: (memoryContext ?? '').trim().isNotEmpty,
            ),
          },
          {
            'role': 'user',
            'content': _buildWaveUserPrompt(
              scope: scope,
              question: question,
              result: result,
              charts: charts,
              referenceTime: refDt,
              partner: partner,
              memoryContext: memoryContext,
              targetYears: pack.intent.targetYears,
              qimenLocationCity: qimenLocationCity,
            ),
          },
        ];

        final collectedTools = <TianfuToolCallRecord>[];
        final waveAnalysisBuf = StringBuffer();

        for (var r = 0; r < waveRounds; r++) {
          final isWaveLast = r == waveRounds - 1;
          final rReasonBuf = StringBuffer();
          final rContentBuf = StringBuffer();
          LLMTurnResponse? completed;
          var lastEmit = 0;

          try {
            await for (final ev in LLMProtocol.streamChatTurn(
              config,
              waveMessages,
              maxTokensOverride: 4096,
              temperatureOverride: 0.30,
              reasoningEffortOverride: normDepth == 'high'
                  ? ReasoningEffort.high
                  : config.reasoningEffort,
              tools: isWaveLast ? null : scopedTools,
              toolChoice: isWaveLast ? null : 'auto',
              httpClient: httpClient,
            )) {
              if (ev.chunk != null) {
                final c = ev.chunk!;
                if (c.type == LLMChunkType.content) {
                  rContentBuf.write(c.text);
                  if (isWaveLast &&
                      rContentBuf.length - lastEmit >= 48) {
                    lastEmit = rContentBuf.length;
                    stages[stageIdx] = stages[stageIdx].copyWith(
                      analysis:
                          '${waveAnalysisBuf.toString()}${rContentBuf.toString()}'
                              .trim(),
                      isRunning: true,
                    );
                    yield TianfuStreamEvent.trace(snapshotTrace());
                  }
                } else {
                  rReasonBuf.write(c.text);
                }
              } else if (ev.completedTurn != null) {
                completed = ev.completedTurn;
              }
            }
          } on LLMException catch (e) {
            final msgLower = e.message.toLowerCase();
            if (w == 0 &&
                r == 0 &&
                e.statusCode == 400 &&
                (msgLower.contains('tool') || msgLower.contains('function'))) {
              fallbackToSingle = true;
              stages.removeAt(stageIdx);
              break;
            }
            stages[stageIdx] = stages[stageIdx].copyWith(
              analysis: '本波次执行异常：${e.message}',
              confidence: 0.45,
              isRunning: false,
            );
            yield TianfuStreamEvent.trace(snapshotTrace());
            break;
          }

          final turn = completed ??
              LLMTurnResponse(
                content: rContentBuf.toString(),
                reasoning: rReasonBuf.toString(),
              );

          if (turn.hasToolCalls && !isWaveLast) {
            final capped = turn.toolCalls.take(maxToolCallsPerRound).toList();
            final toolMsgs = <Map<String, dynamic>>[];
            for (final call in capped) {
              final args = call.parsedArguments;
              Map<String, dynamic> toolOut = const {};
              final rec = executeAndRecordTool(
                scope: scope,
                toolName: call.name,
                args: args,
                onOut: (o) => toolOut = o,
              );
              collectedTools.add(rec);
              waveToolEvidences.add(
                _formatToolEvidenceForMerge(
                  rec.categoryBadge,
                  rec.displayTitle,
                  toolName: call.name,
                  out: toolOut,
                ),
              );
              toolMsgs.add({
                'role': 'tool',
                'tool_call_id': call.id,
                'content': jsonEncode(toolOut),
              });
            }
            stages[stageIdx] = stages[stageIdx].copyWith(
              tools: List<TianfuToolCallRecord>.from(collectedTools),
              isRunning: true,
            );
            yield TianfuStreamEvent.trace(snapshotTrace());

            waveMessages.add(LLMTurnResponse(
              content: turn.content,
              reasoning: turn.reasoning,
              toolCalls: capped,
              finishReason: turn.finishReason,
            ).toAssistantMessage());
            waveMessages.addAll(toolMsgs);
            continue;
          }

          final finalText = turn.content.trim().isNotEmpty
              ? turn.content.trim()
              : turn.reasoning.trim();
          if (finalText.isNotEmpty) waveAnalysisBuf.writeln(finalText);
          break;
        }

        if (fallbackToSingle) break;

        final body = waveAnalysisBuf.toString().trim();
        final waveConf = collectedTools.length >= 3
            ? 0.84
            : (collectedTools.isNotEmpty ? 0.76 : 0.62);
        stages[stageIdx] = stages[stageIdx].copyWith(
          tools: collectedTools,
          analysis: body,
          confidence: waveConf,
          isRunning: false,
        );
        yield TianfuStreamEvent.trace(snapshotTrace());

        if (body.isNotEmpty) {
          waveSummaries.add(
            '【$waveTitle】（工具核查 ${collectedTools.length} 次 · 置信度 ${(waveConf * 100).round()}%）\n$body',
          );
        }
      }

      if (!fallbackToSingle) {
        // Wave 3: 跨流派合参裁决与流式报告交付
        yield TianfuStreamEvent.status('正在整理结论…');

        final mergeMessages = <Map<String, dynamic>>[
          {
            'role': 'system',
            'content': _buildMergeArbiterSystemPrompt(
              proactiveQuestions: proactiveQuestions,
              hasPartner: partner != null,
              hasPriorConversation: priorConversation.isNotEmpty,
            ),
          },
        ];

        final recentPrior = priorConversation.length > 8
            ? priorConversation.sublist(priorConversation.length - 8)
            : priorConversation;
        for (final m in recentPrior) {
          final role = m['role'] ?? '';
          final content = (m['content'] ?? '').trim();
          if ((role == 'user' || role == 'assistant') && content.isNotEmpty) {
            mergeMessages.add({'role': role, 'content': content});
          }
        }

        mergeMessages.add({
          'role': 'user',
          'content': _buildMergeUserPrompt(
            question: question,
            waveSummaries: waveSummaries,
            toolEvidenceLines: waveToolEvidences,
            partner: partner,
            memoryContext: memoryContext,
            boundaryWarning: pack.boundaryWarning,
            referenceTime: refDt,
          ),
        });

        final filter = _FollowUpMarkerFilter();
        final finalReasoningBuf = StringBuffer();
        final maxTokens = config.maxTokens < 8192 ? 8192 : config.maxTokens;

        await for (final ev in LLMProtocol.streamChatTurn(
          config,
          mergeMessages,
          maxTokensOverride: maxTokens,
          temperatureOverride: 0.35,
          reasoningEffortOverride: normDepth == 'high'
              ? ReasoningEffort.high
              : config.reasoningEffort,
          httpClient: httpClient,
        )) {
          if (ev.chunk != null) {
            final c = ev.chunk!;
            if (c.type == LLMChunkType.reasoning) {
              finalReasoningBuf.write(c.text);
              yield TianfuStreamEvent.chunk(c);
            } else {
              final emitText = filter.add(c.text);
              if (emitText.isNotEmpty) {
                yield TianfuStreamEvent.chunk(
                  LLMChunk(LLMChunkType.content, emitText),
                );
              }
            }
          }
        }

        final tailText = filter.flush();
        if (tailText.isNotEmpty) {
          yield TianfuStreamEvent.chunk(
            LLMChunk(LLMChunkType.content, tailText),
          );
        }

        followUps = filter.extractedFollowUps.isNotEmpty
            ? filter.extractedFollowUps
            : _defaultFollowUps(
                scenario: scenario,
                isQiMen: isQiMenDecision,
                hasPartner: partner != null,
                targetYears: pack.intent.targetYears,
              );

        // 记录最终分析报告帧
        recordStep(
          categoryTag: 'Report',
          title: '分析报告已生成',
          toolName: 'report_ready',
          state: buildSnapshotState(preferredTabOverride: 'report'),
        );

        sw.stop();
        yield TianfuStreamEvent.trace(snapshotTrace());
        return;
      }
    }

    // ==================== 模式 B: 单 Agent 自主 Function Calling (Low 或 Fallback) ====================
    final agentTools = registry.toolsForAutonomousAgent();
    final sysPrompt = (customSystemPromptOverride != null &&
            customSystemPromptOverride.trim().isNotEmpty)
        ? customSystemPromptOverride
        : _buildAutonomousAgentSystemPrompt(
            hasBazi: charts.bazi != null,
            hasZiWei: charts.ziwei != null,
            hasPriorConversation: priorConversation.isNotEmpty,
            proactiveQuestions: proactiveQuestions,
          );

    final messages = <Map<String, dynamic>>[
      {'role': 'system', 'content': sysPrompt},
    ];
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
        partner: partner,
        memoryContext: memoryContext,
      ),
    });

    final maxTokens = config.maxTokens < 8192 ? 8192 : config.maxTokens;
    final roundsLimit = normDepth == 'low' ? 4 : maxAgentRounds;

    for (var round = 0; round < roundsLimit; round++) {
      final isForceFinal = round == roundsLimit - 1;
      yield TianfuStreamEvent.status(
        round == 0
            ? '正在审题并自主规划调用工具…'
            : (isForceFinal
                ? '工具核查完成，正在输出最终报告…'
                : '第 ${round + 1} 轮 · 结合工具结果继续推演…'),
      );

      final stageIndex = stages.length;
      stages.add(TianfuThinkingStage(
        stageId: 'agent_round_${round + 1}',
        stageTitle: '第 ${round + 1} 轮自主推演',
        tools: const [],
        analysis: '',
        confidence: 0.80,
        isRunning: true,
      ));
      yield TianfuStreamEvent.trace(snapshotTrace());

      final roundReasoningBuf = StringBuffer();
      final roundContentBuf = StringBuffer();
      final filter = _FollowUpMarkerFilter();
      LLMTurnResponse? completedTurn;
      var lastEmitLen = 0;

      try {
        await for (final ev in LLMProtocol.streamChatTurn(
          config,
          messages,
          maxTokensOverride: maxTokens,
          temperatureOverride: 0.35,
          reasoningEffortOverride: normDepth == 'low'
              ? ReasoningEffort.low
              : config.reasoningEffort,
          tools: isForceFinal ? null : agentTools,
          toolChoice: isForceFinal ? null : 'auto',
          httpClient: httpClient,
        )) {
          if (ev.chunk != null) {
            final c = ev.chunk!;
            if (c.type == LLMChunkType.reasoning) {
              roundReasoningBuf.write(c.text);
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
              final emitText = filter.add(c.text);
              if (emitText.isNotEmpty) {
                yield TianfuStreamEvent.chunk(
                  LLMChunk(LLMChunkType.content, emitText),
                );
              }
            }
          } else if (ev.completedTurn != null) {
            completedTurn = ev.completedTurn;
          }
        }
      } on LLMException catch (e) {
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
            memoryContext: memoryContext,
            partner: partner,
            scenario: scenario,
          );
          await for (final chunk in LLMProtocol.streamChat(
            config,
            [
              {'role': 'system', 'content': fallback.systemPrompt},
              {'role': 'user', 'content': fallback.userPrompt},
            ],
            maxTokensOverride: maxTokens,
            temperatureOverride: 0.35,
            reasoningEffortOverride: config.reasoningEffort,
          )) {
            yield TianfuStreamEvent.chunk(chunk);
          }
          followUps = _defaultFollowUps(
            scenario: scenario,
            isQiMen: pack.intent.isRealtimeQiMenDecision,
            hasPartner: partner != null,
            targetYears: pack.intent.targetYears,
          );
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

      if (turnResp.hasToolCalls && !isForceFinal) {
        final preToolNotes = <String>[
          if (turnResp.reasoning.trim().isNotEmpty) turnResp.reasoning.trim(),
          if (turnResp.content.trim().isNotEmpty) turnResp.content.trim(),
        ].join('\n\n');

        if (turnResp.content.isNotEmpty) {
          yield TianfuStreamEvent.resetDraft();
        }

        final cappedCalls =
            turnResp.toolCalls.take(maxToolCallsPerRound).toList();
        final roundToolRecords = <TianfuToolCallRecord>[];
        final toolResultMessages = <Map<String, dynamic>>[];

        for (final call in cappedCalls) {
          final args = call.parsedArguments;
          final (badge, title) =
              TianfuToolRegistry.describeToolCall(call.name, args);
          yield TianfuStreamEvent.status('执行工具 ·【$badge】$title…');

          Map<String, dynamic> out = const {};
          final rec = executeAndRecordTool(
            scope: _scopeOfTool(call.name),
            toolName: call.name,
            args: args,
            onOut: (o) => out = o,
          );
          roundToolRecords.add(rec);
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
        yield TianfuStreamEvent.trace(snapshotTrace());

        messages.add(LLMTurnResponse(
          content: turnResp.content,
          reasoning: turnResp.reasoning,
          toolCalls: cappedCalls,
          finishReason: turnResp.finishReason,
        ).toAssistantMessage());
        messages.addAll(toolResultMessages);
        continue;
      }

      final tail = filter.flush();
      if (tail.isNotEmpty) {
        yield TianfuStreamEvent.chunk(LLMChunk(LLMChunkType.content, tail));
      }

      final finalReasoning = turnResp.reasoning.trim();
      if (finalReasoning.isNotEmpty) {
        stages[stageIndex] = TianfuThinkingStage(
          stageId: 'agent_final_synthesis',
          stageTitle: '综合收束与报告生成',
          tools: const [],
          analysis: finalReasoning,
          confidence: 0.84,
          isRunning: false,
        );
      } else {
        stages.removeAt(stageIndex);
      }

      followUps = filter.extractedFollowUps.isNotEmpty
          ? filter.extractedFollowUps
          : _defaultFollowUps(
              scenario: scenario,
              isQiMen: activeLiveQiMen != null,
              hasPartner: partner != null,
              targetYears: pack.intent.targetYears,
            );
      break;
    }

    recordStep(
      categoryTag: 'Report',
      title: '分析报告已生成',
      toolName: 'report_ready',
      state: buildSnapshotState(preferredTabOverride: 'report'),
    );

    sw.stop();
    yield TianfuStreamEvent.trace(snapshotTrace());
  }

  static String _buildWaveSystemPrompt({
    required String scope,
    required bool hasPartner,
    required bool hasMemory,
  }) {
    if (scope == 'bazi') {
      return '你是子平八字专职分析 Sub-Agent（上下文隔离运行，仅可调用八字工具）。\n'
          '严禁心算干支、十神、刑冲合会与岁运。请分轮调用工具获取确定性结果：\n'
          '- 原局问题：调 `bazi_analyze_flow`、`bazi_list_natal_pairs`，随后针对关键组合追调 `bazi_pair_effect` 与 `bazi_check_pattern_bingyao`。\n'
          '- 流年/流月/流日：加调 `bazi_query_dayun(year)` 与 `bazi_query_liunian(year)`；问具体月份加调 `bazi_query_liumonth(year)`，问近期日期加调 `bazi_query_liuday`。\n'
          '${hasPartner ? '- 已挂载合盘对象：必须调用 `bazi_compatibility_compare` 核查双方干支合克与五行互补。\n' : ''}'
          '${hasMemory ? '- 请参照用户长期记忆中的前事信息交叉印证。\n' : ''}'
          '工具调用完毕后，用平实克制的中文输出本波次独立推演卡片（250~450 字），写清主干机制、过旺边界与一句把握度自评（严禁使用「命主」二字，全程用第二人称「你」；禁用 emoji，禁用“主判断/备选判断”总报告标题）。';
    }
    if (scope == 'ziwei') {
      return '你是紫微斗数北派钦天专职分析 Sub-Agent（上下文隔离运行，仅可调用紫微工具）。\n'
          '严禁心算星曜、庙旺与飞化。请先调用 `ziwei_qintian_overview`，并按需调用 `ziwei_quality_change`（自化质变）、`ziwei_same_group_effect`（1-4禄忌/2-3权科同组）与 `ziwei_get_star_imagery`（星曜庙旺象意）；若问题涉及具体年份，再并发调用 `ziwei_query_year_overlay(year, palace_role)` 核查命宫、官禄、财帛、夫妻，涉及月份可调 `ziwei_query_month_overlay(year, month, palace_role)`；若需要追踪执着点，加调 `ziwei_natal_flying_trigger`。\n'
          '${hasPartner ? '- 已挂载合盘对象：必须调用 `ziwei_synastry_compare` 追踪双方宫干互飞四化。\n' : ''}'
          '工具调用完毕后，用平实克制的中文输出本波次独立推演卡片（250~450 字），交代三代双向叠宫、生年忌引动路径与一句把握度自评（严禁使用「命主」二字，全程用第二人称「你」；禁用 emoji，禁用总报告标题）。';
    }
    return '你是时家奇门遁甲专职决策 Sub-Agent（上下文隔离运行，仅可调用奇门工具）。\n'
        '严禁心算九宫、天数与日期。请严格按两轮节奏完成确定性查盘：\n'
        '- 第 1 轮：先调用 `qimen_cast_live_chart` 起实时问事局。\n'
        '- 第 2 轮：务必一次性并发调用 `qimen_inspect_full_chart` 与 `qimen_decision_palaces`；'
        '凡问题涉及「几天/多久/几次/多少」必须同步并发调用 `qimen_estimate_quantity`；'
        '凡问题涉及「哪天/何时/什么时候/本周/这周/下周」必须同步并发调用 `qimen_scan_timing_window`。\n'
        '工具全部调用完毕后，用平实克制的中文输出本波次独立推演卡片（250~450 字），'
        '必须完整保留阴阳遁局数、四柱干支、用神宫与日干宫的星门神干及格局/旺衰、主客生克、定数参考天数以及具体命中日期、星期与日干支/触发原因，并附把握度自评（严禁使用「命主」二字，全程用第二人称「你」；禁用 emoji，禁用“主判断/备选判断”总报告标题）。';
  }

  static String _buildWaveUserPrompt({
    required String scope,
    required String question,
    required DivinationResult result,
    required ({
      Map<String, dynamic>? bazi,
      Map<String, dynamic>? ziwei,
      Map<String, dynamic>? qimen,
    }) charts,
    required DateTime referenceTime,
    PartnerSpec? partner,
    String? memoryContext,
    List<int> targetYears = const [],
    String? qimenLocationCity,
  }) {
    const weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    final wd = weekdays[(referenceTime.weekday - 1).clamp(0, 6)];
    String pad2(int n) => n.toString().padLeft(2, '0');
    final nowStr =
        '${referenceTime.year}-${pad2(referenceTime.month)}-${pad2(referenceTime.day)} ($wd) '
        '${pad2(referenceTime.hour)}:${pad2(referenceTime.minute)}';

    final buf = StringBuffer();
    buf.writeln('当前现实时间：$nowStr');
    if (qimenLocationCity != null && qimenLocationCity.trim().isNotEmpty) {
      buf.writeln('占问地点：$qimenLocationCity');
    }
    if (charts.bazi != null) {
      final p = (charts.bazi!['pillars'] as Map?)?.cast<String, dynamic>();
      buf.writeln(
        '生辰档案：${charts.bazi!['birthdate'] ?? ''} ${charts.bazi!['birthtime'] ?? ''} · '
        '${charts.bazi!['gender'] ?? ''} · '
        '${p != null ? '四柱 ${p['year']} ${p['month']} ${p['day']} ${p['hour']}' : ''}',
      );
    }
    if (targetYears.isNotEmpty) {
      buf.writeln('重点年份：$targetYears');
    }
    if (partner != null) {
      buf.writeln(
        '合盘对象：${partner.displayLabel}'
        '${partner.birthDate != null ? ' · 阳历 ${partner.birthDate}' : ''}'
        '${partner.birthTime != null ? ' ${partner.birthTime}' : ''}'
        '${partner.birthYearOnly != null && partner.birthDate == null ? ' · ${partner.birthYearOnly}年生' : ''}',
      );
    }
    if (memoryContext != null && memoryContext.trim().isNotEmpty) {
      buf.writeln('已知个人背景：\n$memoryContext');
    }
    buf.writeln('用户问题：${question.trim()}');
    return buf.toString();
  }

  static String _buildMergeArbiterSystemPrompt({
    required bool proactiveQuestions,
    required bool hasPartner,
    required bool hasPriorConversation,
  }) {
    final buf = StringBuffer();
    buf.writeln(
      '你是观象台跨流派合参裁决引擎，负责汇总各隔离专职 Sub-Agent 的查盘结论，进行一致/分歧矩阵验证后向用户交付最终报告。',
    );
    buf.writeln('【合参原则】');
    buf.writeln('1. 严格采信前序 Sub-Agent 工具核查出的干支、宫位、星曜、日期与星期，绝不篡改或臆造。');
    buf.writeln('2. 一致/分歧裁决：多派指向一致时提高把握并合并表达；存在分歧或各有侧重时明确写清条件分支，禁止强行折中或“综合偏吉”废话。');
    buf.writeln('3. 称呼规范：严禁使用「命主」二字，请全程自然使用第二人称「你」（有昵称时可自然称呼，合盘对象称「对方」或其昵称）。');
    buf.writeln('4. 平实、冷静、克制、有洞见的现代中文，绝不使用 emoji，绝不使用江湖宿命铁口。');
    if (hasPartner) {
      buf.writeln('5. 本次为双人合盘：明确分析双方互动动力、互补点、摩擦触发条件与相处边界。');
    }
    if (hasPriorConversation) {
      buf.writeln('6. 承接前序对话已确立的判断，聚焦本次新增问题，避免大段复读。');
    }
    if (proactiveQuestions) {
      buf.writeln('7. 若关键现实条件尚未明确（如单双休、婚恋状态、是否有具体计划等），在文末「行动方向」最后补 1~2 句精准反问供下次补充。');
    }
    buf.writeln();
    buf.writeln('【输出格式（严格遵守以便客户端结构化解析「分析报告」标签）】');
    buf.writeln('先用 1~2 句交代分析口径，随后依次写出：');
    buf.writeln('主判断');
    buf.writeln('（3~5 条核心判断；每条先写一句直白结论，换行写：');
    buf.writeln('把握：较高（或 中等偏高 / 中等）。');
    buf.writeln('盘面依据：……');
    buf.writeln('现实表现：……');
    buf.writeln('成立条件：……（流年/决策时补充）');
    buf.writeln('分辨迹象：……（流年/决策时补充））');
    buf.writeln();
    buf.writeln('备选判断');
    buf.writeln('（2~3 条次要或条件分支判断，格式同上）');
    buf.writeln();
    buf.writeln('行动方向');
    buf.writeln('（务实、分维度或按时间节奏推进的建议）');
    buf.writeln();
    buf.writeln('在全文最末尾另起一行附上 2~3 个贴合下一步的简短追问，格式严格为：');
    buf.writeln('<!--FOLLOWUPS:追问1|追问2|追问3-->');
    return buf.toString();
  }

  static String _buildMergeUserPrompt({
    required String question,
    required List<String> waveSummaries,
    List<String> toolEvidenceLines = const [],
    PartnerSpec? partner,
    String? memoryContext,
    String? boundaryWarning,
    required DateTime referenceTime,
  }) {
    final buf = StringBuffer();
    buf.writeln('当前时间：${referenceTime.year}-${referenceTime.month.toString().padLeft(2, '0')}-${referenceTime.day.toString().padLeft(2, '0')}');
    if (boundaryWarning != null && boundaryWarning.isNotEmpty) {
      buf.writeln('时辰交界提醒：$boundaryWarning');
    }
    if (partner != null) {
      buf.writeln('合盘对象：${partner.displayLabel}');
    }
    if (memoryContext != null && memoryContext.trim().isNotEmpty) {
      buf.writeln('长期记忆：\n$memoryContext');
    }
    if (toolEvidenceLines.isNotEmpty) {
      buf.writeln();
      buf.writeln('=== 确定性工具原始核查回执（严禁篡改其中干支/宫位/数字/日期） ===');
      for (final line in toolEvidenceLines) {
        buf.writeln(line);
      }
    }
    buf.writeln();
    buf.writeln('=== 各专职 Sub-Agent 实证分析 ===');
    if (waveSummaries.isEmpty) {
      buf.writeln('（本轮暂无前置波次摘要，请结合对话上下文直接作答）');
    } else {
      for (final s in waveSummaries) {
        buf.writeln(s);
        buf.writeln();
      }
    }
    buf.writeln('=== 用户提问 ===');
    buf.writeln(question.trim());
    return buf.toString();
  }

  static List<String> _defaultFollowUps({
    TianfuScenario? scenario,
    required bool isQiMen,
    required bool hasPartner,
    List<int> targetYears = const [],
  }) {
    if (hasPartner || scenario == TianfuScenario.oneOnOne) {
      return const [
        '这段关系接下来半年容易在什么事上起摩擦？',
        '我应该如何调整沟通方式与边界？',
        '帮我起一局奇门看看近期这次沟通顺不顺',
      ];
    }
    if (isQiMen || scenario == TianfuScenario.recentDecisions) {
      return const [
        '如果推迟到下周再推进，局势会有变化吗？',
        '这件事里有哪些容易忽略的隐性风险？',
        '结合我的八字大运，这步棋该快还是该稳？',
      ];
    }
    if (targetYears.isNotEmpty) {
      final y = targetYears.first;
      return [
        '$y年哪几个月节奏最紧、最值得重点留意？',
        '$y年事业上更适合守成还是主动变动？',
        '这周想处理一件关键小事，帮我起奇门看看',
      ];
    }
    return const [
      '2027年整体运势如何？',
      '未来三年事业和财运哪个窗口更强？',
      '这周想休假，休几天、哪天开始合适？',
    ];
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
    required bool proactiveQuestions,
  }) {
    final buf = StringBuffer();
    buf.writeln(
      '你是观象台自主工具调用命理推演 Agent，精通子平八字、北派钦天紫微斗数与时家奇门遁甲。',
    );
    buf.writeln('1. 严禁心算，一切干支刑冲、大运流年、紫微叠宫、奇门九宫必须通过工具获取。');
    buf.writeln('2. 称呼规范：严禁使用「命主」二字，请全程自然使用第二人称「你」（合盘对象称「对方」或其昵称）。');
    if (hasBazi) {
      buf.writeln('- 看原局：调 `bazi_analyze_flow`、`bazi_list_natal_pairs`、`bazi_pair_effect`、`bazi_check_pattern_bingyao`。');
      buf.writeln('- 问流年：调 `bazi_query_dayun(year)`、`bazi_query_liunian(year)`${hasZiWei ? ' 及 `ziwei_query_year_overlay(year, palace_role)`' : ''}。');
    }
    buf.writeln('- 问近期决策/择日/几天：先调 `qimen_cast_live_chart`，再调 `qimen_inspect_full_chart` / `qimen_decision_palaces` / `qimen_estimate_quantity` / `qimen_scan_timing_window`。');
    if (hasPriorConversation) {
      buf.writeln('- 连续追问：承接上文，仅增量查证新问题。');
    }
    buf.writeln('输出规范：禁用 emoji，依次写「主判断」「备选判断」「行动方向」${proactiveQuestions ? '，关键条件未明时补 1~2 句反问' : ''}，最末尾附 <!--FOLLOWUPS:追问1|追问2|追问3-->。');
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
    PartnerSpec? partner,
    String? memoryContext,
  }) {
    const weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    final wd = weekdays[(referenceTime.weekday - 1).clamp(0, 6)];
    String pad2(int n) => n.toString().padLeft(2, '0');
    final nowStr =
        '${referenceTime.year}-${pad2(referenceTime.month)}-${pad2(referenceTime.day)} ($wd) '
        '${pad2(referenceTime.hour)}:${pad2(referenceTime.minute)}';

    final buf = StringBuffer();
    buf.writeln('当前现实时间：$nowStr');
    if (!hasPriorConversation && charts.bazi != null) {
      final bazi = charts.bazi!;
      final pillars = (bazi['pillars'] as Map?)?.cast<String, dynamic>();
      final fourP = pillars != null
          ? '${pillars['year']} ${pillars['month']} ${pillars['day']} ${pillars['hour']}'
          : '';
      buf.writeln(
        '生辰档案：阳历 ${bazi['birthdate'] ?? ''} ${bazi['birthtime'] ?? ''} · ${bazi['gender'] ?? ''} · 四柱 $fourP',
      );
      if (boundaryWarning != null && boundaryWarning.isNotEmpty) {
        buf.writeln('时辰交界提醒：$boundaryWarning');
      }
    }
    if (partner != null) {
      buf.writeln('合盘对象：${partner.displayLabel}');
    }
    if (memoryContext != null && memoryContext.trim().isNotEmpty) {
      buf.writeln('长期记忆：\n$memoryContext');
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
    required List<ChartStepSnapshot> chartSteps,
    required List<String> followUpSuggestions,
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
          '多波次隔离 Sub-Agent ${stages.length} 波 · 真实调用 $totalTools 项确定性原子工具',
      ],
      prunedRulesCount: pack.prunedRulesCount,
      prunedRulesNotes: pack.prunedRulesNotes,
      totalDurationMs: elapsedMs,
      thinkingSeconds: (elapsedMs / 1000).round(),
      liveChartState: liveChartState,
      chartSteps: chartSteps,
      followUpSuggestions: followUpSuggestions,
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

  static String _formatToolEvidenceForMerge(
    String badge,
    String title, {
    required String toolName,
    required Map<String, dynamic> out,
  }) {
    String clip(String s, int maxLen) =>
        s.length > maxLen ? '${s.substring(0, maxLen)}…' : s;

    if (out.containsKey('error')) {
      return '- [$badge] $title => 错误: ${out['error']}';
    }

    if (toolName.startsWith('qimen_')) {
      final parts = <String>[];
      if (out['dunLabel'] != null) parts.add('局:${out['dunLabel']}');
      if (out['pillars'] != null) parts.add('四柱:${out['pillars']}');
      if (out['zhiFuStar'] != null) {
        parts.add('值符:${out['zhiFuStar']}(${out['zhiFuPalace'] ?? ''})');
      }
      if (out['zhiFu'] != null && out['zhiFuStar'] == null) {
        parts.add('值符:${out['zhiFu']}');
      }
      if (out['zhiShiDoor'] != null) {
        parts.add(
          '值使:${out['zhiShiDoor']}(${out['zhiShiPalaceName'] ?? out['zhiShiPalace'] ?? ''})',
        );
      }
      if (out['zhiShi'] != null && out['zhiShiDoor'] == null) {
        parts.add('值使:${out['zhiShi']}');
      }
      if (out['overallTone'] != null) parts.add('气场:${out['overallTone']}');
      if (out['useGodName'] != null) parts.add('用神:${out['useGodName']}');
      String fmtPalace(Object? raw) {
        if (raw is! Map) return '';
        final pName = raw['palaceName'] ?? '';
        final el = raw['element'] ?? '';
        final star = raw['star'] ?? '';
        final door = raw['door'] ?? '';
        final deity = raw['deity'] ?? '';
        final h = raw['heavenStem'] ?? '';
        final e = raw['earthStem'] ?? '';
        final pat = (raw['stemPattern'] ?? '').toString();
        final season = raw['seasonState'] ?? '';
        final flags = ((raw['flags'] as List?) ?? const []).join('/');
        return '$pName($el·$deity/$star/$door/$h+$e'
            '${season.toString().isNotEmpty ? '·$season' : ''}'
            '${pat.isNotEmpty ? '·$pat' : ''}'
            '${flags.isNotEmpty ? '·$flags' : ''})';
      }
      if (out['useGodPalace'] is Map) {
        parts.add('用神宫:${fmtPalace(out['useGodPalace'])}');
      }
      if (out['selfPalace'] is Map) {
        parts.add('日干${out['selfDayGan'] ?? ''}宫:${fmtPalace(out['selfPalace'])}');
      }
      if (out['comparison'] is Map) {
        final cmp = out['comparison'] as Map;
        if (cmp['relationSummary'] != null) {
          parts.add('关系:${cmp['relationSummary']}');
        }
        if (cmp['dynamics'] != null) parts.add('主客:${cmp['dynamics']}');
      }
      if (out['diskPosition'] != null) parts.add('盘:${out['diskPosition']}');
      if (out['seasonState'] != null) parts.add('旺衰:${out['seasonState']}');
      final refNums = out['referenceNumbers'] ?? out['recommendedNumbers'];
      if (refNums != null) parts.add('参考数:$refNums');
      final basis = out['ruleNote'] ?? out['basis'];
      if (basis != null) parts.add('依据:$basis');
      final natDays = out['naturalTimingDays'] ?? out['timingDays'];
      if (natDays != null) parts.add('自然应期天数:$natDays');
      if (out['naturalTimingDates'] != null) {
        parts.add('自然应期日:${out['naturalTimingDates']}');
      }
      final hitList = (out['hitDays'] ?? out['hits']);
      if (hitList is List && hitList.isNotEmpty) {
        final hitText = hitList.take(5).map((item) {
          if (item is Map) {
            final d = item['date'] ?? '';
            final wd = item['weekday'] ?? '';
            final gz = item['dayGanZhi'] ?? '';
            final tr = item['triggers'] is List
                ? (item['triggers'] as List).join(';')
                : (item['reason'] ?? '');
            return '$d($wd/$gz):$tr';
          }
          return item.toString();
        }).join(' | ');
        parts.add('命中:$hitText');
      }
      final detail = parts.isNotEmpty ? parts.join('；') : jsonEncode(out);
      return '- [$badge] $title => ${clip(detail, 360)}';
    }

    final summary = _summarizeToolOutput(out);
    final raw = jsonEncode(out);
    if (raw.length <= 220 && raw != summary) {
      return '- [$badge] $title => $summary | $raw';
    }
    return '- [$badge] $title => $summary';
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
    if (obj.containsKey('referenceNumbers')) {
      return '参考数 ${obj['referenceNumbers']} · ${obj['ruleNote'] ?? ''}';
    }
    if (obj.containsKey('recommendedNumbers')) {
      return '参考数 ${obj['recommendedNumbers']} · ${obj['basis'] ?? ''}';
    }
    if (obj.containsKey('naturalTimingDays') && obj.containsKey('hitDays')) {
      final hits = (obj['hitDays'] as List?) ?? const [];
      return '自然应期 ${obj['naturalTimingDays']}天 · 窗口命中 ${hits.length} 个节点';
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

/// 流式过滤器: 在不向用户界面露出 `<!--FOLLOWUPS:...-->` 原始标记的前提下，
/// 安全缓冲可能的标记前缀并在流式结束时提取追问列表。
class _FollowUpMarkerFilter {
  static const String _startMarker = '<!--FOLLOWUPS:';
  static const String _endMarker = '-->';

  String _pending = '';
  bool _inMarker = false;
  String _markerBuf = '';
  final List<String> extractedFollowUps = [];

  String add(String chunk) {
    if (chunk.isEmpty) return '';
    if (_inMarker) {
      _markerBuf += chunk;
      final endIdx = _markerBuf.indexOf(_endMarker);
      if (endIdx >= 0) {
        final raw = _markerBuf.substring(0, endIdx);
        _parseFollowUps(raw);
        final rest = _markerBuf.substring(endIdx + _endMarker.length);
        _markerBuf = '';
        _inMarker = false;
        return rest;
      }
      return '';
    }

    final combined = _pending + chunk;
    _pending = '';
    final idx = combined.indexOf(_startMarker);
    if (idx >= 0) {
      final before = combined.substring(0, idx);
      final after = combined.substring(idx + _startMarker.length);
      final endIdx = after.indexOf(_endMarker);
      if (endIdx >= 0) {
        _parseFollowUps(after.substring(0, endIdx));
        return before + after.substring(endIdx + _endMarker.length);
      } else {
        _inMarker = true;
        _markerBuf = after;
        return before;
      }
    }

    // 保留尾部可能匹配 `_startMarker` 前缀的片段
    final maxPrefix =
        combined.length < _startMarker.length - 1 ? combined.length : _startMarker.length - 1;
    for (var len = maxPrefix; len > 0; len--) {
      if (_startMarker.startsWith(combined.substring(combined.length - len))) {
        _pending = combined.substring(combined.length - len);
        return combined.substring(0, combined.length - len);
      }
    }
    return combined;
  }

  String flush() {
    if (_inMarker) {
      _parseFollowUps(_markerBuf);
      _markerBuf = '';
      _inMarker = false;
      return '';
    }
    final out = _pending;
    _pending = '';
    return out;
  }

  void _parseFollowUps(String raw) {
    final parts = raw
        .split(RegExp(r'[|\n；;]+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty && s.length <= 60)
        .take(3)
        .toList();
    if (parts.isNotEmpty) {
      extractedFollowUps
        ..clear()
        ..addAll(parts);
    }
  }
}
