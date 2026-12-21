// 子平八字确定性规则引擎 (纯 Dart, 零 Flutter 依赖).
//
// 提供天府 Agent 所需的原子级确定性八字规则计算:
//   - 四柱藏干(本气/中气/余气)、纳音、十二长生、旬空(空亡)
//   - 天干五合/相冲，地支六冲/六合/三合/半合/三会/相刑/六害/墓库
//   - 日主旺衰量化 (得令/得地/得生/得助 + 调候) 与喜用神/忌神推导
//   - 高信噪比核心神煞 (剔除低价值杂煞)
//   - 任意目标年份 大运 × 流年 × 原局 动态作用分析与多候选年份应期打分对比

import 'package:lunar/lunar.dart';

const List<String> baziGans = [
  '甲', '乙', '丙', '丁', '戊', '己', '庚', '辛', '壬', '癸',
];
const List<String> baziZhis = [
  '子', '丑', '寅', '卯', '辰', '巳', '午', '未', '申', '酉', '戌', '亥',
];

const Map<String, String> ganElement = {
  '甲': '木', '乙': '木',
  '丙': '火', '丁': '火',
  '戊': '土', '己': '土',
  '庚': '金', '辛': '金',
  '壬': '水', '癸': '水',
};

const Map<String, bool> ganIsYang = {
  '甲': true, '乙': false,
  '丙': true, '丁': false,
  '戊': true, '己': false,
  '庚': true, '辛': false,
  '壬': true, '癸': false,
};

const Map<String, String> zhiElement = {
  '寅': '木', '卯': '木',
  '巳': '火', '午': '火',
  '辰': '土', '丑': '土', '戌': '土', '未': '土',
  '申': '金', '酉': '金',
  '亥': '水', '子': '水',
};

/// 地支藏干 [本气, 中气?, 余气?]
const Map<String, List<String>> zhiHiddenGans = {
  '子': ['癸'],
  '丑': ['己', '癸', '辛'],
  '寅': ['甲', '丙', '戊'],
  '卯': ['乙'],
  '辰': ['戊', '乙', '癸'],
  '巳': ['丙', '庚', '戊'],
  '午': ['丁', '己'],
  '未': ['己', '丁', '乙'],
  '申': ['庚', '壬', '戊'],
  '酉': ['辛'],
  '戌': ['戊', '辛', '丁'],
  '亥': ['壬', '甲'],
};

const Map<String, String> _generates = {
  '木': '火',
  '火': '土',
  '土': '金',
  '金': '水',
  '水': '木',
};

const Map<String, String> _controls = {
  '木': '土',
  '土': '水',
  '水': '火',
  '火': '金',
  '金': '木',
};

const Map<String, String> _generatedBy = {
  '木': '水',
  '火': '木',
  '土': '火',
  '金': '土',
  '水': '金',
};

const Map<String, String> _controlledBy = {
  '木': '金',
  '火': '水',
  '土': '木',
  '金': '火',
  '水': '土',
};

/// 根据日主天干计算任意天干对应的十神名称.
String tenGodOf(String dayMaster, String targetGan) {
  final dmEl = ganElement[dayMaster];
  final tgEl = ganElement[targetGan];
  if (dmEl == null || tgEl == null) return '';
  final samePolarity = ganIsYang[dayMaster] == ganIsYang[targetGan];
  if (dmEl == tgEl) return samePolarity ? '比肩' : '劫财';
  if (_generates[dmEl] == tgEl) return samePolarity ? '食神' : '伤官';
  if (_controls[dmEl] == tgEl) return samePolarity ? '偏财' : '正财';
  if (_controlledBy[dmEl] == tgEl) return samePolarity ? '七杀' : '正官';
  if (_generatedBy[dmEl] == tgEl) return samePolarity ? '偏印' : '正印';
  return '';
}

/// 60 甲子序号 (0..59), 无效返回 -1.
int ganZhiIndex(String gz) {
  if (gz.length < 2) return -1;
  final g = baziGans.indexOf(gz[0]);
  final z = baziZhis.indexOf(gz[1]);
  if (g < 0 || z < 0) return -1;
  for (var i = 0; i < 60; i++) {
    if (i % 10 == g && i % 12 == z) return i;
  }
  return -1;
}

/// 旬空 (空亡两地支).
List<String> xunKongOf(String gz) {
  final idx = ganZhiIndex(gz);
  if (idx < 0) return const [];
  final xunStart = idx - (idx % 10);
  // 甲子旬空戌亥 (10,11), 甲戌旬空申酉 (8,9), ...
  final startZhi = xunStart % 12;
  final k1 = (startZhi + 10) % 12;
  final k2 = (startZhi + 11) % 12;
  return [baziZhis[k1], baziZhis[k2]];
}

class _PairRule {
  final String a;
  final String b;
  final String label;
  final String? resultElement;
  const _PairRule(this.a, this.b, this.label, [this.resultElement]);
  bool matches(String x, String y) => (x == a && y == b) || (x == b && y == a);
}

const List<_PairRule> _ganHeRules = [
  _PairRule('甲', '己', '甲己合化土', '土'),
  _PairRule('乙', '庚', '乙庚合化金', '金'),
  _PairRule('丙', '辛', '丙辛合化水', '水'),
  _PairRule('丁', '壬', '丁壬合化木', '木'),
  _PairRule('戊', '癸', '戊癸合化火', '火'),
];

const List<_PairRule> _ganChongRules = [
  _PairRule('甲', '庚', '甲庚相冲'),
  _PairRule('乙', '辛', '乙辛相冲'),
  _PairRule('丙', '壬', '丙壬相冲'),
  _PairRule('丁', '癸', '丁癸相冲'),
];

const List<_PairRule> _zhiChongRules = [
  _PairRule('子', '午', '子午冲'),
  _PairRule('丑', '未', '丑未冲'),
  _PairRule('寅', '申', '寅申冲'),
  _PairRule('卯', '酉', '卯酉冲'),
  _PairRule('辰', '戌', '辰戌冲'),
  _PairRule('巳', '亥', '巳亥冲'),
];

const List<_PairRule> _zhiHeRules = [
  _PairRule('子', '丑', '子丑合土', '土'),
  _PairRule('寅', '亥', '寅亥合木', '木'),
  _PairRule('卯', '戌', '卯戌合火', '火'),
  _PairRule('辰', '酉', '辰酉合金', '金'),
  _PairRule('巳', '申', '巳申合水', '水'),
  _PairRule('午', '未', '午未合土', '土'),
];

const List<_PairRule> _zhiHaiRules = [
  _PairRule('子', '未', '子未相害'),
  _PairRule('丑', '午', '丑午相害'),
  _PairRule('寅', '巳', '寅巳相害'),
  _PairRule('卯', '辰', '卯辰相害'),
  _PairRule('申', '亥', '申亥相害'),
  _PairRule('酉', '戌', '酉戌相害'),
];

const List<List<String>> _sanHeGroups = [
  ['申', '子', '辰', '水'],
  ['寅', '午', '戌', '火'],
  ['巳', '酉', '丑', '金'],
  ['亥', '卯', '未', '木'],
];

const List<List<String>> _sanHuiGroups = [
  ['寅', '卯', '辰', '木'],
  ['巳', '午', '未', '火'],
  ['申', '酉', '戌', '金'],
  ['亥', '子', '丑', '水'],
];

const Map<String, String> _graveElements = {
  '辰': '水土库',
  '戌': '火库',
  '丑': '金库',
  '未': '木库',
};

const Map<String, List<String>> _tianYiGuiRen = {
  '甲': ['丑', '未'],
  '戊': ['丑', '未'],
  '庚': ['丑', '未'],
  '乙': ['子', '申'],
  '己': ['子', '申'],
  '丙': ['亥', '酉'],
  '丁': ['亥', '酉'],
  '壬': ['卯', '巳'],
  '癸': ['卯', '巳'],
  '辛': ['午', '寅'],
};

const Map<String, String> _luShen = {
  '甲': '寅', '乙': '卯', '丙': '巳', '丁': '午', '戊': '巳',
  '己': '午', '庚': '申', '辛': '酉', '壬': '亥', '癸': '子',
};

const Map<String, String> _yangRen = {
  '甲': '卯', '乙': '寅', '丙': '午', '丁': '巳', '戊': '午',
  '己': '巳', '庚': '酉', '辛': '申', '壬': '子', '癸': '亥',
};

const Map<String, String> _wenChang = {
  '甲': '巳', '乙': '午', '丙': '申', '丁': '酉', '戊': '申',
  '己': '酉', '庚': '亥', '辛': '子', '壬': '寅', '癸': '卯',
};

/// 红鸾 / 天喜 (按年支索引 0..11)
const List<String> _hongLuanByYearZhi = [
  '卯', '寅', '丑', '子', '亥', '戌', '酉', '申', '未', '午', '巳', '辰',
];
const List<String> _tianXiByYearZhi = [
  '酉', '申', '未', '午', '巳', '辰', '卯', '寅', '丑', '子', '亥', '戌',
];

String _yiMaOf(String zhi) {
  if (const ['申', '子', '辰'].contains(zhi)) return '寅';
  if (const ['寅', '午', '戌'].contains(zhi)) return '申';
  if (const ['巳', '酉', '丑'].contains(zhi)) return '亥';
  return '巳';
}

String _taoHuaOf(String zhi) {
  if (const ['申', '子', '辰'].contains(zhi)) return '酉';
  if (const ['寅', '午', '戌'].contains(zhi)) return '卯';
  if (const ['巳', '酉', '丑'].contains(zhi)) return '午';
  return '子';
}

String _huaGaiOf(String zhi) {
  if (const ['申', '子', '辰'].contains(zhi)) return '辰';
  if (const ['寅', '午', '戌'].contains(zhi)) return '戌';
  if (const ['巳', '酉', '丑'].contains(zhi)) return '丑';
  return '未';
}

class BaziRuleEngine {
  /// 基于 EightChar + 基础 extras 生成完整的原局确定性规则分析包.
  static Map<String, dynamic> analyzeNatal({
    required EightChar ec,
    required bool timeKnown,
    required String gender,
    required List<Map<String, dynamic>> daYun,
  }) {
    final yearGz = ec.getYear();
    final monthGz = ec.getMonth();
    final dayGz = ec.getDay();
    final hourGz = timeKnown ? ec.getTime() : '';
    final dm = dayGz[0];

    final pillars = <String, String>{
      '年柱': yearGz,
      '月柱': monthGz,
      '日柱': dayGz,
      if (hourGz.isNotEmpty) '时柱': hourGz,
    };

    final hiddenDetails = <String, List<Map<String, String>>>{};
    for (final entry in pillars.entries) {
      final zhi = entry.value[1];
      final hiddens = zhiHiddenGans[zhi] ?? const [];
      hiddenDetails[entry.key] = [
        for (var i = 0; i < hiddens.length; i++)
          {
            'gan': hiddens[i],
            'tier': i == 0 ? '本气' : (i == 1 ? '中气' : '余气'),
            'shiShen': tenGodOf(dm, hiddens[i]),
            'element': ganElement[hiddens[i]] ?? '',
          },
      ];
    }

    final interactions = solveInteractions(pillars);
    final strength = quantifyStrengthAndYongShen(
      yearGz: yearGz,
      monthGz: monthGz,
      dayGz: dayGz,
      hourGz: hourGz,
    );
    final shenSha = computeHighSignalShenSha(
      yearGz: yearGz,
      monthGz: monthGz,
      dayGz: dayGz,
      hourGz: hourGz,
    );

    String safeCall(String Function() fn) {
      try {
        return fn();
      } catch (_) {
        return '';
      }
    }

    return {
      'dayMaster': dm,
      'dayMasterElement': ganElement[dm] ?? '',
      'naYin': {
        '年柱': safeCall(() => ec.getYearNaYin()),
        '月柱': safeCall(() => ec.getMonthNaYin()),
        '日柱': safeCall(() => ec.getDayNaYin()),
        if (timeKnown) '时柱': safeCall(() => ec.getTimeNaYin()),
      },
      'diShi': {
        '年柱': safeCall(() => ec.getYearDiShi()),
        '月柱': safeCall(() => ec.getMonthDiShi()),
        '日柱': safeCall(() => ec.getDayDiShi()),
        if (timeKnown) '时柱': safeCall(() => ec.getTimeDiShi()),
      },
      'taiYuan': safeCall(() => ec.getTaiYuan()),
      'xunKong': {
        '日柱空亡': xunKongOf(dayGz),
        '年柱空亡': xunKongOf(yearGz),
      },
      'hiddenStems': hiddenDetails,
      'interactions': interactions,
      'strength': strength,
      'shenSha': shenSha,
      'gender': gender,
      'daYunCount': daYun.length,
    };
  }

  /// 计算一组带标签的干支之间的刑冲合害/三合/三会/墓库.
  static Map<String, dynamic> solveInteractions(Map<String, String> labeledGz) {
    final entries = labeledGz.entries
        .where((e) => e.value.length >= 2)
        .toList();

    final ganHe = <String>[];
    final ganChong = <String>[];
    final zhiChong = <String>[];
    final zhiHe = <String>[];
    final zhiHai = <String>[];
    final zhiXing = <String>[];
    final sanHe = <String>[];
    final sanHui = <String>[];
    final graves = <String>[];

    for (var i = 0; i < entries.length; i++) {
      final z = entries[i].value[1];
      if (_graveElements.containsKey(z)) {
        graves.add('${entries[i].key}($z:${_graveElements[z]})');
      }
    }

    for (var i = 0; i < entries.length; i++) {
      for (var j = i + 1; j < entries.length; j++) {
        final k1 = entries[i].key;
        final k2 = entries[j].key;
        final g1 = entries[i].value[0];
        final g2 = entries[j].value[0];
        final z1 = entries[i].value[1];
        final z2 = entries[j].value[1];

        for (final r in _ganHeRules) {
          if (r.matches(g1, g2)) ganHe.add('$k1-$k2: ${r.label}');
        }
        for (final r in _ganChongRules) {
          if (r.matches(g1, g2)) ganChong.add('$k1-$k2: ${r.label}');
        }
        for (final r in _zhiChongRules) {
          if (r.matches(z1, z2)) zhiChong.add('$k1-$k2: ${r.label}');
        }
        for (final r in _zhiHeRules) {
          if (r.matches(z1, z2)) zhiHe.add('$k1-$k2: ${r.label}');
        }
        for (final r in _zhiHaiRules) {
          if (r.matches(z1, z2)) zhiHai.add('$k1-$k2: ${r.label}');
        }

        // 相刑
        if ((z1 == '子' && z2 == '卯') || (z1 == '卯' && z2 == '子')) {
          zhiXing.add('$k1-$k2: 子卯无礼之刑');
        } else if (z1 == z2 && const ['辰', '午', '酉', '亥'].contains(z1)) {
          zhiXing.add('$k1-$k2: $z1$z2自刑');
        } else if ((z1 == '寅' && z2 == '巳') ||
            (z1 == '巳' && z2 == '寅') ||
            (z1 == '巳' && z2 == '申') ||
            (z1 == '申' && z2 == '巳') ||
            (z1 == '寅' && z2 == '申') ||
            (z1 == '申' && z2 == '寅')) {
          zhiXing.add('$k1-$k2: $z1$z2相刑(无恩)');
        } else if ((z1 == '丑' && z2 == '戌') ||
            (z1 == '戌' && z2 == '丑') ||
            (z1 == '戌' && z2 == '未') ||
            (z1 == '未' && z2 == '戌') ||
            (z1 == '丑' && z2 == '未') ||
            (z1 == '未' && z2 == '丑')) {
          zhiXing.add('$k1-$k2: $z1$z2相刑(恃势)');
        }
      }
    }

    final zhiSet = entries.map((e) => e.value[1]).toSet();
    for (final grp in _sanHeGroups) {
      final a = grp[0], b = grp[1], c = grp[2], el = grp[3];
      if (zhiSet.contains(a) && zhiSet.contains(b) && zhiSet.contains(c)) {
        sanHe.add('$a$b$c三合$el局');
      } else if (zhiSet.contains(a) && zhiSet.contains(b)) {
        sanHe.add('$a$b半合$el局(生旺)');
      } else if (zhiSet.contains(b) && zhiSet.contains(c)) {
        sanHe.add('$b$c半合$el局(旺墓)');
      }
    }
    for (final grp in _sanHuiGroups) {
      if (zhiSet.contains(grp[0]) &&
          zhiSet.contains(grp[1]) &&
          zhiSet.contains(grp[2])) {
        sanHui.add('${grp[0]}${grp[1]}${grp[2]}三会${grp[3]}方');
      }
    }

    return {
      'ganHe': ganHe,
      'ganChong': ganChong,
      'zhiChong': zhiChong,
      'zhiHe': zhiHe,
      'zhiHai': zhiHai,
      'zhiXing': zhiXing,
      'sanHe': sanHe,
      'sanHui': sanHui,
      'graves': graves,
    };
  }

  /// 量化日主五行能量、旺衰档位、月令格局与喜用神/忌神.
  static Map<String, dynamic> quantifyStrengthAndYongShen({
    required String yearGz,
    required String monthGz,
    required String dayGz,
    required String hourGz,
  }) {
    final dm = dayGz[0];
    final dmEl = ganElement[dm]!;
    final resourceEl = _generatedBy[dmEl]!; // 印星
    final outputEl = _generates[dmEl]!; // 食伤
    final wealthEl = _controls[dmEl]!; // 财星
    final officerEl = _controlledBy[dmEl]!; // 官杀

    final scores = <String, double>{
      '木': 0, '火': 0, '土': 0, '金': 0, '水': 0,
    };

    void addHidden(String zhi, double totalWeight) {
      final h = zhiHiddenGans[zhi] ?? const [];
      if (h.isEmpty) return;
      final ratios = h.length == 1
          ? [1.0]
          : (h.length == 2 ? [0.7, 0.3] : [0.6, 0.25, 0.15]);
      for (var i = 0; i < h.length; i++) {
        final el = ganElement[h[i]];
        if (el != null) scores[el] = (scores[el] ?? 0) + totalWeight * ratios[i];
      }
    }

    // 权重分配: 月令 36, 日支 18, 年干 8, 年支 10, 月干 10, 时干 8, 时支 10 (总分 100)
    scores[ganElement[yearGz[0]]!] = scores[ganElement[yearGz[0]]!]! + 8;
    addHidden(yearGz[1], 10);
    scores[ganElement[monthGz[0]]!] = scores[ganElement[monthGz[0]]!]! + 10;
    addHidden(monthGz[1], 36);
    addHidden(dayGz[1], 18);
    if (hourGz.length >= 2) {
      scores[ganElement[hourGz[0]]!] = scores[ganElement[hourGz[0]]!]! + 8;
      addHidden(hourGz[1], 10);
    } else {
      // 缺时柱时将 18 分按现有比例归一化
      final sum = scores.values.fold<double>(0, (a, b) => a + b);
      if (sum > 0) {
        for (final k in scores.keys) {
          scores[k] = scores[k]! * (100.0 / sum);
        }
      }
    }

    final supportScore = (scores[dmEl]! + scores[resourceEl]!).round();
    final drainScore =
        (scores[outputEl]! + scores[wealthEl]! + scores[officerEl]!).round();

    final monthZhi = monthGz[1];
    final monthMainGan = (zhiHiddenGans[monthZhi] ?? const [''])[0];
    final monthMainEl = ganElement[monthMainGan] ?? '';
    final deLing = monthMainEl == dmEl || monthMainEl == resourceEl;

    final String level;
    final List<String> favorable;
    final List<String> unfavorable;
    final String pattern;

    if (supportScore >= 78) {
      level = '极旺(偏专旺倾向)';
      favorable = [outputEl, wealthEl, dmEl];
      unfavorable = [officerEl];
    } else if (supportScore >= 56) {
      level = '偏旺(身强)';
      favorable = [officerEl, wealthEl, outputEl];
      unfavorable = [resourceEl, dmEl];
    } else if (supportScore >= 44) {
      level = '中和(平衡)';
      // 缺者为用
      final sorted = scores.entries.toList()
        ..sort((a, b) => a.value.compareTo(b.value));
      favorable = [sorted[0].key, sorted[1].key];
      unfavorable = [sorted.last.key];
    } else if (supportScore >= 24) {
      level = '偏弱(身弱)';
      favorable = [resourceEl, dmEl];
      unfavorable = [officerEl, wealthEl, outputEl];
    } else {
      level = '极弱(从格倾向需结合气势验核)';
      favorable = [resourceEl, dmEl];
      unfavorable = [officerEl, wealthEl];
    }

    // 月令主气定格
    final monthShiShen = tenGodOf(dm, monthMainGan);
    if (monthShiShen == '比肩') {
      pattern = '建禄格';
    } else if (monthShiShen == '劫财') {
      pattern = '月劫/阳刃格';
    } else if (monthShiShen.isNotEmpty) {
      pattern = '$monthShiShen格';
    } else {
      pattern = '普通正格';
    }

    // 寒暖调候提示
    String tiaoHou = '气候平顺';
    if (const ['亥', '子', '丑'].contains(monthZhi)) {
      tiaoHou = '冬月寒湿，喜丙丁火暖局调候';
    } else if (const ['巳', '午', '未'].contains(monthZhi)) {
      tiaoHou = '夏月炎燥，喜壬癸水润局调候';
    }

    return {
      'dayMaster': dm,
      'dayMasterElement': dmEl,
      'supportScore': supportScore,
      'drainScore': drainScore,
      'deLing': deLing,
      'level': level,
      'pattern': pattern,
      'tiaoHou': tiaoHou,
      'favorableElements': favorable,
      'unfavorableElements': unfavorable,
      'elementScores': {
        for (final e in scores.entries) e.key: e.value.round(),
      },
    };
  }

  /// 提取高信噪比核心神煞.
  static Map<String, List<String>> computeHighSignalShenSha({
    required String yearGz,
    required String monthGz,
    required String dayGz,
    required String hourGz,
  }) {
    final dm = dayGz[0];
    final yearGan = yearGz[0];
    final yearZhi = yearGz[1];
    final dayZhi = dayGz[1];
    final pillarMap = <String, String>{
      '年支': yearGz[1],
      '月支': monthGz[1],
      '日支': dayGz[1],
      if (hourGz.length >= 2) '时支': hourGz[1],
    };

    final res = <String, List<String>>{};
    void add(String name, String where) {
      res.putIfAbsent(name, () => <String>[]);
      if (!res[name]!.contains(where)) res[name]!.add(where);
    }

    final guiRen = {...?_tianYiGuiRen[dm], ...?_tianYiGuiRen[yearGan]};
    final lu = _luShen[dm];
    final ren = _yangRen[dm];
    final wc = _wenChang[dm];
    final yiMaSet = {_yiMaOf(yearZhi), _yiMaOf(dayZhi)};
    final taoHuaSet = {_taoHuaOf(yearZhi), _taoHuaOf(dayZhi)};
    final huaGaiSet = {_huaGaiOf(yearZhi), _huaGaiOf(dayZhi)};
    final yzIdx = baziZhis.indexOf(yearZhi);
    final hongLuan = yzIdx >= 0 ? _hongLuanByYearZhi[yzIdx] : '';
    final tianXi = yzIdx >= 0 ? _tianXiByYearZhi[yzIdx] : '';

    for (final e in pillarMap.entries) {
      final pos = '${e.key}(${e.value})';
      if (guiRen.contains(e.value)) add('天乙贵人', pos);
      if (e.value == lu) add('禄神', pos);
      if (e.value == ren) add('羊刃', pos);
      if (e.value == wc) add('文昌', pos);
      if (yiMaSet.contains(e.value)) add('驿马', pos);
      if (taoHuaSet.contains(e.value)) add('桃花(咸池)', pos);
      if (huaGaiSet.contains(e.value)) add('华盖', pos);
      if (e.value == hongLuan) add('红鸾', pos);
      if (e.value == tianXi) add('天喜', pos);
    }

    if (const ['庚辰', '庚戌', '壬辰', '戊戌'].contains(dayGz)) {
      add('魁罡', '日柱($dayGz)');
    }
    if (const [
      '丙子', '丙午', '丁丑', '丁未', '戊寅', '戊申',
      '辛卯', '辛酉', '壬辰', '壬戌', '癸巳', '癸亥',
    ].contains(dayGz)) {
      add('阴差阳错', '日柱($dayGz)');
    }

    return res;
  }

  /// 根据公历目标年份, 确定性计算该年流年干支、所处大运、岁运原局交互与事件触发信号.
  static Map<String, dynamic> analyzeTargetYear(
    Map<String, dynamic> baziExtras,
    int targetYear,
  ) {
    final pillars = (baziExtras['pillars'] as Map).cast<String, dynamic>();
    final yearGz = (pillars['year'] as String?) ?? '';
    final monthGz = (pillars['month'] as String?) ?? '';
    final dayGz = (pillars['day'] as String?) ?? '';
    final hourGz = (pillars['hour'] as String?) ?? '';
    final dm = (baziExtras['dayMaster'] as String?) ?? dayGz[0];
    final gender = (baziExtras['gender'] as String?) ?? '';
    final birthdate = (baziExtras['birthdate'] as String?) ?? '';
    final birthYear = int.tryParse(birthdate.split('-').first) ?? 1990;
    final age = targetYear - birthYear + 1; // 传统虚岁

    // 定位流年干支 (取该年年中公历 6 月 15 日, 确在立春后)
    final lnGz = Solar.fromYmd(targetYear, 6, 15)
        .getLunar()
        .getEightChar()
        .getYear();
    final lnGan = lnGz[0];
    final lnZhi = lnGz[1];

    // 定位大运干支
    final daYunList =
        ((baziExtras['daYun'] as List?) ?? const []).cast<Map>();
    String activeDaYunGz = '(起运前)';
    String daYunRange = '';
    for (final d in daYunList) {
      final sy = d['startYear'] as int? ?? 0;
      final ey = d['endYear'] as int? ?? 0;
      if (targetYear >= sy && targetYear <= ey) {
        activeDaYunGz = (d['gz'] as String?) ?? '';
        daYunRange = '$sy-$ey';
        break;
      }
    }

    final natalPillars = <String, String>{
      '年柱': yearGz,
      '月柱': monthGz,
      '日柱': dayGz,
      if (hourGz.isNotEmpty) '时柱': hourGz,
    };

    final combined = <String, String>{
      ...natalPillars,
      if (activeDaYunGz.length == 2 && !activeDaYunGz.contains('起运'))
        '大运': activeDaYunGz,
      '流年': lnGz,
    };
    final interactions = solveInteractions(combined);

    // 仅提取涉及流年或大运的动态作用
    List<String> filterDynamic(List<dynamic> list) => list
        .cast<String>()
        .where((s) => s.contains('流年') || s.contains('大运'))
        .toList();

    final dynChong = filterDynamic(interactions['zhiChong'] as List);
    final dynHe = filterDynamic(interactions['zhiHe'] as List);
    final dynXing = filterDynamic(interactions['zhiXing'] as List);
    final dynHai = filterDynamic(interactions['zhiHai'] as List);
    final dynGanHe = filterDynamic(interactions['ganHe'] as List);
    final dynGanChong = filterDynamic(interactions['ganChong'] as List);

    final specialFlags = <String>[];
    if (activeDaYunGz == lnGz) specialFlags.add('岁运并临($lnGz)');
    for (final e in natalPillars.entries) {
      if (e.value == lnGz) specialFlags.add('流年伏吟${e.key}($lnGz)');
      if (activeDaYunGz == e.value) specialFlags.add('大运伏吟${e.key}($activeDaYunGz)');
      // 天克地冲检测
      final gClash = _ganChongRules.any((r) => r.matches(e.value[0], lnGan));
      final zClash = _zhiChongRules.any((r) => r.matches(e.value[1], lnZhi));
      if (gClash && zClash) {
        specialFlags.add('流年天克地冲${e.key}(${e.value}↔$lnGz)');
      }
    }

    // 喜忌匹配
    final ruleAnalysis = (baziExtras['ruleAnalysis'] as Map?) ??
        quantifyStrengthAndYongShen(
          yearGz: yearGz,
          monthGz: monthGz,
          dayGz: dayGz,
          hourGz: hourGz,
        );
    final strength = (ruleAnalysis['strength'] as Map?) ?? ruleAnalysis;
    final fav = ((strength['favorableElements'] as List?) ?? const [])
        .cast<String>();
    final unfav = ((strength['unfavorableElements'] as List?) ?? const [])
        .cast<String>();

    final lnGanEl = ganElement[lnGan] ?? '';
    final lnZhiEl = zhiElement[lnZhi] ?? '';
    final lnGanSS = tenGodOf(dm, lnGan);
    final lnZhiMainGan = (zhiHiddenGans[lnZhi] ?? const [''])[0];
    final lnZhiSS = tenGodOf(dm, lnZhiMainGan);

    final dyGanSS =
        activeDaYunGz.length == 2 ? tenGodOf(dm, activeDaYunGz[0]) : '';
    final dyZhiSS = activeDaYunGz.length == 2
        ? tenGodOf(dm, (zhiHiddenGans[activeDaYunGz[1]] ?? const [''])[0])
        : '';

    // 关键流年神煞触发 (红鸾/天喜/桃花/驿马/羊刃/墓库冲)
    final yearZhiIdx = baziZhis.indexOf(yearGz[1]);
    final triggers = <String>[];
    if (yearZhiIdx >= 0 && lnZhi == _hongLuanByYearZhi[yearZhiIdx]) {
      triggers.add('红鸾星动');
    }
    if (yearZhiIdx >= 0 && lnZhi == _tianXiByYearZhi[yearZhiIdx]) {
      triggers.add('天喜星动');
    }
    if (lnZhi == _taoHuaOf(yearGz[1]) || lnZhi == _taoHuaOf(dayGz[1])) {
      triggers.add('桃花流年');
    }
    if (lnZhi == _yiMaOf(yearGz[1]) || lnZhi == _yiMaOf(dayGz[1])) {
      triggers.add('驿马变动/迁移/出行');
    }
    if (lnZhi == _yangRen[dm]) {
      triggers.add('流年逢羊刃(防血光/冲动/手术)');
    }

    // 夫妻宫/配偶星/父母宫/子女宫专项引动标记
    final isMale = gender == '男' || gender.toLowerCase() == 'male';
    final spouseStars = isMale ? const ['正财', '偏财'] : const ['正官', '七杀'];
    final spousePalaceHit = dynHe.any((s) => s.contains('日柱')) ||
        dynChong.any((s) => s.contains('日柱')) ||
        dynXing.any((s) => s.contains('日柱'));
    final spouseStarPresent =
        spouseStars.contains(lnGanSS) || spouseStars.contains(lnZhiSS);
    if (spousePalaceHit) triggers.add('引动日支夫妻宫');
    if (spouseStarPresent) triggers.add('流年透配偶星($lnGanSS/$lnZhiSS)');
    if (dynChong.any((s) => s.contains('年柱') || s.contains('月柱')) ||
        dynXing.any((s) => s.contains('年柱') || s.contains('月柱'))) {
      triggers.add('冲刑年月父母祖辈宫');
    }
    if (dynChong.any((s) => s.contains('时柱')) ||
        dynHe.any((s) => s.contains('时柱'))) {
      triggers.add('引动时柱子女宫');
    }

    final favorability = (fav.contains(lnGanEl) ? 1 : 0) +
        (fav.contains(lnZhiEl) ? 1 : 0) -
        (unfav.contains(lnGanEl) ? 1 : 0) -
        (unfav.contains(lnZhiEl) ? 1 : 0);

    return {
      'year': targetYear,
      'nominalAge': age,
      'liuNian': lnGz,
      'liuNianShiShen': '$lnGanSS/$lnZhiSS',
      'liuNianElements': '$lnGanEl$lnZhiEl',
      'daYun': activeDaYunGz,
      'daYunRange': daYunRange,
      'daYunShiShen': dyGanSS.isNotEmpty ? '$dyGanSS/$dyZhiSS' : '',
      'favorabilityScore': favorability,
      'specialFlags': specialFlags,
      'dynamicChong': dynChong,
      'dynamicHe': dynHe,
      'dynamicXing': dynXing,
      'dynamicHai': dynHai,
      'dynamicGanHe': dynGanHe,
      'dynamicGanChong': dynGanChong,
      'sanHe': interactions['sanHe'],
      'triggers': triggers,
    };
  }

  /// 对多个候选年份按指定主题做八字应期强度横向打分对比.
  static Map<String, dynamic> compareCandidateYears(
    Map<String, dynamic> baziExtras,
    List<int> years,
    String topic,
  ) {
    final uniqueYears = years.toSet().toList()..sort();
    final rows = <Map<String, dynamic>>[];
    final gender = (baziExtras['gender'] as String?) ?? '';
    final isMale = gender == '男' || gender.toLowerCase() == 'male';

    for (final y in uniqueYears) {
      final info = analyzeTargetYear(baziExtras, y);
      final triggers = (info['triggers'] as List).cast<String>();
      final dynHe = (info['dynamicHe'] as List).cast<String>();
      final dynChong = (info['dynamicChong'] as List).cast<String>();
      final dynXing = (info['dynamicXing'] as List).cast<String>();
      final dynGanHe = (info['dynamicGanHe'] as List).cast<String>();
      final special = (info['specialFlags'] as List).cast<String>();
      final ss = info['liuNianShiShen'] as String;
      final fav = info['favorabilityScore'] as int;

      int topicScore = 0;
      final reasons = <String>[];

      if (topic == '婚姻') {
        if (dynHe.any((s) => s.contains('日柱'))) {
          topicScore += 4;
          reasons.add('流年合入夫妻宫');
        }
        if (dynGanHe.any((s) => s.contains('日柱'))) {
          topicScore += 3;
          reasons.add('日干逢天干五合');
        }
        if (triggers.contains('红鸾星动') || triggers.contains('天喜星动')) {
          topicScore += 3;
          reasons.add('红鸾/天喜星动');
        }
        if (triggers.any((t) => t.contains('配偶星'))) {
          topicScore += 3;
          reasons.add('流年见配偶星($ss)');
        }
        if (dynChong.any((s) => s.contains('日柱'))) {
          topicScore += 2;
          reasons.add('冲动夫妻宫(主婚动或变动)');
        }
        if (triggers.contains('桃花流年')) {
          topicScore += 1;
          reasons.add('桃花流年');
        }
      } else if (topic == '健康' || topic == '灾劫') {
        if (special.any((s) => s.contains('天克地冲') || s.contains('岁运并临'))) {
          topicScore += 5;
          reasons.add('岁运天克地冲/并临');
        }
        if (dynChong.isNotEmpty) {
          topicScore += 2 * dynChong.length;
          reasons.add('地支相冲(${dynChong.length}组)');
        }
        if (dynXing.isNotEmpty) {
          topicScore += 2;
          reasons.add('流年构刑');
        }
        if (fav < 0) {
          topicScore += 2;
          reasons.add('流年走忌神五行');
        }
        if (ss.contains('七杀') || ss.contains('伤官') || ss.contains('偏印')) {
          topicScore += 2;
          reasons.add('流年见凶神($ss)');
        }
        if (triggers.any((t) => t.contains('羊刃'))) {
          topicScore += 2;
          reasons.add('流年逢羊刃');
        }
      } else if (topic == '家庭') {
        if (dynChong.any((s) => s.contains('年柱') || s.contains('月柱'))) {
          topicScore += 4;
          reasons.add('流年冲动年月父母/祖辈宫');
        }
        if (dynXing.any((s) => s.contains('年柱') || s.contains('月柱'))) {
          topicScore += 3;
          reasons.add('流年刑动年月父母宫');
        }
        if (ss.contains('偏财') || ss.contains('正印') || ss.contains('偏印')) {
          topicScore += 2;
          reasons.add('透父母星($ss)');
        }
        if (special.any((s) => s.contains('年柱') || s.contains('月柱'))) {
          topicScore += 3;
          reasons.add('年月柱伏吟或天克地冲');
        }
      } else if (topic == '子女') {
        final childStars = isMale ? const ['正官', '七杀'] : const ['食神', '伤官'];
        if (dynHe.any((s) => s.contains('时柱')) ||
            dynChong.any((s) => s.contains('时柱'))) {
          topicScore += 4;
          reasons.add('流年引动时柱子女宫');
        }
        if (childStars.any((cs) => ss.contains(cs))) {
          topicScore += 3;
          reasons.add('流年透子女星($ss)');
        }
        if (triggers.contains('天喜星动') || triggers.contains('红鸾星动')) {
          topicScore += 2;
          reasons.add('天喜/红鸾添丁象');
        }
      } else if (topic == '事业' || topic == '财运' || topic == '学业') {
        if (fav > 0) {
          topicScore += 3;
          reasons.add('流年走喜用神');
        }
        if (topic == '学业' && (ss.contains('正印') || ss.contains('偏印') || ss.contains('食神'))) {
          topicScore += 3;
          reasons.add('印星/食神利学业考试($ss)');
        }
        if (topic == '财运' && (ss.contains('正财') || ss.contains('偏财') || ss.contains('食神'))) {
          topicScore += 3;
          reasons.add('财食生发($ss)');
        }
        if (topic == '事业' && (ss.contains('正官') || ss.contains('七杀') || ss.contains('正印'))) {
          topicScore += 3;
          reasons.add('官印相生($ss)');
        }
        if (triggers.any((t) => t.contains('驿马'))) {
          topicScore += 2;
          reasons.add('驿马变动/升迁/远行');
        }
      } else {
        topicScore = dynChong.length * 2 + dynHe.length + special.length * 3;
        if (special.isNotEmpty) reasons.addAll(special);
      }

      rows.add({
        ...info,
        'topicScore': topicScore,
        'topicReasons': reasons,
      });
    }

    rows.sort((a, b) => (b['topicScore'] as int).compareTo(a['topicScore'] as int));
    return {
      'topic': topic,
      'rankedYears': rows,
      'topYear': rows.isNotEmpty ? rows.first['year'] : null,
    };
  }

  // ==================== Tianfu 推理级深度八字算子 (流通/藏干暗战/病药/大运/流年) ====================

  static String _seasonState(String monthEl, String el) {
    if (el == monthEl) return '旺(当令)';
    if (_generates[monthEl] == el) return '相';
    if (_generatedBy[monthEl] == el) return '休';
    if (_controlledBy[monthEl] == el) return '囚';
    return '死(绝地)';
  }

  static bool _isWetEarth(String zhi) => zhi == '丑' || zhi == '辰';
  static bool _isDryEarth(String zhi) => zhi == '未' || zhi == '戌';

  static Map<String, String> _pillarsOf(Map<String, dynamic> baziExtras) {
    final p = (baziExtras['pillars'] as Map).cast<String, dynamic>();
    return {
      '年柱': (p['year'] as String?) ?? '',
      '月柱': (p['month'] as String?) ?? '',
      '日柱': (p['day'] as String?) ?? '',
      if (((p['hour'] as String?) ?? '').length >= 2) '时柱': p['hour'] as String,
    };
  }

  /// 1:1 复刻「分析流通 · 命主八字原局流通关系」:
  /// 输出月令主线、干支透藏、单柱坐支与盖头截脚、湿燥土辨析与全局寒暖燥湿流通链.
  static Map<String, dynamic> analyzeFlow(Map<String, dynamic> baziExtras) {
    final pillars = _pillarsOf(baziExtras);
    final monthGz = pillars['月柱'] ?? '';
    final dayGz = pillars['日柱'] ?? '';
    final dm = dayGz.isNotEmpty ? dayGz[0] : '';
    final dmEl = ganElement[dm] ?? '';
    final monthZhi = monthGz.length >= 2 ? monthGz[1] : '';
    final monthEl = zhiElement[monthZhi] ?? '';

    final revealedElements = <String, int>{};
    final hiddenOnlyElements = <String>{};
    final allBranchEls = <String>{};
    final pillarMechanics = <Map<String, dynamic>>[];

    for (final e in pillars.entries) {
      final gz = e.value;
      if (gz.length < 2) continue;
      final g = gz[0];
      final z = gz[1];
      final gEl = ganElement[g] ?? '';
      final zEl = zhiElement[z] ?? '';
      final hiddens = zhiHiddenGans[z] ?? const [];
      revealedElements[gEl] = (revealedElements[gEl] ?? 0) + 1;
      allBranchEls.add(zEl);
      for (final hg in hiddens) {
        final he = ganElement[hg];
        if (he != null) allBranchEls.add(he);
      }

      // 单柱上下关系 (盖头 / 截脚 / 坐生 / 湿燥土)
      String verticalRelation = '比和/通气';
      if (_controls[gEl] == zEl) {
        verticalRelation = '盖头($g$gEl克坐支$z$zEl及藏干${hiddens.join("/")})';
      } else if (_controls[zEl] == gEl) {
        verticalRelation = '截脚/坐克($g$gEl坐$z$zEl受克，根气虚浮)';
      } else if (_generates[zEl] == gEl) {
        verticalRelation = '坐生($z$zEl生$g$gEl)';
      } else if (_generates[gEl] == zEl) {
        verticalRelation = '坐泄($g$gEl生泄向$z$zEl)';
      }

      String earthNature = '';
      if (_isWetEarth(z)) {
        earthNature = '$z为湿土(生金、晦火、蓄水增湿)';
      } else if (_isDryEarth(z)) {
        earthNature = '$z为燥土(脆金、蓄火、燥湿制水)';
      }

      pillarMechanics.add({
        'pillar': e.key,
        'ganZhi': gz,
        'ganShiShen': e.key == '日柱' ? '日主' : tenGodOf(dm, g),
        'ganSeasonState': _seasonState(monthEl, gEl),
        'hiddenGans': hiddens,
        'verticalRelation': verticalRelation,
        if (earthNature.isNotEmpty) 'earthNature': earthNature,
      });
    }

    for (final el in allBranchEls) {
      if (!revealedElements.containsKey(el)) {
        hiddenOnlyElements.add(el);
      }
    }

    // 寒暖燥湿定性
    final zhiList = pillars.values.where((v) => v.length >= 2).map((v) => v[1]).toList();
    final wetCount = zhiList.where((z) => const ['亥', '子', '丑', '辰', '申'].contains(z)).length;
    final dryCount = zhiList.where((z) => const ['巳', '午', '未', '戌', '寅'].contains(z)).length;
    final hasRevealedFire = (revealedElements['火'] ?? 0) > 0;
    final fireSeason = _seasonState(monthEl, '火');
    String climateNote;
    if (wetCount >= 3 && (monthEl == '金' || monthEl == '水')) {
      climateNote = hasRevealedFire && (fireSeason.contains('囚') || fireSeason.contains('死') || fireSeason.contains('休'))
          ? '金水寒湿偏重：虽天干见火，但火在$monthZhi月失令且缺少强根，暖局之力有限，喜有根之火暖局、燥土调湿、木来导水生火。'
          : '金水寒湿偏重，急需木火暖局流通。';
    } else if (dryCount >= 3 && (monthEl == '火' || monthEl == '土')) {
      climateNote = '火土炎燥偏显，喜壬癸水润局调候。';
    } else {
      climateNote = '寒暖燥湿相对均衡，顺月令主线看生泄流通即可。';
    }

    // 生泄主线判断
    final outletEl = _generates[monthEl] ?? '';
    final outletHasSource = allBranchEls.contains(outletEl) || revealedElements.containsKey(outletEl);
    final outletRevealed = revealedElements.containsKey(outletEl);
    final flowChain = outletHasSource
        ? '$monthZhi月$monthEl当令为主线 → $monthEl旺顺生$outletEl(${outletRevealed ? "已透干清流" : "有源但藏支未透，需看地支合会引出与土之制泄"})'
        : '$monthZhi月$monthEl当令为主线，原局缺$outletEl泄秀，需看克制或比劫帮扶流通。';

    // 精确天干通根表 (检出每个透干在四柱地支中的本气/中气/余气根, 以及根支是否被冲或盖头)
    final allBranches = <String, ({String stem, String zhi, bool isCapped})>{};
    for (final e in pillars.entries) {
      if (e.value.length < 2) continue;
      final g = e.value[0];
      final z = e.value[1];
      allBranches[e.key] = (
        stem: g,
        zhi: z,
        isCapped: _controls[ganElement[g]] == zhiElement[z],
      );
    }
    final clashedBranches = <String>{};
    final bList = allBranches.values.map((v) => v.zhi).toList();
    for (var i = 0; i < bList.length; i++) {
      for (var j = i + 1; j < bList.length; j++) {
        if (_zhiChongRules.any((r) => r.matches(bList[i], bList[j]))) {
          clashedBranches.add(bList[i]);
          clashedBranches.add(bList[j]);
        }
      }
    }

    final stemRoots = <Map<String, dynamic>>[];
    for (final e in pillars.entries) {
      final gz = e.value;
      if (gz.length < 2) continue;
      final g = gz[0];
      final gEl = ganElement[g] ?? '';
      final roots = <String>[];
      var hasUnbrokenMain = false;
      var hasMainOrMid = false;
      var anyRootInjured = false;

      for (final be in allBranches.entries) {
        final z = be.value.zhi;
        final hiddens = zhiHiddenGans[z] ?? const [];
        for (var idx = 0; idx < hiddens.length; idx++) {
          final hg = hiddens[idx];
          if (ganElement[hg] == gEl) {
            final tier = idx == 0 ? '本气根' : (idx == 1 ? '中气根' : '余气根');
            final flags = <String>[];
            if (be.value.isCapped) flags.add('被${be.value.stem}盖头');
            if (clashedBranches.contains(z)) flags.add('逢冲动摇');
            final injured = flags.isNotEmpty;
            if (idx <= 1) {
              hasMainOrMid = true;
              if (!injured && idx == 0) hasUnbrokenMain = true;
            }
            if (injured) anyRootInjured = true;
            roots.add(
              '${be.key}$z中$hg($tier${flags.isNotEmpty ? '·${flags.join('且')}' : ''})',
            );
          }
        }
      }

      String rootStatus;
      if (hasUnbrokenMain) {
        rootStatus = '得强根';
      } else if (hasMainOrMid && anyRootInjured) {
        rootStatus = '根气受制/受冲';
      } else if (hasMainOrMid) {
        rootStatus = '得中气根';
      } else if (roots.isNotEmpty) {
        rootStatus = '仅余气微根';
      } else {
        rootStatus = '虚浮无根';
      }

      stemRoots.add({
        'pillar': e.key,
        'stem': g,
        'element': gEl,
        'shiShen': e.key == '日柱' ? '日主' : tenGodOf(dm, g),
        'seasonState': _seasonState(monthEl, gEl),
        'roots': roots,
        'rootStatus': rootStatus,
      });
    }

    return {
      'monthCommand': '$monthZhi月 ($monthEl当令)',
      'dayMasterState': '$dm($dmEl) 在 $monthZhi月 处${_seasonState(monthEl, dmEl)}',
      'fiveElementSeasonStates': {
        for (final el in const ['木', '火', '土', '金', '水'])
          el: _seasonState(monthEl, el),
      },
      'revealedElements': revealedElements,
      'hiddenOnlyElements': hiddenOnlyElements.toList(),
      'flowChain': flowChain,
      'climateBalance': climateNote,
      'pillarMechanics': pillarMechanics,
      'stemRoots': stemRoots,
    };
  }

  /// 枚举原局所有成对/成组干支作用 (含争合、六冲+半刑、月令偏向六合、半合、半会).
  static List<Map<String, dynamic>> enumeratePairInteractions(
    Map<String, dynamic> baziExtras,
  ) {
    final pillars = _pillarsOf(baziExtras);
    final entries = pillars.entries.where((e) => e.value.length >= 2).toList();
    final monthZhi = (pillars['月柱'] ?? '子').length >= 2 ? pillars['月柱']![1] : '子';
    final monthEl = zhiElement[monthZhi] ?? '';
    final dm = (baziExtras['dayMaster'] as String?) ?? '';

    final pairs = <Map<String, dynamic>>[];

    // 1. 天干五合 & 争合检测
    final ganCounts = <String, List<String>>{};
    for (final e in entries) {
      ganCounts.putIfAbsent(e.value[0], () => []).add(e.key);
    }
    for (final r in _ganHeRules) {
      final posA = ganCounts[r.a] ?? const [];
      final posB = ganCounts[r.b] ?? const [];
      if (posA.isEmpty || posB.isEmpty) continue;
      final isContested = posA.length >= 2 || posB.length >= 2;
      final resEl = r.resultElement ?? '';
      final monthSupports = resEl == monthEl || _generates[monthEl] == resEl;
      final resRevealed = ganCounts.keys.any((g) => ganElement[g] == resEl);
      final trulyTransforms = !isContested && monthSupports && resRevealed;

      final name = isContested ? '${r.a}${r.b}争合' : '${r.a}${r.b}相合';
      final effect = trulyTransforms
          ? '${posA.join("与")}(${r.a})与${posB.join("与")}(${r.b})相合，得$monthZhi月令助化$resEl气。'
          : '${posA.join("与")}(${r.a})与${posB.join("与")}(${r.b})${isContested ? "争合" : "相合"}，'
              '但$monthZhi月化$resEl之气不足(未成真化)，只作合绊牵制看：'
              '${tenGodOf(dm, r.a).isEmpty ? r.a : "${r.a}(${tenGodOf(dm, r.a)})"}与'
              '${tenGodOf(dm, r.b).isEmpty ? r.b : "${r.b}(${tenGodOf(dm, r.b)})"}力量被牵扯分散，难以集中发用。';

      pairs.add({
        'pairKey': name,
        'kind': isContested ? '天干争合(合绊)' : '天干五合',
        'positions': [...posA, ...posB],
        'trulyTransforms': trulyTransforms,
        'effect': effect,
      });
    }

    // 2. 地支六冲 (+ 藏干级暗战) & 半刑 & 月令偏向六合
    final seenBranchPairs = <String>{};
    for (var i = 0; i < entries.length; i++) {
      for (var j = i + 1; j < entries.length; j++) {
        final k1 = entries[i].key;
        final k2 = entries[j].key;
        final z1 = entries[i].value[1];
        final z2 = entries[j].value[1];

        // 六冲 + 藏干暗战
        for (final r in _zhiChongRules) {
          if (r.matches(z1, z2)) {
            final key = r.label.replaceAll('冲', '相冲');
            if (seenBranchPairs.add('chong_$key')) {
              final h1 = zhiHiddenGans[z1] ?? const [];
              final h2 = zhiHiddenGans[z2] ?? const [];
              final el1 = zhiElement[z1] ?? '';
              final el2 = zhiElement[z2] ?? '';
              final z1Stronger = el1 == monthEl || _controls[el1] == el2;
              final attacker = z1Stronger ? z1 : z2;
              final defender = z1Stronger ? z2 : z1;
              final atkH = z1Stronger ? h1 : h2;
              final defH = z1Stronger ? h2 : h1;

              final hiddenClashes = <String>[];
              for (final ah in atkH) {
                for (final dh in defH) {
                  if (_controls[ganElement[ah]] == ganElement[dh]) {
                    hiddenClashes.add('$attacker中$ah(${ganElement[ah]})克制$defender中$dh(${ganElement[dh]})');
                  }
                }
              }

              pairs.add({
                'pairKey': key,
                'kind': '地支六冲(藏干激荡)',
                'positions': ['$k1($z1)', '$k2($z2)'],
                'hiddenStemBattles': hiddenClashes,
                'effect':
                    '$k1($z1)与$k2($z2)相冲：$attacker势强冲动$defender，藏干交战见${hiddenClashes.isEmpty ? "本气激荡" : hiddenClashes.join("、")}，'
                    '$defender所载之根气受损动摇。',
              });
            }
          }
        }

        // 地支六合 (按月令辨湿燥/偏向)
        for (final r in _zhiHeRules) {
          if (r.matches(z1, z2)) {
            final key = '${r.a}${r.b}相合';
            if (seenBranchPairs.add('he_$key')) {
              String biasNote;
              if (r.matches('子', '丑')) {
                biasNote = (monthEl == '金' || monthEl == '水')
                    ? '$monthZhi月金水当势，子丑合不化燥土反而合而偏水，丑土湿意加重，虽仍可生金却失去制水之力，局势更偏寒湿黏滞。'
                    : '子丑合偏向土气羁绊水势。';
              } else if (r.matches('寅', '亥')) {
                biasNote = '寅亥六合生木，亥水润养寅木并可缓冲金木之冲。';
              } else {
                biasNote = '${r.label}，须视$monthZhi月令旺衰论合绊或助化。';
              }
              pairs.add({
                'pairKey': key,
                'kind': '地支六合(月令辨偏)',
                'positions': ['$k1($z1)', '$k2($z2)'],
                'effect': '$k1($z1)与$k2($z2)$key：$biasNote',
              });
            }
          }
        }

        // 半刑 / 相刑 (如 寅申半刑、寅巳半刑、巳申半刑、丑戌半刑、子卯刑、自刑)
        String? xingName;
        String? xingDesc;
        if ((z1 == '寅' && z2 == '申') || (z1 == '申' && z2 == '寅')) {
          xingName = '申寅半刑';
          xingDesc = '寅申相冲兼带寅巳申无恩之半刑，加剧金木相战与火根损耗。';
        } else if ((z1 == '寅' && z2 == '巳') || (z1 == '巳' && z2 == '寅')) {
          xingName = '寅巳半刑';
          xingDesc = '寅巳相刑兼害，木火生克带摩擦消耗。';
        } else if ((z1 == '丑' && z2 == '戌') || (z1 == '戌' && z2 == '丑') ||
            (z1 == '丑' && z2 == '未') || (z1 == '未' && z2 == '丑') ||
            (z1 == '戌' && z2 == '未') || (z1 == '未' && z2 == '戌')) {
          xingName = '$z1$z2相刑';
          xingDesc = '土支恃势相刑，激荡墓库藏干与内在根基。';
        } else if ((z1 == '子' && z2 == '卯') || (z1 == '卯' && z2 == '子')) {
          xingName = '子卯相刑';
          xingDesc = '子卯无礼之刑，水木相生带情绪或人际摩擦。';
        } else if (z1 == z2 && const ['辰', '午', '酉', '亥'].contains(z1)) {
          xingName = '$z1$z2自刑';
          xingDesc = '$z1字伏吟自刑，易反复内耗纠结。';
        }
        if (xingName != null && seenBranchPairs.add('xing_$xingName')) {
          pairs.add({
            'pairKey': xingName,
            'kind': '地支刑伤',
            'positions': ['$k1($z1)', '$k2($z2)'],
            'effect': xingDesc,
          });
        }
      }
    }

    // 3. 三合 / 半合
    final zhiSet = entries.map((e) => e.value[1]).toSet();
    for (final grp in _sanHeGroups) {
      final a = grp[0], b = grp[1], c = grp[2], el = grp[3];
      if (zhiSet.contains(a) && zhiSet.contains(b) && zhiSet.contains(c)) {
        pairs.add({
          'pairKey': '$a$b$c三合$el局',
          'kind': '地支三合局',
          'effect': '$a$b$c三合$el局成势，全局能量强烈汇向$el行。',
        });
      } else if (zhiSet.contains(a) && zhiSet.contains(b)) {
        pairs.add({
          'pairKey': '$a$b半合',
          'kind': '地支半合(生旺)',
          'effect': '$a$b半合$el局，打通生旺泄秀通道，使能量实实在在流向$el行。',
        });
      } else if (zhiSet.contains(b) && zhiSet.contains(c)) {
        pairs.add({
          'pairKey': '$b$c半合',
          'kind': '地支半合(旺墓)',
          'effect': '$b$c半合$el局，旺气入库蓄势，待岁运引动$a即可成全三合。',
        });
      }
    }

    // 4. 三会 / 半会 (相邻两支同方成半会)
    for (final grp in _sanHuiGroups) {
      final a = grp[0], b = grp[1], c = grp[2], el = grp[3];
      final hit = [a, b, c].where(zhiSet.contains).toList();
      if (hit.length == 3) {
        pairs.add({
          'pairKey': '$a$b$c三会$el局',
          'kind': '地支三会方',
          'effect': '$a$b$c三会$el方成势，一方之气极厚。',
        });
      } else if (hit.length == 2) {
        final missing = [a, b, c].firstWhere((x) => !hit.contains(x));
        pairs.add({
          'pairKey': '${hit.join("")}半会',
          'kind': '地支半会(待字成局)',
          'effect': '${hit.join("")}半会$el方之气，助长$el势；大运或流年一旦逢「$missing」即凑齐$a$b$c三会$el局！',
        });
      }
    }

    return pairs;
  }

  /// 查询指定单组干支关系对原局的影响 (供 `bazi_pair_effect` 工具按需调用).
  static Map<String, dynamic> analyzePairEffect(
    Map<String, dynamic> baziExtras,
    String pairQuery,
  ) {
    final all = enumeratePairInteractions(baziExtras);
    final q = pairQuery.trim();
    for (final item in all) {
      final k = item['pairKey'] as String;
      if (k == q || k.contains(q) || q.contains(k)) {
        return item;
      }
    }
    return {
      'pairKey': q,
      'note': '原局未直接匹配到「$q」，以下为原局全部生效组合供核对',
      'allNatalPairs': all,
    };
  }

  /// 1:1 复刻「检查命盘 · 格局与喜忌分析」:
  /// 结合流通气势 + 原局刑冲合会给出格局清浊度、第一用神、通关/调候喜神与过旺边界条件.
  static Map<String, dynamic> checkPatternAndBingYao(
    Map<String, dynamic> baziExtras,
  ) {
    final pillars = _pillarsOf(baziExtras);
    final flow = analyzeFlow(baziExtras);
    final pairs = enumeratePairInteractions(baziExtras);
    final st = quantifyStrengthAndYongShen(
      yearGz: pillars['年柱'] ?? '',
      monthGz: pillars['月柱'] ?? '',
      dayGz: pillars['日柱'] ?? '',
      hourGz: pillars['时柱'] ?? '',
    );

    final dmEl = st['dayMasterElement'] as String;
    final supportScore = st['supportScore'] as int;
    final outputEl = _generates[dmEl]!;
    final wealthEl = _controls[dmEl]!;
    final officerEl = _controlledBy[dmEl]!;
    final resourceEl = _generatedBy[dmEl]!;

    final revealed = (flow['revealedElements'] as Map).cast<String, int>();
    final hiddenOnly = (flow['hiddenOnlyElements'] as List).cast<String>();
    final hasOutputRoute = pairs.any((p) =>
        (p['effect'] as String).contains('$outputEl局') ||
        (p['effect'] as String).contains('偏$outputEl')) ||
        (revealed[outputEl] ?? 0) > 0;
    final hasWetEarth =
        pillars.values.any((gz) => gz.length >= 2 && _isWetEarth(gz[1]));
    final hasColdWet = (flow['climateBalance'] as String).contains('寒湿');

    String mainPattern;
    String purity;
    String primaryYongShen;
    final xiShen = <String>[];
    final boundaryConditions = <String>[];
    final jiShen = <String>[];

    final dmInSeason = (flow['dayMasterState'] as String).contains('旺(当令)');
    final isStrong = supportScore >= 52 || (dmInSeason && supportScore >= 44);

    if (isStrong && hasOutputRoute) {
      final outputRevealed = (revealed[outputEl] ?? 0) > 0;
      mainPattern = '$dmEl旺用$outputEl泄秀（食伤泄秀主线）';
      purity = outputRevealed && !hasWetEarth
          ? '高纯度清局'
          : '中等清局（$outputEl${outputRevealed ? '透干' : '藏于地支清透不足'}${hasWetEarth ? '，且带湿土混杂' : ''}）';
      primaryYongShen = '第一用神取$outputEl（食伤泄秀），承接旺$dmEl之气形成有序出口';
      xiShen.add('喜$wealthEl承接$outputEl气并通关生$officerEl');
      if (hasColdWet) {
        xiShen.add('喜有根之火暖局调候，令寒水转温、木火得生');
        boundaryConditions.add('水虽为用但原局寒湿，若独水无火暖木导，泄秀易沦为清冷、思虑重、表达不落地');
        boundaryConditions.add('火/官星可用作调候与立身份，但必须得木通关或岁运补根；若火过旺而无木通关，反成伤官见官之争');
        boundaryConditions.add('燥土(未/戌)仅可条件性制湿，不宜过重而反克用神水');
        jiShen.add('忌湿土己土/丑辰（浊水增湿并制伤官）');
      }
      jiShen.add('忌重$dmEl比劫（加重旺势、夺$wealthEl并加剧偏枯）');
    } else if (isStrong) {
      mainPattern = '身强${st["pattern"]}（宜克泄耗并济）';
      purity = '常规正格';
      primaryYongShen = '首取$officerEl制衡或$outputEl泄秀、$wealthEl生发';
      xiShen.add('喜$wealthEl、$outputEl、$officerEl顺势流通');
      boundaryConditions.add('官杀与食伤并见时须防相战，得财星通关方稳');
      jiShen.add('忌印星($resourceEl)与比劫($dmEl)再助旺');
    } else if (supportScore <= 43) {
      mainPattern = '身弱${st["pattern"]}（宜印比扶身）';
      purity = (revealed[resourceEl] ?? 0) > 0 ? '印星透干清局' : '偏弱待扶之局';
      primaryYongShen = '首取$resourceEl（印星生身）与$dmEl（比劫帮扶）';
      xiShen.add('喜$resourceEl化官杀生身，喜$dmEl分担财官压力');
      boundaryConditions.add('行财官运须防身弱难任，先保根基与印比护身');
      jiShen.add('忌重$officerEl克身、重$wealthEl坏印与重$outputEl泄气');
    } else {
      mainPattern = '中和${st["pattern"]}（视岁运向背取平衡）';
      purity = '中和平衡之局';
      primaryYongShen = '取局中最弱失衡之五行（${(st["favorableElements"] as List).join("/")}）调和流通';
      xiShen.add('顺势流通，补偏救弊');
      boundaryConditions.add('中和之命最怕岁运打破单一平衡导致偏枯');
      jiShen.add('忌局中过旺之${(st["unfavorableElements"] as List).join("/")}再生偏颇');
    }

    return {
      'mainPattern': mainPattern,
      'purity': purity,
      'supportScore': supportScore,
      'hiddenOnlyElements': hiddenOnly,
      'primaryYongShen': primaryYongShen,
      'xiShen': xiShen,
      'boundaryConditions': boundaryConditions,
      'jiShen': jiShen,
      'climateNote': flow['climateBalance'],
    };
  }

  /// 1:1 复刻「查询大运 · XX大运干支十神与原局合会害」.
  static Map<String, dynamic> queryDaYunDetail(
    Map<String, dynamic> baziExtras, {
    int? targetYear,
    String? daYunGz,
  }) {
    final pillars = _pillarsOf(baziExtras);
    final dm = (baziExtras['dayMaster'] as String?) ?? '';
    final daYunList = ((baziExtras['daYun'] as List?) ?? const []).cast<Map>();

    Map? picked;
    if (daYunGz != null && daYunGz.length == 2) {
      for (final d in daYunList) {
        if (d['gz'] == daYunGz) {
          picked = d;
          break;
        }
      }
    }
    if (picked == null && targetYear != null) {
      for (final d in daYunList) {
        final sy = d['startYear'] as int? ?? 0;
        final ey = d['endYear'] as int? ?? 0;
        if (targetYear >= sy && targetYear <= ey) {
          picked = d;
          break;
        }
      }
    }
    final gz = (picked?['gz'] as String?) ?? daYunGz ?? '';
    if (gz.length < 2 || gz.contains('起运')) {
      return {'error': '未定位到有效大运干支 (targetYear=$targetYear)'};
    }

    final g = gz[0];
    final z = gz[1];
    final gEl = ganElement[g] ?? '';
    final zEl = zhiElement[z] ?? '';
    final gSS = tenGodOf(dm, g);
    final zHiddens = zhiHiddenGans[z] ?? const [];
    final zHiddenSS = [for (final hg in zHiddens) '$hg(${tenGodOf(dm, hg)})'];

    // 运柱自身盖头截脚分析
    String verticalMechanism = '运干与运支气机相顺';
    if (_controls[gEl] == zEl) {
      final mainHide = zHiddens.isNotEmpty ? zHiddens.first : '';
      final mainHideSS = mainHide.isNotEmpty ? tenGodOf(dm, mainHide) : '';
      verticalMechanism =
          '运干$g($gSS/${_isWetEarth(z) || g == "己" ? "湿" : gEl})坐$z($zEl)，自身制$zEl力有限，但构成「盖头克$z中$mainHide($mainHideSS)」→ 形成「$gSS制$mainHideSS」的内在拉扯！';
    } else if (_controls[zEl] == gEl) {
      verticalMechanism = '运干$g($gSS)坐$z($zEl)受截脚克制，天干之象虚浮难独立落地。';
    } else if (_generates[zEl] == gEl) {
      verticalMechanism = '运支$z生运干$g($gSS)，此十年运干十神力量得坐下实根支撑。';
    }

    // 并入原局后的三会 / 三合 / 六合解冲 / 相冲 / 相害
    final natalZhis = {
      for (final e in pillars.entries)
        if (e.value.length >= 2) e.key: e.value[1],
    };
    final allZhiSet = {...natalZhis.values, z};
    final sanHuiHits = <String>[];
    final sanHeHits = <String>[];
    final liuHeHits = <String>[];
    final chongHits = <String>[];
    final haiHits = <String>[];

    for (final grp in _sanHuiGroups) {
      if (grp.sublist(0, 3).contains(z) &&
          grp.sublist(0, 3).every(allZhiSet.contains)) {
        sanHuiHits.add('大运$z加入原局凑成「${grp[0]}${grp[1]}${grp[2]}三会${grp[3]}局」，显著放大${grp[3]}行主线能量');
      }
    }
    for (final grp in _sanHeGroups) {
      if (grp.sublist(0, 3).contains(z) &&
          grp.sublist(0, 3).every(allZhiSet.contains)) {
        sanHeHits.add('大运$z凑成「${grp[0]}${grp[1]}${grp[2]}三合${grp[3]}局」');
      }
    }
    for (final e in natalZhis.entries) {
      for (final r in _zhiHeRules) {
        if (r.matches(z, e.value)) {
          liuHeHits.add('大运$z与原局${e.key}(${e.value})构成${r.a}${r.b}六合(${r.label})，牵动并缓冲${e.key}原本所受之冲克');
        }
      }
      for (final r in _zhiChongRules) {
        if (r.matches(z, e.value)) {
          chongHits.add('大运$z冲原局${e.key}(${e.value}) [${r.label}]');
        }
      }
      for (final r in _zhiHaiRules) {
        if (r.matches(z, e.value)) {
          haiHits.add('大运$z与原局${e.key}(${e.value})构成${r.label}，暗中仍有牵制摩擦');
        }
      }
    }

    return {
      'daYunGz': gz,
      'range': picked != null
          ? '${picked["startYear"]}-${picked["endYear"]} (${picked["startAge"]}-${picked["endAge"]}岁)'
          : '',
      'ganShiShen': '$g($gSS · $gEl${g == "己" ? "/湿土" : ""})',
      'zhiHiddenShiShen': zHiddenSS,
      'verticalMechanism': verticalMechanism,
      'sanHuiWithNatal': sanHuiHits,
      'sanHeWithNatal': sanHeHits,
      'liuHeWithNatal': liuHeHits,
      'chongWithNatal': chongHits,
      'haiWithNatal': haiHits,
    };
  }

  /// 1:1 复刻「查询流年 · YYYY流年干支十神与原局大运激荡」.
  static Map<String, dynamic> queryLiuNianDetail(
    Map<String, dynamic> baziExtras,
    int targetYear,
  ) {
    final base = analyzeTargetYear(baziExtras, targetYear);
    final dy = queryDaYunDetail(baziExtras, targetYear: targetYear);
    final pillars = _pillarsOf(baziExtras);
    final dm = (baziExtras['dayMaster'] as String?) ?? '';

    final lnGz = base['liuNian'] as String;
    final lnGan = lnGz[0];
    final lnZhi = lnGz[1];
    final lnGanEl = ganElement[lnGan] ?? '';
    final lnGanSS = tenGodOf(dm, lnGan);
    final lnHiddens = zhiHiddenGans[lnZhi] ?? const [];
    final lnHiddenSS = [for (final h in lnHiddens) '$h(${tenGodOf(dm, h)})'];

    // 检查官杀并见(混杂)、偏印制伤加固、燥湿调候
    final natalGans = pillars.values.where((v) => v.length >= 2).map((v) => v[0]).toList();
    final natalSS = [for (final g in natalGans) tenGodOf(dm, g)];
    final stemMechanisms = <String>[];

    if ((lnGanSS == '七杀' && natalSS.contains('正官')) ||
        (lnGanSS == '正官' && natalSS.contains('七杀'))) {
      stemMechanisms.add('流年透$lnGan($lnGanSS)与原局正官/七杀并见，形成「官杀混杂」：既有制度规范压力，又叠加直接紧迫的考核与竞争压力');
    }
    if ((lnGanSS == '伤官' && natalSS.contains('正官')) ||
        (lnGanSS == '正官' && natalSS.contains('伤官'))) {
      stemMechanisms.add('流年构成「伤官见官」倾向，易在表达、制度、上级或公开评价上起摩擦');
    }

    final dyGz = (dy['daYunGz'] as String?) ?? '';
    if (dyGz.length == 2) {
      final dyGan = dyGz[0];
      final dyGanSS = tenGodOf(dm, dyGan);
      final dyGanEl = ganElement[dyGan] ?? '';
      if (_generates[lnGanEl] == dyGanEl && lnHiddens.contains(dyGan)) {
        stemMechanisms.add(
          '流年$lnGan($lnGanSS)生$lnZhi中$dyGan($dyGanSS)并与大运运干$dyGan呼应得根，显著加固大运「$dyGanSS」的制约路线',
        );
      } else if (_generates[lnGanEl] == dyGanEl) {
        stemMechanisms.add('流年天干$lnGan($lnGanSS)生助大运运干$dyGan($dyGanSS)');
      }
    }

    String zhiNature = '';
    if (_isDryEarth(lnZhi)) {
      zhiNature = '$lnZhi为燥土(藏${lnHiddenSS.join("/")})，能缓解寒湿闷滞、提升外在可见度与行动力，但也引入燥湿激荡';
    } else if (_isWetEarth(lnZhi)) {
      zhiNature = '$lnZhi为湿土(藏${lnHiddenSS.join("/")})，偏重蓄水增湿、缓滞收敛';
    }

    // 岁支与大运支拱半合检测 (如 亥未半合木意)
    final archHe = <String>[];
    if (dyGz.length == 2) {
      final dyZhi = dyGz[1];
      for (final grp in _sanHeGroups) {
        if (grp.sublist(0, 3).contains(lnZhi) &&
            grp.sublist(0, 3).contains(dyZhi) &&
            lnZhi != dyZhi) {
          archHe.add('流年$lnZhi与大运$dyZhi拱合${grp[3]}意，牵动${grp[3]}行对应十神资源入口');
        }
      }
    }

    // 日支冲合专项解读
    final dayZhi = (pillars['日柱'] ?? '  ')[1];
    final hitsDayBranch = _zhiChongRules.any((r) => r.matches(lnZhi, dayZhi));
    final dayBranchNote = hitsDayBranch
        ? '流年$lnZhi直冲日支$dayZhi(内在根基/住所/配偶宫)：生活节奏、居住安排、安全感与亲密关系基础均显「动象」，须防冲动决策，但不可机械铁口断分手或结婚。'
        : '';

    return {
      ...base,
      'liuNianHiddenShiShen': lnHiddenSS,
      'zhiNature': zhiNature,
      'stemMechanisms': stemMechanisms,
      'archHeWithDaYun': archHe,
      if (dayBranchNote.isNotEmpty) 'dayBranchClashNote': dayBranchNote,
    };
  }

  /// 1:1 复刻 Tianfu「工具输出的不确定性」:
  /// 对非确定性强的「强弱判断 / 格局从正分岔」显式输出置信度与边界提醒, 绝不以武断分数锁死模型判断.
  static Map<String, dynamic> evaluateStrengthWithUncertainty(
    Map<String, dynamic> baziExtras,
  ) {
    final pillars = _pillarsOf(baziExtras);
    final flow = analyzeFlow(baziExtras);
    final st = quantifyStrengthAndYongShen(
      yearGz: pillars['年柱'] ?? '',
      monthGz: pillars['月柱'] ?? '',
      dayGz: pillars['日柱'] ?? '',
      hourGz: pillars['时柱'] ?? '',
    );

    final supportScore = st['supportScore'] as int;
    final stemRoots = ((flow['stemRoots'] as List?) ?? const []).cast<Map>();
    final dmRootEntry = stemRoots.firstWhere(
      (r) => r['pillar'] == '日柱',
      orElse: () => const {'rootStatus': '未知', 'roots': []},
    );
    final dmRootStatus = (dmRootEntry['rootStatus'] as String?) ?? '未知';
    final dmHasUnbrokenRoot =
        dmRootStatus == '得强根' || dmRootStatus == '得中气根';

    String regime;
    double toolConfidence;
    String uncertaintyNote;

    if (supportScore <= 24 && !dmHasUnbrokenRoot) {
      regime = '从弱/从势候选';
      toolConfidence = 0.62;
      uncertaintyNote =
          '日主极弱且乏强根，须严辨从财/从杀/从儿格与假从格，不可机械按身弱硬取印比生扶。';
    } else if (supportScore >= 78) {
      regime = '专旺/从强候选';
      toolConfidence = 0.64;
      uncertaintyNote =
          '全局印比党众势专，须辨专旺顺势泄秀与正格克泄，忌逆势激怒旺神。';
    } else if (supportScore >= 44 && supportScore <= 55) {
      regime = '中和临界(流通调候优先)';
      toolConfidence = 0.68;
      uncertaintyNote =
          '扶抑参考分处于中和临界带，不宜执着身强身弱二分，应优先看月令流通出口、通关与寒暖燥湿调候。';
    } else if (supportScore > 55) {
      regime = '身强正格';
      toolConfidence = 0.82;
      uncertaintyNote =
          '日主得令或党众根实，宜结合月令气势看食伤泄秀、财星生发或官杀制衡，并兼顾寒暖调候。';
    } else {
      regime = '身弱正格';
      toolConfidence = 0.80;
      uncertaintyNote =
          '日主失令或克泄偏重，宜印星化杀生身、比劫分担财官，行运忌再逢重克重泄。';
    }

    return {
      'supportScore': supportScore,
      'dayMasterRootStatus': dmRootStatus,
      'dayMasterRoots': dmRootEntry['roots'],
      'regime': regime,
      'toolConfidence': toolConfidence,
      'uncertaintyNote': uncertaintyNote,
      'climateBalance': flow['climateBalance'],
      'flowChain': flow['flowChain'],
    };
  }

  /// 将目标年份的大运拆解为与原版 Tianfu UI 一致的细粒度原子工具清单:
  /// 如 [查询大运] 己亥大运干支十神配置 / 大运亥与原局寅相合 / 大运亥与原局三会水局 / 大运亥与原局申相害.
  static List<Map<String, dynamic>> decomposeDaYunAtomicCalls(
    Map<String, dynamic> baziExtras,
    int targetYear,
  ) {
    final dy = queryDaYunDetail(baziExtras, targetYear: targetYear);
    if (dy.containsKey('error')) return const [];

    final gz = dy['daYunGz'] as String;
    final z = gz[1];
    final calls = <Map<String, dynamic>>[
      {
        'badge': '查询大运',
        'title': '$gz大运干支十神配置',
        'toolName': 'bazi_dayun_config',
        'args': {'year': targetYear, 'dayun_gz': gz},
        'output': {
          'daYunGz': gz,
          'range': dy['range'],
          'ganShiShen': dy['ganShiShen'],
          'zhiHiddenShiShen': dy['zhiHiddenShiShen'],
          'verticalMechanism': dy['verticalMechanism'],
        },
      },
    ];

    String extractBranch(String text) {
      final m = RegExp(r'原局[年月日时]柱\(([子丑寅卯辰巳午未申酉戌亥])\)').firstMatch(text);
      return m?.group(1) ?? '';
    }

    for (final s in ((dy['liuHeWithNatal'] as List?) ?? const []).cast<String>()) {
      final nz = extractBranch(s);
      calls.add({
        'badge': '查询大运',
        'title': nz.isNotEmpty ? '大运$z与原局$nz相合' : '大运$z与原局六合关系',
        'toolName': 'bazi_dayun_natal_link',
        'args': {'dayun_gz': gz, 'kind': 'liuHe', 'target': nz},
        'output': {'relation': s},
      });
    }
    for (final s in ((dy['sanHuiWithNatal'] as List?) ?? const []).cast<String>()) {
      final m = RegExp(r'三会([木火土金水])局').firstMatch(s);
      final el = m?.group(1) ?? '';
      calls.add({
        'badge': '查询大运',
        'title': '大运$z与原局三会$el局',
        'toolName': 'bazi_dayun_natal_link',
        'args': {'dayun_gz': gz, 'kind': 'sanHui', 'element': el},
        'output': {'relation': s},
      });
    }
    for (final s in ((dy['sanHeWithNatal'] as List?) ?? const []).cast<String>()) {
      final m = RegExp(r'三合([木火土金水])局').firstMatch(s);
      final el = m?.group(1) ?? '';
      calls.add({
        'badge': '查询大运',
        'title': '大运$z与原局三合$el局',
        'toolName': 'bazi_dayun_natal_link',
        'args': {'dayun_gz': gz, 'kind': 'sanHe', 'element': el},
        'output': {'relation': s},
      });
    }
    for (final s in ((dy['chongWithNatal'] as List?) ?? const []).cast<String>()) {
      final nz = extractBranch(s);
      calls.add({
        'badge': '查询大运',
        'title': nz.isNotEmpty ? '大运$z与原局$nz相冲' : '大运$z与原局相冲',
        'toolName': 'bazi_dayun_natal_link',
        'args': {'dayun_gz': gz, 'kind': 'chong', 'target': nz},
        'output': {'relation': s},
      });
    }
    for (final s in ((dy['haiWithNatal'] as List?) ?? const []).cast<String>()) {
      final nz = extractBranch(s);
      calls.add({
        'badge': '查询大运',
        'title': nz.isNotEmpty ? '大运$z与原局$nz相害' : '大运$z与原局相害',
        'toolName': 'bazi_dayun_natal_link',
        'args': {'dayun_gz': gz, 'kind': 'hai', 'target': nz},
        'output': {'relation': s},
      });
    }
    return calls;
  }

  /// 将目标年份的流年拆解为细粒度原子工具清单:
  /// 如 [查询流年] 丁未流年干支十神配置 / 未丑相冲的刑冲关系 / 流年未与大运亥拱合木意.
  static List<Map<String, dynamic>> decomposeLiuNianAtomicCalls(
    Map<String, dynamic> baziExtras,
    int targetYear,
  ) {
    final ln = queryLiuNianDetail(baziExtras, targetYear);
    final lnGz = ln['liuNian'] as String;
    final lnZhi = lnGz[1];
    final calls = <Map<String, dynamic>>[
      {
        'badge': '查询流年',
        'title': '$lnGz流年干支十神配置',
        'toolName': 'bazi_liunian_config',
        'args': {'year': targetYear, 'liunian_gz': lnGz},
        'output': {
          'year': targetYear,
          'nominalAge': ln['nominalAge'],
          'liuNian': lnGz,
          'daYun': ln['daYun'],
          'liuNianShiShen': ln['liuNianShiShen'],
          'liuNianHiddenShiShen': ln['liuNianHiddenShiShen'],
          'zhiNature': ln['zhiNature'],
          'stemMechanisms': ln['stemMechanisms'],
          'specialFlags': ln['specialFlags'],
        },
      },
    ];

    String extractOtherBranch(String text, String selfZhi) {
      final pairMatch = RegExp(
        r'([子丑寅卯辰巳午未申酉戌亥])([子丑寅卯辰巳午未申酉戌亥])(?:冲|六?合|相[冲合])',
      ).firstMatch(text);
      if (pairMatch != null) {
        final a = pairMatch.group(1)!;
        final b = pairMatch.group(2)!;
        if (a == selfZhi && b != selfZhi) return b;
        if (b == selfZhi && a != selfZhi) return a;
      }
      final branches = RegExp(r'[子丑寅卯辰巳午未申酉戌亥]')
          .allMatches(text)
          .map((m) => m.group(0)!)
          .where((b) => b != selfZhi)
          .toList();
      return branches.isNotEmpty ? branches.first : '';
    }

    final seenTitles = <String>{};
    final dynChong = ((ln['dynamicChong'] as List?) ?? const []).cast<String>();
    for (final c in dynChong) {
      if (!c.contains('流年')) continue;
      final other = extractOtherBranch(c, lnZhi);
      final title = other.isNotEmpty ? '$lnZhi$other相冲的刑冲关系' : '$lnGz流年相冲刑克关系';
      if (seenTitles.add(title)) {
        calls.add({
          'badge': '查询流年',
          'title': title,
          'toolName': 'bazi_liunian_interaction',
          'args': {'year': targetYear, 'kind': 'chong', 'target': other},
          'output': {
            'clash': c,
            if (ln['dayBranchClashNote'] != null)
              'dayBranchClashNote': ln['dayBranchClashNote'],
            'dynamicXing': ln['dynamicXing'],
          },
        });
      }
    }

    final archHe = ((ln['archHeWithDaYun'] as List?) ?? const []).cast<String>();
    for (final a in archHe) {
      final m = RegExp(r'流年([子丑寅卯辰巳午未申酉戌亥])与大运([子丑寅卯辰巳午未申酉戌亥])拱合([木火土金水])意')
          .firstMatch(a);
      final title = m != null
          ? '流年${m.group(1)}与大运${m.group(2)}拱合${m.group(3)}意'
          : '$lnGz流年与大运拱合关系';
      if (seenTitles.add(title)) {
        calls.add({
          'badge': '查询流年',
          'title': title,
          'toolName': 'bazi_liunian_interaction',
          'args': {'year': targetYear, 'kind': 'archHe'},
          'output': {'relation': a},
        });
      }
    }

    final dynHe = ((ln['dynamicHe'] as List?) ?? const []).cast<String>();
    for (final h in dynHe) {
      if (!h.contains('流年')) continue;
      final other = extractOtherBranch(h, lnZhi);
      final title = other.isNotEmpty ? '$lnZhi$other相合的合化关系' : '$lnGz流年六合关系';
      if (seenTitles.add(title)) {
        calls.add({
          'badge': '查询流年',
          'title': title,
          'toolName': 'bazi_liunian_interaction',
          'args': {'year': targetYear, 'kind': 'he', 'target': other},
          'output': {'combine': h},
        });
      }
    }

    if (calls.length == 1) {
      final xing = ((ln['dynamicXing'] as List?) ?? const []).cast<String>();
      final hai = ((ln['dynamicHai'] as List?) ?? const []).cast<String>();
      final triggers = ((ln['triggers'] as List?) ?? const []).cast<String>();
      if (xing.isNotEmpty || hai.isNotEmpty || triggers.isNotEmpty) {
        calls.add({
          'badge': '查询流年',
          'title': '$lnGz流年刑害与宫位引动关系',
          'toolName': 'bazi_liunian_interaction',
          'args': {'year': targetYear, 'kind': 'triggers'},
          'output': {
            'dynamicXing': xing,
            'dynamicHai': hai,
            'triggers': triggers,
          },
        });
      }
    }
    return calls;
  }
}
