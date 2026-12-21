// 真太阳时 (apparent solar time) 修正.
//
// 八字传统排盘要的是用户出生地的"真太阳时", 不是手表上的标准时。
// 手表时间和真太阳时的差异由两部分组成:
//
// 1. 经度修正 (与时区中心经度的差):
//    时区中心 = tzHours × 15°. 用户实际经度差 Δlon 度, 时间差 4 × Δlon 分钟.
//    例: 北京时间中心 = 120°E. 乌鲁木齐 ~87°E, 差 33°, 即手表时间快 132 分钟.
//    所以乌鲁木齐 12:00 北京时间 = 真太阳时 ~9:48.
//
// 2. 均时差 (Equation of Time, EoT):
//    地球公转椭圆 + 自转轴倾斜, 导致"日晷正午"在不同日期与"钟表正午"差 ±16 分钟.
//    跟地点无关, 只跟日期 (年内日序) 有关.
//    用 Whitman 近似公式 (1 分钟以内精度, 八字够用):
//      B = 2π × (N - 81) / 365     (N 是年内日序 1-365)
//      EoT = 9.87·sin(2B) - 7.53·cos(B) - 1.5·sin(B)   (分钟)
//
// 总修正: solar = clock - (tzMeridian - lonUser) × 4 + EoT
//   其中 (tzMeridian - lonUser) > 0 表示用户在时区中心以西, 真太阳时落后于钟表.
//
// 中国全境统一用北京时间, 国土横跨 ~60°, 所以境内修正幅度从 0 到 ~132 分钟都有.
// 其它国家也存在, 只是单国跨度小; 西班牙用 CET 慢 ~75 分钟; 法国 ~50 分钟.

import 'dart:math' as math;

import 'astrology_cities.dart';

/// 修正信息. 调用方拿到修正后的 DateTime 和明细 (用于 UI 显示和 LLM prompt 注明).
class SolarCorrection {
  final DateTime original;        // 用户填的钟表时间
  final DateTime corrected;       // 修正后的真太阳时
  final int offsetMinutes;        // corrected - original, 分钟 (带符号)
  final double longitudeMinutes;  // 经度部分
  final double eotMinutes;        // 均时差部分
  final String? city;             // 命中的城市名 (没找到为 null)
  final String? note;             // 用户能看懂的说明

  const SolarCorrection({
    required this.original,
    required this.corrected,
    required this.offsetMinutes,
    required this.longitudeMinutes,
    required this.eotMinutes,
    this.city,
    this.note,
  });

  bool get applied => city != null;

  /// 没找到城市 → identity (修正 = 0).
  factory SolarCorrection.skip(DateTime clock, String reason) {
    return SolarCorrection(
      original: clock,
      corrected: clock,
      offsetMinutes: 0,
      longitudeMinutes: 0,
      eotMinutes: 0,
      city: null,
      note: reason,
    );
  }
}

/// 均时差 (分钟). N 为年内日序 1-365 (闰年 1-366).
/// Whitman 1996 近似, 精度 ~1 min, 八字时柱跨 2 小时, 足够.
double _equationOfTimeMinutes(int dayOfYear) {
  final b = 2 * math.pi * (dayOfYear - 81) / 365.0;
  return 9.87 * math.sin(2 * b)
       - 7.53 * math.cos(b)
       - 1.5 * math.sin(b);
}

/// dayOfYear: 1 月 1 日 = 1.
int _dayOfYear(DateTime dt) {
  return dt.difference(DateTime(dt.year)).inDays + 1;
}

/// 给定钟表时间和城市, 返回修正信息.
/// city 为 null (没找到) → 原样返回, applied=false.
SolarCorrection correctToSolarTime(DateTime clockTime, City? city) {
  if (city == null) {
    return SolarCorrection.skip(clockTime, '未提供/未识别出生地, 按钟表时间排盘');
  }
  final tzMeridian = city.tzHours * 15.0;
  // 时区中心以东为正; 用户在中心以东 → 真太阳时快于钟表
  final lonOffsetMin = (city.lon - tzMeridian) * 4.0;
  final eotMin = _equationOfTimeMinutes(_dayOfYear(clockTime));
  final totalMin = lonOffsetMin + eotMin;
  // 用 round 避免 0.5 分钟漂移
  final corrected = clockTime.add(
    Duration(seconds: (totalMin * 60).round()),
  );
  final sign = totalMin >= 0 ? '+' : '';
  final note = '${city.name}: 经度 ${city.lon.toStringAsFixed(2)}°, '
      '时区中心 ${tzMeridian.toStringAsFixed(0)}°  →  '
      '修正 $sign${totalMin.toStringAsFixed(1)} 分钟 '
      '(经度 ${lonOffsetMin.toStringAsFixed(1)} + 均时差 ${eotMin.toStringAsFixed(1)})';
  return SolarCorrection(
    original: clockTime,
    corrected: corrected,
    offsetMinutes: (totalMin).round(),
    longitudeMinutes: lonOffsetMin,
    eotMinutes: eotMin,
    city: city.name,
    note: note,
  );
}

/// 便捷封装: 给定 ymdhm 和 birthplace 文本, 返回修正结果.
/// birthplace 可以是城市名 / 别名 / "lat,lon" / "lat,lon,tz" / 空.
SolarCorrection correctFromInputs({
  required int year,
  required int month,
  required int day,
  required int hour,
  required int minute,
  required String birthplace,
}) {
  final clock = DateTime(year, month, day, hour, minute);
  if (birthplace.trim().isEmpty) {
    return SolarCorrection.skip(clock, '未填出生地, 按钟表时间排盘');
  }
  final city = findCity(birthplace) ?? parseLatLon(birthplace);
  if (city == null) {
    return SolarCorrection.skip(clock,
        '"$birthplace" 未识别为城市/坐标, 按钟表时间排盘 (可填 "上海" 或 "31.23,121.47")');
  }
  return correctToSolarTime(clock, city);
}

const List<String> _hourZhiLabels = [
  '子', '丑', '寅', '卯', '辰', '巳', '午', '未', '申', '酉', '戌', '亥',
];

int _hourToZhiIndex(int hour) {
  if (hour == 23 || hour == 0) return 0;
  return (hour + 1) ~/ 2;
}

/// 跨时辰交界风险评估结果 (用于天府置信度校准与双时辰提示).
class HourBoundaryRisk {
  final bool hasRisk;
  final String primaryZhi;
  final String? alternateZhi;
  final String reason;
  final double confidencePenalty;

  const HourBoundaryRisk({
    required this.hasRisk,
    required this.primaryZhi,
    this.alternateZhi,
    this.reason = '',
    this.confidencePenalty = 0.0,
  });

  Map<String, dynamic> toJson() => {
        'hasRisk': hasRisk,
        'primaryZhi': primaryZhi,
        if (alternateZhi != null) 'alternateZhi': alternateZhi,
        'reason': reason,
        'confidencePenalty': confidencePenalty,
      };
}

/// 检测真太阳时修正跨时辰、距离奇点数交界 ±12 分钟内、或宽泛国名靠近交界的风险.
HourBoundaryRisk checkHourBoundaryRisk({
  required DateTime clockTime,
  required SolarCorrection correction,
  required String rawPlace,
}) {
  final rawZhiIdx = _hourToZhiIndex(clockTime.hour);
  final eff = correction.corrected;
  final effZhiIdx = _hourToZhiIndex(eff.hour);
  final primaryZhi = _hourZhiLabels[effZhiIdx];

  // 1. 钟表时间与真太阳时落在不同时辰
  if (correction.applied && rawZhiIdx != effZhiIdx) {
    final alt = _hourZhiLabels[rawZhiIdx];
    return HourBoundaryRisk(
      hasRisk: true,
      primaryZhi: primaryZhi,
      alternateZhi: alt,
      reason:
          '真太阳时修正 (${correction.offsetMinutes} 分钟) 跨越时辰交界：钟表属$alt时，真太阳时属$primaryZhi时。',
      confidencePenalty: 0.10,
    );
  }

  // 2. 距离奇数整点 (01:00/03:00/.../23:00) ±12 分钟内
  final minsFromMidnight = eff.hour * 60 + eff.minute;
  int minDist = 999;
  int nearestBoundaryHour = 1;
  for (var bh = 1; bh <= 25; bh += 2) {
    final bMin = bh * 60;
    final dist = (minsFromMidnight - bMin).abs();
    if (dist < minDist) {
      minDist = dist;
      nearestBoundaryHour = bh % 24;
    }
  }
  final dist23 = (minsFromMidnight - 23 * 60).abs();
  final distWrap = (minsFromMidnight + 60).abs(); // 00:xx 距前日 23:00
  if (dist23 < minDist) {
    minDist = dist23;
    nearestBoundaryHour = 23;
  }
  if (distWrap < minDist) {
    minDist = distWrap;
    nearestBoundaryHour = 23;
  }

  if (minDist <= 12) {
    final before = eff.subtract(const Duration(minutes: 20));
    final after = eff.add(const Duration(minutes: 20));
    final zBefore = _hourZhiLabels[_hourToZhiIndex(before.hour)];
    final zAfter = _hourZhiLabels[_hourToZhiIndex(after.hour)];
    final alt = zBefore != primaryZhi ? zBefore : zAfter;
    return HourBoundaryRisk(
      hasRisk: true,
      primaryZhi: primaryZhi,
      alternateZhi: alt,
      reason:
          '出生时间距 $nearestBoundaryHour:00 时辰交界仅 $minDist 分钟，存在跨入$alt时的可能。',
      confidencePenalty: 0.08,
    );
  }

  // 3. 宽泛国名/区域未做经度修正，且处于某时辰前 30 分钟或后 30 分钟
  final lowPlace = rawPlace.trim().toLowerCase();
  const broadRegions = {'usa', 'malaysia', '中国', '大陆', '美国', '马来西亚', '台湾', '广东'};
  if (!correction.applied && broadRegions.contains(lowPlace) && minDist <= 35) {
    final altIdx = (eff.hour % 2 == 1)
        ? (effZhiIdx + 11) % 12
        : (effZhiIdx + 1) % 12;
    return HourBoundaryRisk(
      hasRisk: true,
      primaryZhi: primaryZhi,
      alternateZhi: _hourZhiLabels[altIdx],
      reason:
          '出生地仅精确到「$rawPlace」未作经度修正，若真太阳时偏移超过 $minDist 分钟可能跨入${_hourZhiLabels[altIdx]}时。',
      confidencePenalty: 0.06,
    );
  }

  return HourBoundaryRisk(
    hasRisk: false,
    primaryZhi: primaryZhi,
    reason: '时辰落点居中，无明显交界漂移风险。',
  );
}
