// 像素级复刻极简纵线思考时间轴 (对齐实机 `Worked for 4m 4s ∨` + `Ran N chart checks ∨` + 可点击联动命盘的工具行).

import 'package:flutter/material.dart';

import '../../tianfu/models.dart';
import '../theme/tianfu_theme.dart';

class TianfuTracePanel extends StatefulWidget {
  final TianfuHarnessTrace trace;
  final Color accent;
  final bool initialExpanded;
  final bool live;
  /// 点击任意一条查盘工具行时触发，将右侧命盘滑块跳转到对应快照帧 (1-based).
  final ValueChanged<int>? onTapStep;

  const TianfuTracePanel({
    super.key,
    required this.trace,
    required this.accent,
    this.initialExpanded = false,
    this.live = false,
    this.onTapStep,
  });

  @override
  State<TianfuTracePanel> createState() => _TianfuTracePanelState();
}

class _TianfuTracePanelState extends State<TianfuTracePanel> {
  late bool _expanded = widget.initialExpanded || widget.live;
  final Map<String, bool> _toolsExpanded = {};
  final Map<String, bool> _reasonExpanded = {};

  @override
  void didUpdateWidget(covariant TianfuTracePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.live && !oldWidget.live) {
      _expanded = true;
    } else if (oldWidget.live && !widget.live && !widget.initialExpanded) {
      _expanded = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = TianfuPalette.of(context);
    final t = widget.trace;
    final dur = t.formattedThinkingDuration;
    final headerLabel = widget.live
        ? '思考中 · 已执行 ${t.totalToolCalls} 项查盘'
        : (dur.isNotEmpty
            ? '思考了 $dur · ${t.totalToolCalls} 项查盘'
            : '已完成 ${t.totalToolCalls} 项查盘');

    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 顶行极简折叠标题（无边框/无厚底）
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.live) ...[
                    SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.5,
                        color: pal.mutedForeground,
                      ),
                    ),
                    const SizedBox(width: 7),
                  ],
                  Text(
                    headerLabel,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: pal.thinkingSummary,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    _expanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 16,
                    color: pal.thinkingSummary,
                  ),
                ],
              ),
            ),
          ),
          if (_expanded)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Container(
                padding: const EdgeInsets.only(left: 14),
                decoration: BoxDecoration(
                  border: Border(
                    left: BorderSide(color: pal.thinkingLine, width: 1.1),
                  ),
                ),
                child: t.stages.isNotEmpty
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (var i = 0; i < t.stages.length; i++)
                            _buildStageBlock(pal, t.stages[i], i),
                        ],
                      )
                    : _buildLegacyCompact(pal, t),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildStageBlock(
    TianfuPalette pal,
    TianfuThinkingStage st,
    int index,
  ) {
    final tOpen = _toolsExpanded[st.stageId] ?? true;
    final rOpen = _reasonExpanded[st.stageId] ?? true;

    return Padding(
      padding: EdgeInsets.only(top: index == 0 ? 0 : 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (st.tools.isNotEmpty) ...[
            InkWell(
              onTap: () => setState(() => _toolsExpanded[st.stageId] = !tOpen),
              borderRadius: BorderRadius.circular(5),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.search_rounded,
                      size: 14,
                      color: pal.thinkingAction,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '执行了 ${st.tools.length} 项查盘',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: pal.thinkingAction,
                      ),
                    ),
                    const SizedBox(width: 3),
                    Icon(
                      tOpen
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      size: 15,
                      color: pal.thinkingSummary,
                    ),
                  ],
                ),
              ),
            ),
            if (tOpen)
              Padding(
                padding: const EdgeInsets.only(left: 18, top: 4, bottom: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final call in st.tools) _buildToolLine(pal, call),
                  ],
                ),
              ),
          ],
          if (st.analysis.isNotEmpty || st.isRunning) ...[
            InkWell(
              onTap: () => setState(() => _reasonExpanded[st.stageId] = !rOpen),
              borderRadius: BorderRadius.circular(5),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.lightbulb_outline_rounded,
                      size: 14,
                      color: pal.thinkingAction,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      st.stageTitle.isNotEmpty ? st.stageTitle : '推演分析',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: pal.thinkingAction,
                      ),
                    ),
                    const SizedBox(width: 3),
                    Icon(
                      rOpen
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      size: 15,
                      color: pal.thinkingSummary,
                    ),
                  ],
                ),
              ),
            ),
            if (rOpen)
              Padding(
                padding: const EdgeInsets.only(left: 20, top: 4, bottom: 4),
                child: st.analysis.isNotEmpty
                    ? SelectableText(
                        st.analysis,
                        style: TextStyle(
                          fontSize: 12.8,
                          height: 1.65,
                          color: pal.thinkingBody,
                        ),
                      )
                    : Text(
                        '正在调用确定性工具核查…',
                        style: TextStyle(
                          fontSize: 12,
                          color: pal.thinkingSummary,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildToolLine(TianfuPalette pal, TianfuToolCallRecord call) {
    final clickable = call.chartStepIndex != null && widget.onTapStep != null;
    final badge = call.categoryBadge.isNotEmpty ? call.categoryBadge : '查盘';
    final title = call.displayTitle.isNotEmpty ? call.displayTitle : call.toolName;

    return InkWell(
      onTap: clickable ? () => widget.onTapStep!(call.chartStepIndex!) : null,
      borderRadius: BorderRadius.circular(5),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Icon(
              Icons.drag_indicator_rounded,
              size: 13,
              color: pal.thinkingSummary,
            ),
            const SizedBox(width: 4),
            Text(
              badge,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: pal.thinkingStep,
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 12.5,
                  color: pal.thinkingBody,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (clickable)
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Icon(
                  Icons.north_east_rounded,
                  size: 11,
                  color: pal.thinkingSummary,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildLegacyCompact(TianfuPalette pal, TianfuHarnessTrace t) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '主题：${t.topic} · 置信度 ${(t.overallConfidence * 100).round()}%'
          '${t.prunedRulesCount > 0 ? ' · 已剪枝 ${t.prunedRulesCount} 条弱规则' : ''}',
          style: TextStyle(fontSize: 12.5, color: pal.thinkingBody),
        ),
        if (t.precomputedTools.isNotEmpty) ...[
          const SizedBox(height: 6),
          for (final call in t.precomputedTools.take(10))
            _buildToolLine(pal, call),
        ],
        if (t.confidenceBreakdown.isNotEmpty) ...[
          const SizedBox(height: 6),
          for (final line in t.confidenceBreakdown)
            Text(
              '• $line',
              style: TextStyle(
                fontSize: 11.5,
                color: pal.thinkingSummary,
                height: 1.5,
              ),
            ),
        ],
      ],
    );
  }
}
