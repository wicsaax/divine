// 天府确定性原子工具注册表 (35 个参数化原子工具 + 按流派动态可见范围裁剪, 纯 Dart).
//
// 复刻 Tianfu Agent 的核心工程思想:
//   - 彻底禁止大模型心算干支刑冲、大运流年、紫微飞星四化或奇门九宫生克
//   - 动态工具范围控制 (Dynamic Tool Scoping):
//     BaziSubAgent 仅见 12 个 bazi_* 工具, ZiWeiSubAgent 仅见 12 个 ziwei_* 工具,
//     QiMenSubAgent 仅见 11 个 qimen_* 工具, 杜绝全量工具列表污染上下文.

import 'package:lunar/lunar.dart';

import '../core/bazi_rules.dart';
import '../core/qimen.dart';
import '../core/ziwei.dart';
import '../core/ziwei_rules.dart';
import 'models.dart';

class TianfuToolRegistry {
  final Map<String, dynamic>? baziExtras;
  final Map<String, dynamic>? ziweiExtras;
  final Map<String, dynamic>? qimenExtras;
  final String gender;
  final DateTime? referenceTime;
  final PartnerSpec? partner;

  /// 运行期可由 Agent 主动调用 `qimen_cast_live_chart` 实时起出的当前问事奇门盘。
  Map<String, dynamic>? _liveQiMenExtras;

  TianfuToolRegistry({
    this.baziExtras,
    this.ziweiExtras,
    this.qimenExtras,
    this.gender = '',
    this.referenceTime,
    this.partner,
  });

  /// 当前生效的奇门盘（若 Agent 已实时起局则优先返回实时问事盘，否则返回原盘）。
  Map<String, dynamic>? get activeQiMenExtras => _liveQiMenExtras ?? qimenExtras;

  /// 是否已由 Agent 在本轮自主起出了新的实时问事奇门盘。
  Map<String, dynamic>? get castLiveQiMenChart => _liveQiMenExtras;

  /// 面向真·自主 Function Calling Agent 的高纯度工具集（覆盖八字/紫微钦天/奇门实时决策）。
  /// 严格精简在 14~16 个高语义工具内，避免工具列表冗余导致模型选错。
  List<Map<String, dynamic>> toolsForAutonomousAgent() => [
        if (baziExtras != null) ..._baziProgressiveSchemas,
        if (baziExtras != null) ..._baziExtendedSchemas,
        if (baziExtras != null && partner != null) _baziCompatibilitySchema,
        if (ziweiExtras != null) ..._ziweiProgressiveSchemas,
        if (ziweiExtras != null) ..._ziweiExtendedSchemas,
        if (ziweiExtras != null && partner != null) _ziweiCompatibilitySchema,
        ..._qimenAutonomousSchemas,
      ];

  /// 面向隔离 Multi-Sub-Agent 的严格作用域工具集（「看不到=不存在」）.
  List<Map<String, dynamic>> toolsForIsolatedSubAgent(String scope) =>
      switch (scope) {
        'bazi' => baziExtras != null
            ? [
                ..._baziProgressiveSchemas,
                ..._baziExtendedSchemas,
                if (partner != null) _baziCompatibilitySchema,
              ]
            : const [],
        'ziwei' => ziweiExtras != null
            ? [
                ..._ziweiProgressiveSchemas,
                ..._ziweiExtendedSchemas,
                if (partner != null) _ziweiCompatibilitySchema,
              ]
            : const [],
        'qimen' => _qimenAutonomousSchemas,
        _ => const [],
      };

  /// 返回指定流派的 OpenAI `tools` JSON schema 列表.
  List<Map<String, dynamic>> toolsForScope(String scope) {
    return switch (scope) {
      'bazi' => baziExtras != null ? [..._baziProgressiveSchemas, ..._baziSchemas] : const [],
      'ziwei' => ziweiExtras != null ? [..._ziweiProgressiveSchemas, ..._ziweiSchemas] : const [],
      'qimen' => qimenExtras != null ? _qimenSchemas : const [],
      _ => [
          if (baziExtras != null) ..._baziSchemas,
          if (ziweiExtras != null) ..._ziweiSchemas,
          if (qimenExtras != null) ..._qimenSchemas,
        ],
    };
  }

  /// 1:1 复刻 Tianfu Agent 渐进式交错思考专用精简工具集 (Reasoning-as-a-Tool):
  /// 控制在 9~12 个高纯度语义工具，彻底避免工具过多导致的选错与上下文污染.
  List<Map<String, dynamic>> toolsForProgressiveMode({
    required bool includeQiMen,
  }) =>
      [
        if (baziExtras != null) ..._baziProgressiveSchemas,
        if (ziweiExtras != null) ..._ziweiProgressiveSchemas,
        if (includeQiMen && qimenExtras != null) ..._qimenSchemas.take(5),
      ];

  static final Map<String, dynamic> _baziCompatibilitySchema = _fn(
    'bazi_compatibility_compare',
    '【双人合盘】确定性对比本人与合盘对象（完整生辰或仅出生年）的天干五合/生克十神、年日支六冲/六合/相刑/六害及五行互补',
    properties: {
      'relation': {'type': 'string', 'description': '关系类型，如 恋人/配偶/亲子/朋友/商业/其他'},
    },
  );

  Map<String, dynamic> _executeCompatibilityCompare(
    Map<String, dynamic> selfBazi,
    Map<String, dynamic> args,
  ) {
    final p = partner;
    if (p == null) return {'error': '当前未选择合盘对象'};
    final rel = (args['relation']?.toString() ?? p.relation).trim();
    final selfPillars =
        (selfBazi['pillars'] as Map?)?.cast<String, dynamic>() ?? {};
    final selfDm = (selfBazi['dayMaster'] as String?) ?? '';
    final selfYearGz = (selfPillars['year'] as String?) ?? '';
    final selfMonthGz = (selfPillars['month'] as String?) ?? '';
    final selfDayGz = (selfPillars['day'] as String?) ?? '';
    final selfHourGz = (selfPillars['hour'] as String?) ?? '';

    const chongPairs = {'子午', '午子', '丑未', '未丑', '寅申', '申寅', '卯酉', '酉卯', '辰戌', '戌辰', '巳亥', '亥巳'};
    const hePairs = {'子丑', '丑子', '寅亥', '亥寅', '卯戌', '戌卯', '辰酉', '酉辰', '巳申', '申巳', '午未', '未午'};
    const haiPairs = {'子未', '未子', '丑午', '午丑', '寅巳', '巳寅', '卯辰', '辰卯', '申亥', '亥申', '酉戌', '戌酉'};
    const ganHePairs = {'甲己', '己甲', '乙庚', '庚乙', '丙辛', '辛丙', '丁壬', '壬丁', '戊癸', '癸戊'};
    const xingPairs = {'寅巳', '巳寅', '巳申', '申巳', '寅申', '申寅', '丑戌', '戌丑', '戌未', '未戌', '丑未', '未丑', '子卯', '卯子'};

    String pairRelation(String a, String b) {
      if (a.isEmpty || b.isEmpty) return '';
      final key = '$a$b';
      if (chongPairs.contains(key)) return '$a$b六冲';
      if (hePairs.contains(key)) return '$a$b六合';
      if (haiPairs.contains(key)) return '$a$b六害';
      if (xingPairs.contains(key)) return '$a$b相刑';
      return '';
    }

    final interactions = <String>[];

    // 模式 A：完整生辰日期
    final bd = (p.birthDate ?? '').trim();
    final dmMatch = RegExp(r'^(\d{4})\D(\d{1,2})\D(\d{1,2})$').firstMatch(bd);
    if (dmMatch != null) {
      final py = int.parse(dmMatch.group(1)!);
      final pm = int.parse(dmMatch.group(2)!);
      final pd = int.parse(dmMatch.group(3)!);
      final bt = (p.birthTime ?? '').trim();
      final tmMatch = RegExp(r'^(\d{1,2})\D(\d{1,2})').firstMatch(bt);
      final hasTime = tmMatch != null;
      final solar = hasTime
          ? Solar.fromYmdHms(
              py, pm, pd, int.parse(tmMatch.group(1)!), int.parse(tmMatch.group(2)!), 0)
          : Solar.fromYmdHms(py, pm, pd, 12, 0, 0);
      final ec = solar.getLunar().getEightChar();
      final pYear = ec.getYear();
      final pMonth = ec.getMonth();
      final pDay = ec.getDay();
      final pHour = hasTime ? ec.getTime() : '';
      final pDm = pDay.isNotEmpty ? pDay[0] : '';

      final selfToPartner = (selfDm.isNotEmpty && pDm.isNotEmpty)
          ? tenGodOf(selfDm, pDm)
          : '';
      final partnerToSelf = (selfDm.isNotEmpty && pDm.isNotEmpty)
          ? tenGodOf(pDm, selfDm)
          : '';
      if (selfDm.isNotEmpty && pDm.isNotEmpty && ganHePairs.contains('$selfDm$pDm')) {
        interactions.add('日干五合：$selfDm与$pDm相合（主吸引力与羁绊）');
      }
      for (final item in [
        ('年支', selfYearGz, pYear),
        ('月支', selfMonthGz, pMonth),
        ('日支(配偶宫)', selfDayGz, pDay),
      ]) {
        if (item.$2.length >= 2 && item.$3.length >= 2) {
          final r = pairRelation(item.$2[1], item.$3[1]);
          if (r.isNotEmpty) interactions.add('${item.$1}$r');
        }
      }
      if (selfDayGz.length >= 2 && pDay.length >= 2) {
        final selfDayEl = zhiElement[selfDayGz[1]] ?? '';
        final pDayEl = zhiElement[pDay[1]] ?? '';
        if (selfDayEl.isNotEmpty && selfDayEl == pDayEl) {
          interactions.add('双方日支同属$selfDayEl，节奏接近');
        }
      }

      final selfEls = _countElements([selfYearGz, selfMonthGz, selfDayGz, selfHourGz]);
      final partnerEls = _countElements([pYear, pMonth, pDay, pHour]);
      final complement = <String>[];
      for (final el in const ['木', '火', '土', '金', '水']) {
        if ((selfEls[el] ?? 0) <= 1 && (partnerEls[el] ?? 0) >= 2) {
          complement.add('对方补足本人偏弱之$el');
        }
        if ((partnerEls[el] ?? 0) <= 1 && (selfEls[el] ?? 0) >= 2) {
          complement.add('本人补足对方偏弱之$el');
        }
      }

      return {
        'mode': 'full_chart',
        'relation': rel,
        'partnerLabel': p.displayLabel,
        'selfPillars': '$selfYearGz $selfMonthGz $selfDayGz ${selfHourGz.isEmpty ? "—" : selfHourGz}',
        'partnerPillars': '$pYear $pMonth $pDay ${pHour.isEmpty ? "—" : pHour}',
        'selfDayMaster': selfDm,
        'partnerDayMaster': pDm,
        'tenGodView': '本人看对方日干为「$selfToPartner」，对方看本人日干为「$partnerToSelf」',
        'interactions': interactions,
        'elementBalance': {
          'self': selfEls,
          'partner': partnerEls,
          'complementNotes': complement,
        },
        'caveat': hasTime ? '双方四柱完整' : '对方未填具体时辰，时柱与子女/晚年契合受限',
      };
    }

    // 模式 B：仅填出生年
    final yr = p.birthYearOnly;
    if (yr != null && yr >= 1900 && yr <= 2100) {
      final pYear = Solar.fromYmd(yr, 6, 15).getLunar().getEightChar().getYear();
      final pGan = pYear.isNotEmpty ? pYear[0] : '';
      final pZhi = pYear.length >= 2 ? pYear[1] : '';
      final ganRel = (selfDm.isNotEmpty && pGan.isNotEmpty)
          ? '对方年干$pGan为本人日干$selfDm之「${tenGodOf(selfDm, pGan)}」'
          : '';
      if (selfYearGz.length >= 2 && pZhi.isNotEmpty) {
        final r = pairRelation(selfYearGz[1], pZhi);
        if (r.isNotEmpty) interactions.add('年支对照：$r');
      }
      if (selfDayGz.length >= 2 && pZhi.isNotEmpty) {
        final r = pairRelation(selfDayGz[1], pZhi);
        if (r.isNotEmpty) interactions.add('本人日支×对方年支：$r');
      }
      if (selfDm.isNotEmpty && pGan.isNotEmpty && ganHePairs.contains('$selfDm$pGan')) {
        interactions.add('本人日干与对方年干相合：$selfDm$pGan');
      }
      return {
        'mode': 'birth_year_only',
        'relation': rel,
        'partnerLabel': p.displayLabel,
        'partnerYearGanZhi': pYear,
        'tenGodView': ganRel,
        'interactions': interactions,
        'caveat': '仅提供对方出生年份，只能做年柱与本命年/日柱粗粒度对照，不能推断对方日主与时柱细节。',
      };
    }

    return {'error': '合盘对象缺少出生日期或出生年份'};
  }

  static Map<String, int> _countElements(List<String> gzs) {
    final m = {'木': 0, '火': 0, '土': 0, '金': 0, '水': 0};
    for (final gz in gzs) {
      if (gz.isEmpty) continue;
      final ge = ganElement[gz[0]];
      if (ge != null) m[ge] = (m[ge] ?? 0) + 1;
      if (gz.length >= 2) {
        final ze = zhiElement[gz[1]];
        if (ze != null) m[ze] = (m[ze] ?? 0) + 1;
      }
    }
    return m;
  }

  /// 确定性提取某次工具调用对应的八字六柱动态虚线圈 + 弧线叠加层（供右侧命盘实时绘弧）.
  static List<BaziRelationOverlay> extractBaziRelationOverlays({
    required String toolName,
    required Map<String, dynamic> args,
    required Map<String, dynamic>? baziExtras,
    String? daYunGz,
    String? liuNianGz,
  }) {
    if (baziExtras == null) return const [];
    final pillars =
        (baziExtras['pillars'] as Map?)?.cast<String, dynamic>() ?? {};

    final cols = <String, String>{
      if (liuNianGz != null && liuNianGz.length >= 2) 'liunian': liuNianGz,
      if (daYunGz != null && daYunGz.length >= 2) 'dayun': daYunGz,
      'year': (pillars['year'] as String?) ?? '',
      'month': (pillars['month'] as String?) ?? '',
      'day': (pillars['day'] as String?) ?? '',
      'hour': (pillars['hour'] as String?) ?? '',
    };

    const gans = '甲乙丙丁戊己庚辛壬癸';
    const zhis = '子丑寅卯辰巳午未申酉戌亥';
    const chongPairs = {'子午', '午子', '丑未', '未丑', '寅申', '申寅', '卯酉', '酉卯', '辰戌', '戌辰', '巳亥', '亥巳'};
    const hePairs = {'子丑', '丑子', '寅亥', '亥寅', '卯戌', '戌卯', '辰酉', '酉辰', '巳申', '申巳', '午未', '未午'};
    const haiPairs = {'子未', '未子', '丑午', '午丑', '寅巳', '巳寅', '卯辰', '辰卯', '申亥', '亥申', '酉戌', '戌酉'};
    const xingPairs = {'寅巳', '巳寅', '巳申', '申巳', '寅申', '申寅', '丑戌', '戌丑', '戌未', '未戌', '丑未', '未丑', '子卯', '卯子'};
    const halfHePairs = {
      '申子', '子申', '子辰', '辰子', '寅午', '午寅', '午戌', '戌午',
      '巳酉', '酉巳', '酉丑', '丑酉', '亥卯', '卯亥', '卯未', '未卯',
    };

    String? classifyZhi(String a, String b) {
      final k = '$a$b';
      if (chongPairs.contains(k)) return '冲';
      if (hePairs.contains(k)) return '合';
      if (xingPairs.contains(k)) return '刑';
      if (halfHePairs.contains(k)) return '会';
      if (haiPairs.contains(k)) return '害';
      return null;
    }

    List<String> findColsFor(String ch, String row) {
      final out = <String>[];
      for (final k in const ['liunian', 'dayun', 'year', 'month', 'day', 'hour']) {
        final gz = cols[k] ?? '';
        if (gz.length < 2) continue;
        if (row == 'gan' && gz[0] == ch) out.add(k);
        if (row == 'zhi' && gz[1] == ch) out.add(k);
      }
      return out;
    }

    final overlays = <BaziRelationOverlay>[];
    void addUnique(String row, String a, String b, String label) {
      if (a == b) return;
      final exists = overlays.any((o) =>
          o.row == row &&
          ((o.colA == a && o.colB == b) || (o.colA == b && o.colB == a)));
      if (!exists) {
        overlays.add(BaziRelationOverlay(row: row, colA: a, colB: b, label: label));
      }
    }

    if (toolName == 'bazi_pair_effect') {
      final pair = (args['pair']?.toString() ?? '').trim();
      final label = pair.contains('冲')
          ? '冲'
          : (pair.contains('争合') || pair.contains('合')
              ? '合'
              : (pair.contains('刑')
                  ? '刑'
                  : (pair.contains('会')
                      ? '会'
                      : (pair.contains('害') ? '害' : '合'))));
      final matchedGans = <String>[];
      final matchedZhis = <String>[];
      for (var i = 0; i < pair.length; i++) {
        final ch = pair[i];
        if (gans.contains(ch) && !matchedGans.contains(ch)) matchedGans.add(ch);
        if (zhis.contains(ch) && !matchedZhis.contains(ch)) matchedZhis.add(ch);
      }
      if (matchedZhis.length >= 2) {
        final aCols = findColsFor(matchedZhis[0], 'zhi');
        final bCols = findColsFor(matchedZhis[1], 'zhi');
        for (final ca in aCols) {
          for (final cb in bCols) {
            addUnique('zhi', ca, cb, label);
          }
        }
      } else if (matchedGans.length >= 2) {
        final aCols = findColsFor(matchedGans[0], 'gan');
        final bCols = findColsFor(matchedGans[1], 'gan');
        for (final ca in aCols) {
          for (final cb in bCols) {
            addUnique('gan', ca, cb, label);
          }
        }
      }
      return overlays.take(3).toList();
    }

    if (toolName == 'bazi_query_dayun' && cols.containsKey('dayun')) {
      final dyZhi = cols['dayun']![1];
      for (final target in const ['hour', 'day', 'month', 'year']) {
        final tgz = cols[target] ?? '';
        if (tgz.length < 2) continue;
        final rel = classifyZhi(dyZhi, tgz[1]);
        if (rel != null) {
          addUnique('zhi', 'dayun', target, rel);
          if (overlays.length >= 2) break;
        }
      }
      return overlays;
    }

    if (toolName == 'bazi_query_liunian' && cols.containsKey('liunian')) {
      final lnZhi = cols['liunian']![1];
      for (final target in const ['day', 'dayun', 'month', 'year', 'hour']) {
        final tgz = cols[target] ?? '';
        if (tgz.length < 2) continue;
        final rel = classifyZhi(lnZhi, tgz[1]);
        if (rel != null) {
          addUnique('zhi', 'liunian', target, rel);
          if (overlays.length >= 2) break;
        }
      }
      return overlays;
    }

    if (toolName == 'bazi_list_natal_pairs') {
      const natal = ['year', 'month', 'day', 'hour'];
      for (var i = 0; i < natal.length; i++) {
        final a = cols[natal[i]] ?? '';
        if (a.length < 2) continue;
        for (var j = i + 1; j < natal.length; j++) {
          final b = cols[natal[j]] ?? '';
          if (b.length < 2) continue;
          final rel = classifyZhi(a[1], b[1]);
          if (rel == '冲' || rel == '合') {
            addUnique('zhi', natal[i], natal[j], rel!);
            if (overlays.length >= 2) return overlays;
          }
        }
      }
    }

    return overlays;
  }

  /// 生成与原版 Tianfu UI 一致的中文语义工具胶囊 (badge, displayTitle).
  static (String badge, String title) describeToolCall(
    String toolName,
    Map<String, dynamic> args,
  ) {
    switch (toolName) {
      case 'bazi_analyze_flow':
        return ('分析流通', '八字原局流通关系');
      case 'bazi_list_natal_pairs':
        return ('排布命盘', '扫描原局全部干支刑冲合会关系');
      case 'bazi_pair_effect':
        final p = (args['pair']?.toString() ?? '干支组合').trim();
        return ('排布命盘', '$p对原局的影响');
      case 'bazi_check_pattern_bingyao':
        return ('检查命盘', '格局与喜忌分析');
      case 'bazi_strength_uncertainty':
        return ('检查命盘', '强弱候选与工具不确定性评估');
      case 'bazi_query_dayun':
        final y = args['year']?.toString() ?? '';
        final aspect = args['aspect']?.toString() ?? '干支十神与原局合会害';
        return ('查询大运', '${y.isNotEmpty ? '$y年所在' : ''}大运$aspect');
      case 'bazi_compatibility_compare':
        final rel = (args['relation']?.toString() ?? '关系').trim();
        return ('双人合盘', '对比双方命盘日主/地支合克与$rel契合度');
      case 'bazi_query_liunian':
        final y = args['year']?.toString() ?? '';
        final aspect = args['aspect']?.toString() ?? '干支十神与刑冲激荡';
        return ('查询流年', '$y流年$aspect');
      case 'bazi_query_liumonth':
        final y = args['year']?.toString() ?? '';
        final mo = args['month']?.toString() ?? '';
        return ('查询流月', '$y年${mo.isNotEmpty ? "$mo月" : "全年"}流月重点与冲合');
      case 'bazi_query_liuday':
        final d = args['date']?.toString() ?? '近期';
        return ('查询流日', '$d流日干支与原局互动');
      case 'qimen_birth_chart':
        return ('终身奇门', '按生辰排布终身奇门四干落宫');
      case 'ziwei_qintian_overview':
        return ('查询星曜', '本命十二宫钦天四化(生年/离心/向心)结构');
      case 'ziwei_query_year_overlay':
        final y = args['year']?.toString() ?? '';
        final rawRole = (args['palace_role']?.toString() ?? '命宫').trim();
        final role = rawRole.endsWith('宫') ? rawRole : '$rawRole宫';
        return ('查询星曜', '$y流年$role星曜及大限层级');
      case 'ziwei_query_month_overlay':
        final y = args['year']?.toString() ?? '';
        final mo = args['month']?.toString() ?? '';
        final role = (args['palace_role']?.toString() ?? '命宫').trim();
        return ('查询流月', '$y年$mo月 紫微流月$role四代叠宫');
      case 'ziwei_natal_flying_trigger':
        final from = args['from_palace']?.toString() ?? '命宫';
        return ('查询星曜', '$from宫干飞化与生年忌交汇');
      case 'ziwei_quality_change':
        final role = (args['palace_role']?.toString() ?? '全盘').trim();
        return ('自化质变', '查核$role生年遇自化质变规则');
      case 'ziwei_same_group_effect':
        return ('同组象意', '查核全盘禄忌/权科同组与对宫成线');
      case 'ziwei_get_star_imagery':
        final role = (args['palace_role']?.toString() ?? '命宫').trim();
        return ('星曜象意', '核对$role星曜庙旺与传统象意');
      case 'ziwei_synastry_compare':
        return ('紫微合盘', '追踪双方宫干互飞四化与交汇宫位');
      case 'qimen_cast_live_chart':
        return ('排布命盘', '获取实时奇门盘');
      case 'qimen_inspect_full_chart':
        return ('查看全盘', '当前整体气场与伏吟反吟状态');
      case 'qimen_decision_palaces':
        final q = (args['question']?.toString() ?? '').trim();
        return ('查询宫位', q.isNotEmpty ? '定位「$q」用神宫与日干宫对照' : '事项用神宫与日干宫对照');
      case 'qimen_palace_detail':
        final pnum = args['palace_num']?.toString() ?? '';
        return ('查询宫位', '洛书第 $pnum 宫星门神干与格局');
      case 'qimen_palace_relation':
        return ('对照宫位', '两宫五行生克与主客关系');
      case 'qimen_estimate_quantity':
        return ('查询工具', '奇门定数工具（值使内外盘与旺衰）');
      case 'qimen_scan_timing_window':
        return ('查询时段', '定应期与未来 7 天逐日马星逢冲/空亡填实扫描');
      default:
        if (toolName.startsWith('bazi_')) return ('八字算子', toolName);
        if (toolName.startsWith('ziwei_')) return ('紫微算子', toolName);
        if (toolName.startsWith('qimen_')) return ('奇门算子', toolName);
        return ('原子工具', toolName);
    }
  }

  /// 原有 35 个基础原子工具名称清单 (供兼容性测试与审计).
  static List<String> allToolNames() => [
        for (final t in [..._baziSchemas, ..._ziweiSchemas, ..._qimenSchemas])
          (t['function'] as Map)['name'] as String,
      ];

  /// 含渐进式推理级工具在内的全部工具名称清单.
  static List<String> allProgressiveToolNames() => [
        for (final t in [..._baziProgressiveSchemas, ..._ziweiProgressiveSchemas])
          (t['function'] as Map)['name'] as String,
      ];

  /// 确定性执行单个原子工具调用 (<2ms 本地内存计算).
  Map<String, dynamic> execute(String toolName, Map<String, dynamic> args) {
    if (toolName.startsWith('bazi_')) {
      return _executeBazi(toolName, args);
    }
    if (toolName.startsWith('ziwei_')) {
      return _executeZiWei(toolName, args);
    }
    if (toolName.startsWith('qimen_')) {
      return _executeQiMen(toolName, args);
    }
    return {'error': '未知原子工具: $toolName'};
  }

  // ======================= 八字 12 个原子工具 =======================

  Map<String, dynamic> _executeBazi(String name, Map<String, dynamic> args) {
    final ex = baziExtras;
    if (ex == null) return {'error': '当前会话缺少八字盘数据'};
    final ra = (ex['ruleAnalysis'] as Map?)?.cast<String, dynamic>() ?? {};
    final pillars = (ex['pillars'] as Map?)?.cast<String, dynamic>() ?? {};
    final ss = (ex['shiShen'] as Map?)?.cast<String, dynamic>() ?? {};

    switch (name) {
      case 'bazi_analyze_flow':
        return BaziRuleEngine.analyzeFlow(ex);
      case 'bazi_list_natal_pairs':
        return {'natalPairs': BaziRuleEngine.enumeratePairInteractions(ex)};
      case 'bazi_pair_effect':
        final pair = (args['pair']?.toString() ?? '').trim();
        return BaziRuleEngine.analyzePairEffect(ex, pair);
      case 'bazi_check_pattern_bingyao':
        return BaziRuleEngine.checkPatternAndBingYao(ex);
      case 'bazi_strength_uncertainty':
        return BaziRuleEngine.evaluateStrengthWithUncertainty(ex);
      case 'bazi_query_dayun':
        return BaziRuleEngine.queryDaYunDetail(
          ex,
          targetYear: _parseInt(args['year']),
          daYunGz: args['dayun_gz']?.toString(),
        );
      case 'bazi_compatibility_compare':
        return _executeCompatibilityCompare(ex, args);
      case 'bazi_query_liunian':
        final year = _parseInt(args['year']) ?? DateTime.now().year;
        return BaziRuleEngine.queryLiuNianDetail(ex, year);
      case 'bazi_query_liumonth':
        final year = _parseInt(args['year']) ?? DateTime.now().year;
        final month = _parseInt(args['month']);
        return _executeBaziLiuMonth(ex, year, month);
      case 'bazi_query_liuday':
        final dStr = args['date']?.toString();
        final days = _parseInt(args['days']) ?? 1;
        return _executeBaziLiuDay(ex, dStr, days);
      case 'bazi_chart_overview':
        return {
          'pillars': pillars,
          'dayMaster': ex['dayMaster'],
          'gender': ex['gender'],
          'lunarDate': ex['lunarDate'],
          'shiShen': ss,
          'naYin': ra['naYin'],
          'diShi': ra['diShi'],
          'xunKong': ra['xunKong'],
          'taiYuan': ra['taiYuan'],
        };
      case 'bazi_strength_and_yongshen':
        return (ra['strength'] as Map?)?.cast<String, dynamic>() ??
            BaziRuleEngine.quantifyStrengthAndYongShen(
              yearGz: (pillars['year'] as String?) ?? '',
              monthGz: (pillars['month'] as String?) ?? '',
              dayGz: (pillars['day'] as String?) ?? '',
              hourGz: (pillars['hour'] as String?) ?? '',
            );
      case 'bazi_pillar_interactions':
        return (ra['interactions'] as Map?)?.cast<String, dynamic>() ?? {};
      case 'bazi_high_signal_shensha':
        return {'shenSha': ra['shenSha'] ?? {}};
      case 'bazi_dayun_timeline':
        return {
          'startYun': ex['startYun'],
          'daYun': ex['daYun'],
        };
      case 'bazi_analyze_year':
        final year = _parseInt(args['year']) ?? DateTime.now().year;
        return BaziRuleEngine.analyzeTargetYear(ex, year);
      case 'bazi_compare_candidate_years':
        final years = _parseIntList(args['years']);
        final topic = (args['topic']?.toString() ?? '综合').trim();
        if (years.isEmpty) {
          return {'error': 'years 参数不能为空'};
        }
        return BaziRuleEngine.compareCandidateYears(ex, years, topic);
      case 'bazi_spouse_and_marriage':
        final gender = (ex['gender'] as String?) ?? '';
        final isMale = gender == '男' || gender.toLowerCase() == 'male';
        final dayGz = (pillars['day'] as String?) ?? '';
        return {
          'gender': gender,
          'spousePalace': dayGz,
          'spousePalaceHiddenShiShen': ss['dayZhi'],
          'spouseStarType': isMale ? '正财/偏财(妻星)' : '正官/七杀(夫星)',
          'natalInteractions': ra['interactions'],
          'marriageShenSha': {
            for (final k in const ['红鸾', '天喜', '桃花(咸池)', '阴差阳错'])
              if ((ra['shenSha'] as Map?)?.containsKey(k) == true)
                k: (ra['shenSha'] as Map)[k],
          },
        };
      case 'bazi_career_and_wealth':
        return {
          'monthPillar': pillars['month'],
          'monthShiShen': '${ss["monthGan"]} / ${ss["monthZhi"]}',
          'strengthAndYongShen': ra['strength'],
          'daYun': ex['daYun'],
        };
      case 'bazi_health_five_elements':
        final st = (ra['strength'] as Map?)?.cast<String, dynamic>() ?? {};
        final scores =
            (st['elementScores'] as Map?)?.cast<String, dynamic>() ?? {};
        final weakEls = scores.entries
            .where((e) => (e.value as num) <= 10)
            .map((e) => e.key)
            .toList();
        final excessEls = scores.entries
            .where((e) => (e.value as num) >= 35)
            .map((e) => e.key)
            .toList();
        return {
          'elementScores': scores,
          'deficientElements': weakEls,
          'excessElements': excessEls,
          'tiaoHou': st['tiaoHou'],
          'organMapping': const {
            '木': '肝胆/神经情绪',
            '火': '心脏/血液/眼目',
            '土': '脾胃/消化系统',
            '金': '肺呼吸/筋骨/皮肤',
            '水': '肾泌尿/内分泌/耳',
          },
        };
      case 'bazi_six_relatives_palace':
        final rel = (args['relative']?.toString() ?? '父母').trim();
        final mapping = switch (rel) {
          '父亲' || '父' => {
              'palace': '年柱(${pillars["year"]}) / 月柱(${pillars["month"]})',
              'star': '偏财为主、正财为辅',
            },
          '母亲' || '母' => {
              'palace': '月柱(${pillars["month"]}) / 年柱(${pillars["year"]})',
              'star': '正印为主、偏印为辅',
            },
          '子女' || '孩子' => {
              'palace': '时柱(${pillars["hour"]})',
              'star': '男命看官杀、女命看食伤',
            },
          '配偶' => {
              'palace': '日支夫妻宫(${pillars["day"]})',
              'star': '男命看财星、女命看官杀',
            },
          _ => {
              'palace': '年柱(${pillars["year"]}) / 月柱(${pillars["month"]})',
              'star': '偏财(父)与正印(母)',
            },
        };
        return {
          'relative': rel,
          ...mapping,
          'hiddenStems': ra['hiddenStems'],
          'interactions': ra['interactions'],
        };
      case 'bazi_time_boundary_check':
        return {
          'solarCorrection': ex['solarCorrection'],
          'boundaryRisk': ex['boundaryRisk'],
        };
      default:
        return {'error': '未知八字工具: $name'};
    }
  }

  // ======================= 紫微 12 个原子工具 =======================

  Map<String, dynamic> _executeZiWei(String name, Map<String, dynamic> args) {
    final ex = ziweiExtras;
    if (ex == null) return {'error': '当前会话缺少紫微命盘(可能未填出生时辰)'};

    switch (name) {
      case 'ziwei_qintian_overview':
        return ZiWeiRuleEngine.computeQinTianMatrix(ex);
      case 'ziwei_query_year_overlay':
        final year = _parseInt(args['year']) ?? DateTime.now().year;
        final role = (args['palace_role']?.toString() ?? '命宫').trim();
        return ZiWeiRuleEngine.queryYearPalaceOverlay(ex, year, role);
      case 'ziwei_natal_flying_trigger':
        final from = (args['from_palace']?.toString() ?? '命宫').trim();
        return ZiWeiRuleEngine.computeFlyingSiHua(ex, from);
      case 'ziwei_query_month_overlay':
        final year = _parseInt(args['year']) ?? DateTime.now().year;
        final month = _parseInt(args['month']) ?? DateTime.now().month;
        final role = (args['palace_role']?.toString() ?? '命宫').trim();
        return _executeZiWeiMonthOverlay(ex, year, month, role);
      case 'ziwei_quality_change':
        final role = args['palace_role']?.toString();
        return _executeZiWeiQualityChange(ex, role);
      case 'ziwei_same_group_effect':
        return _executeZiWeiSameGroup(ex);
      case 'ziwei_get_star_imagery':
        final role = (args['palace_role']?.toString() ?? '命宫').trim();
        return _executeZiWeiStarImagery(ex, role);
      case 'ziwei_synastry_compare':
        return _executeZiWeiSynastry(ex, _parseInt(args['year']));
      case 'ziwei_chart_overview':
        return {
          'mingPalace': ex['mingPalace'],
          'shenPalaceZhi': ex['shenPalaceZhi'],
          'bureau': ex['bureau'],
          'ziWeiZhi': ex['ziWeiZhi'],
          'yearGanZhi': ex['yearGanZhi'],
          'siHua': ex['siHua'],
          'daXianDirection': ex['daXianDirection'],
          'qiYunAge': ex['qiYunAge'],
          'patterns': ex['patterns'],
          'isLateZi': ex['isLateZi'],
          'isLeapMonth': ex['isLeapMonth'],
        };
      case 'ziwei_sanfang_sizheng':
        final palace = (args['palace']?.toString() ?? '命宫').trim();
        return ZiWeiRuleEngine.getSanFangSiZheng(ex, palace);
      case 'ziwei_palace_detail':
        final palace = (args['palace']?.toString() ?? '命宫').trim();
        return ZiWeiRuleEngine.palaceDetail(ex, palace);
      case 'ziwei_flying_sihua':
        final from = (args['from_palace']?.toString() ?? '命宫').trim();
        return ZiWeiRuleEngine.computeFlyingSiHua(ex, from);
      case 'ziwei_natal_sihua_focus':
        final palaces = ((ex['palaces'] as List?) ?? const []).cast<Map>();
        final focus = <Map<String, dynamic>>[];
        for (final p in palaces) {
          final tagged = [
            ...((p['stars'] as List?) ?? const []).cast<String>(),
            ...((p['luckyStars'] as List?) ?? const []).cast<String>(),
          ].where((s) => RegExp(r'[禄权科忌]$').hasMatch(s)).toList();
          if (tagged.isNotEmpty) {
            focus.add({
              'palace': p['name'],
              'ganZhi': p['ganZhi'],
              'siHuaStars': tagged,
            });
          }
        }
        return {'natalSiHua': ex['siHua'], 'landedPalaces': focus};
      case 'ziwei_classic_patterns':
        return {'patterns': ZiWeiRuleEngine.detectPatterns(ex)};
      case 'ziwei_daxian_timeline':
        return {
          'direction': ex['daXianDirection'],
          'qiYunAge': ex['qiYunAge'],
          'daXian': ex['daXian'],
        };
      case 'ziwei_analyze_year':
        final year = _parseInt(args['year']) ?? DateTime.now().year;
        return ZiWeiRuleEngine.analyzeTargetYear(ex, year);
      case 'ziwei_compare_candidate_years':
        final years = _parseIntList(args['years']);
        final topic = (args['topic']?.toString() ?? '综合').trim();
        if (years.isEmpty) return {'error': 'years 参数不能为空'};
        return ZiWeiRuleEngine.compareCandidateYears(ex, years, topic);
      case 'ziwei_marriage_and_peach':
        return {
          'fuQiSanFang': ZiWeiRuleEngine.getSanFangSiZheng(ex, '夫妻'),
          'fuQiFlying': ZiWeiRuleEngine.computeFlyingSiHua(ex, '夫妻'),
          'fuDe': ZiWeiRuleEngine.palaceDetail(ex, '福德'),
        };
      case 'ziwei_career_and_wealth':
        return {
          'guanLuSanFang': ZiWeiRuleEngine.getSanFangSiZheng(ex, '官禄'),
          'caiBoDetail': ZiWeiRuleEngine.palaceDetail(ex, '财帛'),
          'guanLuFlying': ZiWeiRuleEngine.computeFlyingSiHua(ex, '官禄'),
          'caiBoFlying': ZiWeiRuleEngine.computeFlyingSiHua(ex, '财帛'),
        };
      case 'ziwei_health_and_disaster':
        return {
          'jiESanFang': ZiWeiRuleEngine.getSanFangSiZheng(ex, '疾厄'),
          'jiEFlying': ZiWeiRuleEngine.computeFlyingSiHua(ex, '疾厄'),
          'qianYiDetail': ZiWeiRuleEngine.palaceDetail(ex, '迁移'),
          'fuMuDetail': ZiWeiRuleEngine.palaceDetail(ex, '父母'),
        };
      default:
        return {'error': '未知紫微工具: $name'};
    }
  }

  // ======================= 奇门 11 个原子工具 =======================

  Map<String, dynamic> _executeQiMen(String name, Map<String, dynamic> args) {
    if (name == 'qimen_birth_chart') {
      return _executeBirthQiMen();
    }
    if (name == 'qimen_cast_live_chart') {
      final dtStr = args['datetime_iso']?.toString();
      final dt = (dtStr != null && dtStr.trim().isNotEmpty
              ? DateTime.tryParse(dtStr.trim())
              : null) ??
          referenceTime ??
          DateTime.now();
      final g = (args['gender']?.toString() ?? gender).trim();
      final chart = QiMenRuleEngine.buildChart(
        dateTime: dt,
        gender: g,
        isDestinyChart: false,
      );
      _liveQiMenExtras = chart;
      return {
        'status': 'ok',
        'effectiveDateTime': chart['effectiveDateTime'],
        'jieQi': chart['jieQi'],
        'yuanName': chart['yuanName'],
        'dunLabel': chart['dunLabel'],
        'pillars': '${chart["yearGz"]} ${chart["monthGz"]} ${chart["dayGz"]} ${chart["hourGz"]}',
        'dayGan': chart['dayGan'],
        'hourGan': chart['hourGan'],
        'xunShou': chart['xunShou'],
        'zhiFuStar': chart['zhiFuStar'],
        'zhiFuPalace': chart['zhiFuPalace'],
        'zhiShiDoor': chart['zhiShiDoor'],
        'zhiShiPalace': chart['zhiShiPalace'],
        'hourVoidBranches': chart['hourVoidBranches'],
        'horsePalace': chart['horsePalace'],
        'globalPatterns': chart['globalPatterns'],
      };
    }

    final ex = activeQiMenExtras;
    if (ex == null) {
      return {'error': '当前尚未起奇门盘，请先调用 qimen_cast_live_chart 起实时奇门盘'};
    }

    switch (name) {
      case 'qimen_chart_overview':
        return {
          'effectiveDateTime': ex['effectiveDateTime'],
          'jieQi': ex['jieQi'],
          'yuanName': ex['yuanName'],
          'dunLabel': ex['dunLabel'],
          'pillars': '${ex["yearGz"]} ${ex["monthGz"]} ${ex["dayGz"]} ${ex["hourGz"]}',
          'xunShou': ex['xunShou'],
          'zhiFuStar': ex['zhiFuStar'],
          'zhiFuPalace': ex['zhiFuPalace'],
          'zhiShiDoor': ex['zhiShiDoor'],
          'zhiShiPalace': ex['zhiShiPalace'],
          'globalPatterns': ex['globalPatterns'],
        };
      case 'qimen_palace_detail':
        final num = _parseInt(args['palace_num']) ?? 1;
        return QiMenRuleEngine.palaceDetail(ex, num) ?? {'error': '宫号无效'};
      case 'qimen_locate_stem':
        final stem = (args['stem']?.toString() ?? (ex['dayGan'] as String? ?? '戊')).trim();
        return QiMenRuleEngine.locateStem(ex, stem);
      case 'qimen_yongshen_analysis':
        final topic = (args['topic']?.toString() ?? '综合').trim();
        return QiMenRuleEngine.analyzeYongShen(ex, topic);
      case 'qimen_special_patterns':
        final palaces = ((ex['palaces'] as List?) ?? const []).cast<Map>();
        final hits = <Map<String, dynamic>>[];
        for (final p in palaces) {
          final pat = (p['stemPattern'] as String?) ?? '';
          final flags = ((p['flags'] as List?) ?? const []).cast<String>();
          if (pat.isNotEmpty || flags.isNotEmpty) {
            hits.add({
              'palace': p['palaceName'],
              'stemPattern': pat,
              'flags': flags,
            });
          }
        }
        return {
          'globalPatterns': ex['globalPatterns'],
          'palacePatterns': hits,
        };
      case 'qimen_palace_relation':
        final a = _parseInt(args['palace_a']) ?? 1;
        final b = _parseInt(args['palace_b']) ?? 6;
        return QiMenRuleEngine.palaceRelation(ex, a, b);
      case 'qimen_void_and_horse':
        return {
          'hourVoidBranches': ex['hourVoidBranches'],
          'hourVoidPalaces': ex['hourVoidPalaces'],
          'dayVoidBranches': ex['dayVoidBranches'],
          'dayVoidPalaces': ex['dayVoidPalaces'],
          'horsePalace': ex['horsePalace'],
        };
      case 'qimen_analyze_year':
        final year = _parseInt(args['year']) ?? DateTime.now().year;
        return QiMenRuleEngine.analyzeTargetYear(ex, year);
      case 'qimen_compare_candidate_years':
        final years = _parseIntList(args['years']);
        final topic = (args['topic']?.toString() ?? '综合').trim();
        if (years.isEmpty) return {'error': 'years 参数不能为空'};
        return QiMenRuleEngine.compareCandidateYears(ex, years, topic);
      case 'qimen_direction_and_timing':
        final palaces = ((ex['palaces'] as List?) ?? const []).cast<Map>();
        final luckyDirs = palaces
            .where((p) =>
                const ['开门', '休门', '生门'].contains(p['door']) &&
                !((p['flags'] as List?) ?? const []).contains('门迫'))
            .map((p) => '${p["direction"]}(${p["palaceName"]}·${p["door"]})')
            .toList();
        return {
          'favorableDirections': luckyDirs,
          'zhiShiDoor': ex['zhiShiDoor'],
          'zhiShiPalace': qimenPalaceNames[ex['zhiShiPalace']],
          'horseDirection': qimenPalaceDirection[ex['horsePalace']],
        };
      case 'qimen_family_relatives':
        return {
          'yearGanParents': QiMenRuleEngine.locateStem(ex, (ex['yearGan'] as String?) ?? '戊'),
          'dayGanSelf': QiMenRuleEngine.locateStem(ex, (ex['dayGan'] as String?) ?? '戊'),
          'hourGanChildren': QiMenRuleEngine.locateStem(ex, (ex['hourGan'] as String?) ?? '戊'),
        };
      case 'qimen_inspect_full_chart':
        return QiMenRuleEngine.inspectFullChart(ex);
      case 'qimen_decision_palaces':
        return QiMenRuleEngine.analyzeDecisionPalaces(
          ex,
          args['question']?.toString() ?? '',
        );
      case 'qimen_estimate_quantity':
        return QiMenRuleEngine.estimateQuantity(
          ex,
          question: args['question']?.toString() ?? '',
        );
      case 'qimen_scan_timing_window':
        final refStr = args['reference_time']?.toString();
        final refDt = (refStr != null ? DateTime.tryParse(refStr) : null) ??
            referenceTime ??
            DateTime.now();
        return QiMenRuleEngine.estimateTimingAndScanWindow(
          ex,
          referenceTime: refDt,
          question: args['question']?.toString() ?? '',
        );
      default:
        return {'error': '未知奇门工具: $name'};
    }
  }

  static int? _parseInt(dynamic v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v.trim());
    return null;
  }

  static List<int> _parseIntList(dynamic v) {
    if (v is List) {
      return v.map(_parseInt).whereType<int>().toList();
    }
    if (v is String) {
      return RegExp(r'\d{4}')
          .allMatches(v)
          .map((m) => int.parse(m.group(0)!))
          .toList();
    }
    return const [];
  }

  static Map<String, dynamic> _fn(
    String name,
    String desc, {
    Map<String, dynamic> properties = const {},
    List<String> required = const [],
  }) =>
      {
        'type': 'function',
        'function': {
          'name': name,
          'description': desc,
          'parameters': {
            'type': 'object',
            'properties': properties,
            if (required.isNotEmpty) 'required': required,
          },
        },
      };

  static final List<Map<String, dynamic>> _baziProgressiveSchemas = [
    _fn(
      'bazi_analyze_flow',
      '【分析流通】分析八字原局月令主线、五行生克源流、干支透藏、单柱盖头截脚、湿燥土与寒暖燥湿底色',
    ),
    _fn(
      'bazi_list_natal_pairs',
      '【排布命盘】一次性枚举原局所有实际存在的干支争合/五合/六冲/半刑/月令偏合/半合/半会组合及其藏干效应',
    ),
    _fn(
      'bazi_pair_effect',
      '【排布命盘】深度拆解原局某一组具体刑冲合会(如 丙辛争合/寅申相冲/子丑相合/申子半合/子丑半会/申寅半刑)的月令真假化与藏干对决',
      properties: {
        'pair': {'type': 'string', 'description': '关系名称，如 丙辛争合、寅申相冲、子丑相合'},
      },
      required: ['pair'],
    ),
    _fn(
      'bazi_check_pattern_bingyao',
      '【检查命盘】按流通病药法评定原局格局清浊度、第一用神、通关调候喜神、过旺边界限制条件与忌神',
    ),
    _fn(
      'bazi_strength_uncertainty',
      '【检查命盘】评估日主通根、扶抑参考值、从弱/专旺/中和临界候选状态及工具置信度(非确定性参考)',
    ),
    _fn(
      'bazi_query_dayun',
      '【查询大运】深度分析指定年份所在大运的干支十神、运干盖头截脚制约、运支与原局三会/三合/六合缓冲解冲及相害关系',
      properties: {
        'year': {'type': 'integer', 'description': '公历年份，如 2027'},
        'aspect': {'type': 'string', 'description': '查询侧重点说明，如 干支十神配置 / 与原局三会合害'},
      },
      required: ['year'],
    ),
    _fn(
      'bazi_query_liunian',
      '【查询流年】深度分析指定流年的干支十神、官杀并见混杂、与运干呼应的偏印制伤加固、燥湿调候及冲合日支藏干激荡',
      properties: {
        'year': {'type': 'integer', 'description': '公历年份，如 2027'},
        'aspect': {'type': 'string', 'description': '查询侧重点说明，如 干支十神配置 / 未丑相冲'},
      },
      required: ['year'],
    ),
  ];

  static final List<Map<String, dynamic>> _ziweiProgressiveSchemas = [
    _fn(
      'ziwei_qintian_overview',
      '【查询星曜】获取本命十二宫完整北派钦天四化矩阵(生年四化、本宫离心自化、对宫向心四化、权忌交战与生年忌执着点)',
    ),
    _fn(
      'ziwei_query_year_overlay',
      '【查询星曜】查询指定公历年流年某宫(命宫/官禄/财帛/夫妻/父母/福德/田宅/疾厄)的三代双向叠宫(流年×大限×本命)、钦天离心/向心四化与飞宫引动生年忌链路',
      properties: {
        'year': {'type': 'integer', 'description': '公历年份，如 2027'},
        'palace_role': {'type': 'string', 'description': '流年宫名，如 命宫、官禄、财帛、夫妻'},
      },
      required: ['year', 'palace_role'],
    ),
    _fn(
      'ziwei_natal_flying_trigger',
      '【查询星曜】追踪指定宫位宫干飞出的禄权科忌落入何宫，以及是否飞入或冲照生年忌宫',
      properties: {
        'from_palace': {'type': 'string', 'description': '发射宫名，如 命宫、夫妻、父母、福德'},
      },
      required: ['from_palace'],
    ),
  ];

  static final List<Map<String, dynamic>> _baziSchemas = [
    _fn('bazi_chart_overview', '获取四柱干支、十神、纳音、十二长生与旬空总览'),
    _fn('bazi_strength_and_yongshen', '量化日主旺衰分数、月令格局、调候与喜忌用神'),
    _fn('bazi_pillar_interactions', '查询原局四柱天干五合相冲与地支刑冲合害三合三会墓库'),
    _fn('bazi_high_signal_shensha', '查询高信噪比神煞(天乙贵人/禄神/羊刃/驿马/桃花/红鸾天喜等)'),
    _fn('bazi_dayun_timeline', '获取起运岁数及完整大运干支时间轴'),
    _fn(
      'bazi_analyze_year',
      '确定性推算指定公历年份的大运、流年干支、天克地冲、岁运并临与原局各宫刑冲合害',
      properties: {
        'year': {'type': 'integer', 'description': '公历四位年份，如 1996 或 2026'},
      },
      required: ['year'],
    ),
    _fn(
      'bazi_compare_candidate_years',
      '按指定主题(婚姻/事业/财运/健康/家庭/子女/学业/灾劫)横向打分对比多个候选年份的应期强度',
      properties: {
        'years': {
          'type': 'array',
          'items': {'type': 'integer'},
          'description': '候选公历年份数组，如 [1999, 2002, 2006]',
        },
        'topic': {'type': 'string', 'description': '事件主题'},
      },
      required: ['years', 'topic'],
    ),
    _fn('bazi_spouse_and_marriage', '专项查询日支夫妻宫、配偶星及婚恋核心神煞'),
    _fn('bazi_career_and_wealth', '专项查询月令事业格局、财官用神与大运走势'),
    _fn('bazi_health_five_elements', '按五行偏枯分布与调候分析健康体质隐患'),
    _fn(
      'bazi_six_relatives_palace',
      '专项查询指定六亲(父亲/母亲/配偶/子女)对应的宫位与星象',
      properties: {
        'relative': {'type': 'string', 'description': '父亲/母亲/配偶/子女'},
      },
      required: ['relative'],
    ),
    _fn('bazi_time_boundary_check', '检查真太阳时修正与跨时辰交界风险'),
  ];

  static final List<Map<String, dynamic>> _ziweiSchemas = [
    _fn('ziwei_chart_overview', '获取紫微命宫/身宫/五行局/生年四化与经典格局总览'),
    _fn(
      'ziwei_sanfang_sizheng',
      '查询指定宫位的三方四正(本宫/对宫冲照/财官三合)及空宫借星详情',
      properties: {
        'palace': {'type': 'string', 'description': '宫位名，如 命宫/夫妻/财帛/官禄/疾厄/父母'},
      },
      required: ['palace'],
    ),
    _fn(
      'ziwei_palace_detail',
      '查询单个宫位主星庙旺亮度、六吉六煞与借对宫说明',
      properties: {
        'palace': {'type': 'string', 'description': '宫位名或地支名'},
      },
      required: ['palace'],
    ),
    _fn(
      'ziwei_flying_sihua',
      '由指定宫位宫干计算飞星四化(禄权科忌)飞入何宫、自化及化忌冲对宫',
      properties: {
        'from_palace': {'type': 'string', 'description': '发射飞化的宫位名，如 命宫/夫妻/疾厄'},
      },
      required: ['from_palace'],
    ),
    _fn('ziwei_natal_sihua_focus', '定位生年禄权科忌四化星在本命十二宫的落点'),
    _fn('ziwei_classic_patterns', '列出已检测到的紫微经典高信噪比格局'),
    _fn('ziwei_daxian_timeline', '获取顺逆大限十年一限完整时间轴'),
    _fn(
      'ziwei_analyze_year',
      '确定性推算指定年份的大限宫位、流年十二宫重排及本命/大限/流年三代四化叠忌叠禄预警',
      properties: {
        'year': {'type': 'integer', 'description': '公历四位年份'},
      },
      required: ['year'],
    ),
    _fn(
      'ziwei_compare_candidate_years',
      '按指定主题横向对比多个候选年份的紫微三代四化与叠宫引动强度',
      properties: {
        'years': {
          'type': 'array',
          'items': {'type': 'integer'},
        },
        'topic': {'type': 'string'},
      },
      required: ['years', 'topic'],
    ),
    _fn('ziwei_marriage_and_peach', '专项查询夫妻宫三方四正、夫妻宫飞化与福德宫'),
    _fn('ziwei_career_and_wealth', '专项查询官禄宫与财帛宫三方四正及飞化'),
    _fn('ziwei_health_and_disaster', '专项查询疾厄宫三方四正、疾厄飞化与迁移/父母宫'),
  ];

  static final List<Map<String, dynamic>> _qimenSchemas = [
    _fn('qimen_chart_overview', '获取奇门阴阳遁局数、节气三元、值符值使与全局伏吟反吟总览'),
    _fn(
      'qimen_palace_detail',
      '查询洛书指定宫号(1-9)的八神、九星、八门、天地盘奇仪、克应与击刑入墓门迫',
      properties: {
        'palace_num': {'type': 'integer', 'description': '洛书宫号 1..9'},
      },
      required: ['palace_num'],
    ),
    _fn(
      'qimen_locate_stem',
      '定位指定天干(甲自动转旬首六仪)在天盘和地盘的落宫详情',
      properties: {
        'stem': {'type': 'string', 'description': '天干，如 乙/丙/丁/戊/庚/日干/年干'},
      },
      required: ['stem'],
    ),
    _fn(
      'qimen_yongshen_analysis',
      '按事件主题自动选取奇门用神宫位并计算用神宫对日干宫的五行生克比和',
      properties: {
        'topic': {'type': 'string', 'description': '婚姻/事业/财运/健康/学业/家庭/灾劫/综合'},
      },
      required: ['topic'],
    ),
    _fn('qimen_special_patterns', '列出全盘伏吟反吟、击刑、入墓、门迫及经典十干克应吉凶格'),
    _fn(
      'qimen_palace_relation',
      '计算两宫之间的五行生克比和关系',
      properties: {
        'palace_a': {'type': 'integer'},
        'palace_b': {'type': 'integer'},
      },
      required: ['palace_a', 'palace_b'],
    ),
    _fn('qimen_void_and_horse', '查询日空、时旬空宫位与驿马宫位'),
    _fn(
      'qimen_analyze_year',
      '查询目标公历年份流年干落入奇门盘的宫位象意及与日干宫生克关系',
      properties: {
        'year': {'type': 'integer'},
      },
      required: ['year'],
    ),
    _fn(
      'qimen_compare_candidate_years',
      '按主题横向对比多个候选年份流年干在奇门盘中的应期共振分数',
      properties: {
        'years': {
          'type': 'array',
          'items': {'type': 'integer'},
        },
        'topic': {'type': 'string'},
      },
      required: ['years', 'topic'],
    ),
    _fn('qimen_direction_and_timing', '提取奇门三吉门有利方位与驿马动态方向'),
    _fn('qimen_family_relatives', '查询年干(父母)、日干(自身)、时干(子女)落宫对照'),
  ];

  /// 面向真·自主 Agent 的时家奇门决策精简工具集（支持无生辰直接起实时局）。
  static final List<Map<String, dynamic>> _qimenAutonomousSchemas = [
    _fn(
      'qimen_cast_live_chart',
      '【排布命盘】按当前实时时间（或指定 ISO 时间）即时起时家转盘拆补奇门遁甲盘。每当用户问近期决策、本周/本月行动、休假/出行/面试/谈合作/找物/择日等具体事体时，应先调用此工具起实时盘。',
      properties: {
        'question': {'type': 'string', 'description': '用户所问的具体事体'},
        'datetime_iso': {'type': 'string', 'description': '可选，指定起局时间 ISO8601 字符串，默认当前时刻'},
      },
      required: ['question'],
    ),
    _fn(
      'qimen_inspect_full_chart',
      '【查看全盘】检视当前奇门盘的整体气场、伏吟反吟状态、旬空与驿马位置',
    ),
    _fn(
      'qimen_decision_palaces',
      '【查询宫位与对照】按所问事项自动定位事项用神宫（如休假取休门、工作取开门、求财取生门、感情取六合）与本人日干宫的全部星门神干克应，并计算两宫五行生克与主客牵制关系',
      properties: {
        'question': {'type': 'string', 'description': '用户所问的具体决策问题'},
      },
      required: ['question'],
    ),
    _fn(
      'qimen_palace_detail',
      '【查询宫位】查询洛书指定宫号(1-9)的八神、九星、八门、天地盘奇仪、十干克应与击刑入墓门迫详情',
      properties: {
        'palace_num': {'type': 'integer', 'description': '洛书宫号 1..9'},
      },
      required: ['palace_num'],
    ),
    _fn(
      'qimen_palace_relation',
      '【对照宫位】计算奇门盘中任意两宫之间的五行生克比和与作用方向',
      properties: {
        'palace_a': {'type': 'integer', 'description': '宫号 A (1..9)'},
        'palace_b': {'type': 'integer', 'description': '宫号 B (1..9)'},
      },
      required: ['palace_a', 'palace_b'],
    ),
    _fn(
      'qimen_estimate_quantity',
      '【查询工具·定数】依据值使门内外盘与旺衰计算事件量化天数/次数/数量参考区间（如休几天、持续多久）',
      properties: {
        'question': {'type': 'string', 'description': '涉及数量/天数的问题'},
      },
      required: ['question'],
    ),
    _fn(
      'qimen_scan_timing_window',
      '【查询工具·定应期与时段扫描】同时计算值使门定应期天数，并逐日扫描未来 7 天内的马星逢冲、时空/日空填实等具体命中日期与星期',
      properties: {
        'question': {'type': 'string', 'description': '涉及时间窗口/哪天开始的问题'},
      },
      required: ['question'],
    ),
    _fn(
      'qimen_birth_chart',
      '【终身奇门】按出生生辰排布终身奇门命盘（年/月/日/时干落宫与事业/财源/人际底色）',
    ),
  ];

  // ======================= v2.3.0 扩展精算工具 (流月/流日/终身奇门/紫微合盘/自化质变/同组/星曜象意) =======================

  static final List<Map<String, dynamic>> _baziExtendedSchemas = [
    _fn(
      'bazi_query_liumonth',
      '【查询流月】查询指定年份12个月或特定月份的流月干支、十神及与原局冲合重点月份',
      properties: {
        'year': {'type': 'integer', 'description': '公历年份，如 2027'},
        'month': {'type': 'integer', 'description': '可选公历月份 1..12，留空扫描全年12个月'},
      },
      required: ['year'],
    ),
    _fn(
      'bazi_query_liuday',
      '【查询流日】查询指定日期及未来数日的流日干支、十神与原局日柱冲合互动',
      properties: {
        'date': {'type': 'string', 'description': 'YYYY-MM-DD，留空默认今天'},
        'days': {'type': 'integer', 'description': '连续天数 1..14'},
      },
    ),
  ];

  static final List<Map<String, dynamic>> _ziweiExtendedSchemas = [
    _fn(
      'ziwei_query_month_overlay',
      '【查询流月】按斗君法查询指定年月紫微流月四代叠宫（流月×流年×大限×本命）与流月飞化',
      properties: {
        'year': {'type': 'integer', 'description': '公历年份'},
        'month': {'type': 'integer', 'description': '月份 1..12'},
        'palace_role': {'type': 'string', 'description': '宫位名，如 命宫/官禄/财帛/夫妻'},
      },
      required: ['year', 'month'],
    ),
    _fn(
      'ziwei_quality_change',
      '【自化质变】查核北派钦天16条自化质变规则（生年四化遇离心/向心自化）',
      properties: {
        'palace_role': {'type': 'string', 'description': '可选宫位名，留空查全盘十二宫'},
      },
    ),
    _fn(
      'ziwei_same_group_effect',
      '【同组象意】查核全盘 1-4 同组（禄忌）与 2-3 同组（权科）同宫及对宫成线象意',
    ),
    _fn(
      'ziwei_get_star_imagery',
      '【星曜象意】核对指定宫位星曜精确庙旺落陷与传统宫位象意（含空宫借对宫）',
      properties: {
        'palace_role': {'type': 'string', 'description': '宫位名，如 命宫/官禄/财帛/夫妻'},
      },
      required: ['palace_role'],
    ),
  ];

  static final Map<String, dynamic> _ziweiCompatibilitySchema = _fn(
    'ziwei_synastry_compare',
    '【紫微双人合盘】追踪双方宫干互飞四化、是否撞生年忌及可选流年夫妻宫同步叠宫',
    properties: {
      'year': {'type': 'integer', 'description': '可选核查流年年份'},
    },
  );

  static const _chongSet = {'子午', '午子', '丑未', '未丑', '寅申', '申寅', '卯酉', '酉卯', '辰戌', '戌辰', '巳亥', '亥巳'};
  static const _heSet = {'子丑', '丑子', '寅亥', '亥寅', '卯戌', '戌卯', '辰酉', '酉辰', '巳申', '申巳', '午未', '未午'};
  static const _haiSet = {'子未', '未子', '丑午', '午丑', '寅巳', '巳寅', '卯辰', '辰卯', '申亥', '亥申', '酉戌', '戌酉'};
  static const _xingSet = {'寅巳', '巳寅', '巳申', '申巳', '寅申', '申寅', '丑戌', '戌丑', '戌未', '未戌', '丑未', '未丑', '子卯', '卯子'};
  static const _ganHeSet = {'甲己', '己甲', '乙庚', '庚乙', '丙辛', '辛丙', '丁壬', '壬丁', '戊癸', '癸戊'};

  static List<String> _gzInteractions(String targetGz, List<(String, String)> refs) {
    if (targetGz.length < 2) return const [];
    final tg = targetGz[0];
    final tz = targetGz[1];
    final out = <String>[];
    for (final (lbl, gz) in refs) {
      if (gz.length < 2 || gz == '—') continue;
      final rg = gz[0];
      final rz = gz[1];
      if (_chongSet.contains('$tz$rz')) out.add('冲$lbl($tz$rz冲)');
      if (_ganHeSet.contains('$tg$rg')) out.add('合$lbl干($tg$rg合)');
      if (_heSet.contains('$tz$rz')) out.add('合$lbl支($tz$rz合)');
      if (_xingSet.contains('$tz$rz')) out.add('刑$lbl($tz$rz刑)');
      if (_haiSet.contains('$tz$rz')) out.add('害$lbl($tz$rz害)');
    }
    return out;
  }

  Map<String, dynamic> _executeBaziLiuMonth(
    Map<String, dynamic> ex,
    int year,
    int? month,
  ) {
    final dm = (ex['dayMaster'] as String?) ?? '';
    final pillars = (ex['pillars'] as Map?)?.cast<String, dynamic>() ?? {};
    final refs = <(String, String)>[
      ('年柱', (pillars['year'] as String?) ?? ''),
      ('月柱', (pillars['month'] as String?) ?? ''),
      ('日柱', (pillars['day'] as String?) ?? ''),
      ('时柱', (pillars['hour'] as String?) ?? ''),
    ];
    final months = month != null
        ? [month.clamp(1, 12)]
        : List<int>.generate(12, (i) => i + 1);
    final items = <Map<String, dynamic>>[];
    for (final mo in months) {
      final ec = Solar.fromYmd(year, mo, 15).getLunar().getEightChar();
      final mGz = ec.getMonth();
      final inters = _gzInteractions(mGz, refs);
      var score = 0;
      for (final rel in inters) {
        score += rel.contains('冲日柱') || rel.contains('冲月柱')
            ? 3
            : (rel.contains('冲') || rel.contains('刑') ? 2 : 1);
      }
      items.add({
        'month': mo,
        'label': '$year年$mo月',
        'monthGz': mGz,
        'ganShiShen': mGz.isNotEmpty && dm.isNotEmpty ? tenGodOf(dm, mGz[0]) : '',
        'interactions': inters.take(5).toList(),
        'activityScore': score,
      });
    }
    final ranked = List<Map<String, dynamic>>.from(items)
      ..sort((a, b) => (b['activityScore'] as int).compareTo(a['activityScore'] as int));
    return {
      'year': year,
      'queriedMonth': month,
      'keyMonths': ranked
          .take(4)
          .where((x) => (x['activityScore'] as int) > 0 || items.length == 1)
          .map((x) => '${x["month"]}月(${x["monthGz"]}·${x["ganShiShen"]})')
          .toList(),
      'months': items,
    };
  }

  Map<String, dynamic> _executeBaziLiuDay(
    Map<String, dynamic> ex,
    String? dateStr,
    int days,
  ) {
    final dm = (ex['dayMaster'] as String?) ?? '';
    final pillars = (ex['pillars'] as Map?)?.cast<String, dynamic>() ?? {};
    final refs = <(String, String)>[
      ('年柱', (pillars['year'] as String?) ?? ''),
      ('月柱', (pillars['month'] as String?) ?? ''),
      ('日柱', (pillars['day'] as String?) ?? ''),
      ('时柱', (pillars['hour'] as String?) ?? ''),
    ];
    var base = referenceTime ?? DateTime.now();
    if (dateStr != null && dateStr.trim().isNotEmpty) {
      final m = RegExp(r'^(\d{4})\D(\d{1,2})\D(\d{1,2})').firstMatch(dateStr.trim());
      if (m != null) {
        base = DateTime(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!));
      }
    }
    const wds = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    final span = days.clamp(1, 14);
    final list = <Map<String, dynamic>>[];
    for (var i = 0; i < span; i++) {
      final dt = base.add(Duration(days: i));
      final ec = Solar.fromYmd(dt.year, dt.month, dt.day).getLunar().getEightChar();
      final dGz = ec.getDay();
      final dStr = '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
      list.add({
        'date': dStr,
        'weekday': wds[(dt.weekday - 1).clamp(0, 6)],
        'dayGz': dGz,
        'dayGanShiShen': dGz.isNotEmpty && dm.isNotEmpty ? tenGodOf(dm, dGz[0]) : '',
        'interactions': _gzInteractions(dGz, refs).take(5).toList(),
      });
    }
    return {
      'startDate': list.first['date'],
      'daysCount': span,
      'dayMaster': dm,
      'days': list,
    };
  }

  Map<String, dynamic> _executeBirthQiMen() {
    final ex = baziExtras;
    if (ex == null) return {'error': '缺少生辰数据，无法排终身奇门盘'};
    final bd = (ex['birthdate'] as String?) ?? '';
    final bt = (ex['birthtime'] as String?) ?? '';
    final dm = RegExp(r'^(\d{4})\D(\d{1,2})\D(\d{1,2})$').firstMatch(bd.trim());
    final tm = RegExp(r'^(\d{1,2})\D(\d{1,2})').firstMatch(bt.trim());
    if (dm == null || tm == null) {
      return {'error': '终身奇门排盘需要完整公历出生日期与时辰'};
    }
    final dt = DateTime(
      int.parse(dm.group(1)!),
      int.parse(dm.group(2)!),
      int.parse(dm.group(3)!),
      int.parse(tm.group(1)!),
      int.parse(tm.group(2)!),
    );
    final chart = QiMenRuleEngine.buildChart(
      dateTime: dt,
      gender: (ex['gender'] as String?) ?? gender,
      isDestinyChart: true,
    );
    return {
      'type': 'lifelong_birth_qimen',
      'effectiveDateTime': chart['effectiveDateTime'],
      'dunLabel': chart['dunLabel'],
      'pillars': '${chart["yearGz"]} ${chart["monthGz"]} ${chart["dayGz"]} ${chart["hourGz"]}',
      'zhiFuStar': chart['zhiFuStar'],
      'zhiShiDoor': chart['zhiShiDoor'],
      'globalPatterns': chart['globalPatterns'],
      'yearGanRoots': QiMenRuleEngine.locateStem(chart, (chart['yearGan'] as String?) ?? '戊'),
      'dayGanSelf': QiMenRuleEngine.locateStem(chart, (chart['dayGan'] as String?) ?? '戊'),
      'hourGanOutcome': QiMenRuleEngine.locateStem(chart, (chart['hourGan'] as String?) ?? '戊'),
    };
  }

  Map<String, dynamic> _executeZiWeiQualityChange(
    Map<String, dynamic> ex,
    String? palaceRole,
  ) {
    const outRules = <String, (String, String)>{
      '禄+禄': ('禄出', '财情或好运向外流散，来得容易但留存弱'),
      '禄+权': ('禄转权', '把优势转化为掌控力与扩张欲，需防透支'),
      '禄+科': ('禄转科', '顺势沉淀为口碑、体面与专业名声'),
      '禄+忌': ('禄转忌', '先得后失或由喜转忧，预期需留余量'),
      '权+禄': ('权转禄', '凭实力担当与主导权顺利变现'),
      '权+权': ('权出', '过度用力强控反致泄力疲惫'),
      '权+科': ('权转科', '以专业方法与规则化解硬碰硬'),
      '权+忌': ('权忌交战', '主导欲遇阻引发突发摩擦，忌硬扛'),
      '科+禄': ('科转禄', '凭声誉、证书与专业认可顺势生财'),
      '科+权': ('科转权', '由专业口碑升级为实质话语权'),
      '科+科': ('科出', '过度求体面或解释过多反而稀释'),
      '科+忌': ('科转忌', '文书、合约、评价易生纠葛与反复'),
      '忌+禄': ('忌转禄', '执念压力中出现阶段缓冲但不除根'),
      '忌+权': ('忌转权', '受压反弹强势突破，过程带碰撞感'),
      '忌+科': ('忌转科', '遇卡点有解药，适合学习合规软着陆'),
      '忌+忌': ('忌出', '压力到临界倾向抽离、换环境或重来'),
    };
    final qm = ZiWeiRuleEngine.computeQinTianMatrix(ex);
    final rows = ((qm['matrix'] as List?) ?? const []).cast<Map>();
    final filter = (palaceRole ?? '').trim().replaceAll('宫', '');
    final findings = <Map<String, dynamic>>[];

    String suffixOf(String tag) => tag.isNotEmpty ? tag[tag.length - 1] : '';

    for (final row in rows) {
      final pName = (row['palace'] as String?) ?? '';
      if (filter.isNotEmpty && !pName.contains(filter)) continue;
      final natals = ((row['natalSiHua'] as List?) ?? const []).cast<String>();
      final outs = ((row['liXinSiHua'] as List?) ?? const []).cast<String>();
      final ins = ((row['xiangXinSiHua'] as List?) ?? const []).cast<String>();
      for (final nt in natals) {
        for (final ot in outs) {
          final key = '${suffixOf(nt)}+${suffixOf(ot)}';
          final rule = outRules[key] ?? ('生年遇离心', '四化联动变化');
          findings.add({
            'palace': pName,
            'ganZhi': row['ganZhi'],
            'direction': '离心自化(↑)',
            'combo': '$nt + $ot',
            'rule': rule.$1,
            'interpretation': rule.$2,
          });
        }
        for (final it in ins) {
          findings.add({
            'palace': pName,
            'ganZhi': row['ganZhi'],
            'direction': '向心自化(↓)',
            'combo': '$nt + $it',
            'rule': '生年${suffixOf(nt)}遇向心${suffixOf(it)}',
            'interpretation': '对宫能量主动引动本宫生年象，呈双向拉扯与呼应',
          });
        }
      }
    }
    return {
      'scope': filter.isEmpty ? '全盘十二宫' : filter,
      'count': findings.length,
      'qualityChanges': findings,
    };
  }

  Map<String, dynamic> _executeZiWeiSameGroup(Map<String, dynamic> ex) {
    final qm = ZiWeiRuleEngine.computeQinTianMatrix(ex);
    final rows = ((qm['matrix'] as List?) ?? const []).cast<Map>();
    final byZhi = <String, Map>{};
    for (final r in rows) {
      final gz = (r['ganZhi'] as String?) ?? '';
      if (gz.length >= 2) byZhi[gz[1]] = r;
    }

    Map<String, List<String>> tagsByType(Map r) {
      final mp = <String, List<String>>{};
      for (final k in const ['natalSiHua', 'liXinSiHua', 'xiangXinSiHua']) {
        for (final t in ((r[k] as List?) ?? const []).cast<String>()) {
          if (t.isEmpty) continue;
          final tp = t[t.length - 1];
          (mp[tp] ??= []).add(t);
        }
      }
      return mp;
    }

    final sameHits = <Map<String, dynamic>>[];
    final axisHits = <Map<String, dynamic>>[];
    final seen = <String>{};

    for (final r in rows) {
      final tm = tagsByType(r);
      if (tm.containsKey('禄') && tm.containsKey('忌')) {
        sameHits.add({
          'group': '1-4同组(禄忌)',
          'palace': r['palace'],
          'stars': [...tm['禄']!, ...tm['忌']!],
          'meaning': '物象与得失同宫交织，投入收获并存，遇岁运引动落差感强',
        });
      }
      if (tm.containsKey('权') && tm.containsKey('科')) {
        sameHits.add({
          'group': '2-3同组(权科)',
          'palace': r['palace'],
          'stars': [...tm['权']!, ...tm['科']!],
          'meaning': '功名与专业同宫共振，压力中凭专业或制度背书抬升',
        });
      }
      final gz = (r['ganZhi'] as String?) ?? '';
      if (gz.length < 2) continue;
      final zi = ziweiZhis.indexOf(gz[1]);
      if (zi < 0) continue;
      final opp = byZhi[ziweiZhis[(zi + 6) % 12]];
      if (opp == null) continue;
      final p1 = r['palace'] as String? ?? '';
      final p2 = opp['palace'] as String? ?? '';
      final axKey = p1.compareTo(p2) <= 0 ? '$p1|$p2' : '$p2|$p1';
      if (!seen.add(axKey)) continue;
      final tm2 = tagsByType(opp);
      if ((tm.containsKey('禄') && tm2.containsKey('忌')) ||
          (tm.containsKey('忌') && tm2.containsKey('禄'))) {
        axisHits.add({
          'group': '1-4对宫成线(禄忌线)',
          'axis': '$p1 ↔ $p2',
          'meaning': '两宫成禄忌拉扯线，一边是机会愿景，一边是约束消耗',
        });
      }
      if ((tm.containsKey('权') && tm2.containsKey('科')) ||
          (tm.containsKey('科') && tm2.containsKey('权'))) {
        axisHits.add({
          'group': '2-3对宫成线(权科线)',
          'axis': '$p1 ↔ $p2',
          'meaning': '两宫成权科功名线，利于考核、平台认证与专业跃升',
        });
      }
    }
    return {
      'samePalaceGroups': sameHits,
      'oppositeAxisGroups': axisHits,
      'summary': '同宫同组 ${sameHits.length} 处，对宫同组线 ${axisHits.length} 条',
    };
  }

  Map<String, dynamic> _executeZiWeiStarImagery(
    Map<String, dynamic> ex,
    String palaceRole,
  ) {
    const coreImg = <String, String>{
      '紫微': '统筹主导、资源调度与尊贵体面',
      '天机': '谋划变动、策略思维与弹性应变',
      '太阳': '公开影响、承担发散与先名后利',
      '武曲': '刚毅执行、数字金融与务实变现',
      '天同': '温和审美、内在舒适与慢节奏福气',
      '廉贞': '秩序精密、边界感、桃花与执念',
      '天府': '守成蓄库、包容稳健与风控底盘',
      '太阴': '细腻蓄积、幕后沉淀与房产家庭',
      '贪狼': '欲望人脉、才艺嗅觉与偏财风口',
      '巨门': '口才深究、专业壁垒与防口舌心结',
      '天相': '协调印信、契约体面与平台辅助',
      '天梁': '庇荫规范、解厄监督与长辈专业缘',
      '七杀': '决断开拓、高压破局与一线攻坚',
      '破军': '破旧立新、重组消耗与阶段大转折',
    };
    final detail = ZiWeiRuleEngine.palaceDetail(ex, palaceRole);
    final rawMain = ((detail['mainStars'] as List?) ?? const []).cast<Map>();
    final borrowedMap = (detail['borrowedFromOpposite'] as Map?)?.cast<String, dynamic>();
    final borrowedStars = ((borrowedMap?['stars'] as List?) ?? const []).cast<String>();
    final zhi = (detail['zhi'] as String?) ?? '';
    final starDetails = <Map<String, dynamic>>[
      for (final item in rawMain)
        {
          'star': item['star'],
          'brightness': item['brightness'] ?? ZiWeiRuleEngine.starBrightness((item['star'] as String?) ?? '', zhi),
          'borrowedFromOpposite': false,
          'imagery': coreImg[ZiWeiRuleEngine.stripSiHua((item['star'] as String?) ?? '')] ?? '',
        },
      if (rawMain.isEmpty)
        for (final s in borrowedStars)
          {
            'star': s,
            'brightness': ZiWeiRuleEngine.starBrightness(s, zhi),
            'borrowedFromOpposite': true,
            'imagery': coreImg[ZiWeiRuleEngine.stripSiHua(s)] ?? '',
          },
    ];
    return {
      'palace': detail['name'] ?? palaceRole,
      'ganZhi': detail['ganZhi'],
      'isEmptyPalace': detail['isEmptyMainStars'] == true,
      'starDetails': starDetails,
      'rawDetail': detail,
    };
  }

  Map<String, dynamic> _executeZiWeiMonthOverlay(
    Map<String, dynamic> ex,
    int year,
    int month,
    String palaceRole,
  ) {
    final bd = (ex['birthdate'] as String?) ?? '1996-01-01';
    final bt = (ex['birthtime'] as String?) ?? '12:00';
    final dm = RegExp(r'^(\d{4})\D(\d{1,2})\D(\d{1,2})$').firstMatch(bd.trim());
    final tm = RegExp(r'^(\d{1,2})\D(\d{1,2})').firstMatch(bt.trim());
    final yB = dm != null ? int.parse(dm.group(1)!) : 1996;
    final mB = dm != null ? int.parse(dm.group(2)!) : 1;
    final dB = dm != null ? int.parse(dm.group(3)!) : 1;
    final hB = tm != null ? int.parse(tm.group(1)!) : 12;
    final lunarB = Solar.fromYmdHms(yB, mB, dB, hB, 0, 0).getLunar();
    final lmonth = lunarB.getMonth().abs();
    final hourZhiIdx = (hB == 23 || hB == 0) ? 0 : ((hB + 1) ~/ 2);

    final lnGz = Solar.fromYmd(year, 6, 15).getLunar().getEightChar().getYear();
    final lnMingIdx = ziweiZhis.indexOf(lnGz.length >= 2 ? lnGz[1] : '子');
    final douJunIdx = ((lnMingIdx - (lmonth - 1) + hourZhiIdx) % 12 + 12) % 12;
    final mClamped = month.clamp(1, 12);
    final lyMingIdx = (douJunIdx + (mClamped - 1)) % 12;

    var normRole = palaceRole.trim().replaceAll('宫', '');
    if (normRole == '交友' || normRole == '奴仆') normRole = '仆役';
    if (normRole == '命') normRole = '命宫';
    final rIdx = ziweiPalaceOrder.indexOf(normRole);
    final roleIdx = rIdx >= 0 ? rIdx : 0;
    final targetZhiIdx = ((lyMingIdx - roleIdx) % 12 + 12) % 12;
    final targetZhi = ziweiZhis[targetZhiIdx];
    final palaces = ((ex['palaces'] as List?) ?? const []).cast<Map>();
    final targetPal = palaces.firstWhere(
      (p) => p['zhi'] == targetZhi,
      orElse: () => palaces.isNotEmpty ? palaces.first : <String, dynamic>{},
    );
    final lnRole = ziweiPalaceOrder[((lnMingIdx - targetZhiIdx) % 12 + 12) % 12];

    return {
      'year': year,
      'month': mClamped,
      'liuNianGanZhi': lnGz,
      'douJunZhi': ziweiZhis[douJunIdx],
      'liuYueMingZhi': ziweiZhis[lyMingIdx],
      'queriedRole': ziweiPalaceOrder[roleIdx],
      'fourLayerOverlay': {
        'zhi': targetZhi,
        'ganZhi': targetPal['ganZhi'],
        'liuYuePalace': ziweiPalaceOrder[roleIdx],
        'liuNianPalace': lnRole,
        'natalPalace': targetPal['name'],
        'stars': targetPal['stars'] ?? const [],
      },
    };
  }

  Map<String, dynamic> _executeZiWeiSynastry(
    Map<String, dynamic> selfZw,
    int? year,
  ) {
    final p = partner;
    if (p == null) return {'error': '当前未选择合盘对象'};

    List<Map<String, dynamic>> flyStemInto(String stem, Map<String, dynamic> targetZw) {
      final gIdx = ziweiGans.indexOf(stem);
      if (gIdx < 0) return const [];
      final sh = ziweiSiHuaTable[gIdx];
      final targetPals = ((targetZw['palaces'] as List?) ?? const []).cast<Map>();
      final out = <Map<String, dynamic>>[];
      for (var k = 0; k < 4; k++) {
        final star = sh[k];
        for (final pal in targetPals) {
          final pure = [
            ...((pal['stars'] as List?) ?? const []).cast<String>(),
            ...((pal['luckyStars'] as List?) ?? const []).cast<String>(),
          ].map(ZiWeiRuleEngine.stripSiHua).toList();
          if (pure.contains(star)) {
            out.add({
              'type': ziweiSiHuaLabels[k],
              'star': star,
              'intoPalace': pal['name'],
              'intoGanZhi': pal['ganZhi'],
            });
            break;
          }
        }
      }
      return out;
    }

    final bd = (p.birthDate ?? '').trim();
    final bt = (p.birthTime ?? '').trim();
    if (bd.isNotEmpty && bt.isNotEmpty) {
      final ptRes = ZiWeiEngine().perform(variantKey: 'overall', inputs: {
        'birthdate': bd,
        'birthtime': bt,
        'gender': p.gender ?? '女',
      });
      final ptZw = ptRes.extras;
      final selfPals = ((selfZw['palaces'] as List?) ?? const []).cast<Map>();
      final ptPals = ((ptZw['palaces'] as List?) ?? const []).cast<Map>();

      String ganOf(List<Map> pals, String role) {
        for (final x in pals) {
          if (x['name'] == role) return (x['gan'] as String?) ?? '';
        }
        return '';
      }

      final aToB = <String, dynamic>{};
      final bToA = <String, dynamic>{};
      final keyDynamics = <String>[];
      for (final role in const ['命宫', '夫妻', '官禄', '财帛']) {
        final flAB = flyStemInto(ganOf(selfPals, role), ptZw);
        final flBA = flyStemInto(ganOf(ptPals, role), selfZw);
        aToB[role] = flAB;
        bToA[role] = flBA;
        for (final f in flAB) {
          if ((role == '命宫' || role == '夫妻') &&
              const {'命宫', '夫妻', '田宅', '福德'}.contains(f['intoPalace']) &&
              (f['type'] == '禄' || f['type'] == '忌')) {
            keyDynamics.add('你$role化${f["type"]}(${f["star"]})入对方${f["intoPalace"]}');
          }
        }
        for (final f in flBA) {
          if ((role == '命宫' || role == '夫妻') &&
              const {'命宫', '夫妻', '田宅', '福德'}.contains(f['intoPalace']) &&
              (f['type'] == '禄' || f['type'] == '忌')) {
            keyDynamics.add('对方$role化${f["type"]}(${f["star"]})入你${f["intoPalace"]}');
          }
        }
      }

      return {
        'mode': 'full_double_chart',
        'relation': p.relation,
        'partnerName': p.displayLabel,
        'partnerMingPalace': ptZw['mingPalace'],
        'partnerBureau': ptZw['bureau'],
        'selfToPartnerFlights': aToB,
        'partnerToSelfFlights': bToA,
        'keyDynamics': keyDynamics.take(8).toList(),
        if (year != null)
          'yearSync': {
            'year': year,
            'myLiuNianSpouse': ZiWeiRuleEngine.queryYearPalaceOverlay(selfZw, year, '夫妻')['forwardLiuNianPalace'],
            'partnerLiuNianSpouse': ZiWeiRuleEngine.queryYearPalaceOverlay(ptZw, year, '夫妻')['forwardLiuNianPalace'],
          },
      };
    }

    final yr = p.birthYearOnly ?? (bd.length >= 4 ? int.tryParse(bd.substring(0, 4)) : null) ?? 1996;
    final pyGz = Solar.fromYmd(yr, 6, 15).getLunar().getEightChar().getYear();
    final stem = pyGz.isNotEmpty ? pyGz[0] : '甲';
    return {
      'mode': 'year_stem_synastry',
      'relation': p.relation,
      'partnerName': p.displayLabel,
      'partnerYearGanZhi': pyGz,
      'partnerYearSiHuaIntoSelf': flyStemInto(stem, selfZw),
      'note': '对方未提供精确出生时辰，按对方生年干四化飞入你的本命十二宫评估核心牵引。',
    };
  }
}
