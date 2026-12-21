// 紫微斗数 12 宫盘 (北派钦天四化 A/B/C/D 徽标 + 离心自化外指箭头 + 向心四化跨中宫箭头 + 大限/流年动态高亮).

import 'dart:math' as math;

import 'package:flutter/material.dart';

class ZiWeiChartWidget extends StatelessWidget {
  /// 12 宫数据, 每项含: name, zhi, ganZhi, stars, luckyStars, badStars,
  /// minorStars?, daXianRange?, natalSiHua?, liXinSiHua?, xiangXinSiHua?,
  /// isMing, isShen, isCurrentDaXian, isLiuNian
  final List<Map<String, dynamic>> palaces;
  final String centerInfo;
  final Color accent;
  /// 随对话实时切换的大限/流年地支高亮 (覆盖静态盘默认值).
  final String? activeDaXianZhi;
  final String? activeLiuNianZhi;
  final String? liveFocusLabel;

  const ZiWeiChartWidget({
    super.key,
    required this.palaces,
    required this.centerInfo,
    required this.accent,
    this.activeDaXianZhi,
    this.activeLiuNianZhi,
    this.liveFocusLabel,
  });

  /// 12 地支在 4x4 网格中的位置 (row, col).
  /// 巳午未申 / 辰 酉 / 卯 戌 / 寅丑子亥
  static const Map<int, (int, int)> _zhiToCell = {
    5: (0, 0), 6: (0, 1), 7: (0, 2), 8: (0, 3), // 巳午未申 顶部
    4: (1, 0), 9: (1, 3), // 辰      酉
    3: (2, 0), 10: (2, 3), // 卯      戌
    2: (3, 0), 1: (3, 1), 0: (3, 2), 11: (3, 3), // 寅丑子亥 底部
  };

  static const _zhiOrder = [
    '子', '丑', '寅', '卯', '辰', '巳',
    '午', '未', '申', '酉', '戌', '亥',
  ];

  static String _siHuaLetter(String hua) => switch (hua) {
        '禄' => 'A',
        '权' => 'B',
        '科' => 'C',
        '忌' => 'D',
        _ => '',
      };

  static Color _siHuaBgColor(String letter) => switch (letter) {
        'A' => const Color(0xFFF3D5A5),
        'B' => const Color(0xFFD9C9F2),
        'C' => const Color(0xFFC9E8D2),
        'D' => const Color(0xFFF4C6CE),
        _ => Colors.grey.shade300,
      };

  static Color _siHuaFgColor(String letter) => switch (letter) {
        'A' => const Color(0xFFB35C00),
        'B' => const Color(0xFF4F2B96),
        'C' => const Color(0xFF1F6E3D),
        'D' => const Color(0xFFAD233B),
        _ => Colors.black87,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final byZhi = <String, Map<String, dynamic>>{
      for (final p in palaces) (p['zhi'] as String): p,
    };

    return LayoutBuilder(
      builder: (ctx, c) {
        const outerPad = 20.0;
        final totalW = c.maxWidth;
        final gridW = (totalW - outerPad * 2).clamp(240.0, 560.0);
        final cellW = gridW / 4;
        final cellH = (cellW * 1.18).clamp(84.0, 146.0);
        final gridH = cellH * 4;
        final totalH = gridH + outerPad * 2;
        final leftOffset = (totalW - gridW) / 2;

        return SizedBox(
          width: totalW,
          height: totalH,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              // 主 4x4 盘面背景与细框
              Positioned(
                left: leftOffset,
                top: outerPad,
                width: gridW,
                height: gridH,
                child: Container(
                  decoration: BoxDecoration(
                    color: isDark
                        ? theme.colorScheme.surfaceContainerLow
                        : Colors.white,
                    border: Border.all(
                      color: theme.colorScheme.outlineVariant,
                      width: 1,
                    ),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              // 12 宫格
              for (var i = 0; i < 12; i++)
                _placeCell(
                  byZhi,
                  i,
                  leftOffset,
                  outerPad,
                  cellW,
                  cellH,
                  theme,
                ),
              // 中心 2x2 命主信息区
              Positioned(
                left: leftOffset + cellW,
                top: outerPad + cellH,
                width: cellW * 2,
                height: cellH * 2,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  alignment: Alignment.center,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (liveFocusLabel != null && liveFocusLabel!.isNotEmpty)
                        Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: accent.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Text(
                            liveFocusLabel!,
                            style: TextStyle(
                              fontSize: (cellW * 0.11).clamp(9.5, 11.5),
                              fontWeight: FontWeight.w700,
                              color: accent,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      Text(
                        centerInfo,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurface,
                          height: 1.55,
                          fontSize: (cellW * 0.12).clamp(10.0, 12.5),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              // 钦天四化箭头层 (离心自化外指 + 向心四化跨中宫)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _QinTianArrowsPainter(
                      byZhi: byZhi,
                      leftOffset: leftOffset,
                      topOffset: outerPad,
                      cellW: cellW,
                      cellH: cellH,
                      lineColor: isDark
                          ? Colors.white.withValues(alpha: 0.42)
                          : const Color(0xFF7D8590),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _placeCell(
    Map<String, Map<String, dynamic>> byZhi,
    int zhiIdx,
    double leftOffset,
    double topOffset,
    double cellW,
    double cellH,
    ThemeData theme,
  ) {
    final pos = _zhiToCell[zhiIdx]!;
    final zhi = _zhiOrder[zhiIdx];
    final palace = byZhi[zhi];
    if (palace == null) return const SizedBox.shrink();

    final isMing = palace['isMing'] == true;
    final isShen = palace['isShen'] == true;
    final isDaXian = activeDaXianZhi != null
        ? zhi == activeDaXianZhi
        : palace['isCurrentDaXian'] == true;
    final isLiuNian = activeLiuNianZhi != null
        ? zhi == activeLiuNianZhi
        : palace['isLiuNian'] == true;

    final stars = ((palace['stars'] as List?) ?? const []).cast<String>();
    final luckyStars =
        ((palace['luckyStars'] as List?) ?? const []).cast<String>();
    final minorStars =
        ((palace['minorStars'] as List?) ?? const []).cast<String>();
    final badStars = ((palace['badStars'] as List?) ?? const []).cast<String>();
    final ganZhi = (palace['ganZhi'] as String?) ?? '';
    final daXianRange = (palace['daXianRange'] as String?) ?? '';
    final rawName = (palace['name'] as String?) ?? '';
    final displayName = rawName == '仆役' ? '交友' : rawName;

    final Color? tint = isLiuNian
        ? Colors.green.withValues(alpha: 0.11)
        : (isDaXian
            ? Colors.orange.withValues(alpha: 0.10)
            : (isMing ? accent.withValues(alpha: 0.08) : null));
    final borderColor = isLiuNian
        ? Colors.green.shade600
        : (isDaXian
            ? Colors.orange.shade600
            : (isMing
                ? accent.withValues(alpha: 0.7)
                : theme.colorScheme.outlineVariant.withValues(alpha: 0.7)));
    final borderW = (isLiuNian || isDaXian || isMing) ? 1.5 : 0.7;

    final starFont = (cellW * 0.125).clamp(9.5, 12.5);
    final metaFont = (cellW * 0.105).clamp(8.5, 11.0);

    return Positioned(
      left: leftOffset + pos.$2 * cellW,
      top: topOffset + pos.$1 * cellH,
      width: cellW,
      height: cellH,
      child: Container(
        padding: const EdgeInsets.fromLTRB(5, 4, 4, 3),
        decoration: BoxDecoration(
          color: tint,
          border: Border.all(color: borderColor, width: borderW),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 上半区: 左星曜列 + 右竖排干支
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      physics: const NeverScrollableScrollPhysics(),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final s in stars)
                            _starRow(s, starFont, theme, kind: _StarKind.main),
                          for (final s in luckyStars)
                            _starRow(s, starFont * 0.94, theme,
                                kind: _StarKind.lucky),
                          for (final s in minorStars)
                            _starRow(s, starFont * 0.92, theme,
                                kind: _StarKind.minor),
                          for (final s in badStars)
                            _starRow(s, starFont * 0.92, theme,
                                kind: _StarKind.bad),
                        ],
                      ),
                    ),
                  ),
                  // 右上角竖排宫干支 + 状态小标
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (ganZhi.length >= 2)
                        Text(
                          '${ganZhi[0]}\n${ganZhi[1]}',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: metaFont,
                            height: 1.15,
                            color: theme.colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      if (isLiuNian)
                        _miniTag('年', Colors.green.shade700, metaFont * 0.85),
                      if (isDaXian)
                        _miniTag('限', Colors.orange.shade800, metaFont * 0.85),
                      if (isShen && !isMing)
                        _miniTag('身', accent, metaFont * 0.85),
                    ],
                  ),
                ],
              ),
            ),
            // 底部栏: 左大限年龄区间 + 右宫名
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (daXianRange.isNotEmpty)
                  Expanded(
                    child: Text(
                      daXianRange,
                      style: TextStyle(
                        fontSize: (metaFont * 0.88).clamp(7.5, 10.0),
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  )
                else
                  const Spacer(),
                Text(
                  displayName,
                  style: TextStyle(
                    fontSize: (metaFont * 1.04).clamp(9.0, 12.0),
                    fontWeight: FontWeight.w700,
                    color: isMing ? accent : theme.colorScheme.onSurface,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniTag(String label, Color color, double size) {
    return Container(
      margin: const EdgeInsets.only(top: 1.5),
      padding: const EdgeInsets.symmetric(horizontal: 2.5, vertical: 0.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: size.clamp(7.5, 9.5),
          fontWeight: FontWeight.w800,
          color: color,
          height: 1.05,
        ),
      ),
    );
  }

  Widget _starRow(
    String raw,
    double fontSize,
    ThemeData theme, {
    required _StarKind kind,
  }) {
    final hua = _siHuaSuffix(raw);
    final base = hua != null ? raw.substring(0, raw.length - 1) : raw;
    final letter = hua != null ? _siHuaLetter(hua) : '';

    final Color textColor;
    switch (kind) {
      case _StarKind.main:
        textColor = theme.colorScheme.onSurface;
      case _StarKind.lucky:
        textColor = const Color(0xFF2874A6);
      case _StarKind.bad:
        textColor = const Color(0xFFC0392B);
      case _StarKind.minor:
        if (base == '禄存') {
          textColor = const Color(0xFF2E7D32);
        } else if (base == '天马') {
          textColor = const Color(0xFFD68910);
        } else if (base == '红鸾' || base == '天喜' || base == '天姚') {
          textColor = const Color(0xFFC2185B);
        } else {
          textColor = theme.colorScheme.onSurfaceVariant;
        }
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 1),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              base,
              style: TextStyle(
                fontSize: fontSize,
                fontWeight:
                    kind == _StarKind.main ? FontWeight.w700 : FontWeight.w600,
                color: textColor,
                height: 1.15,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (letter.isNotEmpty) ...[
            const SizedBox(width: 2.5),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 0.5),
              decoration: BoxDecoration(
                color: _siHuaBgColor(letter),
                borderRadius: BorderRadius.circular(3),
              ),
              child: Text(
                letter,
                style: TextStyle(
                  fontSize: (fontSize * 0.78).clamp(7.5, 10.0),
                  fontWeight: FontWeight.w900,
                  color: _siHuaFgColor(letter),
                  height: 1.05,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String? _siHuaSuffix(String name) {
    if (name.isEmpty) return null;
    final last = name[name.length - 1];
    if ('禄权科忌'.contains(last)) return last;
    return null;
  }
}

enum _StarKind { main, lucky, minor, bad }

/// 绘制北派钦天四化箭头:
/// 1) 离心自化: 从本宫指向外边框之外 (上排↑ / 下排↓ / 左列← / 右列→) 并标 A/B/C/D;
/// 2) 向心四化: 从对宫内角跨越中心 2x2 区域指向本宫内角并标 A/B/C/D.
class _QinTianArrowsPainter extends CustomPainter {
  final Map<String, Map<String, dynamic>> byZhi;
  final double leftOffset;
  final double topOffset;
  final double cellW;
  final double cellH;
  final Color lineColor;

  _QinTianArrowsPainter({
    required this.byZhi,
    required this.leftOffset,
    required this.topOffset,
    required this.cellW,
    required this.cellH,
    required this.lineColor,
  });

  static String _letterFromTag(String tag) {
    if (tag.endsWith('禄')) return 'A';
    if (tag.endsWith('权')) return 'B';
    if (tag.endsWith('科')) return 'C';
    if (tag.endsWith('忌')) return 'D';
    return '';
  }

  Rect _cellRect(int zhiIdx) {
    final pos = ZiWeiChartWidget._zhiToCell[zhiIdx]!;
    return Rect.fromLTWH(
      leftOffset + pos.$2 * cellW,
      topOffset + pos.$1 * cellH,
      cellW,
      cellH,
    );
  }

  Offset _innerAnchor(int zhiIdx) {
    final r = _cellRect(zhiIdx);
    final pos = ZiWeiChartWidget._zhiToCell[zhiIdx]!;
    final row = pos.$1;
    final col = pos.$2;
    double x = r.center.dx;
    double y = r.center.dy;
    if (col == 0) x = r.right;
    if (col == 3) x = r.left;
    if (row == 0) y = r.bottom;
    if (row == 3) y = r.top;
    return Offset(x, y);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = lineColor
      ..strokeWidth = 1.05
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    for (var zhiIdx = 0; zhiIdx < 12; zhiIdx++) {
      final zhi = ZiWeiChartWidget._zhiOrder[zhiIdx];
      final palace = byZhi[zhi];
      if (palace == null) continue;
      final r = _cellRect(zhiIdx);
      final pos = ZiWeiChartWidget._zhiToCell[zhiIdx]!;
      final row = pos.$1;
      final col = pos.$2;

      // 1. 离心自化外指箭头
      final liXin = ((palace['liXinSiHua'] as List?) ?? const []).cast<String>();
      for (var k = 0; k < liXin.length; k++) {
        final letter = _letterFromTag(liXin[k]);
        if (letter.isEmpty) continue;
        final spread = (k - (liXin.length - 1) / 2) * 14.0;
        Offset start;
        Offset end;
        Offset labelPos;
        if (row == 0) {
          // 顶排向上射出
          final x = r.center.dx + spread;
          start = Offset(x, r.top + 8);
          end = Offset(x, r.top - 12);
          labelPos = Offset(end.dx + 4, end.dy - 2);
        } else if (row == 3) {
          // 底排向下射出
          final x = r.center.dx + spread;
          start = Offset(x, r.bottom - 8);
          end = Offset(x, r.bottom + 12);
          labelPos = Offset(end.dx - 11, end.dy - 10);
        } else if (col == 0) {
          // 左列向左射出
          final y = r.top + cellH * 0.35 + spread;
          start = Offset(r.left + 8, y);
          end = Offset(r.left - 12, y);
          labelPos = Offset(end.dx - 2, end.dy - 12);
        } else {
          // 右列向右射出
          final y = r.top + cellH * 0.35 + spread;
          start = Offset(r.right - 8, y);
          end = Offset(r.right + 12, y);
          labelPos = Offset(end.dx - 4, end.dy - 12);
        }
        _drawArrow(canvas, paint, start, end);
        _drawText(canvas, letter, labelPos);
      }

      // 2. 向心四化跨中宫连线 (对宫 → 本宫)
      final xiangXin =
          ((palace['xiangXinSiHua'] as List?) ?? const []).cast<String>();
      if (xiangXin.isNotEmpty) {
        final letters = xiangXin.map(_letterFromTag).where((l) => l.isNotEmpty).join(' ');
        if (letters.isNotEmpty) {
          final oppIdx = (zhiIdx + 6) % 12;
          final from = _innerAnchor(oppIdx);
          final to = _innerAnchor(zhiIdx);
          final dir = to - from;
          final dist = dir.distance;
          if (dist > 12) {
            final unit = dir / dist;
            final pStart = from + unit * 6;
            final pEnd = to - unit * 4;
            _drawArrow(canvas, paint, pStart, pEnd);
            final labelAnchor = pEnd - unit * 16 + Offset(-unit.dy * 9, unit.dx * 9);
            _drawText(canvas, letters, labelAnchor);
          }
        }
      }
    }
  }

  void _drawArrow(Canvas canvas, Paint paint, Offset from, Offset to) {
    canvas.drawLine(from, to, paint);
    final angle = math.atan2(to.dy - from.dy, to.dx - from.dx);
    const headLen = 5.5;
    const headAngle = 0.52;
    final p1 = Offset(
      to.dx - headLen * math.cos(angle - headAngle),
      to.dy - headLen * math.sin(angle - headAngle),
    );
    final p2 = Offset(
      to.dx - headLen * math.cos(angle + headAngle),
      to.dy - headLen * math.sin(angle + headAngle),
    );
    canvas.drawLine(to, p1, paint);
    canvas.drawLine(to, p2, paint);
  }

  void _drawText(Canvas canvas, String text, Offset pos) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          color: lineColor,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, pos);
  }

  @override
  bool shouldRepaint(covariant _QinTianArrowsPainter oldDelegate) =>
      oldDelegate.byZhi != byZhi ||
      oldDelegate.cellW != cellW ||
      oldDelegate.lineColor != lineColor;
}
