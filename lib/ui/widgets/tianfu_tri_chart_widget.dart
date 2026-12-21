// 天府实时动态三合一命盘与报告工作台 (1:1 复刻截图: 紫微斗数 | 八字奇门 | 分析报告).
//
// 随多轮对话实时联动变动:
//   - Turn 1 原局: 展示标准四柱 + 本命紫微钦天盘 (A/B/C/D 徽标 + 离心/向心箭头) + 终身奇门盘
//   - Turn 2 追问某流年(如 2027): 八字表左侧动态增列「流年」「大运」列, 紫微盘实时切换大限/流年高亮
//   - Turn 3 近期决策(如本周休假): 下方奇门盘实时切换为当前起局的「实时问事奇门盘」并高亮日干/用神宫
//   - 「分析报告」Tab 实时汇总每轮正文提取的「主判断 / 备选判断 / 行动方向」卡片.

import 'package:flutter/material.dart';

import '../../tianfu/models.dart';
import 'bazi_widget.dart';
import 'qimen_chart_widget.dart';
import 'ziwei_chart_widget.dart';

class TianfuTriChartWidget extends StatefulWidget {
  final Map<String, dynamic> extras;
  final Color accent;
  final TianfuLiveChartState? liveState;
  final List<TianfuReportEntry> reportEntries;
  final bool isModalSheet;
  final VoidCallback? onClose;
  final int? initialTab;
  /// 可选：允许用户在命盘工作台内直接切换原局 / 指定流年（null 表示回到原局）。
  final ValueChanged<int?>? onSelectYear;
  /// 可选：允许用户一键以当前时间重起实时奇门盘。
  final VoidCallback? onCastRealtimeQiMen;

  const TianfuTriChartWidget({
    super.key,
    required this.extras,
    required this.accent,
    this.liveState,
    this.reportEntries = const [],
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
    _tabIndex = widget.initialTab ?? _defaultTabForState();
  }

  @override
  void didUpdateWidget(covariant TianfuTriChartWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialTab != null && widget.initialTab != oldWidget.initialTab) {
      _tabIndex = widget.initialTab!;
    }
  }

  int _defaultTabForState() {
    final pref = widget.liveState?.preferredTab;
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
    if (widget.liveState?.liveQiMenChart != null) {
      return widget.liveState!.liveQiMenChart;
    }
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
    final theme = Theme.of(context);
    final bazi = _baziData;
    final ziwei = _ziweiData;
    final qimen = _activeQiMenData;
    final boundaryWarn = (widget.extras['boundaryWarning'] as String?) ?? '';
    final live = widget.liveState;

    final tabDefs = <(int, IconData, String)>[
      (0, Icons.auto_awesome_mosaic_outlined, '紫微斗数'),
      (1, Icons.view_week_outlined, '八字奇门'),
      (2, Icons.analytics_outlined, '分析报告'),
    ];

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 顶部三 Tab 导航栏 (1:1 对齐截图: 紫微斗数 | 八字奇门 | 分析报告  ×)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: theme.dividerColor.withValues(alpha: 0.5),
              ),
            ),
          ),
          child: Row(
            children: [
              for (final t in tabDefs)
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => setState(() => _tabIndex = t.$1),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: 8,
                        horizontal: 4,
                      ),
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            color: _tabIndex == t.$1
                                ? theme.colorScheme.onSurface
                                : Colors.transparent,
                            width: 2,
                          ),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            t.$2,
                            size: 16,
                            color: _tabIndex == t.$1
                                ? theme.colorScheme.onSurface
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              t.$3,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: _tabIndex == t.$1
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: _tabIndex == t.$1
                                    ? theme.colorScheme.onSurface
                                    : theme.colorScheme.onSurfaceVariant,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (t.$1 == 2 && widget.reportEntries.isNotEmpty) ...[
                            const SizedBox(width: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: widget.accent.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                '${widget.reportEntries.length}',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: widget.accent,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              if (widget.isModalSheet && widget.onClose != null)
                IconButton(
                  tooltip: '关闭',
                  visualDensity: VisualDensity.compact,
                  onPressed: widget.onClose,
                  icon: const Icon(Icons.close, size: 20),
                ),
            ],
          ),
        ),
        // 实时状态动态同步条 + 交互式流年/即时奇门快捷栏
        if ((live != null && live.badgeLabel.isNotEmpty) ||
            widget.onSelectYear != null ||
            widget.onCastRealtimeQiMen != null)
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (live != null && live.badgeLabel.isNotEmpty)
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _liveStatusPill(theme, live),
                      if (live.activeYear != null &&
                          live.activeLiuNianGz != null)
                        _miniInfoChip(
                          theme,
                          '流年 ${live.activeYear} ${live.activeLiuNianGz}'
                          '${live.activeDaYunGz != null ? ' · 大运 ${live.activeDaYunGz}' : ''}',
                          const Color(0xFFB45309),
                        ),
                      if (live.liveQiMenChart != null)
                        _miniInfoChip(
                          theme,
                          '奇门实时盘 (${live.liveQiMenChart!['dunLabel'] ?? ''})',
                          const Color(0xFF1F6E66),
                        ),
                    ],
                  ),
                if ((widget.onSelectYear != null && bazi != null) ||
                    widget.onCastRealtimeQiMen != null) ...[
                  const SizedBox(height: 6),
                  _buildInteractiveToolbar(theme, bazi != null, live),
                ],
              ],
            ),
          ),
        if (boundaryWarn.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: Colors.amber.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: Colors.amber.shade700.withValues(alpha: 0.4),
              ),
            ),
            child: Row(
              children: [
                Icon(Icons.schedule_outlined,
                    size: 16, color: Colors.amber.shade800),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    boundaryWarn,
                    style: theme.textTheme.bodySmall?.copyWith(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 10),
        if (_tabIndex == 0) _buildZiWeiTab(theme, ziwei, bazi, live),
        if (_tabIndex == 1) _buildBaziQiMenTab(theme, bazi, qimen, live),
        if (_tabIndex == 2) _buildReportTab(theme, widget.reportEntries),
      ],
    );

    if (widget.isModalSheet) {
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
        child: body,
      );
    }
    return body;
  }

  Widget _buildInteractiveToolbar(
    ThemeData theme,
    bool hasBazi,
    TianfuLiveChartState? live,
  ) {
    final nowYear = DateTime.now().year;
    final years = <int>[
      for (int y = nowYear - 1; y <= nowYear + 4; y++) y,
    ];
    if (live?.activeYear != null && !years.contains(live!.activeYear!)) {
      years.add(live.activeYear!);
      years.sort();
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          if (widget.onSelectYear != null && hasBazi) ...[
            _toolbarChip(
              theme,
              label: '原局',
              selected: live?.activeYear == null,
              color: widget.accent,
              onTap: () => widget.onSelectYear!(null),
            ),
            const SizedBox(width: 5),
            for (final y in years) ...[
              _toolbarChip(
                theme,
                label: '$y',
                selected: live?.activeYear == y,
                color: const Color(0xFFB45309),
                onTap: () => widget.onSelectYear!(y),
              ),
              const SizedBox(width: 5),
            ],
          ],
          if (widget.onCastRealtimeQiMen != null)
            _toolbarChip(
              theme,
              label: '即时起奇门',
              icon: Icons.bolt_rounded,
              selected: live?.liveQiMenChart != null,
              color: const Color(0xFF1F6E66),
              onTap: widget.onCastRealtimeQiMen!,
            ),
        ],
      ),
    );
  }

  Widget _toolbarChip(
    ThemeData theme, {
    required String label,
    IconData? icon,
    required bool selected,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: selected
              ? color.withValues(alpha: 0.16)
              : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected
                ? color.withValues(alpha: 0.55)
                : theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 13, color: selected ? color : theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 3),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? color : theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _liveStatusPill(ThemeData theme, TianfuLiveChartState live) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: widget.accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.green.shade600,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            '实时联动 · ${live.badgeLabel}',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: widget.accent,
            ),
          ),
        ],
      ),
    );
  }

  Widget _miniInfoChip(ThemeData theme, String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }

  Widget _buildZiWeiTab(
    ThemeData theme,
    Map<String, dynamic>? ziwei,
    Map<String, dynamic>? bazi,
    TianfuLiveChartState? live,
  ) {
    if (ziwei == null) {
      return _emptyHint(
        theme,
        Icons.schedule_outlined,
        '未填写出生时辰，暂未排紫微命盘',
        '补充准确出生时辰后即可解锁北派钦天四化十二宫与大限/流年实时叠宫。',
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
        : (ziwei['baziYearGanZhi'] as String? ?? ziwei['yearGanZhi'] as String? ?? '');

    final centerBuf = StringBuffer();
    if (gender.isNotEmpty) centerBuf.writeln('性别：$gender');
    centerBuf.writeln('五行局：$bureau');
    if (birthdate.isNotEmpty) centerBuf.writeln('阳历：$birthdate');
    if (lunarDate.isNotEmpty) centerBuf.writeln('农历：$lunarDate');
    if (birthtime.isNotEmpty) centerBuf.writeln('时辰：$birthtime');
    if (fourPillars.isNotEmpty) centerBuf.write('四柱：$fourPillars');

    final liveFocus = (live?.activeYear != null)
        ? '${live!.activeYear} ${live.activeLiuNianGz ?? ''}流年'
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ZiWeiChartWidget(
          palaces: palaces,
          centerInfo: centerBuf.toString().trim(),
          accent: const Color(0xFF5C2E91),
          activeDaXianZhi: live?.activeZiWeiDaXianZhi,
          activeLiuNianZhi: live?.activeZiWeiLiuNianZhi,
          liveFocusLabel: liveFocus,
        ),
        const SizedBox(height: 6),
        Text(
          'A=生年禄 · B=生年权 · C=生年科 · D=生年忌 · 外指箭头=离心自化 · 跨中宫箭头=向心四化 · 橙=大限 · 绿=流年',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            fontSize: 10.5,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _buildBaziQiMenTab(
    ThemeData theme,
    Map<String, dynamic>? bazi,
    Map<String, dynamic>? qimen,
    TianfuLiveChartState? live,
  ) {
    if (bazi == null && qimen == null) {
      return _emptyHint(
        theme,
        Icons.grid_view_outlined,
        '暂无八字与奇门盘面',
        '开始排盘后这里会随对话动态更新四柱、流年大运列与实时奇门九宫。',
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
            accent: const Color(0xFF1F6E66),
            highlightSelfPalace: live?.qimenSelfPalace,
            highlightUseGodPalace: live?.qimenUseGodPalace,
            useGodLabel: live?.qimenUseGodName,
            isLiveQuery: live?.liveQiMenChart != null,
          ),
      ],
    );
  }

  Widget _buildReportTab(
    ThemeData theme,
    List<TianfuReportEntry> entries,
  ) {
    if (entries.isEmpty) {
      return _emptyHint(
        theme,
        Icons.analytics_outlined,
        '尚无分析报告',
        '发起解读或追问后，这里会自动沉淀每轮的「主判断 / 备选判断 / 行动方向」结构化卡片。',
      );
    }

    // 最新轮次优先展示，方便用户实时对照刚刚完成的判断
    final reversed = entries.reversed.toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < reversed.length; i++) ...[
          if (i > 0) const SizedBox(height: 14),
          _reportSectionCard(theme, reversed[i], isLatest: i == 0),
        ],
      ],
    );
  }

  Widget _reportSectionCard(
    ThemeData theme,
    TianfuReportEntry entry, {
    required bool isLatest,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isLatest
              ? widget.accent.withValues(alpha: 0.45)
              : theme.colorScheme.outlineVariant.withValues(alpha: 0.6),
          width: isLatest ? 1.3 : 0.9,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: widget.accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  entry.turnLabel,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: widget.accent,
                  ),
                ),
              ),
              if (isLatest) ...[
                const SizedBox(width: 6),
                Text(
                  '最新',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.green.shade700,
                  ),
                ),
              ],
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  entry.question.isNotEmpty ? entry.question : '全景命局解读',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          if (entry.preamble.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              entry.preamble,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
          ],
          if (entry.mainJudgments.isNotEmpty) ...[
            const SizedBox(height: 10),
            _sectionHeader(theme, '主判断', widget.accent),
            const SizedBox(height: 6),
            for (final j in entry.mainJudgments) _judgmentCard(theme, j),
          ],
          if (entry.altJudgments.isNotEmpty) ...[
            const SizedBox(height: 10),
            _sectionHeader(theme, '备选判断', theme.colorScheme.secondary),
            const SizedBox(height: 6),
            for (final j in entry.altJudgments)
              _judgmentCard(theme, j, muted: true),
          ],
          if (entry.actionDirections.isNotEmpty) ...[
            const SizedBox(height: 10),
            _sectionHeader(theme, '行动方向', const Color(0xFF1F6E66)),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFF1F6E66).withValues(alpha: 0.08),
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
                          const Text('• ',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                          Expanded(
                            child: Text(
                              act,
                              style: theme.textTheme.bodySmall
                                  ?.copyWith(height: 1.5),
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

  Widget _sectionHeader(ThemeData theme, String title, Color color) {
    return Row(
      children: [
        Container(
          width: 3.5,
          height: 13,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          title,
          style: theme.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ],
    );
  }

  Widget _judgmentCard(
    ThemeData theme,
    TianfuJudgmentItem item, {
    bool muted = false,
  }) {
    final confColor = item.confidence.contains('较高')
        ? Colors.green.shade700
        : (item.confidence.contains('偏高')
            ? Colors.teal.shade700
            : Colors.amber.shade800);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest
            .withValues(alpha: muted ? 0.35 : 0.55),
        borderRadius: BorderRadius.circular(8),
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
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                    height: 1.45,
                  ),
                ),
              ),
              if (item.confidence.isNotEmpty) ...[
                const SizedBox(width: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: confColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '把握:${item.confidence}',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: confColor,
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (item.basis.isNotEmpty) _metaLine(theme, '盘面依据', item.basis),
          if (item.manifestation.isNotEmpty)
            _metaLine(theme, '现实表现', item.manifestation),
          if (item.condition.isNotEmpty)
            _metaLine(theme, '成立条件', item.condition),
          if (item.distinction.isNotEmpty)
            _metaLine(theme, '分辨迹象', item.distinction),
        ],
      ),
    );
  }

  Widget _metaLine(ThemeData theme, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: RichText(
        text: TextSpan(
          style: theme.textTheme.bodySmall?.copyWith(
            fontSize: 11.5,
            height: 1.48,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          children: [
            TextSpan(
              text: '$label：',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.85),
              ),
            ),
            TextSpan(text: value),
          ],
        ),
      ),
    );
  }

  Widget _emptyHint(
    ThemeData theme,
    IconData icon,
    String title,
    String subtitle,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
      child: Column(
        children: [
          Icon(icon, size: 32, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(height: 8),
          Text(title, style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}
