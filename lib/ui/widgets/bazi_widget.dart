// 八字四柱视觉化: 4 根竖直柱 (年/月/日/时), 天干在上, 地支在下,
// 按五行配色, 日柱高亮金边, 逐柱"立起"动画.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../core/bazi_rules.dart';
import '../../tianfu/models.dart';
import '../theme/tianfu_theme.dart';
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

/// 像素级复刻 Tianfu「八字奇门」顶部常驻 6 列动态排盘表:
/// 始终展示 流年 | 大运 | 年柱 | 月柱 | 日柱 | 时柱 6 列;
/// 原局时流年/大运显示淡灰 `-`, 切到流年/大运步实时填充干支/主星/藏干,
/// 并支持按 `liveState.baziHighlights` 在表体上层动态绘制虚线圈与贝塞尔弧线关系标记 (冲/合/刑/会/害).
class BaziDynamicTable extends StatelessWidget {
  final Map<String, dynamic> bazi;
  final TianfuLiveChartState? liveState;

  const BaziDynamicTable({
    super.key,
    required this.bazi,
    this.liveState,
  });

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
    final pal = TianfuPalette.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pillars = (bazi['pillars'] as Map).cast<String, dynamic>();
    final dm = (bazi['dayMaster'] as String?) ?? '';
    final gender = (bazi['gender'] as String?) ?? '';
    final dmRole = gender == '女' ? '元女' : (gender == '男' ? '元男' : '日主');

    final yearGz = (pillars['year'] as String?) ?? '';
    final monthGz = (pillars['month'] as String?) ?? '';
    final dayGz = (pillars['day'] as String?) ?? '';
    final hourGz = (pillars['hour'] as String?) ?? '';

    final lnGz = liveState?.activeLiuNianGz ?? '';
    final dyGz = liveState?.activeDaYunGz ?? '';
    final hasLn = lnGz.length >= 2;
    final hasDy = dyGz.length >= 2;

    final cols = <_BaziCol>[
      _BaziCol(
        keyId: 'liunian',
        header: '流年',
        subHeader: hasLn ? liveState?.activeYear?.toString() : null,
        mainStar: hasLn
            ? (liveState!.activeLiuNianShiShen ?? tenGodOf(dm, lnGz[0]))
            : '-',
        gan: hasLn ? lnGz[0] : '-',
        zhi: hasLn ? lnGz[1] : '-',
        hidden: hasLn
            ? (liveState!.activeLiuNianHidden.isNotEmpty
                ? liveState!.activeLiuNianHidden
                : _hiddenForBranch(dm, lnGz[1]))
            : const [],
        isDynamic: hasLn,
        isEmpty: !hasLn,
      ),
      _BaziCol(
        keyId: 'dayun',
        header: '大运',
        mainStar: hasDy
            ? (liveState!.activeDaYunShiShen ?? tenGodOf(dm, dyGz[0]))
            : '-',
        gan: hasDy ? dyGz[0] : '-',
        zhi: hasDy ? dyGz[1] : '-',
        hidden: hasDy
            ? (liveState!.activeDaYunHidden.isNotEmpty
                ? liveState!.activeDaYunHidden
                : _hiddenForBranch(dm, dyGz[1]))
            : const [],
        isDynamic: hasDy,
        isEmpty: !hasDy,
      ),
      _BaziCol(
        keyId: 'year',
        header: '年柱',
        mainStar: yearGz.isNotEmpty ? tenGodOf(dm, yearGz[0]) : '-',
        gan: yearGz.isNotEmpty ? yearGz[0] : '-',
        zhi: yearGz.length > 1 ? yearGz[1] : '-',
        hidden: yearGz.length > 1 ? _hiddenForBranch(dm, yearGz[1]) : const [],
      ),
      _BaziCol(
        keyId: 'month',
        header: '月柱',
        mainStar: monthGz.isNotEmpty ? tenGodOf(dm, monthGz[0]) : '-',
        gan: monthGz.isNotEmpty ? monthGz[0] : '-',
        zhi: monthGz.length > 1 ? monthGz[1] : '-',
        hidden:
            monthGz.length > 1 ? _hiddenForBranch(dm, monthGz[1]) : const [],
      ),
      _BaziCol(
        keyId: 'day',
        header: '日柱',
        mainStar: dmRole,
        gan: dayGz.isNotEmpty ? dayGz[0] : '-',
        zhi: dayGz.length > 1 ? dayGz[1] : '-',
        hidden: dayGz.length > 1 ? _hiddenForBranch(dm, dayGz[1]) : const [],
        isDayMaster: true,
      ),
      _BaziCol(
        keyId: 'hour',
        header: '时柱',
        mainStar:
            hourGz.isNotEmpty && hourGz != '—' ? tenGodOf(dm, hourGz[0]) : '-',
        gan: hourGz.isNotEmpty && hourGz != '—' ? hourGz[0] : '-',
        zhi: hourGz.length > 1 ? hourGz[1] : '-',
        hidden: hourGz.length > 1 ? _hiddenForBranch(dm, hourGz[1]) : const [],
      ),
    ];

    final borderCol = pal.border.withValues(alpha: isDark ? 0.72 : 0.9);
    final labelStyle = TextStyle(
      fontSize: 10.5,
      color: pal.mutedForeground,
      fontWeight: FontWeight.w400,
    );
    final highlights = liveState?.baziHighlights ?? const <BaziRelationOverlay>[];
    const labelColW = 32.0;
    const starRowH = 26.0;
    const ganRowH = 34.0;
    const zhiRowH = 34.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 6 列标题行
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(
            children: [
              const SizedBox(width: labelColW),
              for (final col in cols)
                Expanded(
                  child: Column(
                    children: [
                      Text(
                        col.header,
                        textAlign: TextAlign.center,
                        style: labelStyle.copyWith(
                          color: col.isDynamic
                              ? pal.brandAmber
                              : pal.mutedForeground,
                          fontWeight: col.isDynamic || col.isDayMaster
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                      if (col.subHeader != null)
                        Text(
                          col.subHeader!,
                          style: TextStyle(
                            fontSize: 9,
                            color: pal.brandAmber.withValues(alpha: 0.9),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        // 表体 + 动态刑冲合会虚线圈与弧线叠加层
        Stack(
          clipBehavior: Clip.none,
          children: [
            Column(
              children: [
                _labeledRow(
                  labelColW: labelColW,
                  fixedHeight: starRowH,
                  label: '主星',
                  labelStyle: labelStyle,
                  cols: cols,
                  borderCol: borderCol,
                  bgColor: pal.drawerContent,
                  pal: pal,
                  isFirst: true,
                  isLast: false,
                  builder: (col) => Text(
                    col.mainStar.isEmpty ? '-' : col.mainStar,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: col.isEmpty
                          ? FontWeight.w400
                          : (col.isDayMaster || col.isDynamic
                              ? FontWeight.w600
                              : FontWeight.w500),
                      color: col.isEmpty ? pal.placeholder : pal.foreground,
                    ),
                  ),
                ),
                _labeledRow(
                  labelColW: labelColW,
                  fixedHeight: ganRowH,
                  label: '天干',
                  labelStyle: labelStyle,
                  cols: cols,
                  borderCol: borderCol,
                  bgColor: pal.drawerContent,
                  pal: pal,
                  isFirst: false,
                  isLast: false,
                  builder: (col) => Text(
                    col.gan,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: col.isEmpty ? 13 : 17,
                      fontWeight: FontWeight.w600,
                      color: col.isEmpty
                          ? pal.placeholder
                          : pal.wuxingColor(ganElement[col.gan]),
                      height: 1.05,
                    ),
                  ),
                ),
                _labeledRow(
                  labelColW: labelColW,
                  fixedHeight: zhiRowH,
                  label: '地支',
                  labelStyle: labelStyle,
                  cols: cols,
                  borderCol: borderCol,
                  bgColor: pal.drawerContent,
                  pal: pal,
                  isFirst: false,
                  isLast: false,
                  builder: (col) => Text(
                    col.zhi,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: col.isEmpty ? 13 : 17,
                      fontWeight: FontWeight.w600,
                      color: col.isEmpty
                          ? pal.placeholder
                          : pal.wuxingColor(zhiElement[col.zhi]),
                      height: 1.05,
                    ),
                  ),
                ),
                _labeledRow(
                  labelColW: labelColW,
                  label: '藏干',
                  labelStyle: labelStyle,
                  cols: cols,
                  borderCol: borderCol,
                  bgColor: pal.drawerContent,
                  pal: pal,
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
                          Text(
                            '-',
                            style: TextStyle(
                              fontSize: 11,
                              color: pal.placeholder,
                            ),
                          )
                        else
                          for (final h in col.hidden)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 1.2),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: RichText(
                                  text: TextSpan(
                                    children: [
                                      TextSpan(
                                        text: h['gan'] ?? '',
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w600,
                                          color: pal.wuxingColor(
                                            ganElement[h['gan']],
                                          ),
                                        ),
                                      ),
                                      TextSpan(
                                        text: ' ${h['shiShen'] ?? ''}',
                                        style: TextStyle(
                                          fontSize: 9.5,
                                          color: pal.mutedForeground,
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
            if (highlights.isNotEmpty)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _BaziRelationArcPainter(
                      overlays: highlights,
                      labelColW: labelColW,
                      ganCenterY: starRowH + ganRowH / 2,
                      zhiCenterY: starRowH + ganRowH + zhiRowH / 2,
                      strokeColor: isDark
                          ? const Color(0xFFD8D8D8)
                          : const Color(0xFF4B5563),
                      badgeBg: isDark
                          ? const Color(0xFF282828)
                          : const Color(0xFFF3F4F6),
                      badgeFg: isDark ? Colors.white : const Color(0xFF111827),
                      borderColor: pal.border,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _labeledRow({
    required double labelColW,
    double? fixedHeight,
    required String label,
    required TextStyle labelStyle,
    required List<_BaziCol> cols,
    required Color borderCol,
    required Color bgColor,
    required TianfuPalette pal,
    required bool isFirst,
    required bool isLast,
    required Widget Function(_BaziCol col) builder,
  }) {
    final rowContent = Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: labelColW,
          child: Center(child: Text(label, style: labelStyle)),
        ),
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: bgColor,
              border: Border(
                top: BorderSide(
                  color: borderCol,
                  width: isFirst ? 0.85 : 0.55,
                ),
                left: BorderSide(color: borderCol, width: 0.85),
                right: BorderSide(color: borderCol, width: 0.85),
                bottom: isLast
                    ? BorderSide(color: borderCol, width: 0.85)
                    : BorderSide.none,
              ),
              borderRadius: BorderRadius.vertical(
                top: isFirst ? const Radius.circular(6) : Radius.zero,
                bottom: isLast ? const Radius.circular(6) : Radius.zero,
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
                            ? pal.brandAmber.withValues(alpha: 0.06)
                            : null,
                        border: i > 0
                            ? Border(
                                left: BorderSide(color: borderCol, width: 0.55),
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
    );
    if (fixedHeight != null) {
      return SizedBox(height: fixedHeight, child: rowContent);
    }
    return IntrinsicHeight(child: rowContent);
  }
}

class _BaziCol {
  final String keyId;
  final String header;
  final String? subHeader;
  final String mainStar;
  final String gan;
  final String zhi;
  final List<Map<String, String>> hidden;
  final bool isDayMaster;
  final bool isDynamic;
  final bool isEmpty;

  const _BaziCol({
    required this.keyId,
    required this.header,
    this.subHeader,
    required this.mainStar,
    required this.gan,
    required this.zhi,
    required this.hidden,
    this.isDayMaster = false,
    this.isDynamic = false,
    this.isEmpty = false,
  });
}

/// 在 6 柱八字表上绘制像素级对齐的虚线圈 + 平滑贝塞尔虚线弧 + 中心关系徽标（冲/合/刑/会/害）.
class _BaziRelationArcPainter extends CustomPainter {
  final List<BaziRelationOverlay> overlays;
  final double labelColW;
  final double ganCenterY;
  final double zhiCenterY;
  final Color strokeColor;
  final Color badgeBg;
  final Color badgeFg;
  final Color borderColor;

  _BaziRelationArcPainter({
    required this.overlays,
    required this.labelColW,
    required this.ganCenterY,
    required this.zhiCenterY,
    required this.strokeColor,
    required this.badgeBg,
    required this.badgeFg,
    required this.borderColor,
  });

  static const Map<String, int> _colIndex = {
    'liunian': 0,
    'dayun': 1,
    'year': 2,
    'month': 3,
    'day': 4,
    'hour': 5,
  };

  @override
  void paint(Canvas canvas, Size size) {
    final tableW = size.width - labelColW;
    if (tableW <= 40) return;
    final colW = tableW / 6;

    final dashPaint = Paint()
      ..color = strokeColor
      ..strokeWidth = 1.25
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    const circleR = 13.5;

    for (var i = 0; i < overlays.length; i++) {
      final ov = overlays[i];
      final idxA = _colIndex[ov.colA];
      final idxB = _colIndex[ov.colB];
      if (idxA == null || idxB == null || idxA == idxB) continue;

      final cy = ov.row == 'gan' ? ganCenterY : zhiCenterY;
      final xa = labelColW + (idxA + 0.5) * colW;
      final xb = labelColW + (idxB + 0.5) * colW;
      final leftX = math.min(xa, xb);
      final rightX = math.max(xa, xb);

      // 虚线圆圈
      _drawDashedCircle(canvas, Offset(leftX, cy), circleR, dashPaint);
      _drawDashedCircle(canvas, Offset(rightX, cy), circleR, dashPaint);

      // 贝塞尔虚线弧连接两圆底部（若是天干行则略微向上弧以免遮住地支）
      final isGan = ov.row == 'gan';
      final sign = isGan ? -1.0 : 1.0;
      final span = rightX - leftX;
      final arcDepth = (22.0 + span * 0.08 + i * 10.0).clamp(22.0, 44.0);
      final start = Offset(leftX, cy + sign * circleR);
      final end = Offset(rightX, cy + sign * circleR);
      final ctrl = Offset((leftX + rightX) / 2, cy + sign * (circleR + arcDepth));

      final path = Path()
        ..moveTo(start.dx, start.dy)
        ..quadraticBezierTo(ctrl.dx, ctrl.dy, end.dx, end.dy);
      _drawDashedPath(canvas, path, dashPaint);

      // 中点徽标 (t = 0.5)
      final mid = Offset(
        0.25 * start.dx + 0.5 * ctrl.dx + 0.25 * end.dx,
        0.25 * start.dy + 0.5 * ctrl.dy + 0.25 * end.dy,
      );
      const badgeR = 9.5;
      final rrect = RRect.fromRectAndRadius(
        Rect.fromCenter(center: mid, width: badgeR * 2, height: badgeR * 2),
        const Radius.circular(5),
      );
      canvas.drawRRect(rrect, Paint()..color = badgeBg);
      canvas.drawRRect(
        rrect,
        Paint()
          ..color = borderColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.9,
      );

      final tp = TextPainter(
        text: TextSpan(
          text: ov.label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: badgeFg,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(mid.dx - tp.width / 2, mid.dy - tp.height / 2));
    }
  }

  void _drawDashedCircle(Canvas canvas, Offset center, double r, Paint paint) {
    final path = Path()
      ..addOval(Rect.fromCircle(center: center, radius: r));
    _drawDashedPath(canvas, path, paint, dash: 3.4, gap: 2.8);
  }

  void _drawDashedPath(
    Canvas canvas,
    Path path,
    Paint paint, {
    double dash = 4.0,
    double gap = 3.0,
  }) {
    for (final metric in path.computeMetrics()) {
      double d = 0;
      while (d < metric.length) {
        final next = math.min(d + dash, metric.length);
        canvas.drawPath(metric.extractPath(d, next), paint);
        d += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _BaziRelationArcPainter old) =>
      old.overlays != overlays || old.strokeColor != strokeColor;
}
