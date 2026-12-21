// 八字四柱视觉化: 4 根竖直柱 (年/月/日/时), 天干在上, 地支在下,
// 按五行配色, 日柱高亮金边, 逐柱"立起"动画.

import 'package:flutter/material.dart';
import '../../core/bazi_rules.dart';
import '../../tianfu/models.dart';
import 'animated_reveal.dart';

// 天干 → 五行
const Map<String, String> _ganElement = {
  '甲': '木', '乙': '木',
  '丙': '火', '丁': '火',
  '戊': '土', '己': '土',
  '庚': '金', '辛': '金',
  '壬': '水', '癸': '水',
};

// 地支 → 五行 (本气)
const Map<String, String> _zhiElement = {
  '寅': '木', '卯': '木',
  '巳': '火', '午': '火',
  '辰': '土', '丑': '土', '戌': '土', '未': '土',
  '申': '金', '酉': '金',
  '亥': '水', '子': '水',
};

// 五行配色 (主+亮色)
const Map<String, (Color, Color)> _elementColors = {
  '金': (Color(0xFFD4A24C), Color(0xFFFFE4A1)),
  '木': (Color(0xFF4F7942), Color(0xFFA9D49B)),
  '水': (Color(0xFF2E5C8E), Color(0xFF8FBFDE)),
  '火': (Color(0xFFC0392B), Color(0xFFF1A89E)),
  '土': (Color(0xFF8B6F47), Color(0xFFD4B58D)),
};

class BaziPillars extends StatelessWidget {
  final String year, month, day, hour;
  final String dayMaster;
  final bool hourKnown;

  const BaziPillars({
    super.key,
    required this.year,
    required this.month,
    required this.day,
    required this.hour,
    required this.dayMaster,
    required this.hourKnown,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final labels = ['年柱', '月柱', '日柱', '时柱'];
    final gz = [year, month, day, hour];
    final isMaster = [false, false, true, false];
    final known = [true, true, true, hourKnown];

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < 4; i++)
                AnimatedReveal(
                  delayMs: 150 + i * 200,
                  slideFrom: const Offset(0, 0.3),
                  durationMs: 600,
                  child: _Pillar(
                    label: labels[i],
                    ganZhi: gz[i],
                    isMaster: isMaster[i],
                    known: known[i],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          AnimatedReveal(
            delayMs: 1000,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Icon(Icons.center_focus_strong,
                      size: 18, color: theme.colorScheme.onSurfaceVariant),
                  const SizedBox(width: 8),
                  Expanded(
                    child: RichText(
                      text: TextSpan(
                        style: theme.textTheme.bodyMedium,
                        children: [
                          TextSpan(text: '日主: ',
                              style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
                          TextSpan(
                            text: dayMaster,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 17,
                            ),
                          ),
                          TextSpan(
                            text: ' · 五行属${_ganElement[dayMaster] ?? "?"}',
                            style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Pillar extends StatelessWidget {
  final String label;
  final String ganZhi;
  final bool isMaster;
  final bool known;
  const _Pillar({
    required this.label,
    required this.ganZhi,
    required this.isMaster,
    required this.known,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (!known || ganZhi.isEmpty || ganZhi == '—') {
      return SizedBox(
        width: 64,
        child: Column(
          children: [
            Text(label, style: theme.textTheme.labelSmall),
            const SizedBox(height: 4),
            Container(
              width: 56, height: 110,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: theme.dividerColor, style: BorderStyle.solid),
              ),
              child: Text(
                '未\n知',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontSize: 14,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final gan = ganZhi[0];
    final zhi = ganZhi.length > 1 ? ganZhi[1] : '';
    final ganElement = _ganElement[gan];
    final zhiElement = _zhiElement[zhi];
    final ganColors = _elementColors[ganElement] ?? _elementColors['土']!;
    final zhiColors = _elementColors[zhiElement] ?? _elementColors['土']!;

    return SizedBox(
      width: 64,
      child: Column(
        children: [
          Text(label,
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: isMaster ? FontWeight.w700 : FontWeight.w500,
                color: isMaster ? const Color(0xFFD4AF37) : null,
              )),
          const SizedBox(height: 4),
          Container(
            width: 56, height: 110,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isMaster ? const Color(0xFFD4AF37) : theme.colorScheme.outlineVariant,
                width: isMaster ? 2.5 : 1,
              ),
              boxShadow: isMaster
                  ? [
                      BoxShadow(
                        color: const Color(0xFFD4AF37).withValues(alpha: 0.4),
                        blurRadius: 10,
                      ),
                    ]
                  : null,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(7),
              child: Column(
                children: [
                  // 天干
                  Expanded(
                    child: Container(
                      width: double.infinity,
                      color: ganColors.$1,
                      alignment: Alignment.center,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            gan,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 30,
                              fontWeight: FontWeight.w700,
                              height: 1,
                              shadows: [Shadow(color: Colors.black38, blurRadius: 3)],
                            ),
                          ),
                          Text(
                            ganElement ?? '',
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 10,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  // 地支
                  Expanded(
                    child: Container(
                      width: double.infinity,
                      color: zhiColors.$1.withValues(alpha: 0.7),
                      alignment: Alignment.center,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            zhi,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 26,
                              fontWeight: FontWeight.w700,
                              height: 1,
                              shadows: [Shadow(color: Colors.black38, blurRadius: 3)],
                            ),
                          ),
                          Text(
                            zhiElement ?? '',
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 10,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 1:1 复刻 Tianfu「八字奇门」顶部动态排盘表:
/// 原局默认 4 列 (年柱/月柱/日柱/时柱), 当对话提及流年或大运时左侧动态滑入「流年」「大运」列,
/// 展示主星 / 天干 / 地支 / 藏干十神五行着色表.
class BaziDynamicTable extends StatelessWidget {
  final Map<String, dynamic> bazi;
  final TianfuLiveChartState? liveState;

  const BaziDynamicTable({
    super.key,
    required this.bazi,
    this.liveState,
  });

  static Color _wuxingColor(String? el) => switch (el) {
        '木' => const Color(0xFF2E7D32),
        '火' => const Color(0xFFC0392B),
        '土' => const Color(0xFF9C7B52),
        '金' => const Color(0xFFE09F24),
        '水' => const Color(0xFF2B6CB0),
        _ => const Color(0xFF64748B),
      };

  static List<Map<String, String>> _hiddenForBranch(
    String dayMaster,
    String zhi,
  ) {
    final hidden = zhiHiddenGans[zhi] ?? const <String>[];
    return [
      for (final g in hidden) {'gan': g, 'shiShen': tenGodOf(dayMaster, g)},
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final pillars = (bazi['pillars'] as Map).cast<String, dynamic>();
    final dm = (bazi['dayMaster'] as String?) ?? '';
    final gender = (bazi['gender'] as String?) ?? '';
    final dmRole = gender == '女' ? '元女' : (gender == '男' ? '元男' : '日主');

    final yearGz = (pillars['year'] as String?) ?? '';
    final monthGz = (pillars['month'] as String?) ?? '';
    final dayGz = (pillars['day'] as String?) ?? '';
    final hourGz = (pillars['hour'] as String?) ?? '';

    final cols = <_BaziCol>[];
    final hasDynamic = liveState != null &&
        ((liveState!.activeLiuNianGz ?? '').length >= 2 ||
            (liveState!.activeDaYunGz ?? '').length >= 2);

    if (liveState != null && (liveState!.activeLiuNianGz ?? '').length >= 2) {
      final lnGz = liveState!.activeLiuNianGz!;
      cols.add(_BaziCol(
        header: liveState!.activeYear != null ? '流年' : '流年',
        subHeader: liveState!.activeYear?.toString(),
        mainStar: liveState!.activeLiuNianShiShen ?? tenGodOf(dm, lnGz[0]),
        gan: lnGz[0],
        zhi: lnGz[1],
        hidden: liveState!.activeLiuNianHidden.isNotEmpty
            ? liveState!.activeLiuNianHidden
            : _hiddenForBranch(dm, lnGz[1]),
        isDynamic: true,
      ));
    }
    if (liveState != null && (liveState!.activeDaYunGz ?? '').length >= 2) {
      final dyGz = liveState!.activeDaYunGz!;
      cols.add(_BaziCol(
        header: '大运',
        mainStar: liveState!.activeDaYunShiShen ?? tenGodOf(dm, dyGz[0]),
        gan: dyGz[0],
        zhi: dyGz[1],
        hidden: liveState!.activeDaYunHidden.isNotEmpty
            ? liveState!.activeDaYunHidden
            : _hiddenForBranch(dm, dyGz[1]),
        isDynamic: true,
      ));
    }

    cols.addAll([
      _BaziCol(
        header: '年柱',
        mainStar: yearGz.isNotEmpty ? tenGodOf(dm, yearGz[0]) : '',
        gan: yearGz.isNotEmpty ? yearGz[0] : '—',
        zhi: yearGz.length > 1 ? yearGz[1] : '—',
        hidden: yearGz.length > 1 ? _hiddenForBranch(dm, yearGz[1]) : const [],
      ),
      _BaziCol(
        header: '月柱',
        mainStar: monthGz.isNotEmpty ? tenGodOf(dm, monthGz[0]) : '',
        gan: monthGz.isNotEmpty ? monthGz[0] : '—',
        zhi: monthGz.length > 1 ? monthGz[1] : '—',
        hidden:
            monthGz.length > 1 ? _hiddenForBranch(dm, monthGz[1]) : const [],
      ),
      _BaziCol(
        header: '日柱',
        mainStar: dmRole,
        gan: dayGz.isNotEmpty ? dayGz[0] : '—',
        zhi: dayGz.length > 1 ? dayGz[1] : '—',
        hidden: dayGz.length > 1 ? _hiddenForBranch(dm, dayGz[1]) : const [],
        isDayMaster: true,
      ),
      _BaziCol(
        header: '时柱',
        mainStar:
            hourGz.isNotEmpty && hourGz != '—' ? tenGodOf(dm, hourGz[0]) : '—',
        gan: hourGz.isNotEmpty && hourGz != '—' ? hourGz[0] : '—',
        zhi: hourGz.length > 1 ? hourGz[1] : '—',
        hidden: hourGz.length > 1 ? _hiddenForBranch(dm, hourGz[1]) : const [],
      ),
    ]);

    final borderCol = theme.colorScheme.outlineVariant.withValues(alpha: 0.75);
    final labelStyle = theme.textTheme.bodySmall?.copyWith(
      fontSize: 11,
      color: theme.colorScheme.onSurfaceVariant,
    );

    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 列标题行
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              children: [
                const SizedBox(width: 34),
                for (final col in cols)
                  Expanded(
                    child: Column(
                      children: [
                        Text(
                          col.header,
                          textAlign: TextAlign.center,
                          style: labelStyle?.copyWith(
                            fontWeight: col.isDynamic || col.isDayMaster
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: col.isDynamic
                                ? const Color(0xFFB45309)
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        if (col.subHeader != null)
                          Text(
                            col.subHeader!,
                            style: TextStyle(
                              fontSize: 9.5,
                              color: const Color(0xFFB45309).withValues(alpha: 0.85),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          // 表体: 主星 / 天干 / 地支 / 藏干 (每行自带左侧行标签，避免滚动容器内 unbounded height)
          Column(
            children: [
              _labeledRow(
                label: '主星',
                labelStyle: labelStyle,
                cols: cols,
                borderCol: borderCol,
                bgColor: isDark
                    ? theme.colorScheme.surfaceContainerLow
                    : Colors.white,
                isFirst: true,
                isLast: false,
                builder: (col) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(
                    col.mainStar.isEmpty ? '—' : col.mainStar,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: hasDynamic ? 11.5 : 12.5,
                      fontWeight: col.isDayMaster || col.isDynamic
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ),
              ),
              _labeledRow(
                label: '天干',
                labelStyle: labelStyle,
                cols: cols,
                borderCol: borderCol,
                bgColor: isDark
                    ? theme.colorScheme.surfaceContainerLow
                    : Colors.white,
                isFirst: false,
                isLast: false,
                builder: (col) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(
                    col.gan,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: hasDynamic ? 20 : 22,
                      fontWeight: FontWeight.w700,
                      color: _wuxingColor(ganElement[col.gan]),
                      height: 1.1,
                    ),
                  ),
                ),
              ),
              _labeledRow(
                label: '地支',
                labelStyle: labelStyle,
                cols: cols,
                borderCol: borderCol,
                bgColor: isDark
                    ? theme.colorScheme.surfaceContainerLow
                    : Colors.white,
                isFirst: false,
                isLast: false,
                builder: (col) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(
                    col.zhi,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: hasDynamic ? 20 : 22,
                      fontWeight: FontWeight.w700,
                      color: _wuxingColor(zhiElement[col.zhi]),
                      height: 1.1,
                    ),
                  ),
                ),
              ),
              _labeledRow(
                label: '藏干',
                labelStyle: labelStyle,
                cols: cols,
                borderCol: borderCol,
                bgColor: isDark
                    ? theme.colorScheme.surfaceContainerLow
                    : Colors.white,
                isFirst: false,
                isLast: true,
                builder: (col) => Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 6,
                    horizontal: 2,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (col.hidden.isEmpty)
                        Text('—', style: labelStyle)
                      else
                        for (final h in col.hidden)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 1),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: RichText(
                                text: TextSpan(
                                  children: [
                                    TextSpan(
                                      text: h['gan'] ?? '',
                                      style: TextStyle(
                                        fontSize: hasDynamic ? 10.5 : 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: _wuxingColor(
                                          ganElement[h['gan']],
                                        ),
                                      ),
                                    ),
                                    TextSpan(
                                      text: ' ${h['shiShen'] ?? ''}',
                                      style: TextStyle(
                                        fontSize: hasDynamic ? 9.5 : 10.5,
                                        color:
                                            theme.colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _labeledRow({
    required String label,
    required TextStyle? labelStyle,
    required List<_BaziCol> cols,
    required Color borderCol,
    required Color bgColor,
    required bool isFirst,
    required bool isLast,
    required Widget Function(_BaziCol col) builder,
  }) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 34,
            child: Center(child: Text(label, style: labelStyle)),
          ),
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: bgColor,
                border: Border(
                  top: BorderSide(
                    color: borderCol,
                    width: isFirst ? 0.9 : 0.6,
                  ),
                  left: BorderSide(color: borderCol, width: 0.9),
                  right: BorderSide(color: borderCol, width: 0.9),
                  bottom: isLast
                      ? BorderSide(color: borderCol, width: 0.9)
                      : BorderSide.none,
                ),
                borderRadius: BorderRadius.vertical(
                  top: isFirst ? const Radius.circular(4) : Radius.zero,
                  bottom: isLast ? const Radius.circular(4) : Radius.zero,
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < cols.length; i++)
                    Expanded(
                      child: Container(
                        decoration: BoxDecoration(
                          color: cols[i].isDynamic
                              ? const Color(0xFFF59E0B).withValues(alpha: 0.06)
                              : null,
                          border: i > 0
                              ? Border(
                                  left:
                                      BorderSide(color: borderCol, width: 0.6),
                                )
                              : null,
                        ),
                        alignment: Alignment.center,
                        child: builder(cols[i]),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BaziCol {
  final String header;
  final String? subHeader;
  final String mainStar;
  final String gan;
  final String zhi;
  final List<Map<String, String>> hidden;
  final bool isDayMaster;
  final bool isDynamic;

  const _BaziCol({
    required this.header,
    this.subHeader,
    required this.mainStar,
    required this.gan,
    required this.zhi,
    required this.hidden,
    this.isDayMaster = false,
    this.isDynamic = false,
  });
}
