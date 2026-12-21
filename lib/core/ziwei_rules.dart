// 紫微斗数确定性规则引擎 (纯 Dart, 零 Flutter 依赖).
//
// 提供天府 Agent 所需的紫微原子级确定性推演:
//   - 14 主星十二地支庙旺得利平不陷亮度表
//   - 三方四正 (本宫/对宫/财帛位/官禄位) 与空宫借对宫主星解析
//   - 十二宫宫干飞星四化 (禄/权/科/忌飞入宫位、自化、化忌冲对宫)
//   - 经典格局识别 (紫府同宫/朝垣、杀破狼、机月同梁、日月并明/反背、禄马交驰、火贪铃贪、羊陀夹忌等)
//   - 任意公历年份的大限 + 流年十二宫重排 + 三代四化 (本命/大限/流年) 叠宫与冲照分析
//   - 多候选年份按主题横向应期对比

import 'package:lunar/lunar.dart';

const List<String> ziweiGans = [
  '甲', '乙', '丙', '丁', '戊', '己', '庚', '辛', '壬', '癸',
];
const List<String> ziweiZhis = [
  '子', '丑', '寅', '卯', '辰', '巳', '午', '未', '申', '酉', '戌', '亥',
];
const List<String> ziweiPalaceOrder = [
  '命宫', '兄弟', '夫妻', '子女', '财帛', '疾厄',
  '迁移', '仆役', '官禄', '田宅', '福德', '父母',
];

const List<List<String>> ziweiSiHuaTable = [
  ['廉贞', '破军', '武曲', '太阳'], // 甲
  ['天机', '天梁', '紫微', '太阴'], // 乙
  ['天同', '天机', '文昌', '廉贞'], // 丙
  ['太阴', '天同', '天机', '巨门'], // 丁
  ['贪狼', '太阴', '右弼', '天机'], // 戊
  ['武曲', '贪狼', '天梁', '文曲'], // 己
  ['太阳', '武曲', '太阴', '天同'], // 庚
  ['巨门', '太阳', '文曲', '文昌'], // 辛
  ['天梁', '紫微', '左辅', '武曲'], // 壬
  ['破军', '巨门', '太阴', '贪狼'], // 癸
];

const List<String> ziweiSiHuaLabels = ['禄', '权', '科', '忌'];

/// 14 主星在 12 地支 (子=0..亥=11) 的标准庙旺亮度表 (紫微斗数全书/中州主流).
const Map<String, List<String>> _brightnessTable = {
  '紫微': ['平', '庙', '庙', '旺', '得', '旺', '庙', '庙', '旺', '平', '闲', '旺'],
  '天机': ['庙', '陷', '得', '旺', '利', '平', '庙', '陷', '得', '旺', '利', '平'],
  '太阳': ['陷', '不', '旺', '庙', '旺', '旺', '庙', '得', '得', '平', '不', '陷'],
  '武曲': ['旺', '庙', '得', '利', '庙', '平', '旺', '庙', '得', '利', '庙', '平'],
  '天同': ['旺', '不', '利', '平', '平', '庙', '陷', '不', '旺', '平', '平', '庙'],
  '廉贞': ['平', '利', '庙', '平', '利', '陷', '平', '利', '庙', '平', '利', '陷'],
  '天府': ['庙', '庙', '庙', '得', '庙', '得', '旺', '庙', '得', '旺', '庙', '得'],
  '太阴': ['庙', '庙', '旺', '陷', '陷', '陷', '陷', '平', '利', '旺', '旺', '庙'],
  '贪狼': ['旺', '庙', '平', '利', '庙', '陷', '旺', '庙', '平', '利', '庙', '陷'],
  '巨门': ['旺', '不', '庙', '庙', '陷', '旺', '旺', '不', '庙', '庙', '陷', '旺'],
  '天相': ['庙', '庙', '庙', '陷', '旺', '得', '旺', '得', '庙', '陷', '得', '得'],
  '天梁': ['庙', '旺', '庙', '庙', '旺', '陷', '庙', '旺', '陷', '得', '旺', '陷'],
  '七杀': ['旺', '庙', '庙', '旺', '平', '平', '旺', '庙', '庙', '旺', '平', '平'],
  '破军': ['庙', '旺', '得', '陷', '旺', '平', '庙', '旺', '得', '陷', '旺', '平'],
};

class ZiWeiRuleEngine {
  /// 去掉星名末尾的四化标记 (禄/权/科/忌), 返回纯星名.
  static String stripSiHua(String starWithSuffix) =>
      starWithSuffix.replaceAll(RegExp(r'[禄权科忌]$'), '');

  /// 查某星在某地支的庙旺亮度 (非主星返回空串).
  static String starBrightness(String starName, String zhiName) {
    final pure = stripSiHua(starName);
    final row = _brightnessTable[pure];
    final idx = ziweiZhis.indexOf(zhiName);
    if (row == null || idx < 0) return '';
    return row[idx];
  }

  static List<Map<String, dynamic>> _palacesOf(Map<String, dynamic> extras) {
    return ((extras['palaces'] as List?) ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  static String _normalizePalaceRole(String raw) {
    final q = raw.trim().replaceAll('宫', '');
    if (q == '交友' || q == '奴仆') return '仆役';
    if (q == '事业') return '官禄';
    if (q == '命') return '命宫';
    return q;
  }

  static String displayPalaceName(String raw) =>
      raw == '仆役' ? '交友(仆役)' : raw;

  static Map<String, dynamic>? _findPalace(
    List<Map<String, dynamic>> palaces,
    String query,
  ) {
    final q = _normalizePalaceRole(query);
    for (final p in palaces) {
      final name = p['name'] as String? ?? '';
      final zhi = p['zhi'] as String? ?? '';
      if (name == q || name == '$q宫' || name.replaceAll('宫', '') == q || zhi == q) {
        return p;
      }
    }
    return null;
  }

  /// 计算单宫的钦天四化标签:
  /// - 生年四化: 出生年干化本宫星 (在天成象/先天定数)
  /// - 离心自化: 本宫宫干化本宫星 (向外发散/偶发不持久/主动外放)
  /// - 向心四化: 对宫宫干直飞化本宫星 (对宫外部主动输入与凝聚)
  static Map<String, List<String>> computePalaceQinTianTags({
    required int yearGanIdx,
    required int palaceGanIdx,
    required int oppositeGanIdx,
    required List<String> pureStarsHere,
  }) {
    List<String> matchFor(int gIdx, String kind) {
      if (gIdx < 0 || gIdx >= ziweiSiHuaTable.length) return const [];
      final table = ziweiSiHuaTable[gIdx];
      final out = <String>[];
      for (var k = 0; k < 4; k++) {
        final star = table[k];
        if (pureStarsHere.contains(star)) {
          out.add('$star$kind${ziweiSiHuaLabels[k]}');
        }
      }
      return out;
    }

    return {
      'natalSiHua': matchFor(yearGanIdx, '生年'),
      'liXinSiHua': matchFor(palaceGanIdx, '离心'),
      'xiangXinSiHua': matchFor(oppositeGanIdx, '向心'),
    };
  }

  /// 汇总全盘十二宫钦天四化矩阵 (生年/离心自化/向心四化 + 权忌交战/生年忌执着点).
  static Map<String, dynamic> computeQinTianMatrix(Map<String, dynamic> extras) {
    final palaces = _palacesOf(extras);
    final yearGanCh = ((extras['yearGanZhi'] as String?) ?? '甲')[0];
    final yearGanIdx = ziweiGans.indexOf(yearGanCh);

    final matrix = <Map<String, dynamic>>[];
    final keyAlerts = <String>[];

    for (final p in palaces) {
      final zhi = p['zhi'] as String;
      final zIdx = ziweiZhis.indexOf(zhi);
      final opp = _palaceByZhiIdx(palaces, zIdx + 6);
      final pgIdx = ziweiGans.indexOf((p['gan'] as String?) ?? '');
      final oppGIdx = ziweiGans.indexOf((opp?['gan'] as String?) ?? '');
      final pureStars = [
        ...((p['stars'] as List?) ?? const []).cast<String>().map(stripSiHua),
        ...((p['luckyStars'] as List?) ?? const []).cast<String>().map(stripSiHua),
      ];
      final tags = computePalaceQinTianTags(
        yearGanIdx: yearGanIdx,
        palaceGanIdx: pgIdx,
        oppositeGanIdx: oppGIdx,
        pureStarsHere: pureStars,
      );
      final natal = tags['natalSiHua']!;
      final liXin = tags['liXinSiHua']!;
      final xiangXin = tags['xiangXinSiHua']!;
      final allTags = [...natal, ...liXin, ...xiangXin];

      final notes = <String>[];
      if (natal.any((t) => t.endsWith('忌'))) {
        final ji = natal.firstWhere((t) => t.endsWith('忌'));
        notes.add('$ji为先天长期执着与课题点');
        keyAlerts.add('本命${displayPalaceName(p["name"] as String)}(${p["ganZhi"]})带$ji');
      }
      if (allTags.any((t) => t.endsWith('权')) && allTags.any((t) => t.endsWith('忌'))) {
        notes.add('同宫权忌交战(变动中想掌控又受阻反复权衡)');
        keyAlerts.add('本命${displayPalaceName(p["name"] as String)}见权忌交战(${allTags.join("、")})');
      }
      if (natal.any((t) => t.endsWith('科')) && liXin.any((t) => t.endsWith('科'))) {
        notes.add('生年科叠离心科(专业表达、文字、方案持续向外输出)');
      }
      if (liXin.any((t) => t.endsWith('禄'))) {
        final lu = liXin.firstWhere((t) => t.endsWith('禄'));
        notes.add('$lu主阶段性/偶发性输出收获，非稳定持续厚积');
      }
      if (xiangXin.any((t) => t.endsWith('科'))) {
        final ke = xiangXin.firstWhere((t) => t.endsWith('科'));
        notes.add('$ke主外部协调、认可或规范化契机主动汇入');
      }

      matrix.add({
        'palace': displayPalaceName(p['name'] as String),
        'ganZhi': p['ganZhi'],
        'mainStars': ((p['stars'] as List?) ?? const []).cast<String>().map(stripSiHua).toList(),
        'luckyStars': ((p['luckyStars'] as List?) ?? const []).cast<String>().map(stripSiHua).toList(),
        'badStars': ((p['badStars'] as List?) ?? const []).cast<String>(),
        'natalSiHua': natal,
        'liXinSiHua': liXin,
        'xiangXinSiHua': xiangXin,
        if (notes.isNotEmpty) 'qinTianNotes': notes,
      });
    }

    return {
      'yearGanZhi': extras['yearGanZhi'],
      'siHua': extras['siHua'],
      'keyAlerts': keyAlerts,
      'palaces': matrix,
    };
  }

  /// 1:1 复刻 Tianfu Agent「查询星曜 · YYYY流年XX宫星曜及大限层级」:
  /// 同时返回:
  ///   1) 正向叠宫: targetYear 流年 [roleQuery] 宫落本命何宫 × 大限何宫 + 钦天四化 + 宫干飞宫(是否撞生年忌)
  ///   2) 反向归位: 本命 [roleQuery] 宫在 targetYear 成为流年何宫 × 大限何宫 + 哪些大限/流年宫飞禄权科忌引动它
  ///   3) 若查命宫，同时附带当年流年父母宫与本命田宅宫(若带生年忌)的联动链
  static Map<String, dynamic> queryYearPalaceOverlay(
    Map<String, dynamic> extras,
    int targetYear,
    String roleQuery,
  ) {
    final palaces = _palacesOf(extras);
    final role = _normalizePalaceRole(roleQuery);
    final yearGanCh = ((extras['yearGanZhi'] as String?) ?? '甲')[0];
    final yearGanIdx = ziweiGans.indexOf(yearGanCh);

    final birthdate = (extras['birthdate'] as String?) ?? '';
    final lunarBirthYear = (extras['lunarBirthYear'] as int?) ??
        (int.tryParse(birthdate.split('-').first) ?? 1990);
    final nominalAge = targetYear - lunarBirthYear + 1;

    final daXianList = ((extras['daXian'] as List?) ?? const []).cast<Map>();
    Map? activeDaXian;
    for (final d in daXianList) {
      final sa = d['startAge'] as int? ?? 0;
      final ea = d['endAge'] as int? ?? 0;
      if (nominalAge >= sa && nominalAge <= ea) {
        activeDaXian = d;
        break;
      }
    }
    activeDaXian ??= daXianList.isNotEmpty ? daXianList.first : null;
    final dxZhi = (activeDaXian?['zhi'] as String?) ?? (palaces.first['zhi'] as String);
    final dxZhiIdx = ziweiZhis.indexOf(dxZhi);

    final lnLunar = Solar.fromYmd(targetYear, 6, 15).getLunar();
    final lnYearGz = lnLunar.getYearInGanZhi();
    final lnZhi = lnYearGz[1];
    final lnZhiIdx = ziweiZhis.indexOf(lnZhi);

    Map<String, Map<String, dynamic>> buildLayerMap(int layerMingZhiIdx) {
      final m = <String, Map<String, dynamic>>{};
      for (var i = 0; i < 12; i++) {
        final z = ((layerMingZhiIdx - i) % 12 + 12) % 12;
        final natal = _palaceByZhiIdx(palaces, z);
        if (natal != null) m[ziweiPalaceOrder[i]] = natal;
      }
      return m;
    }

    final dxMap = buildLayerMap(dxZhiIdx);
    final lnMap = buildLayerMap(lnZhiIdx);

    String roleInMap(Map<String, Map<String, dynamic>> map, String zhi) {
      for (final e in map.entries) {
        if (e.value['zhi'] == zhi) return displayPalaceName(e.key);
      }
      return '';
    }

    Map<String, dynamic> describePalaceWithLayers(Map<String, dynamic> p) {
      final z = p['zhi'] as String;
      final zIdx = ziweiZhis.indexOf(z);
      final opp = _palaceByZhiIdx(palaces, zIdx + 6);
      final pgIdx = ziweiGans.indexOf((p['gan'] as String?) ?? '');
      final oppGIdx = ziweiGans.indexOf((opp?['gan'] as String?) ?? '');
      final pureStars = [
        ...((p['stars'] as List?) ?? const []).cast<String>().map(stripSiHua),
        ...((p['luckyStars'] as List?) ?? const []).cast<String>().map(stripSiHua),
      ];
      final qt = computePalaceQinTianTags(
        yearGanIdx: yearGanIdx,
        palaceGanIdx: pgIdx,
        oppositeGanIdx: oppGIdx,
        pureStarsHere: pureStars,
      );

      // 该宫宫干飞化落点 (同时标注落入本命/大限/流年何宫)
      final outFlights = <String>[];
      if (pgIdx >= 0) {
        final stars4 = ziweiSiHuaTable[pgIdx];
        for (var k = 0; k < 4; k++) {
          final st = stars4[k];
          final hua = ziweiSiHuaLabels[k];
          for (final tp in palaces) {
            final tpPure = [
              ...((tp['stars'] as List?) ?? const []).cast<String>().map(stripSiHua),
              ...((tp['luckyStars'] as List?) ?? const []).cast<String>().map(stripSiHua),
            ];
            if (tpPure.contains(st)) {
              final tz = tp['zhi'] as String;
              final isSelf = tz == z;
              final natalJiHere = ((tp['natalSiHua'] as List?) ?? const [])
                  .cast<String>()
                  .where((s) => s.endsWith('忌'))
                  .toList();
              final hitJiNote = natalJiHere.isNotEmpty
                  ? '【引动/直撞该宫${natalJiHere.join("、")}】'
                  : '';
              outFlights.add(
                isSelf
                    ? '自化$st离心$hua'
                    : '飞$st化$hua入流年${roleInMap(lnMap, tz)}(大限${roleInMap(dxMap, tz)}/本命${displayPalaceName(tp["name"] as String)})$hitJiNote',
              );
              break;
            }
          }
        }
      }

      return {
        'ganZhi': p['ganZhi'],
        'natalPalace': displayPalaceName(p['name'] as String),
        'daXianPalace': roleInMap(dxMap, z),
        'liuNianPalace': roleInMap(lnMap, z),
        'mainStars': [
          for (final s in ((p['stars'] as List?) ?? const []).cast<String>())
            '${stripSiHua(s)}(${starBrightness(s, z)})',
        ],
        'luckyStars': ((p['luckyStars'] as List?) ?? const []).cast<String>().map(stripSiHua).toList(),
        'badStars': ((p['badStars'] as List?) ?? const []).cast<String>(),
        'natalSiHua': qt['natalSiHua'],
        'liXinSiHua': qt['liXinSiHua'],
        'xiangXinSiHua': qt['xiangXinSiHua'],
        'outboundFlyingSiHua': outFlights,
      };
    }

    // 反查: 哪些重要大限/流年宫飞禄权科忌进入目标宫位 targetPalace
    List<String> incomingTriggersFor(Map<String, dynamic> target) {
      final targetPure = [
        ...((target['stars'] as List?) ?? const []).cast<String>().map(stripSiHua),
        ...((target['luckyStars'] as List?) ?? const []).cast<String>().map(stripSiHua),
      ];
      if (targetPure.isEmpty) return const [];
      final triggers = <String>[];
      for (final srcRole in ['命宫', '夫妻', '官禄', '财帛', '父母', '福德']) {
        final src = dxMap[srcRole];
        if (src == null || src['zhi'] == target['zhi']) continue;
        final sgIdx = ziweiGans.indexOf((src['gan'] as String?) ?? '');
        if (sgIdx < 0) continue;
        final stars4 = ziweiSiHuaTable[sgIdx];
        final hits = <String>[];
        for (var k = 0; k < 4; k++) {
          if (targetPure.contains(stars4[k])) {
            hits.add('${stars4[k]}化${ziweiSiHuaLabels[k]}');
          }
        }
        if (hits.isNotEmpty) {
          triggers.add(
            '大限${displayPalaceName(srcRole)}(本命${displayPalaceName(src["name"] as String)} ${src["ganZhi"]}) 飞入 ${hits.join("、")}',
          );
        }
      }
      return triggers;
    }

    final forwardPalace = lnMap[role] ?? _findPalace(palaces, role) ?? palaces.first;
    final reverseNatal = _findPalace(palaces, role) ?? palaces.first;

    // 额外联动: 查命宫时附带当年流年父母宫与本命生年忌所在宫的触发链
    Map<String, dynamic>? linkedParent;
    Map<String, dynamic>? linkedNatalJiPalace;
    if (role == '命宫') {
      final lnParent = lnMap['父母'];
      if (lnParent != null) linkedParent = describePalaceWithLayers(lnParent);
      for (final p in palaces) {
        final nsh = ((p['natalSiHua'] as List?) ?? const []).cast<String>();
        if (nsh.any((s) => s.endsWith('忌'))) {
          linkedNatalJiPalace = {
            ...describePalaceWithLayers(p),
            'incomingDaXianTriggers': incomingTriggersFor(p),
          };
          break;
        }
      }
    }

    return {
      'year': targetYear,
      'nominalAge': nominalAge,
      'liuNianGanZhi': lnYearGz,
      'liuNianZhi': lnZhi,
      'activeDaXianZhi': dxZhi,
      'activeDaXian': activeDaXian == null
          ? null
          : '第${activeDaXian["index"]}限(${activeDaXian["startAge"]}-${activeDaXian["endAge"]}岁) 大限命宫在本命${displayPalaceName(activeDaXian["palace"] as String)}(${dxMap["命宫"]?["ganZhi"] ?? dxZhi})',
      'queriedRole': displayPalaceName(role),
      'forwardLiuNianPalace': {
        ...describePalaceWithLayers(forwardPalace),
        'incomingDaXianTriggers': incomingTriggersFor(forwardPalace),
      },
      'reverseNatalPalace': {
        ...describePalaceWithLayers(reverseNatal),
        'incomingDaXianTriggers': incomingTriggersFor(reverseNatal),
      },
      if (linkedParent != null) 'linkedLiuNianFuMu': linkedParent,
      if (linkedNatalJiPalace != null) 'linkedNatalJiPalace': linkedNatalJiPalace,
    };
  }

  static Map<String, dynamic>? _palaceByZhiIdx(
    List<Map<String, dynamic>> palaces,
    int zhiIdx,
  ) {
    final z = ziweiZhis[((zhiIdx % 12) + 12) % 12];
    for (final p in palaces) {
      if (p['zhi'] == z) return p;
    }
    return null;
  }

  /// 获取某宫详单 (含主星亮度、空宫自动借对宫说明).
  static Map<String, dynamic> palaceDetail(
    Map<String, dynamic> extras,
    String palaceQuery,
  ) {
    final palaces = _palacesOf(extras);
    final p = _findPalace(palaces, palaceQuery);
    if (p == null) {
      return {'error': '未找到宫位: $palaceQuery'};
    }
    final zhi = p['zhi'] as String;
    final zhiIdx = ziweiZhis.indexOf(zhi);
    final opp = _palaceByZhiIdx(palaces, zhiIdx + 6);
    final mainStars = ((p['stars'] as List?) ?? const []).cast<String>();
    final borrowed = mainStars.isEmpty && opp != null
        ? ((opp['stars'] as List?) ?? const []).cast<String>()
        : const <String>[];

    return {
      'name': p['name'],
      'ganZhi': p['ganZhi'],
      'zhi': zhi,
      'isMing': p['isMing'] == true,
      'isShen': p['isShen'] == true,
      'mainStars': [
        for (final s in mainStars)
          {
            'star': s,
            'brightness': starBrightness(s, zhi),
          },
      ],
      'isEmptyMainStars': mainStars.isEmpty,
      if (borrowed.isNotEmpty)
        'borrowedFromOpposite': {
          'oppositePalace': opp!['name'],
          'oppositeGanZhi': opp['ganZhi'],
          'stars': borrowed,
          'note': '本宫无主星，按紫微通例借对宫主星参看 (能量约七折)。',
        },
      'luckyStars': ((p['luckyStars'] as List?) ?? const []).cast<String>(),
      'badStars': ((p['badStars'] as List?) ?? const []).cast<String>(),
    };
  }

  /// 获取指定宫位的三方四正 (本宫 + 对宫 + 财帛三合位 + 官禄三合位).
  static Map<String, dynamic> getSanFangSiZheng(
    Map<String, dynamic> extras,
    String palaceQuery,
  ) {
    final palaces = _palacesOf(extras);
    final base = _findPalace(palaces, palaceQuery);
    if (base == null) {
      return {'error': '未找到宫位: $palaceQuery'};
    }
    final zIdx = ziweiZhis.indexOf(base['zhi'] as String);
    final opp = _palaceByZhiIdx(palaces, zIdx + 6)!;
    final triA = _palaceByZhiIdx(palaces, zIdx + 4)!;
    final triB = _palaceByZhiIdx(palaces, zIdx + 8)!;

    Map<String, dynamic> pack(Map<String, dynamic> p, String role) {
      final z = p['zhi'] as String;
      final ms = ((p['stars'] as List?) ?? const []).cast<String>();
      return {
        'role': role,
        'palace': p['name'],
        'ganZhi': p['ganZhi'],
        'mainStars': [
          for (final s in ms)
            '$s(${starBrightness(s, z).isEmpty ? "平" : starBrightness(s, z)})',
        ],
        'luckyStars': ((p['luckyStars'] as List?) ?? const []).cast<String>(),
        'badStars': ((p['badStars'] as List?) ?? const []).cast<String>(),
      };
    }

    final allStars = <String>[
      ...((base['stars'] as List?) ?? const []).cast<String>(),
      ...((opp['stars'] as List?) ?? const []).cast<String>(),
      ...((triA['stars'] as List?) ?? const []).cast<String>(),
      ...((triB['stars'] as List?) ?? const []).cast<String>(),
    ];
    final allLucky = <String>[
      ...((base['luckyStars'] as List?) ?? const []).cast<String>(),
      ...((opp['luckyStars'] as List?) ?? const []).cast<String>(),
      ...((triA['luckyStars'] as List?) ?? const []).cast<String>(),
      ...((triB['luckyStars'] as List?) ?? const []).cast<String>(),
    ];
    final allBad = <String>[
      ...((base['badStars'] as List?) ?? const []).cast<String>(),
      ...((opp['badStars'] as List?) ?? const []).cast<String>(),
      ...((triA['badStars'] as List?) ?? const []).cast<String>(),
      ...((triB['badStars'] as List?) ?? const []).cast<String>(),
    ];

    return {
      'focusPalace': base['name'],
      'isEmptyMain': ((base['stars'] as List?) ?? const []).isEmpty,
      'benGong': pack(base, '本宫'),
      'duiGong': pack(opp, '对宫(冲照)'),
      'sanHe1': pack(triA, '三合位一'),
      'sanHe2': pack(triB, '三合位二'),
      'summary': {
        'mainStarsCount': allStars.length,
        'luckyCount': allLucky.length,
        'badCount': allBad.length,
        'siHuaPresent': allStars
            .where((s) => RegExp(r'[禄权科忌]$').hasMatch(s))
            .toList(),
      },
    };
  }

  /// 计算指定宫位宫干飞星四化 (禄/权/科/忌飞入宫、自化、冲宫).
  static Map<String, dynamic> computeFlyingSiHua(
    Map<String, dynamic> extras,
    String fromPalaceQuery,
  ) {
    final palaces = _palacesOf(extras);
    final from = _findPalace(palaces, fromPalaceQuery);
    if (from == null) {
      return {'error': '未找到宫位: $fromPalaceQuery'};
    }
    final gan = from['gan'] as String;
    final ganIdx = ziweiGans.indexOf(gan);
    if (ganIdx < 0) return {'error': '无效宫干: $gan'};
    final stars4 = ziweiSiHuaTable[ganIdx];

    final flights = <Map<String, dynamic>>[];
    for (var i = 0; i < 4; i++) {
      final star = stars4[i];
      final hua = ziweiSiHuaLabels[i];
      Map<String, dynamic>? target;
      for (final p in palaces) {
        final combined = [
          ...((p['stars'] as List?) ?? const []).cast<String>(),
          ...((p['luckyStars'] as List?) ?? const []).cast<String>(),
        ].map(stripSiHua);
        if (combined.contains(star)) {
          target = p;
          break;
        }
      }
      if (target != null) {
        final isSelf = target['name'] == from['name'];
        final targetZhiIdx = ziweiZhis.indexOf(target['zhi'] as String);
        final chong = _palaceByZhiIdx(palaces, targetZhiIdx + 6);
        flights.add({
          'hua': '化$hua',
          'star': star,
          'targetPalace': target['name'],
          'targetGanZhi': target['ganZhi'],
          'isSelfHua': isSelf,
          if (hua == '忌' && chong != null) 'chongPalace': chong['name'],
          'description': isSelf
              ? '${from["name"]}宫干($gan)使$star自化$hua'
              : '${from["name"]}宫干($gan)使$star化$hua飞入${target["name"]}'
                  '${hua == "忌" && chong != null ? "（冲${chong["name"]}）" : ""}',
        });
      }
    }

    return {
      'fromPalace': from['name'],
      'fromGanZhi': from['ganZhi'],
      'flights': flights,
    };
  }

  /// 检测本命盘经典高信噪比格局.
  static List<String> detectPatterns(Map<String, dynamic> extras) {
    final palaces = _palacesOf(extras);
    if (palaces.isEmpty) return const [];
    final ming = _findPalace(palaces, '命宫')!;
    final mingZhiIdx = ziweiZhis.indexOf(ming['zhi'] as String);
    final sf = getSanFangSiZheng(extras, '命宫');
    final patterns = <String>[];

    Set<String> starsOf(Map<String, dynamic> p) =>
        ((p['stars'] as List?) ?? const []).cast<String>().map(stripSiHua).toSet();
    Set<String> allOf(Map<String, dynamic> p) => {
          ...((p['stars'] as List?) ?? const []).cast<String>().map(stripSiHua),
          ...((p['luckyStars'] as List?) ?? const []).cast<String>().map(stripSiHua),
          ...((p['badStars'] as List?) ?? const []).cast<String>().map(stripSiHua),
        };

    final mingMain = starsOf(ming);
    final triPalaces = [
      ming,
      _palaceByZhiIdx(palaces, mingZhiIdx + 4)!,
      _palaceByZhiIdx(palaces, mingZhiIdx + 8)!,
      _palaceByZhiIdx(palaces, mingZhiIdx + 6)!,
    ];
    final sfMain = triPalaces.expand(starsOf).toSet();
    final sfAll = triPalaces.expand(allOf).toSet();

    if (mingMain.contains('紫微') && mingMain.contains('天府')) {
      patterns.add('紫府同宫格（稳重掌局、财官双美）');
    } else if (sfMain.contains('紫微') && sfMain.contains('天府')) {
      patterns.add('紫府朝垣格（格局宏大、贵人助力强）');
    }
    if (sfMain.contains('七杀') && sfMain.contains('破军') && sfMain.contains('贪狼')) {
      patterns.add('杀破狼格局（主开创变动、大起大落中求突破）');
    }
    if (sfMain.contains('天机') &&
        sfMain.contains('太阴') &&
        sfMain.contains('天同') &&
        sfMain.contains('天梁')) {
      patterns.add('机月同梁格（宜公职/专业技术/企划幕僚稳健发展）');
    }
    if (mingMain.contains('贪狼') &&
        (allOf(ming).contains('火星') || allOf(ming).contains('铃星'))) {
      patterns.add('火贪/铃贪格（主爆发力与偏财机遇，亦需防骤起骤落）');
    }
    if (sfMain.contains('紫微') && (sfAll.contains('左辅') || sfAll.contains('右弼'))) {
      patterns.add('君臣庆会趋势（紫微得辅弼相助，管理统筹力佳）');
    }

    // 夹宫检测 (命宫左右两邻宫)
    final prevP = _palaceByZhiIdx(palaces, mingZhiIdx + 11)!;
    final nextP = _palaceByZhiIdx(palaces, mingZhiIdx + 1)!;
    final prevAll = allOf(prevP);
    final nextAll = allOf(nextP);
    if ((prevAll.contains('左辅') && nextAll.contains('右弼')) ||
        (prevAll.contains('右弼') && nextAll.contains('左辅'))) {
      patterns.add('左右夹命格（得力助手与同辈贵人扶持）');
    }
    if ((prevAll.contains('地空') && nextAll.contains('地劫')) ||
        (prevAll.contains('地劫') && nextAll.contains('地空'))) {
      patterns.add('空劫夹命（思维跳脱、忌盲目重仓投机）');
    }
    if ((prevAll.contains('擎羊') && nextAll.contains('陀罗')) ||
        (prevAll.contains('陀罗') && nextAll.contains('擎羊'))) {
      final hasJi = ((ming['stars'] as List?) ?? const [])
          .cast<String>()
          .any((s) => s.endsWith('忌'));
      patterns.add(hasJi ? '羊陀夹忌格（重大压力与波折警示）' : '羊陀夹命（竞争激烈、劳心自强）');
    }

    // 日月亮度判断
    final sunPalace = palaces.firstWhere(
      (p) => starsOf(p).contains('太阳'),
      orElse: () => <String, dynamic>{},
    );
    final moonPalace = palaces.firstWhere(
      (p) => starsOf(p).contains('太阴'),
      orElse: () => <String, dynamic>{},
    );
    if (sunPalace.isNotEmpty && moonPalace.isNotEmpty) {
      final sb = starBrightness('太阳', sunPalace['zhi'] as String);
      final mb = starBrightness('太阴', moonPalace['zhi'] as String);
      if ((sb == '庙' || sb == '旺') && (mb == '庙' || mb == '旺')) {
        patterns.add('日月并明（太阳${sunPalace["zhi"]}$sb、太阴${moonPalace["zhi"]}$mb，显达顺遂）');
      } else if ((sb == '陷' || sb == '不') && (mb == '陷' || mb == '不')) {
        patterns.add('日月反背（太阳${sunPalace["zhi"]}$sb、太阴${moonPalace["zhi"]}$mb，早年多劳、离乡自创反吉）');
      }
    }

    if (sf['isEmptyMain'] == true) {
      patterns.add('命无正曜格（借对宫迁移主星，适应力强、易受环境牵引）');
    }

    return patterns;
  }

  /// 确定性推算任意目标公历年的大限、流年十二宫重排与本命/大限/流年三代四化叠冲.
  static Map<String, dynamic> analyzeTargetYear(
    Map<String, dynamic> extras,
    int targetYear,
  ) {
    final palaces = _palacesOf(extras);
    final birthdate = (extras['birthdate'] as String?) ?? '';
    final birthYear = int.tryParse(birthdate.split('-').first) ?? 1990;
    final nominalAge = targetYear - birthYear + 1;

    final daXianList = ((extras['daXian'] as List?) ?? const []).cast<Map>();
    Map? activeDaXian;
    for (final d in daXianList) {
      final sa = d['startAge'] as int? ?? 0;
      final ea = d['endAge'] as int? ?? 0;
      if (nominalAge >= sa && nominalAge <= ea) {
        activeDaXian = d;
        break;
      }
    }
    activeDaXian ??= daXianList.isNotEmpty ? daXianList.first : null;

    // 找大限命宫对应本命宫对象
    Map<String, dynamic>? dxPalace;
    if (activeDaXian != null) {
      final dxZhi = activeDaXian['zhi'] as String;
      dxPalace = palaces.firstWhere(
        (p) => p['zhi'] == dxZhi,
        orElse: () => palaces.first,
      );
    }

    // 目标年份农历年干支 (流年以正月初一农历年为准, 6月15日稳在农历年中)
    final lnLunar = Solar.fromYmd(targetYear, 6, 15).getLunar();
    final lnYearGz = lnLunar.getYearInGanZhi();
    final lnGan = lnYearGz[0];
    final lnZhi = lnYearGz[1];
    final lnGanIdx = ziweiGans.indexOf(lnGan);
    final lnZhiIdx = ziweiZhis.indexOf(lnZhi);

    // 流年命宫 = 流年地支所在宫位
    final lnMingPalace = _palaceByZhiIdx(palaces, lnZhiIdx);

    // 给定某层命宫地支索引, 构造该层 12 宫名称到本命宫位的映射 (逆时针排12宫)
    Map<String, Map<String, dynamic>> buildLayerMap(int layerMingZhiIdx) {
      final m = <String, Map<String, dynamic>>{};
      for (var i = 0; i < 12; i++) {
        final z = ((layerMingZhiIdx - i) % 12 + 12) % 12;
        final natal = _palaceByZhiIdx(palaces, z);
        if (natal != null) m[ziweiPalaceOrder[i]] = natal;
      }
      return m;
    }

    final dxZhiIdx =
        dxPalace != null ? ziweiZhis.indexOf(dxPalace['zhi'] as String) : 0;
    final dxMap = buildLayerMap(dxZhiIdx);
    final lnMap = buildLayerMap(lnZhiIdx);

    // 辅助: 给一个天干, 计算其四化 (禄权科忌) 分别落在本命/大限/流年的哪一宫
    List<Map<String, dynamic>> traceSiHuaForGan(String gan, String tierLabel) {
      final gIdx = ziweiGans.indexOf(gan);
      if (gIdx < 0) return const [];
      final stars4 = ziweiSiHuaTable[gIdx];
      final out = <Map<String, dynamic>>[];
      for (var i = 0; i < 4; i++) {
        final star = stars4[i];
        final hua = ziweiSiHuaLabels[i];
        Map<String, dynamic>? hit;
        for (final p in palaces) {
          final names = [
            ...((p['stars'] as List?) ?? const []).cast<String>(),
            ...((p['luckyStars'] as List?) ?? const []).cast<String>(),
          ].map(stripSiHua);
          if (names.contains(star)) {
            hit = p;
            break;
          }
        }
        if (hit != null) {
          final z = hit['zhi'] as String;
          final zIdx = ziweiZhis.indexOf(z);
          final opp = _palaceByZhiIdx(palaces, zIdx + 6);
          final dxName = dxMap.entries
              .firstWhere((e) => e.value['zhi'] == z,
                  orElse: () => MapEntry('', hit!))
              .key;
          final lnName = lnMap.entries
              .firstWhere((e) => e.value['zhi'] == z,
                  orElse: () => MapEntry('', hit!))
              .key;
          out.add({
            'tier': tierLabel,
            'hua': '化$hua',
            'star': star,
            'zhi': z,
            'natalPalace': hit['name'],
            'daXianPalace': dxName,
            'liuNianPalace': lnName,
            if (hua == '忌' && opp != null) 'chongNatalPalace': opp['name'],
          });
        }
      }
      return out;
    }

    final natalYearGan = ((extras['yearGanZhi'] as String?) ?? '甲')[0];
    final natalSiHua = traceSiHuaForGan(natalYearGan, '本命');
    final dxSiHua =
        dxPalace != null ? traceSiHuaForGan(dxPalace['gan'] as String, '大限') : const <Map<String, dynamic>>[];
    final lnSiHua = traceSiHuaForGan(lnGan, '流年');

    // 叠忌 / 叠禄预警: 检查哪几个地支宫位同时汇集两层及以上化忌或化禄
    final jiByZhi = <String, List<String>>{};
    final luByZhi = <String, List<String>>{};
    for (final item in [...natalSiHua, ...dxSiHua, ...lnSiHua]) {
      final z = item['zhi'] as String;
      final tag = '${item["tier"]}${item["star"]}${item["hua"]}';
      if (item['hua'] == '化忌') {
        jiByZhi.putIfAbsent(z, () => []).add(tag);
      } else if (item['hua'] == '化禄') {
        luByZhi.putIfAbsent(z, () => []).add(tag);
      }
    }

    final stackedAlerts = <String>[];
    for (final e in jiByZhi.entries) {
      if (e.value.length >= 2) {
        final p = palaces.firstWhere((x) => x['zhi'] == e.key);
        final opp = _palaceByZhiIdx(palaces, ziweiZhis.indexOf(e.key) + 6);
        final lnRole = lnMap.entries
            .firstWhere((x) => x.value['zhi'] == e.key)
            .key;
        stackedAlerts.add(
          '【双/三代叠忌】${e.value.join("+")} 汇聚于本命${p["name"]}(流年$lnRole)，直冲本命${opp?["name"] ?? ""}',
        );
      }
    }
    for (final e in luByZhi.entries) {
      if (e.value.length >= 2) {
        final p = palaces.firstWhere((x) => x['zhi'] == e.key);
        final lnRole = lnMap.entries
            .firstWhere((x) => x.value['zhi'] == e.key)
            .key;
        stackedAlerts.add(
          '【双/三代叠禄】${e.value.join("+")} 汇聚于本命${p["name"]}(流年$lnRole)，喜庆得财吉象',
        );
      }
    }

    // 关键流年六亲/事宫对照 (流年夫妻/官禄/财帛/疾厄/父母/子女)
    Map<String, String> keyLiuNianPalaces = {};
    for (final role in ['命宫', '夫妻', '财帛', '疾厄', '官禄', '父母', '子女', '迁移']) {
      final p = lnMap[role];
      if (p != null) {
        final ms = ((p['stars'] as List?) ?? const []).cast<String>().join('·');
        final bs = ((p['badStars'] as List?) ?? const []).cast<String>().join('·');
        keyLiuNianPalaces['流年$role'] =
            '落本命${p["name"]}(${p["ganZhi"]}) 主星:${ms.isEmpty ? "空宫" : ms}${bs.isNotEmpty ? " 煞:$bs" : ""}';
      }
    }

    return {
      'year': targetYear,
      'nominalAge': nominalAge,
      'liuNianGanZhi': lnYearGz,
      'liuNianMingPalace': lnMingPalace != null
          ? '本命${lnMingPalace["name"]}(${lnMingPalace["ganZhi"]})'
          : lnZhi,
      'daXian': activeDaXian == null
          ? null
          : {
              'range': '${activeDaXian["startAge"]}-${activeDaXian["endAge"]}岁',
              'palace': '本命${activeDaXian["palace"]}(${dxPalace?["ganZhi"] ?? activeDaXian["zhi"]})',
              'gan': dxPalace?['gan'],
            },
      'daXianSiHua': dxSiHua,
      'liuNianSiHua': lnSiHua,
      'stackedAlerts': stackedAlerts,
      'keyLiuNianPalaces': keyLiuNianPalaces,
      'liuNianGanIdx': lnGanIdx,
    };
  }

  /// 对多个候选年份按指定主题做紫微三代四化与叠宫应期横向对比.
  static Map<String, dynamic> compareCandidateYears(
    Map<String, dynamic> extras,
    List<int> years,
    String topic,
  ) {
    final uniqueYears = years.toSet().toList()..sort();
    final targetPalaces = switch (topic) {
      '婚姻' => const {'夫妻', '福德', '子女', '命宫'},
      '健康' || '灾劫' => const {'疾厄', '命宫', '迁移', '福德'},
      '家庭' => const {'父母', '田宅', '兄弟', '福德'},
      '子女' => const {'子女', '田宅', '夫妻'},
      '财运' => const {'财帛', '田宅', '福德', '官禄'},
      '事业' => const {'官禄', '财帛', '迁移', '命宫'},
      '学业' => const {'官禄', '父母', '命宫', '迁移'},
      _ => const {'命宫', '官禄', '财帛', '迁移'},
    };

    final rows = <Map<String, dynamic>>[];
    for (final y in uniqueYears) {
      final info = analyzeTargetYear(extras, y);
      final dxSiHua = (info['daXianSiHua'] as List).cast<Map<String, dynamic>>();
      final lnSiHua = (info['liuNianSiHua'] as List).cast<Map<String, dynamic>>();
      final alerts = (info['stackedAlerts'] as List).cast<String>();

      int score = 0;
      final reasons = <String>[];

      for (final h in [...dxSiHua, ...lnSiHua]) {
        final np = h['natalPalace'] as String? ?? '';
        final lp = h['liuNianPalace'] as String? ?? '';
        final cp = h['chongNatalPalace'] as String? ?? '';
        final hua = h['hua'] as String? ?? '';
        final weight = h['tier'] == '流年' ? 2 : 1;

        final hitPalace = targetPalaces.contains(np) ||
            targetPalaces.contains(lp) ||
            targetPalaces.contains(cp);
        if (!hitPalace) continue;

        if (topic == '健康' || topic == '灾劫' || topic == '家庭') {
          if (hua == '化忌') {
            score += 3 * weight;
            reasons.add(
                '${h["tier"]}${h["star"]}化忌落本命$np(流年$lp)${cp.isNotEmpty ? "冲$cp" : ""}');
          }
        } else if (topic == '婚姻' || topic == '子女' || topic == '财运' || topic == '事业' || topic == '学业') {
          if (hua == '化禄' || hua == '化科' || hua == '化权') {
            score += 2 * weight;
            reasons.add('${h["tier"]}${h["star"]}$hua入本命$np(流年$lp)');
          } else if (hua == '化忌' && topic == '婚姻' && (np == '夫妻' || lp == '夫妻')) {
            // 婚姻中夫妻宫化忌也主感情强绑定/变动事件
            score += 1;
            reasons.add('${h["tier"]}${h["star"]}化忌引动夫妻宫');
          }
        }
      }

      if (alerts.isNotEmpty) {
        for (final a in alerts) {
          if (targetPalaces.any((tp) => a.contains(tp))) {
            score += 3;
            reasons.add(a);
          }
        }
      }

      // 流年命宫直落目标本命宫加权
      final lnMing = info['liuNianMingPalace'] as String? ?? '';
      if (targetPalaces.any((tp) => lnMing.contains('本命$tp'))) {
        score += 2;
        reasons.add('流年命宫直踏$lnMing');
      }

      rows.add({
        'year': y,
        'nominalAge': info['nominalAge'],
        'liuNianGanZhi': info['liuNianGanZhi'],
        'liuNianMingPalace': lnMing,
        'daXian': info['daXian'],
        'stackedAlerts': alerts,
        'topicScore': score,
        'topicReasons': reasons.take(6).toList(),
      });
    }

    rows.sort((a, b) => (b['topicScore'] as int).compareTo(a['topicScore'] as int));
    return {
      'topic': topic,
      'rankedYears': rows,
      'topYear': rows.isNotEmpty ? rows.first['year'] : null,
    };
  }
}
