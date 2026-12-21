// 像素级复刻实时动态三合一命盘与报告工作台（紫微斗数 | 八字奇门 | 分析报告）
// + 底部 Step X/N 回放滑块条 + 输入框上方缩略盘条 TianfuMiniChartStrip.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../tianfu/models.dart';
import '../theme/tianfu_theme.dart';
import 'bazi_widget.dart';
import 'qimen_chart_widget.dart';
import 'ziwei_chart_widget.dart';

class TianfuTriChartWidget extends StatefulWidget {
  final Map<String, dynamic> extras;
  final Color accent;
  final TianfuLiveChartState? liveState;
  final List<TianfuReportEntry> reportEntries;
  final List<ChartStepSnapshot> steps;
  final int activeStepIndex; // 0-based index into steps
  final ValueChanged<int>? onStepChanged;
  final bool autoFollowChart;
  final bool isModalSheet;
  final VoidCallback? onClose;
  final int? initialTab;
  final ValueChanged<int?>? onSelectYear;
  final VoidCallback? onCastRealtimeQiMen;

  const TianfuTriChartWidget({
    super.key,
    required this.extras,
    required this.accent,
    this.liveState,
    this.reportEntries = const [],
    this.steps = const [],
    this.activeStepIndex = 0,
    this.onStepChanged,
    this.autoFollowChart = true,
    this.isModalSheet = false,
    this.onClose,
    this.initialTab,
    this.onSelectYear,
    this.onCastRealtimeQiMen,
  });

  @override
  State<TianfuTriChartWidget> createState() => _TianfuTriChartWidgetState();
}

class _TianfuTriChartWidgetState extends State<TianfuTriChartWidget> {
  // 0 = 紫微斗数, 1 = 八字奇门, 2 = 分析报告
  late int _tabIndex;

  @override
  void initState() {
    super.initState();
    _tabIndex = widget.initialTab ?? _defaultTabForState(_effectiveLiveState);
  }

  @override
  void didUpdateWidget(covariant TianfuTriChartWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialTab != null && widget.initialTab != oldWidget.initialTab) {
      _tabIndex = widget.initialTab!;
    } else if (widget.autoFollowChart &&
        widget.activeStepIndex != oldWidget.activeStepIndex &&
        widget.steps.isNotEmpty) {
      final safeIdx = widget.activeStepIndex.clamp(0, widget.steps.length - 1);
      final pref = widget.steps[safeIdx].liveState.preferredTab;
      _tabIndex = _tabFromPref(pref);
    }
  }

  ChartStepSnapshot? get _currentStep {
    if (widget.steps.isEmpty) return null;
    final idx = widget.activeStepIndex.clamp(0, widget.steps.length - 1);
    return widget.steps[idx];
  }

  TianfuLiveChartState? get _effectiveLiveState =>
      _currentStep?.liveState ?? widget.liveState;

  int _tabFromPref(String pref) {
    if (pref == 'ziwei' && _ziweiData != null) return 0;
    if (pref == 'report') return 2;
    return 1;
  }

  int _defaultTabForState(TianfuLiveChartState? st) {
    final pref = st?.preferredTab;
    if (pref == 'ziwei' && _ziweiData != null) return 0;
    if (pref == 'report' && widget.reportEntries.isNotEmpty) return 2;
    if (_baziData != null || _activeQiMenData != null) return 1;
    if (_ziweiData != null) return 0;
    return 1;
  }

  Map<String, dynamic>? get _baziData {
    final nested = (widget.extras['bazi'] as Map?)?.cast<String, dynamic>();
    if (nested != null) return nested;
    if (widget.extras.containsKey('pillars') &&
        widget.extras.containsKey('dayMaster')) {
      return widget.extras;
    }
    return null;
  }

  Map<String, dynamic>? get _ziweiData {
    final nested = (widget.extras['ziwei'] as Map?)?.cast<String, dynamic>();
    if (nested != null) return nested;
    if (widget.extras.containsKey('palaces') &&
        widget.extras.containsKey('mingPalace')) {
      return widget.extras;
    }
    return null;
  }

  Map<String, dynamic>? get _activeQiMenData {
    final st = _effectiveLiveState;
    if (st?.liveQiMenChart != null) return st!.liveQiMenChart;
    final nested = (widget.extras['qimen'] as Map?)?.cast<String, dynamic>();
    if (nested != null) return nested;
    if (widget.extras.containsKey('dunLabel') &&
        widget.extras.containsKey('palaces')) {
      return widget.extras;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final pal = TianfuPalette.of(context);
    final bazi = _baziData;
    final ziwei = _ziweiData;
    final qimen = _activeQiMenData;
    final boundaryWarn = (widget.extras['boundaryWarning'] as String?) ?? '';
    final live = _effectiveLiveState;
    final step = _currentStep;

    final tabDefs = <(int, IconData, String)>[
      (0, Icons.track_changes_outlined, '紫微斗数'),
      (1, Icons.view_headline_rounded, '八字奇门'),
      (2, Icons.analytics_outlined, '分析报告'),
    ];

    final middleScroll = SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (boundaryWarn.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 7,
              ),
              decoration: BoxDecoration(
                color: pal.brandAmber.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: pal.brandAmber.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.schedule_outlined,
                    size: 15,
                    color: pal.brandAmber,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      boundaryWarn,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: pal.foreground,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (_tabIndex == 0) _buildZiWeiTab(pal, ziwei, bazi, live),
          if (_tabIndex == 1) _buildBaziQiMenTab(pal, bazi, qimen, live),
          if (_tabIndex == 2) _buildReportTab(pal, widget.reportEntries),
          if (_tabIndex != 2 &&
              ((widget.onSelectYear != null && bazi != null) ||
                  widget.onCastRealtimeQiMen != null)) ...[
            const SizedBox(height: 10),
            _buildCompactQuickBar(pal, bazi != null, live),
          ],
        ],
      ),
    );

    final headerBar = Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: pal.borderSubtle, width: 0.8),
        ),
      ),
      child: Row(
        children: [
          for (var i = 0; i < tabDefs.length; i++) ...[
            if (i > 0)
              Container(
                width: 1,
                height: 16,
                color: pal.border,
              ),
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => setState(() => _tabIndex = tabDefs[i].$1),
                child: Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        tabDefs[i].$2,
                        size: 15,
                        color: _tabIndex == tabDefs[i].$1
                            ? pal.foreground
                            : pal.mutedForeground,
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          tabDefs[i].$3,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: _tabIndex == tabDefs[i].$1
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: _tabIndex == tabDefs[i].$1
                                ? pal.foreground
                                : pal.mutedForeground,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (tabDefs[i].$1 == 2 &&
                          widget.reportEntries.isNotEmpty) ...[
                        const SizedBox(width: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 0.5,
                          ),
                          decoration: BoxDecoration(
                            color: pal.brandAmber.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '${widget.reportEntries.length}',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: pal.brandAmber,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
          if (widget.onClose != null)
            IconButton(
              tooltip: '关闭',
              visualDensity: VisualDensity.compact,
              onPressed: widget.onClose,
              icon: Icon(Icons.close, size: 18, color: pal.mutedForeground),
            ),
        ],
      ),
    );

    final footerBar = widget.steps.isNotEmpty
        ? _buildStepBar(pal, step!)
        : (live != null && live.badgeLabel.isNotEmpty
            ? _buildFallbackStepBar(pal, live)
            : null);

    final cardContent = LayoutBuilder(
      builder: (_, constraints) {
        final bounded = constraints.hasBoundedHeight;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: bounded ? MainAxisSize.max : MainAxisSize.min,
          children: [
            headerBar,
            if (bounded) Expanded(child: middleScroll) else middleScroll,
            if (footerBar != null) footerBar,
          ],
        );
      },
    );

    if (widget.isModalSheet) {
      return Container(
        decoration: BoxDecoration(
          color: pal.drawerContent,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
        ),
        child: cardContent,
      );
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(0, 12, 12, 12),
      decoration: BoxDecoration(
        color: pal.drawerContent,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: pal.border, width: 0.9),
      ),
      clipBehavior: Clip.antiAlias,
      child: cardContent,
    );
  }

  Widget _buildCompactQuickBar(
    TianfuPalette pal,
    bool hasBazi,
    TianfuLiveChartState? live,
  ) {
    final nowYear = DateTime.now().year;
    final years = <int>[for (int y = nowYear - 1; y <= nowYear + 3; y++) y];
    if (live?.activeYear != null && !years.contains(live!.activeYear!)) {
      years.add(live.activeYear!);
      years.sort();
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          if (widget.onSelectYear != null && hasBazi) ...[
            _chipBtn(
              pal,
              '原局',
              selected: live?.activeYear == null,
              onTap: () => widget.onSelectYear!(null),
            ),
            const SizedBox(width: 5),
            for (final y in years) ...[
              _chipBtn(
                pal,
                '$y',
                selected: live?.activeYear == y,
                onTap: () => widget.onSelectYear!(y),
              ),
              const SizedBox(width: 5),
            ],
          ],
          if (widget.onCastRealtimeQiMen != null)
            _chipBtn(
              pal,
              '即时奇门',
              icon: Icons.bolt_rounded,
              selected: live?.liveQiMenChart != null,
              onTap: widget.onCastRealtimeQiMen!,
            ),
        ],
      ),
    );
  }

  Widget _chipBtn(
    TianfuPalette pal,
    String label, {
    IconData? icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
        decoration: BoxDecoration(
          color: selected ? pal.chipSelectedBg : pal.hover,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected
                ? pal.foreground.withValues(alpha: 0.35)
                : pal.borderSubtle,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 12, color: selected ? pal.brandAmber : pal.mutedForeground),
              const SizedBox(width: 2.5),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? pal.foreground : pal.mutedForeground,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStepBar(TianfuPalette pal, ChartStepSnapshot step) {
    final total = widget.steps.length;
    final idx = widget.activeStepIndex.clamp(0, total - 1);
    final canPrev = idx > 0;
    final canNext = idx < total - 1;

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      decoration: BoxDecoration(
        color: pal.screen.withValues(alpha: 0.65),
        border: Border(
          top: BorderSide(color: pal.borderSubtle, width: 0.8),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _stepArrowBtn(
                pal,
                Icons.chevron_left_rounded,
                enabled: canPrev,
                onTap: () => widget.onStepChanged?.call(idx - 1),
              ),
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 4,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                    overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                    activeTrackColor: pal.mutedForeground,
                    inactiveTrackColor: pal.border,
                    thumbColor: pal.foreground,
                  ),
                  child: Slider(
                    value: total <= 1 ? 1.0 : idx.toDouble(),
                    min: 0,
                    max: total <= 1 ? 1.0 : (total - 1).toDouble(),
                    onChanged: total <= 1
                        ? null
                        : (v) => widget.onStepChanged?.call(v.round()),
                  ),
                ),
              ),
              _stepArrowBtn(
                pal,
                Icons.chevron_right_rounded,
                enabled: canNext,
                onTap: () => widget.onStepChanged?.call(idx + 1),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            'Step ${idx + 1}/$total · ${step.categoryTag}',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: pal.foreground,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            step.title,
            style: TextStyle(
              fontSize: 11,
              color: pal.mutedForeground,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildFallbackStepBar(TianfuPalette pal, TianfuLiveChartState live) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      decoration: BoxDecoration(
        color: pal.screen.withValues(alpha: 0.65),
        border: Border(top: BorderSide(color: pal.borderSubtle, width: 0.8)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Step 1/1 · ${live.preferredTab == 'ziwei' ? 'Ziwei' : 'BaZi Qimen'}',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: pal.foreground,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            live.badgeLabel.isNotEmpty ? live.badgeLabel : '命盘初始化完成',
            style: TextStyle(fontSize: 11, color: pal.mutedForeground),
          ),
        ],
      ),
    );
  }

  Widget _stepArrowBtn(
    TianfuPalette pal,
    IconData icon, {
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: pal.surface,
          border: Border.all(color: pal.border),
        ),
        child: Icon(
          icon,
          size: 16,
          color: enabled ? pal.foreground : pal.placeholder,
        ),
      ),
    );
  }

  Widget _buildZiWeiTab(
    TianfuPalette pal,
    Map<String, dynamic>? ziwei,
    Map<String, dynamic>? bazi,
    TianfuLiveChartState? live,
  ) {
    if (ziwei == null) {
      return _emptyHint(
        pal,
        Icons.schedule_outlined,
        '未填写出生时辰，暂未排紫微命盘',
        '补充出生时辰后即可查看十二宫星曜、生年/离心/向心四化及大限流年叠宫。',
      );
    }
    final palaces = ((ziwei['palaces'] as List?) ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final gender = (ziwei['gender'] as String?) ?? '';
    final bureau = (ziwei['bureau'] as String?) ?? '';
    final birthdate = (ziwei['birthdate'] as String?) ?? '';
    final birthtime = (ziwei['birthtime'] as String?) ?? '';
    final lunarDate = (ziwei['lunarDate'] as String?) ?? '';
    final pillars = (bazi?['pillars'] as Map?)?.cast<String, dynamic>();
    final fourPillars = pillars != null
        ? '${pillars['year']} ${pillars['month']} ${pillars['day']} ${pillars['hour']}'
        : (ziwei['baziYearGanZhi'] as String? ??
            ziwei['yearGanZhi'] as String? ??
            '');

    final centerBuf = StringBuffer();
    if (gender.isNotEmpty) centerBuf.writeln('性别：$gender');
    centerBuf.writeln('五行局：$bureau');
    if (birthdate.isNotEmpty) centerBuf.writeln('阳历：$birthdate');
    if (lunarDate.isNotEmpty) centerBuf.writeln('农历：$lunarDate');
    if (birthtime.isNotEmpty) centerBuf.writeln('时辰：$birthtime');
    if (fourPillars.isNotEmpty) centerBuf.write('四柱：$fourPillars');

    final liveFocus = (live?.activeYear != null)
        ? '${live!.activeYear} ${live.activeLiuNianGz ?? ''}'
            '${live.activeZiWeiQueriedRole != null ? ' · ${live.activeZiWeiQueriedRole}' : ''}'
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ZiWeiChartWidget(
          palaces: palaces,
          centerInfo: centerBuf.toString().trim(),
          accent: pal.brandAmber,
          activeDaXianZhi: live?.activeZiWeiDaXianZhi,
          activeLiuNianZhi: live?.activeZiWeiLiuNianZhi,
          liveFocusLabel: liveFocus,
          highlightPalaceZhis: live?.activeZiWeiHighlightZhis ?? const [],
        ),
        const SizedBox(height: 6),
        Text(
          'A禄 B权 C科 D忌 · 外箭头=离心自化 · 跨宫=向心 · 金=流年宫 · 白=大限宫',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 10, color: pal.mutedForeground),
        ),
      ],
    );
  }

  Widget _buildBaziQiMenTab(
    TianfuPalette pal,
    Map<String, dynamic>? bazi,
    Map<String, dynamic>? qimen,
    TianfuLiveChartState? live,
  ) {
    if (bazi == null && qimen == null) {
      return _emptyHint(
        pal,
        Icons.grid_view_outlined,
        '暂无八字与奇门盘面',
        '选择档案或发起即时奇门问事后，这里会随推演步骤动态联动。',
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (bazi != null) ...[
          BaziDynamicTable(bazi: bazi, liveState: live),
          if (qimen != null) const SizedBox(height: 14),
        ],
        if (qimen != null)
          QiMenChartWidget(
            chart: qimen,
            accent: pal.brandAmber,
            highlightSelfPalace: live?.qimenSelfPalace,
            highlightUseGodPalace: live?.qimenUseGodPalace,
            useGodLabel: live?.qimenUseGodName,
            isLiveQuery: live?.liveQiMenChart != null,
          ),
      ],
    );
  }

  Widget _buildReportTab(
    TianfuPalette pal,
    List<TianfuReportEntry> entries,
  ) {
    if (entries.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 110, horizontal: 20),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.menu_book_outlined,
              size: 40,
              color: pal.mutedForeground.withValues(alpha: 0.65),
            ),
            const SizedBox(height: 12),
            Text(
              '暂无分析报告',
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w500,
                color: pal.foreground,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              '本轮推演生成的结构化判断与行动方向会沉淀在此处。',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: pal.mutedForeground,
                height: 1.5,
              ),
            ),
          ],
        ),
      );
    }

    final reversed = entries.reversed.toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < reversed.length; i++) ...[
          if (i > 0) const SizedBox(height: 12),
          _reportSectionCard(pal, reversed[i], isLatest: i == 0),
        ],
      ],
    );
  }

  Widget _reportSectionCard(
    TianfuPalette pal,
    TianfuReportEntry entry, {
    required bool isLatest,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: pal.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isLatest ? pal.brandAmber.withValues(alpha: 0.5) : pal.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: pal.hover,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  entry.turnLabel,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: pal.brandAmber,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  entry.question.isNotEmpty ? entry.question : '全景命局解读',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: pal.mutedForeground,
                    fontWeight: FontWeight.w500,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                tooltip: '复制报告',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.copy_rounded,
                  size: 14,
                  color: pal.mutedForeground,
                ),
                onPressed: () {
                  final buf = StringBuffer();
                  buf.writeln(entry.question);
                  for (final j in entry.mainJudgments) {
                    buf.writeln('- ${j.headline}（把握:${j.confidence}）');
                    if (j.basis.isNotEmpty) buf.writeln('  依据：${j.basis}');
                  }
                  for (final a in entry.actionDirections) {
                    buf.writeln('• $a');
                  }
                  Clipboard.setData(ClipboardData(text: buf.toString()));
                },
              ),
            ],
          ),
          if (entry.mainJudgments.isNotEmpty) ...[
            const SizedBox(height: 8),
            _sectionHeader(pal, '主判断', pal.brandAmber),
            const SizedBox(height: 6),
            for (final j in entry.mainJudgments) _judgmentCard(pal, j),
          ],
          if (entry.altJudgments.isNotEmpty) ...[
            const SizedBox(height: 8),
            _sectionHeader(pal, '备选判断', pal.mutedForeground),
            const SizedBox(height: 6),
            for (final j in entry.altJudgments)
              _judgmentCard(pal, j, muted: true),
          ],
          if (entry.actionDirections.isNotEmpty) ...[
            const SizedBox(height: 8),
            _sectionHeader(pal, '行动方向', pal.wood),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: pal.hover,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final act in entry.actionDirections)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '• ',
                            style: TextStyle(
                              color: pal.foreground,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Expanded(
                            child: Text(
                              act,
                              style: TextStyle(
                                fontSize: 12,
                                color: pal.foreground.withValues(alpha: 0.9),
                                height: 1.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _sectionHeader(TianfuPalette pal, String title, Color color) {
    return Row(
      children: [
        Container(
          width: 3,
          height: 12,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          title,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ],
    );
  }

  Widget _judgmentCard(
    TianfuPalette pal,
    TianfuJudgmentItem item, {
    bool muted = false,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 7),
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: muted ? pal.screen : pal.hover,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: pal.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  item.headline,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: pal.foreground,
                    height: 1.45,
                  ),
                ),
              ),
              if (item.confidence.isNotEmpty) ...[
                const SizedBox(width: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                  decoration: BoxDecoration(
                    color: pal.surface,
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: pal.border),
                  ),
                  child: Text(
                    item.confidence,
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w600,
                      color: pal.brandAmber,
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (item.basis.isNotEmpty) _metaLine(pal, '盘面依据', item.basis),
          if (item.manifestation.isNotEmpty)
            _metaLine(pal, '现实表现', item.manifestation),
          if (item.condition.isNotEmpty)
            _metaLine(pal, '成立条件', item.condition),
          if (item.distinction.isNotEmpty)
            _metaLine(pal, '分辨迹象', item.distinction),
        ],
      ),
    );
  }

  Widget _metaLine(TianfuPalette pal, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: RichText(
        text: TextSpan(
          style: TextStyle(
            fontSize: 11,
            height: 1.5,
            color: pal.mutedForeground,
          ),
          children: [
            TextSpan(
              text: '$label：',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: pal.foreground.withValues(alpha: 0.85),
              ),
            ),
            TextSpan(text: value),
          ],
        ),
      ),
    );
  }

  Widget _emptyHint(
    TianfuPalette pal,
    IconData icon,
    String title,
    String subtitle,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 16),
      child: Column(
        children: [
          Icon(icon, size: 30, color: pal.mutedForeground),
          const SizedBox(height: 10),
          Text(
            title,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
              color: pal.foreground,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11.5,
              color: pal.mutedForeground,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}

/// 像素级复刻贴合在输入框正上方的缩略命盘条（一点即展开右侧抽屉 / 移动端全屏盘面）.
class TianfuMiniChartStrip extends StatelessWidget {
  final String label;
  final int stepCount;
  final VoidCallback onTap;

  const TianfuMiniChartStrip({
    super.key,
    required this.label,
    this.stepCount = 0,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final pal = TianfuPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: InkWell(
        onTap: onTap,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 5, 12, 5),
          decoration: BoxDecoration(
            color: pal.hover.withValues(alpha: 0.72),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
            border: Border(
              top: BorderSide(color: pal.border, width: 0.7),
              left: BorderSide(color: pal.border, width: 0.7),
              right: BorderSide(color: pal.border, width: 0.7),
            ),
          ),
          child: Row(
            children: [
              // 迷你盘缩略网格
              Container(
                width: 48,
                height: 28,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: pal.drawerContent,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: pal.border, width: 0.7),
                ),
                child: CustomPaint(
                  painter: _MiniChartThumbPainter(pal),
                ),
              ),
              const SizedBox(width: 9),
              Icon(
                stepCount > 1
                    ? Icons.view_headline_rounded
                    : Icons.track_changes_outlined,
                size: 13.5,
                color: pal.mutedForeground,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    color: pal.mutedForeground,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (stepCount > 1)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: pal.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: pal.border),
                  ),
                  child: Text(
                    '$stepCount',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: pal.mutedForeground,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniChartThumbPainter extends CustomPainter {
  final TianfuPalette pal;
  _MiniChartThumbPainter(this.pal);

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = pal.border
      ..strokeWidth = 0.6;
    for (var i = 1; i < 4; i++) {
      final x = size.width * i / 4;
      final y = size.height * i / 4;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
    // 中心彩点模拟紫微/八字星盘
    canvas.drawCircle(
      Offset(size.width * 0.25, size.height * 0.25),
      1.6,
      Paint()..color = pal.ziweiMainStar,
    );
    canvas.drawCircle(
      Offset(size.width * 0.75, size.height * 0.25),
      1.6,
      Paint()..color = pal.ziweiLucunStar,
    );
    canvas.drawCircle(
      Offset(size.width * 0.25, size.height * 0.75),
      1.6,
      Paint()..color = pal.metal,
    );
    canvas.drawCircle(
      Offset(size.width * 0.75, size.height * 0.75),
      1.6,
      Paint()..color = pal.brandAmber,
    );
    canvas.drawLine(
      Offset(size.width * 0.28, size.height * 0.28),
      Offset(size.width * 0.72, size.height * 0.72),
      Paint()
        ..color = pal.mutedForeground.withValues(alpha: 0.6)
        ..strokeWidth = 0.6,
    );
  }

  @override
  bool shouldRepaint(covariant _MiniChartThumbPainter oldDelegate) => false;
}
