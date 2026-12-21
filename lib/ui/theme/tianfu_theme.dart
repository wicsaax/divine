// 像素级复刻 Tianfu Agent 极简单色炭黑 / 宣纸浅白双主题设计系统
// 色彩、圆角、阴影、思考时间轴层级与五行/紫微星曜色值均对齐实测 CSS Token.

import 'package:flutter/material.dart';

class TianfuPalette extends ThemeExtension<TianfuPalette> {
  final Color screen;
  final Color sidebar;
  final Color surface;
  final Color drawerContent;
  final Color hover;
  final Color border;
  final Color borderSubtle;
  final Color foreground;
  final Color mutedForeground;
  final Color placeholder;
  final Color primaryPillBg;
  final Color primaryPillFg;
  final Color brandAmber;
  final Color thinkingAction;
  final Color thinkingStep;
  final Color thinkingBody;
  final Color thinkingSummary;
  final Color thinkingLine;
  final Color userBubbleBg;
  final Color chipSelectedBg;

  // 五行精准色值
  final Color wood;
  final Color fire;
  final Color earth;
  final Color metal;
  final Color water;

  // 紫微星曜精准色值
  final Color ziweiMainStar;
  final Color ziweiLuckyStar;
  final Color ziweiLucunStar;
  final Color ziweiBadStar;
  final Color ziweiMinorStar;
  final Color ziweiArrow;

  const TianfuPalette({
    required this.screen,
    required this.sidebar,
    required this.surface,
    required this.drawerContent,
    required this.hover,
    required this.border,
    required this.borderSubtle,
    required this.foreground,
    required this.mutedForeground,
    required this.placeholder,
    required this.primaryPillBg,
    required this.primaryPillFg,
    required this.brandAmber,
    required this.thinkingAction,
    required this.thinkingStep,
    required this.thinkingBody,
    required this.thinkingSummary,
    required this.thinkingLine,
    required this.userBubbleBg,
    required this.chipSelectedBg,
    required this.wood,
    required this.fire,
    required this.earth,
    required this.metal,
    required this.water,
    required this.ziweiMainStar,
    required this.ziweiLuckyStar,
    required this.ziweiLucunStar,
    required this.ziweiBadStar,
    required this.ziweiMinorStar,
    required this.ziweiArrow,
  });

  static const TianfuPalette dark = TianfuPalette(
    screen: Color(0xFF121212),
    sidebar: Color(0xFF121212),
    surface: Color(0xFF1C1C1C),
    drawerContent: Color(0xFF181818),
    hover: Color(0xFF242424),
    border: Color(0xFF333333),
    borderSubtle: Color(0xFF262626),
    foreground: Color(0xFFDBDBDB),
    mutedForeground: Color(0xFF969BA3),
    placeholder: Color(0xFF6B7078),
    primaryPillBg: Color(0xFFEBEBEB),
    primaryPillFg: Color(0xFF121212),
    brandAmber: Color(0xFFC47D31),
    thinkingAction: Color(0xD6DBDBDB),
    thinkingStep: Color(0xC7DBDBDB),
    thinkingBody: Color(0xA8DBDBDB),
    thinkingSummary: Color(0x94DBDBDB),
    thinkingLine: Color(0x1FDBDBDB),
    userBubbleBg: Color(0xFF262626),
    chipSelectedBg: Color(0xFF4D4D4D),
    wood: Color(0xFF568D56),
    fire: Color(0xFFCE5C5C),
    earth: Color(0xFFD8A279),
    metal: Color(0xFFF4CC74),
    water: Color(0xFF527CDD),
    ziweiMainStar: Color(0xFF6BA7FF),
    ziweiLuckyStar: Color(0xFF5DD39E),
    ziweiLucunStar: Color(0xFF00B894),
    ziweiBadStar: Color(0xFFFD79A8),
    ziweiMinorStar: Color(0xFF969BA3),
    ziweiArrow: Color(0x88DBDBDB),
  );

  static const TianfuPalette light = TianfuPalette(
    screen: Color(0xFFF5F5F5),
    sidebar: Color(0xFFF5F5F5),
    surface: Color(0xFFFFFFFF),
    drawerContent: Color(0xFFFFFFFF),
    hover: Color(0xFFEEEEEE),
    border: Color(0xFFE5E5E5),
    borderSubtle: Color(0xFFECECEC),
    foreground: Color(0xFF313131),
    mutedForeground: Color(0xFF737373),
    placeholder: Color(0xFF9B9B9B),
    primaryPillBg: Color(0xFF1F1F1F),
    primaryPillFg: Color(0xFFFFFFFF),
    brandAmber: Color(0xFFC47D31),
    thinkingAction: Color(0xD6313131),
    thinkingStep: Color(0xC7313131),
    thinkingBody: Color(0xA8313131),
    thinkingSummary: Color(0x94313131),
    thinkingLine: Color(0x1F313131),
    userBubbleBg: Color(0xFFECECEC),
    chipSelectedBg: Color(0xFFE0E0E0),
    wood: Color(0xFF2E7D32),
    fire: Color(0xFFC0392B),
    earth: Color(0xFF9C7B52),
    metal: Color(0xFFD4961C),
    water: Color(0xFF2B6CB0),
    ziweiMainStar: Color(0xFF1F2937),
    ziweiLuckyStar: Color(0xFF2563EB),
    ziweiLucunStar: Color(0xFF15803D),
    ziweiBadStar: Color(0xFFC81E4E),
    ziweiMinorStar: Color(0xFF64748B),
    ziweiArrow: Color(0xFF7D8590),
  );

  Color wuxingColor(String? el) => switch (el) {
        '木' => wood,
        '火' => fire,
        '土' => earth,
        '金' => metal,
        '水' => water,
        _ => mutedForeground,
      };

  static TianfuPalette of(BuildContext context) {
    final ext = Theme.of(context).extension<TianfuPalette>();
    if (ext != null) return ext;
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }

  @override
  TianfuPalette copyWith({
    Color? screen,
    Color? sidebar,
    Color? surface,
    Color? drawerContent,
    Color? hover,
    Color? border,
    Color? borderSubtle,
    Color? foreground,
    Color? mutedForeground,
    Color? placeholder,
    Color? primaryPillBg,
    Color? primaryPillFg,
    Color? brandAmber,
    Color? thinkingAction,
    Color? thinkingStep,
    Color? thinkingBody,
    Color? thinkingSummary,
    Color? thinkingLine,
    Color? userBubbleBg,
    Color? chipSelectedBg,
    Color? wood,
    Color? fire,
    Color? earth,
    Color? metal,
    Color? water,
    Color? ziweiMainStar,
    Color? ziweiLuckyStar,
    Color? ziweiLucunStar,
    Color? ziweiBadStar,
    Color? ziweiMinorStar,
    Color? ziweiArrow,
  }) =>
      TianfuPalette(
        screen: screen ?? this.screen,
        sidebar: sidebar ?? this.sidebar,
        surface: surface ?? this.surface,
        drawerContent: drawerContent ?? this.drawerContent,
        hover: hover ?? this.hover,
        border: border ?? this.border,
        borderSubtle: borderSubtle ?? this.borderSubtle,
        foreground: foreground ?? this.foreground,
        mutedForeground: mutedForeground ?? this.mutedForeground,
        placeholder: placeholder ?? this.placeholder,
        primaryPillBg: primaryPillBg ?? this.primaryPillBg,
        primaryPillFg: primaryPillFg ?? this.primaryPillFg,
        brandAmber: brandAmber ?? this.brandAmber,
        thinkingAction: thinkingAction ?? this.thinkingAction,
        thinkingStep: thinkingStep ?? this.thinkingStep,
        thinkingBody: thinkingBody ?? this.thinkingBody,
        thinkingSummary: thinkingSummary ?? this.thinkingSummary,
        thinkingLine: thinkingLine ?? this.thinkingLine,
        userBubbleBg: userBubbleBg ?? this.userBubbleBg,
        chipSelectedBg: chipSelectedBg ?? this.chipSelectedBg,
        wood: wood ?? this.wood,
        fire: fire ?? this.fire,
        earth: earth ?? this.earth,
        metal: metal ?? this.metal,
        water: water ?? this.water,
        ziweiMainStar: ziweiMainStar ?? this.ziweiMainStar,
        ziweiLuckyStar: ziweiLuckyStar ?? this.ziweiLuckyStar,
        ziweiLucunStar: ziweiLucunStar ?? this.ziweiLucunStar,
        ziweiBadStar: ziweiBadStar ?? this.ziweiBadStar,
        ziweiMinorStar: ziweiMinorStar ?? this.ziweiMinorStar,
        ziweiArrow: ziweiArrow ?? this.ziweiArrow,
      );

  @override
  TianfuPalette lerp(ThemeExtension<TianfuPalette>? other, double t) {
    if (other is! TianfuPalette) return this;
    return TianfuPalette(
      screen: Color.lerp(screen, other.screen, t)!,
      sidebar: Color.lerp(sidebar, other.sidebar, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      drawerContent: Color.lerp(drawerContent, other.drawerContent, t)!,
      hover: Color.lerp(hover, other.hover, t)!,
      border: Color.lerp(border, other.border, t)!,
      borderSubtle: Color.lerp(borderSubtle, other.borderSubtle, t)!,
      foreground: Color.lerp(foreground, other.foreground, t)!,
      mutedForeground: Color.lerp(mutedForeground, other.mutedForeground, t)!,
      placeholder: Color.lerp(placeholder, other.placeholder, t)!,
      primaryPillBg: Color.lerp(primaryPillBg, other.primaryPillBg, t)!,
      primaryPillFg: Color.lerp(primaryPillFg, other.primaryPillFg, t)!,
      brandAmber: Color.lerp(brandAmber, other.brandAmber, t)!,
      thinkingAction: Color.lerp(thinkingAction, other.thinkingAction, t)!,
      thinkingStep: Color.lerp(thinkingStep, other.thinkingStep, t)!,
      thinkingBody: Color.lerp(thinkingBody, other.thinkingBody, t)!,
      thinkingSummary: Color.lerp(thinkingSummary, other.thinkingSummary, t)!,
      thinkingLine: Color.lerp(thinkingLine, other.thinkingLine, t)!,
      userBubbleBg: Color.lerp(userBubbleBg, other.userBubbleBg, t)!,
      chipSelectedBg: Color.lerp(chipSelectedBg, other.chipSelectedBg, t)!,
      wood: Color.lerp(wood, other.wood, t)!,
      fire: Color.lerp(fire, other.fire, t)!,
      earth: Color.lerp(earth, other.earth, t)!,
      metal: Color.lerp(metal, other.metal, t)!,
      water: Color.lerp(water, other.water, t)!,
      ziweiMainStar: Color.lerp(ziweiMainStar, other.ziweiMainStar, t)!,
      ziweiLuckyStar: Color.lerp(ziweiLuckyStar, other.ziweiLuckyStar, t)!,
      ziweiLucunStar: Color.lerp(ziweiLucunStar, other.ziweiLucunStar, t)!,
      ziweiBadStar: Color.lerp(ziweiBadStar, other.ziweiBadStar, t)!,
      ziweiMinorStar: Color.lerp(ziweiMinorStar, other.ziweiMinorStar, t)!,
      ziweiArrow: Color.lerp(ziweiArrow, other.ziweiArrow, t)!,
    );
  }
}

class TianfuTheme {
  static ThemeData build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final p = isDark ? TianfuPalette.dark : TianfuPalette.light;
    final scheme = ColorScheme(
      brightness: brightness,
      primary: p.brandAmber,
      onPrimary: Colors.white,
      secondary: p.foreground,
      onSecondary: p.screen,
      error: const Color(0xFFEF4444),
      onError: Colors.white,
      surface: p.screen,
      onSurface: p.foreground,
      surfaceContainerLowest: p.screen,
      surfaceContainerLow: p.surface,
      surfaceContainer: p.surface,
      surfaceContainerHigh: p.hover,
      surfaceContainerHighest: p.hover,
      onSurfaceVariant: p.mutedForeground,
      outline: p.border,
      outlineVariant: p.borderSubtle,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: p.screen,
      dividerColor: p.border,
      extensions: [p],
      appBarTheme: AppBarTheme(
        backgroundColor: p.screen,
        foregroundColor: p.foreground,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: p.border, width: 0.9),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: p.border),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.primaryPillBg,
          foregroundColor: p.primaryPillFg,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: p.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: p.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: p.foreground.withValues(alpha: 0.45)),
        ),
        filled: true,
        fillColor: p.surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return isDark ? const Color(0xFF121212) : Colors.white;
          }
          return p.mutedForeground;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return p.primaryPillBg;
          }
          return p.hover;
        }),
        trackOutlineColor: WidgetStateProperty.all(p.border),
      ),
    );
  }
}

/// 极简几何节点品牌图标 (复刻 Tianfu 的五点互联几何徽标, 品牌仍为 divine).
class DivineNodeMark extends StatelessWidget {
  final double size;
  final Color? color;

  const DivineNodeMark({super.key, this.size = 24, this.color});

  @override
  Widget build(BuildContext context) {
    final c = color ?? TianfuPalette.of(context).foreground;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _DivineNodePainter(c)),
    );
  }
}

class _DivineNodePainter extends CustomPainter {
  final Color color;
  _DivineNodePainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = Paint()
      ..color = color
      ..strokeWidth = (w * 0.085).clamp(1.3, 2.8)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final center = Offset(w * 0.5, h * 0.5);
    final top = Offset(w * 0.5, h * 0.16);
    final bottom = Offset(w * 0.5, h * 0.84);
    final left = Offset(w * 0.16, h * 0.5);
    final right = Offset(w * 0.84, h * 0.5);
    final rCenter = w * 0.13;
    final rOuter = w * 0.09;

    // 十字连线（跳过圆圈内部）
    canvas.drawLine(
      Offset(center.dx, top.dy + rOuter),
      Offset(center.dx, center.dy - rCenter),
      stroke,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy + rCenter),
      Offset(center.dx, bottom.dy - rOuter),
      stroke,
    );
    canvas.drawLine(
      Offset(left.dx + rOuter, center.dy),
      Offset(center.dx - rCenter, center.dy),
      stroke,
    );
    canvas.drawLine(
      Offset(center.dx + rCenter, center.dy),
      Offset(right.dx - rOuter, center.dy),
      stroke,
    );

    canvas.drawCircle(center, rCenter, stroke);
    canvas.drawCircle(top, rOuter, stroke);
    canvas.drawCircle(bottom, rOuter, stroke);
    canvas.drawCircle(left, rOuter, stroke);
    canvas.drawCircle(right, rOuter, stroke);
  }

  @override
  bool shouldRepaint(covariant _DivineNodePainter oldDelegate) =>
      oldDelegate.color != color;
}
