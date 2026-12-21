// 奇门遁甲洛书九宫盘 (1:1 复刻 Tianfu 专业九宫视图: 外圈方位八卦/马星/空亡/月令旺相 + 实时用神/日干高亮).

import 'package:flutter/material.dart';

import '../../core/bazi_rules.dart';

class QiMenChartWidget extends StatelessWidget {
  final Map<String, dynamic> chart;
  final Color accent;
  /// 实时问事模式下高亮命主日干宫与事项用神宫.
  final int? highlightSelfPalace;
  final int? highlightUseGodPalace;
  final String? useGodLabel;
  final bool isLiveQuery;

  const QiMenChartWidget({
    super.key,
    required this.chart,
    required this.accent,
    this.highlightSelfPalace,
    this.highlightUseGodPalace,
    this.useGodLabel,
    this.isLiveQuery = false,
  });

  /// 洛书标准排布顺序 (行主序 3x3: 巽4 离9 坤2 / 震3 中5 兑7 / 艮8 坎1 乾6).
  static const List<int> _luoshuOrder = [4, 9, 2, 3, 5, 7, 8, 1, 6];

  static Color _wuxingColor(String? el) => switch (el) {
        '木' => const Color(0xFF2E7D32),
        '火' => const Color(0xFFC0392B),
        '土' => const Color(0xFF9C7B52),
        '金' => const Color(0xFFE09F24),
        '水' => const Color(0xFF2B6CB0),
        _ => const Color(0xFF475569),
      };

  static String _shortStar(String s) {
    if (s.startsWith('天芮')) return '芮 禽';
    if (s.startsWith('天') && s.length >= 2) return s.substring(1, 2);
    return s;
  }

  static Color _starColor(String s) {
    if (s.contains('蓬')) return _wuxingColor('水');
    if (s.contains('任') || s.contains('芮') || s.contains('禽')) {
      return _wuxingColor('土');
    }
    if (s.contains('冲') || s.contains('辅')) return _wuxingColor('木');
    if (s.contains('英')) return _wuxingColor('火');
    if (s.contains('柱') || s.contains('心')) return _wuxingColor('金');
    return const Color(0xFF475569);
  }

  static String _shortDoor(String d) => d.isNotEmpty ? d[0] : '';

  static Color _doorColor(String d) => switch (d) {
        '休门' => _wuxingColor('水'),
        '生门' || '死门' => _wuxingColor('土'),
        '伤门' || '杜门' => _wuxingColor('木'),
        '景门' => _wuxingColor('火'),
        '惊门' || '开门' => _wuxingColor('金'),
        _ => const Color(0xFF475569),
      };

  static String _shortDeity(String g) => switch (g) {
        '值符' => '符',
        '腾蛇' => '蛇',
        '太阴' => '阴',
        '六合' => '合',
        '白虎' => '虎',
        '玄武' => '武',
        '九地' => '地',
        '九天' => '天',
        _ => g,
      };

  static Color _deityColor(String g) => switch (g) {
        '值符' || '九地' => _wuxingColor('土'),
        '腾蛇' => _wuxingColor('火'),
        '太阴' || '白虎' || '九天' => _wuxingColor('金'),
        '六合' => _wuxingColor('木'),
        '玄武' => _wuxingColor('水'),
        _ => const Color(0xFF475569),
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final rawPalaces = ((chart['palaces'] as List?) ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final byNum = <int, Map<String, dynamic>>{
      for (final p in rawPalaces) (p['palaceNumber'] as int): p,
    };
    final globalPatterns =
        ((chart['globalPatterns'] as List?) ?? const []).cast<String>();
    final horsePalace = (chart['horsePalace'] as int?) ?? 4;
    final hourVoidBranches =
        ((chart['hourVoidBranches'] as List?) ?? const []).cast<String>();
    final monthCommand = (chart['monthCommandLabel'] as String?) ?? '';

    final borderCol = theme.colorScheme.outlineVariant.withValues(alpha: 0.78);
    final compassStyle = TextStyle(
      fontSize: 10.5,
      fontWeight: FontWeight.w700,
      color: theme.colorScheme.onSurfaceVariant,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isLiveQuery || globalPatterns.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (isLiveQuery)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: accent.withValues(alpha: 0.35)),
                    ),
                    child: Text(
                      '实时奇门 · ${chart['effectiveDateTime'] ?? ''} · ${chart['dunLabel'] ?? ''}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: accent,
                      ),
                    ),
                  ),
                if (highlightUseGodPalace != null &&
                    (useGodLabel ?? '').isNotEmpty)
                  _legendChip('用神: $useGodLabel', Colors.teal.shade700),
                if (highlightSelfPalace != null)
                  _legendChip(
                      '日干: ${chart['dayGan'] ?? ''}', Colors.indigo.shade600),
                for (final gp in globalPatterns)
                  _legendChip(gp, theme.colorScheme.error),
              ],
            ),
          ),
        // 顶方位条: SE · 巽 · S · 离 · SW
        Row(
          children: [
            SizedBox(
              width: 24,
              child: Text('SE', style: compassStyle, textAlign: TextAlign.center),
            ),
            Expanded(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _trigramTag('☴ 巽', horse: horsePalace == 4, theme: theme),
                  Text('S', style: compassStyle),
                  _trigramTag('☲ 离', horse: horsePalace == 9, theme: theme),
                ],
              ),
            ),
            SizedBox(
              width: 26,
              child: Text('SW', style: compassStyle, textAlign: TextAlign.center),
            ),
          ],
        ),
        const SizedBox(height: 3),
        // 主九宫格 + 左右方位条
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // 左侧方位 E + 震/马
            SizedBox(
              width: 24,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  Text('E', style: compassStyle),
                  const SizedBox(height: 4),
                  Text(
                    '☳\n震',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 9.5,
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.15,
                    ),
                  ),
                  if (horsePalace == 3 || horsePalace == 8)
                    Text('马',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: Colors.amber.shade800,
                        )),
                ],
              ),
            ),
            // 3x3 九宫框
            Expanded(
              child: LayoutBuilder(
                builder: (ctx, c) {
                  final cellW = c.maxWidth / 3;
                  final cellH = (cellW * 0.96).clamp(86.0, 128.0);
                  return Container(
                    decoration: BoxDecoration(
                      color: isDark
                          ? theme.colorScheme.surfaceContainerLow
                          : Colors.white,
                      border: Border.all(color: borderCol, width: 1.0),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Column(
                      children: [
                        for (var row = 0; row < 3; row++)
                          Row(
                            children: [
                              for (var col = 0; col < 3; col++)
                                Expanded(
                                  child: SizedBox(
                                    height: cellH,
                                    child: _buildCell(
                                      context,
                                      byNum[_luoshuOrder[row * 3 + col]],
                                      row: row,
                                      col: col,
                                      borderCol: borderCol,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
            // 右侧方位 W + 坤/兑/乾空亡标记
            SizedBox(
              width: 26,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  Text('☷\n坤',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 9.5,
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.1,
                      )),
                  const SizedBox(height: 10),
                  Text('W', style: compassStyle),
                  Text('☱\n兑',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 9.5,
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.1,
                      )),
                  const SizedBox(height: 10),
                  if (hourVoidBranches.isNotEmpty)
                    Text(
                      '${hourVoidBranches.first}\n空',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.amber.shade800,
                        height: 1.1,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 3),
        // 底方位条: NE · 月令旺相 · N · 空亡 · NW
        Row(
          children: [
            SizedBox(
              width: 24,
              child: Text('NE', style: compassStyle, textAlign: TextAlign.center),
            ),
            Expanded(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _trigramTag('☶ 艮', horse: horsePalace == 8, theme: theme),
                  Text(
                    monthCommand.isNotEmpty
                        ? '$monthCommand · N'
                        : 'N · ${chart['dunLabel'] ?? ''}',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    hourVoidBranches.length > 1
                        ? '${hourVoidBranches[1]}空'
                        : '☰ 乾',
                    style: TextStyle(
                      fontSize: 10,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              width: 26,
              child: Text('NW', style: compassStyle, textAlign: TextAlign.center),
            ),
          ],
        ),
      ],
    );
  }

  Widget _trigramTag(
    String text, {
    required bool horse,
    required ThemeData theme,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          text,
          style: TextStyle(
            fontSize: 10,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        if (horse)
          Padding(
            padding: const EdgeInsets.only(left: 3),
            child: Text(
              '马',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: Colors.amber.shade800,
              ),
            ),
          ),
      ],
    );
  }

  Widget _legendChip(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  Widget _buildCell(
    BuildContext context,
    Map<String, dynamic>? p, {
    required int row,
    required int col,
    required Color borderCol,
  }) {
    final theme = Theme.of(context);
    if (p == null) return const SizedBox.shrink();
    final num = p['palaceNumber'] as int;

    final cellBorder = Border(
      top: row > 0 ? BorderSide(color: borderCol, width: 0.7) : BorderSide.none,
      left: col > 0 ? BorderSide(color: borderCol, width: 0.7) : BorderSide.none,
    );

    if (num == 5) {
      return Container(
        decoration: BoxDecoration(
          border: cellBorder,
          color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.22),
        ),
        padding: const EdgeInsets.all(6),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '${chart["yearGz"] ?? ""} ${chart["monthGz"] ?? ""} ${chart["dayGz"] ?? ""} ${chart["hourGz"] ?? ""}',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ),
            const SizedBox(height: 5),
            Text(
              '值符：${chart["zhiFuStar"] ?? ""}',
              style: TextStyle(
                fontSize: 10.5,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '值使：${chart["zhiShiDoor"] ?? ""}',
              style: TextStyle(
                fontSize: 10.5,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              (chart['dunLabel'] as String?) ?? '',
              style: TextStyle(
                fontSize: 9.5,
                color: accent,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );
    }

    final isSelf = highlightSelfPalace == num;
    final isUseGod = highlightUseGodPalace == num;
    final flags = ((p['flags'] as List?) ?? const []).cast<String>();
    final hasTomb = flags.any((f) => f.contains('入墓'));
    final hasXing = flags.any((f) => f.contains('击刑'));
    final hasPo = flags.any((f) => f.contains('门迫'));
    final hasVoid = flags.any((f) => f.contains('时旬空'));
    final hasHorse = flags.any((f) => f.contains('驿马'));

    final star = (p['star'] as String?) ?? '';
    final door = (p['door'] as String?) ?? '';
    final deity = (p['deity'] as String?) ?? '';
    final hStem = (p['heavenStem'] as String?) ?? '';
    final carry = (p['heavenCarryStem'] as String?) ?? '';
    final eStem = (p['earthStem'] as String?) ?? '';

    final Color? highlightBg = isUseGod
        ? Colors.teal.withValues(alpha: 0.11)
        : (isSelf ? Colors.indigo.withValues(alpha: 0.10) : null);

    return Container(
      decoration: BoxDecoration(
        color: highlightBg,
        border: isUseGod || isSelf
            ? Border.all(
                color: isUseGod ? Colors.teal.shade600 : Colors.indigo.shade500,
                width: 1.6,
              )
            : cellBorder,
      ),
      padding: const EdgeInsets.fromLTRB(7, 5, 7, 5),
      child: Stack(
        children: [
          Row(
            children: [
              // 左侧三行: 九星 / 八门 / 八神
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      _shortStar(star),
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: _starColor(star),
                        height: 1.1,
                      ),
                    ),
                    Text(
                      _shortDoor(door),
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: _doorColor(door),
                        height: 1.1,
                      ),
                    ),
                    Text(
                      _shortDeity(deity),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: _deityColor(deity),
                        height: 1.1,
                      ),
                    ),
                  ],
                ),
              ),
              // 右侧两行: 天盘干(含寄干) / 地盘干
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (carry.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: Text(
                            carry,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: _wuxingColor(ganElement[carry])
                                  .withValues(alpha: 0.8),
                            ),
                          ),
                        ),
                      Text(
                        hStem,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: _wuxingColor(ganElement[hStem]),
                          height: 1.15,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    eStem,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: _wuxingColor(ganElement[eStem]),
                      height: 1.15,
                    ),
                  ),
                ],
              ),
            ],
          ),
          // 顶部角标 (用神/日干/马/空)
          if (isUseGod || isSelf || hasHorse || hasVoid)
            Positioned(
              right: 0,
              top: 0,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isUseGod)
                    _dotBadge(useGodLabel ?? '用神', Colors.teal.shade700),
                  if (isSelf) _dotBadge('日干', Colors.indigo.shade600),
                  if (!isUseGod && !isSelf && hasHorse)
                    _dotBadge('马', Colors.amber.shade800),
                  if (!isUseGod && !isSelf && hasVoid)
                    _dotBadge('空', Colors.grey.shade600),
                ],
              ),
            ),
          // 右下角微标 (墓/刑/迫)
          if (hasTomb || hasXing || hasPo)
            Positioned(
              right: 0,
              bottom: 0,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (hasTomb) _circleBadge('墓', theme),
                  if (hasXing) _circleBadge('刑', theme, warn: true),
                  if (hasPo) _circleBadge('迫', theme, warn: true),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _dotBadge(String text, Color color) {
    return Container(
      margin: const EdgeInsets.only(left: 2),
      padding: const EdgeInsets.symmetric(horizontal: 3.5, vertical: 0.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(
        text.length > 2 ? text.substring(0, 2) : text,
        style: TextStyle(
          fontSize: 8.5,
          fontWeight: FontWeight.w800,
          color: color,
          height: 1.1,
        ),
      ),
    );
  }

  Widget _circleBadge(String ch, ThemeData theme, {bool warn = false}) {
    final c = warn ? Colors.red.shade600 : theme.colorScheme.onSurfaceVariant;
    return Container(
      margin: const EdgeInsets.only(left: 2),
      width: 14,
      height: 14,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: c.withValues(alpha: 0.14),
        border: Border.all(color: c.withValues(alpha: 0.45), width: 0.7),
      ),
      child: Text(
        ch,
        style: TextStyle(
          fontSize: 8.5,
          fontWeight: FontWeight.w700,
          color: c,
          height: 1,
        ),
      ),
    );
  }
}
