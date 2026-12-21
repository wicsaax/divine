// 天府工程推演链路与模块化阶段思考面板 (可折叠, 1:1 复刻 Tianfu 语义胶囊 + 阶段推演流, 兼容历史回放).

import 'package:flutter/material.dart';

import '../../tianfu/models.dart';

class TianfuTracePanel extends StatefulWidget {
  final TianfuHarnessTrace trace;
  final Color accent;
  final bool initialExpanded;
  final bool live;

  const TianfuTracePanel({
    super.key,
    required this.trace,
    required this.accent,
    this.initialExpanded = false,
    this.live = false,
  });

  @override
  State<TianfuTracePanel> createState() => _TianfuTracePanelState();
}

class _TianfuTracePanelState extends State<TianfuTracePanel> {
  late bool _expanded = widget.initialExpanded;

  @override
  void didUpdateWidget(covariant TianfuTracePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 流式阶段从“思考中”转入“正文已开始输出”时自动折起，节省阅读视野
    if (oldWidget.live && !widget.live && _expanded && !widget.initialExpanded) {
      _expanded = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = widget.trace;
    final pct = (t.overallConfidence * 100).round();
    final confColor = t.overallConfidence >= 0.75
        ? Colors.green.shade700
        : (t.overallConfidence >= 0.55
            ? Colors.amber.shade800
            : Colors.red.shade600);

    final modeBadge = t.mode == TianfuInferenceMode.harness
        ? '深度推演'
        : '极速合参';
    final durationLabel = t.formattedThinkingDuration;
    final roundCount = t.stages.length;
    final headerText = widget.live
        ? '思考中 · 已自主调用 ${t.totalToolCalls} 项工具${roundCount > 0 ? ' (第 $roundCount 轮)' : ''}'
        : '${durationLabel.isNotEmpty ? '思考了 $durationLabel · ' : ''}'
            '${t.mode == TianfuInferenceMode.harness ? '自主调用 ${t.totalToolCalls} 项工具' : '${t.totalToolCalls} 项预计算规则'}'
            ' · 置信度 $pct%';

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.52),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: widget.accent.withValues(alpha: 0.28),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: BorderRadius.circular(8),
            child: Row(
              children: [
                if (widget.live) ...[
                  SizedBox(
                    width: 13,
                    height: 13,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.8,
                      color: widget.accent,
                    ),
                  ),
                  const SizedBox(width: 7),
                ],
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: widget.accent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    modeBadge,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: widget.accent,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    headerText,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: widget.live
                          ? theme.colorScheme.onSurfaceVariant
                          : confColor,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Icon(
                  _expanded ? Icons.expand_less : Icons.expand_more,
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: widget.live ? null : t.overallConfidence.clamp(0.0, 1.0),
              minHeight: 3.5,
              backgroundColor: theme.colorScheme.surfaceContainerHighest,
              valueColor: AlwaysStoppedAnimation<Color>(
                widget.live ? widget.accent : confColor,
              ),
            ),
          ),
          if (_expanded) ...[
            const SizedBox(height: 10),
            if (t.stages.isNotEmpty)
              ..._buildStageTimeline(theme, t)
            else
              ..._buildLegacyDetail(theme, t),
          ],
        ],
      ),
    );
  }

  /// 1:1 复刻 Tianfu Agent 的渐进阶段时间轴: 每层先展示语义工具胶囊, 紧跟本层中文推演段落.
  List<Widget> _buildStageTimeline(ThemeData theme, TianfuHarnessTrace t) {
    final widgets = <Widget>[];
    for (var i = 0; i < t.stages.length; i++) {
      final st = t.stages[i];
      if (i > 0) {
        widgets.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Divider(
            height: 1,
            color: theme.dividerColor.withValues(alpha: 0.45),
          ),
        ));
      }

      // 工具胶囊列表（展示真实工具名、调用参数、执行耗时与确定性返回摘要）
      for (final call in st.tools) {
        final argParts = <String>[];
        call.arguments.forEach((k, v) {
          if (v != null && v.toString().trim().isNotEmpty) {
            argParts.add('$k=${v.toString().trim()}');
          }
        });
        final argLine = argParts.join(', ');
        widgets.add(Container(
          margin: const EdgeInsets.only(bottom: 5),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface.withValues(alpha: 0.65),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: widget.accent.withValues(alpha: 0.18),
              width: 0.8,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: widget.accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(
                      call.categoryBadge.isNotEmpty
                          ? call.categoryBadge
                          : call.agentId,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: widget.accent,
                      ),
                    ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      call.displayTitle.isNotEmpty
                          ? call.displayTitle
                          : call.toolName,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color:
                            theme.colorScheme.onSurface.withValues(alpha: 0.9),
                      ),
                    ),
                  ),
                  Text(
                    '${call.durationMs}ms',
                    style: TextStyle(
                      fontSize: 10,
                      color: theme.colorScheme.onSurfaceVariant
                          .withValues(alpha: 0.7),
                    ),
                  ),
                ],
              ),
              if (argLine.isNotEmpty || call.resultSummary.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  '${call.toolName}${argLine.isNotEmpty ? '($argLine)' : ''}'
                  '${call.resultSummary.isNotEmpty ? ' → ${call.resultSummary}' : ''}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 10.5,
                    color: theme.colorScheme.onSurfaceVariant
                        .withValues(alpha: 0.85),
                    height: 1.38,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ],
          ),
        ));
      }

      if (st.analysis.isNotEmpty) {
        widgets.add(Padding(
          padding: const EdgeInsets.only(top: 4),
          child: SelectableText(
            st.analysis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.92),
              height: 1.6,
              fontSize: 12.5,
            ),
          ),
        ));
      } else if (st.isRunning) {
        widgets.add(Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            '正在推演「${st.stageTitle}」…',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontStyle: FontStyle.italic,
            ),
          ),
        ));
      }
    }

    // 底部汇总置信度与时辰预警
    widgets.add(const SizedBox(height: 10));
    widgets.add(Text(
      '主题: ${t.topic}'
      '${t.extractedYears.isNotEmpty ? ' · 锁定年份: ${t.extractedYears.join(', ')}' : ''}'
      ' · 共识度 ${(t.consensusScore * 100).round()}%'
      '${t.prunedRulesCount > 0 ? ' · 已剪枝 ${t.prunedRulesCount} 条弱规则' : ''}',
      style: theme.textTheme.bodySmall?.copyWith(
        fontSize: 11.5,
        color: theme.colorScheme.onSurfaceVariant,
      ),
    ));
    if (t.boundaryWarning != null && t.boundaryWarning!.isNotEmpty) {
      widgets.add(Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(
          '时辰提醒: ${t.boundaryWarning}',
          style: theme.textTheme.bodySmall?.copyWith(
            color: Colors.amber.shade800,
          ),
        ),
      ));
    }
    return widgets;
  }

  /// 模式 2 (蒸馏极速) 或历史兼容视图.
  List<Widget> _buildLegacyDetail(ThemeData theme, TianfuHarnessTrace t) {
    return [
      Text(
        '主题: ${t.topic}'
        '${t.extractedYears.isNotEmpty ? ' · 锁定年份: ${t.extractedYears.join(', ')}' : ''}'
        ' · 共识度 ${(t.consensusScore * 100).round()}%'
        '${t.prunedRulesCount > 0 ? ' · 已剪枝 ${t.prunedRulesCount} 条弱规则' : ''}',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      if (t.boundaryWarning != null && t.boundaryWarning!.isNotEmpty) ...[
        const SizedBox(height: 4),
        Text(
          '时辰提醒: ${t.boundaryWarning}',
          style: theme.textTheme.bodySmall?.copyWith(
            color: Colors.amber.shade800,
          ),
        ),
      ],
      if (t.confidenceBreakdown.isNotEmpty) ...[
        const SizedBox(height: 6),
        for (final line in t.confidenceBreakdown)
          Text(
            '• $line',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.4,
            ),
          ),
      ],
      if (t.conflictsResolved.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text(
          '跨派分歧裁决:',
          style: theme.textTheme.labelSmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: widget.accent,
          ),
        ),
        for (final c in t.conflictsResolved)
          Text(
            '• $c',
            style: theme.textTheme.bodySmall?.copyWith(height: 1.4),
          ),
      ],
      if (t.subAgentReports.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text(
          '专职 Sub-Agent 独立研判:',
          style: theme.textTheme.labelSmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: widget.accent,
          ),
        ),
        const SizedBox(height: 4),
        for (final r in t.subAgentReports)
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${r.agentLabel} · 局部置信 ${(r.confidence * 100).round()}% · 工具 ${r.toolCalls.length} 次',
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  r.summary,
                  style: theme.textTheme.bodySmall?.copyWith(height: 1.4),
                ),
              ],
            ),
          ),
      ],
      if (t.totalToolCalls > 0) ...[
        const SizedBox(height: 6),
        Text(
          '确定性原子工具调用记录:',
          style: theme.textTheme.labelSmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: widget.accent,
          ),
        ),
        const SizedBox(height: 3),
        for (final call in [
          ...t.precomputedTools,
          ...t.subAgentReports.expand((r) => r.toolCalls),
        ].take(16))
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (call.categoryBadge.isNotEmpty) ...[
                  Container(
                    margin: const EdgeInsets.only(top: 1, right: 6),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: widget.accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      call.categoryBadge,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: widget.accent,
                      ),
                    ),
                  ),
                ],
                Expanded(
                  child: Text(
                    call.displayTitle.isNotEmpty
                        ? '${call.displayTitle} → ${call.resultSummary}'
                        : '▸ [${call.agentId}] ${call.toolName} → ${call.resultSummary}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 11.5,
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    ];
  }
}
