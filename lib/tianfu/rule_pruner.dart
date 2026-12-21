// 天府规则剪枝器与意图/目标年份提取器 (纯 Dart, 零 Flutter 依赖).
//
// 核心机制 (复刻 Tianfu Agent 的 Rule Pruning 工程经验):
//   1. 自动从问题及选项中识别事件主题 (12 类) 与全部提及的公历年份/年龄
//   2. 本地零延迟预跑针对目标年份的原子规则 (八字岁运/紫微三代四化/奇门流年干)
//   3. 三级权重规则剪枝: 当 Tier-3 孤立末梢神煞与 Tier-1 结构主干直接冲突时自动剪除或降噪,
//      避免矛盾碎规则干扰长链推理.

import '../core/bazi_rules.dart';
import '../core/qimen.dart';
import '../core/ziwei_rules.dart';
import 'models.dart';

class QueryIntent {
  final String topic;
  final List<int> targetYears;
  final bool isYearSelectionQuestion;
  /// 是否属于需要「实时起时家奇门局」的近期具体行动决策 (如: 这周休假几天/哪天合适/今天签约行不行/最近跳槽吗).
  final bool isRealtimeQiMenDecision;

  const QueryIntent({
    required this.topic,
    required this.targetYears,
    required this.isYearSelectionQuestion,
    this.isRealtimeQiMenDecision = false,
  });
}

class PrunedFeaturePack {
  final QueryIntent intent;
  final String? boundaryWarning;
  final double boundaryPenalty;
  final Map<String, dynamic> baziDigest;
  final Map<String, dynamic> ziweiDigest;
  final Map<String, dynamic> qimenDigest;
  final Map<String, dynamic> yearComparison;
  final List<TianfuToolCallRecord> executedTools;
  final int prunedRulesCount;
  final List<String> prunedRulesNotes;
  final bool benchmarkMode;

  const PrunedFeaturePack({
    required this.intent,
    this.boundaryWarning,
    this.boundaryPenalty = 0.0,
    this.baziDigest = const {},
    this.ziweiDigest = const {},
    this.qimenDigest = const {},
    this.yearComparison = const {},
    this.executedTools = const [],
    this.prunedRulesCount = 0,
    this.prunedRulesNotes = const [],
    this.benchmarkMode = false,
  });

  /// 渲染为高信噪比、结构紧凑的工程化上下文 (供模式 2 蒸馏单次调用或模式 1 回退包使用).
  String toCompactContext() {
    final buf = StringBuffer();
    buf.writeln('=== 天府确定性预计算与规则剪枝特征包 ===');
    buf.writeln('识别主题: ${intent.topic}'
        '${intent.targetYears.isNotEmpty ? "  ·  锁定目标年份: ${intent.targetYears.join(", ")}" : ""}');
    if (boundaryWarning != null && boundaryWarning!.isNotEmpty) {
      buf.writeln('【时辰边界预警】$boundaryWarning');
    }
    if (prunedRulesCount > 0) {
      buf.writeln('【已执行规则剪枝 ($prunedRulesCount 条)】${prunedRulesNotes.join("；")}');
    }

    if (baziDigest.isNotEmpty) {
      buf.writeln();
      buf.writeln('【一、子平八字主干事实 (确定性排出，禁止重排)】');
      buf.writeln('四柱: ${baziDigest['pillars']}  ·  日主: ${baziDigest['dayMaster']}  ·  性别: ${baziDigest['gender']}');
      buf.writeln('十神: ${baziDigest['shiShen']}');
      final flow = baziDigest['flow'] as Map?;
      if (flow != null) {
        buf.writeln('月令与流通: ${flow['monthCommand']} · ${flow['dayMasterState']} · ${flow['flowChain']}');
        buf.writeln('寒暖燥湿: ${flow['climateBalance']}');
        final stemRoots = ((flow['stemRoots'] as List?) ?? const []).cast<Map>();
        if (stemRoots.isNotEmpty) {
          final rootParts = stemRoots.map((r) {
            final rs = ((r['roots'] as List?) ?? const []).cast<String>();
            return '${r['pillar']}${r['stem']}(${r['shiShen']}·${r['seasonState']}):${rs.isEmpty ? '无根' : rs.join(',')}[${r['rootStatus']}]';
          });
          buf.writeln('天干通根: ${rootParts.join(' | ')}');
        }
        final mechs = ((flow['pillarMechanics'] as List?) ?? const []).cast<Map>();
        final mechParts = <String>[];
        for (final m in mechs) {
          final vr = (m['verticalRelation'] as String?) ?? '';
          final en = (m['earthNature'] as String?) ?? '';
          if (vr.startsWith('盖头') || vr.startsWith('截脚') || en.isNotEmpty) {
            mechParts.add('${m['pillar']}(${m['ganZhi']}): $vr${en.isNotEmpty ? '；$en' : ''}');
          }
        }
        if (mechParts.isNotEmpty) {
          buf.writeln('单柱盖头截脚/湿燥: ${mechParts.join(' | ')}');
        }
      }
      final natalPairs = ((baziDigest['natalPairs'] as List?) ?? const []).cast<Map>();
      if (natalPairs.isNotEmpty) {
        final pairSummaries = <String>[];
        for (final p in natalPairs) {
          final key = p['pairKey'] as String? ?? '';
          final battles = ((p['hiddenStemBattles'] as List?) ?? const []).cast<String>();
          if (battles.isNotEmpty) {
            pairSummaries.add('$key(${battles.join('、')})');
          } else if (p.containsKey('trulyTransforms')) {
            pairSummaries.add('$key(${p['trulyTransforms'] == true ? '得令助化' : '合绊不化'})');
          } else {
            pairSummaries.add('$key(${p['kind'] ?? ''})');
          }
        }
        buf.writeln('原局干支组合: ${pairSummaries.join(' | ')}');
      }
      final su = baziDigest['strengthUncertainty'] as Map?;
      if (su != null) {
        if (benchmarkMode) {
          buf.writeln(
            '扶抑支持度: ${su['supportScore']}/100 · 日主通根:${su['dayMasterRootStatus']} · 态势:${su['regime']}',
          );
        } else {
          final tc = (((su['toolConfidence'] as num?) ?? 0.7) * 100).round();
          buf.writeln(
            '强弱与格局候选参考(非确定性工具·置信度$tc%): ${su['regime']} '
            '[扶抑参考${su['supportScore']}/100 · 日主通根:${su['dayMasterRootStatus']}] — '
            '${su['uncertaintyNote']}',
          );
        }
      }
      final ss = baziDigest['prunedShenSha'] as Map?;
      if (ss != null && ss.isNotEmpty) {
        buf.writeln('核心神煞(已剪枝): ${ss.entries.map((e) => '${e.key}:${(e.value as List).join('/')}').join('；')}');
      }
      final dy = baziDigest['daYunSummary'] as String?;
      if (dy != null && dy.isNotEmpty) buf.writeln('大运: $dy');
    }

    if (ziweiDigest.isNotEmpty) {
      buf.writeln();
      buf.writeln('【二、紫微斗数北派钦天四化全盘 (正月初一/闰月分界/晚子时零误差)】');
      buf.writeln(
        '命宫: ${ziweiDigest['mingPalace']} · 身宫支: ${ziweiDigest['shenPalaceZhi']} · '
        '${ziweiDigest['bureau']} · 起运${ziweiDigest['qiYunAge']}岁(${ziweiDigest['daXianDirection']})',
      );
      buf.writeln('生年四化: ${ziweiDigest['siHua']}');
      final pats = (ziweiDigest['patterns'] as List?)?.cast<String>() ?? const [];
      if (pats.isNotEmpty) buf.writeln('主干格局: ${pats.join('；')}');
      final qtAlerts = (ziweiDigest['qinTianAlerts'] as List?)?.cast<String>() ?? const [];
      if (qtAlerts.isNotEmpty) buf.writeln('钦天关键信号: ${qtAlerts.join('；')}');
      final allPalaces = (ziweiDigest['allPalaces'] as List?)?.cast<String>() ?? const [];
      if (allPalaces.isNotEmpty) {
        buf.writeln('十二宫全盘(含主星庙旺、吉煞与生年/离心↑/向心↓四化):');
        for (final line in allPalaces) {
          buf.writeln('  $line');
        }
      }
      final flights = (ziweiDigest['keyFlights'] as List?)?.cast<String>() ?? const [];
      if (flights.isNotEmpty) {
        buf.writeln('核心宫干飞化: ${flights.join('；')}');
      }
    }

    if (qimenDigest.isNotEmpty) {
      buf.writeln();
      buf.writeln('【三、奇门遁甲主干事实 (时家转盘拆补法)】');
      buf.writeln(
        '局数: ${qimenDigest["dunLabel"]} (${qimenDigest["jieQi"]}·${qimenDigest["yuanName"]}) · '
        '旬首:${qimenDigest["xunShou"]} · 值符:${qimenDigest["zhiFuStar"]}(${qimenDigest["zhiFuPalace"]}宫) · '
        '值使:${qimenDigest["zhiShiDoor"]}(${qimenDigest["zhiShiPalace"]}宫)',
      );
      final gp = (qimenDigest['globalPatterns'] as List?)?.cast<String>() ?? const [];
      if (gp.isNotEmpty) buf.writeln('全局象意: ${gp.join("；")}');
      final selfP = qimenDigest['selfPalaceSummary'] as String?;
      if (selfP != null && selfP.isNotEmpty) buf.writeln('命主/日干宫: $selfP');
      final ys = (qimenDigest['yongShenSummaries'] as List?)?.cast<String>() ?? const [];
      if (ys.isNotEmpty) {
        buf.writeln('主题用神宫: ${ys.join(" | ")}');
      }
    }

    if (yearComparison.isNotEmpty) {
      buf.writeln();
      buf.writeln('【四、目标年份动态岁运与三代双向叠宫扫描 (零心算确定性结果)】');
      final perYear = (yearComparison['perYear'] as List?) ?? const [];
      for (final row in perYear.cast<Map>()) {
        buf.writeln('▸ ${row['year']}年 (虚岁${row['nominalAge'] ?? '?'} · 流年${row['liuNianGz'] ?? ''}):');
        if (!benchmarkMode && row['baziDaYunDeep'] != null) {
          buf.writeln('    八字大运机制: ${row['baziDaYunDeep']}');
        }
        if (row['bazi'] != null) buf.writeln('    八字流年: ${row['bazi']}');
        if (row['ziwei'] != null) buf.writeln('    紫微流年: ${row['ziwei']}');
        if (!benchmarkMode || perYear.length <= 2) {
          final overlays = (row['ziweiOverlays'] as List?)?.cast<String>() ?? const [];
          for (final ov in overlays) {
            buf.writeln('      $ov');
          }
        }
        if (row['qimen'] != null) buf.writeln('    奇门: ${row['qimen']}');
      }
    }

    return buf.toString();
  }
}

class RulePruner {
  static const Map<String, List<String>> _topicKeywords = {
    '婚姻': ['结婚', '婚姻', '离异', '离婚', '单身', '太太', '妻子', '老公', '丈夫', '夫妻', '感情', '恋爱', '分手', '正缘', '配偶'],
    '子女': ['子女', '女儿', '儿子', '孩子', '仔女', '怀孕', '生子', '添丁', '生育'],
    '健康': ['健康', '疾病', '生病', '抑郁', '住院', '手术', '食药', '身体', '癌', '病痛', '逝世', '过世', '仙逝'],
    '家庭': ['父亲', '母亲', '父母', '祖母', '祖父', '兄弟', '姐妹', '家人', '家庭', '原生家庭'],
    '事业': ['事业', '工作', '升职', '职业', '创业', '转行', '辞职', '老板', '生意', '官禄', '仕途'],
    '财运': ['财运', '赚钱', '输钱', '股票', '投资', '得财', '意外之财', '负债', '破财', '买房', '置业', '财务'],
    '学业': ['学历', '毕业', '大学', '留学', '考试', '升学', '学习', '成绩', '学位', '专业'],
    '灾劫': ['交通意外', '撞车', '意外', '车祸', '官非', '牢狱', '官司', '灾劫'],
    '性格': ['性格', '性情', '脾气', '为人', '自私', '固执', '强势'],
    '外貌': ['外貌', '长相', '身高', '体型', '相貌'],
  };

  /// 从问题全文 (可含选项) 自动提取事件主题、目标公历年份及是否触发实时奇门决策路由.
  static QueryIntent extractQueryIntent(
    String fullQuestion, {
    int? birthYear,
    String? fallbackFocus,
    int? referenceYear,
    bool benchmarkMode = false,
  }) {
    final text = fullQuestion.trim();
    final refYear = referenceYear ?? DateTime.now().year;

    // 1. 识别主题 (若问题中命中明确关键词优先采用, 否则回退到变体关注方向)
    String topic = '综合';
    int bestHits = 0;
    for (final entry in _topicKeywords.entries) {
      var hits = 0;
      for (final kw in entry.value) {
        if (text.contains(kw)) hits++;
      }
      if (hits > bestHits) {
        bestHits = hits;
        topic = entry.key;
      }
    }
    if (bestHits == 0 && fallbackFocus != null && fallbackFocus.isNotEmpty) {
      if (fallbackFocus.contains('感情') || fallbackFocus.contains('婚')) {
        topic = '婚姻';
      } else if (fallbackFocus.contains('事业')) {
        topic = '事业';
      } else if (fallbackFocus.contains('财')) {
        topic = '财运';
      } else if (fallbackFocus.contains('健康')) {
        topic = '健康';
      }
    }

    // 2. 提取四位公历年份 (排除出生年份本身)
    final years = <int>{};
    for (final m in RegExp(r'(?<!\d)(19[4-9]\d|20[0-4]\d)(?!\d)').allMatches(text)) {
      final y = int.parse(m.group(1)!);
      if (birthYear != null && y == birthYear) continue;
      if (birthYear != null && y < birthYear) continue;
      years.add(y);
    }

    // 2b. 若提及 "YYYY年至今 / 至现在 / 到现在 / 至目前", 展开至 refYear
    for (final m in RegExp(
      r'(19[4-9]\d|20[0-4]\d)\s*年?\s*(?:至今|至现在|至現在|到现在|到現在|至目前)',
    ).allMatches(text)) {
      final startY = int.parse(m.group(1)!);
      if (startY >= (birthYear ?? 1900) && startY <= refYear) {
        if (refYear - startY <= 5) {
          for (var y = startY; y <= refYear; y++) {
            years.add(y);
          }
        } else {
          years.add(startY);
          years.add((startY + refYear) ~/ 2);
          years.add(refYear);
        }
      }
    }

    // 3. 若提及单个年龄 ("28岁"), 折算公历年; 严格跳过大限区间如 "(43-52岁)" 避免注入伪年份
    if (birthYear != null) {
      final textWithoutRanges = text.replaceAll(
        RegExp(r'\d{1,2}\s*[-~～—至到]\s*\d{1,2}\s*岁?'),
        ' ',
      );
      for (final m in RegExp(r'(?<!\d)(\d{1,2})\s*岁').allMatches(textWithoutRanges)) {
        final age = int.tryParse(m.group(1)!);
        if (age != null && age >= 1 && age <= 95) {
          years.add(birthYear + age - 1);
        }
      }
    }

    // 4. 判定是否属于「近期具体行动决策 / 实时奇门起局」诉求 (评测模式严格关闭)
    final hasExplicitYear = years.isNotEmpty;
    final hasExplicitQiMen = RegExp(r'(奇门|起个局|起一局|起局|实时局|择吉|择日)').hasMatch(text);
    final hasShortHorizon = RegExp(
      r'(这周|本周|这一周|下周|今天|今日|明天|明日|后天|最近|近期|这两天|这几天|本月|下个月|哪天|几天|什么时候|何时)',
    ).hasMatch(text);
    final hasTacticalAction = RegExp(
      r'(休假|请假|调休|年假|放假|休息|跳槽|辞职|面试|入职|签约|合同|买房|买车|买入|卖出|表白|见面|约会|出行|旅游|出差|搬家|合不合适|合适|去不去|做不做|行不行|能不能|成不成|选哪天|多久|几天|方位)',
    ).hasMatch(text);
    final isRealtimeQiMen = !benchmarkMode &&
        (hasExplicitQiMen || (!hasExplicitYear && hasShortHorizon && hasTacticalAction));

    // 5. 若非实时奇门问事且提及相对年份 (今年/明年/后年/去年) 或当前状态 (现时/目前/现在), 且无显式四位年份时自动折算
    if (years.isEmpty && !isRealtimeQiMen) {
      if (text.contains('今年')) years.add(refYear);
      if (text.contains('明年')) years.add(refYear + 1);
      if (text.contains('后年')) years.add(refYear + 2);
      if (text.contains('去年')) years.add(refYear - 1);
      if (years.isEmpty &&
          RegExp(r'(现在|現在|现时|現時|目前|如今|当下|近况)').hasMatch(text)) {
        years.add(refYear);
      }
    }

    final sortedYears = years.toList()..sort();
    // 最多保留 8 个最相关年份防止上下文膨胀
    final capped = sortedYears.length > 8 ? sortedYears.sublist(0, 8) : sortedYears;

    final isYearSelect = capped.length >= 2 &&
        (text.contains('何年') ||
            text.contains('哪一年') ||
            text.contains('那一年') ||
            text.contains('何时候') ||
            text.contains('什么时候'));

    return QueryIntent(
      topic: topic,
      targetYears: capped,
      isYearSelectionQuestion: isYearSelect,
      isRealtimeQiMenDecision: isRealtimeQiMen,
    );
  }

  /// 执行本地确定性特征提取、目标年份预扫描与冲突弱规则剪枝.
  static PrunedFeaturePack buildPrunedFeaturePack({
    required String question,
    Map<String, dynamic>? baziExtras,
    Map<String, dynamic>? ziweiExtras,
    Map<String, dynamic>? qimenExtras,
    String? fallbackFocus,
    bool includeQiMen = true,
    bool benchmarkMode = false,
    int? referenceYear,
  }) {
    final effectiveQiMen = includeQiMen ? qimenExtras : null;
    final birthDateStr = (baziExtras?['birthdate'] as String?) ??
        (ziweiExtras?['birthdate'] as String?) ??
        (effectiveQiMen?['birthdate'] as String?) ??
        '';
    final birthYear = int.tryParse(birthDateStr.split('-').first);

    final intent = extractQueryIntent(
      question,
      birthYear: birthYear,
      fallbackFocus: fallbackFocus,
      referenceYear: referenceYear,
      benchmarkMode: benchmarkMode,
    );

    final executedTools = <TianfuToolCallRecord>[];
    final prunedNotes = <String>[];
    int prunedCount = 0;

    // 收集时辰交界风险
    String? boundaryWarning;
    double boundaryPenalty = 0.0;
    for (final src in [baziExtras, ziweiExtras, qimenExtras]) {
      final br = src?['boundaryRisk'];
      if (br is Map && br['hasRisk'] == true) {
        final p = ((br['confidencePenalty'] as num?) ?? 0.0).toDouble();
        if (p > boundaryPenalty) {
          boundaryPenalty = p;
          boundaryWarning = br['reason']?.toString();
        }
      }
    }

    // ---- 1. 八字剪枝摘要 ----
    Map<String, dynamic> baziDigest = {};
    if (baziExtras != null) {
      final pillars = (baziExtras['pillars'] as Map).cast<String, dynamic>();
      final ra = (baziExtras['ruleAnalysis'] as Map?)?.cast<String, dynamic>() ?? {};
      final rawShenSha =
          ((ra['shenSha'] as Map?) ?? const {}).cast<String, dynamic>();
      final interactions =
          ((ra['interactions'] as Map?) ?? const {}).cast<String, dynamic>();

      // 规则剪枝: 根据主题裁剪低相关神煞, 并在 Tier-1 严重冲刑存在时降噪 Tier-3 吉神
      final prunedShenSha = <String, dynamic>{};
      final topicKeep = switch (intent.topic) {
        '婚姻' => const {'红鸾', '天喜', '桃花(咸池)', '阴差阳错', '天乙贵人'},
        '健康' || '灾劫' => const {'羊刃', '驿马', '天乙贵人', '禄神'},
        '学业' => const {'文昌', '华盖', '天乙贵人', '驿马'},
        '事业' || '财运' => const {'天乙贵人', '禄神', '驿马', '羊刃', '魁罡'},
        _ => const {'天乙贵人', '禄神', '羊刃', '驿马', '红鸾', '天喜', '文昌'},
      };
      for (final e in rawShenSha.entries) {
        if (!topicKeep.contains(e.key)) {
          prunedCount++;
          continue;
        }
        // 冲突剪枝示例: 日支夫妻宫逢冲/阴差阳错时，若仅有孤立桃花不作正缘吉论
        if (intent.topic == '婚姻' &&
            e.key == '桃花(咸池)' &&
            ((interactions['zhiChong'] as List?) ?? const [])
                .cast<String>()
                .any((s) => s.contains('日柱'))) {
          prunedCount++;
          prunedNotes.add('日支夫妻宫逢冲(Tier-1)，已降噪孤立桃花神煞(Tier-3)');
          continue;
        }
        prunedShenSha[e.key] = e.value;
      }

      final daYun = ((baziExtras['daYun'] as List?) ?? const []).cast<Map>();
      final dySummary = daYun
          .skip(1)
          .take(7)
          .map((d) => '${d['gz']}(${d['startYear']}-${d['endYear']})')
          .join(' → ');

      final flow = BaziRuleEngine.analyzeFlow(baziExtras);
      final natalPairs = BaziRuleEngine.enumeratePairInteractions(baziExtras);
      final strengthUncertainty =
          BaziRuleEngine.evaluateStrengthWithUncertainty(baziExtras);

      baziDigest = {
        'pillars':
            '${pillars['year']} ${pillars['month']} ${pillars['day']} ${(pillars['hour'] as String).isEmpty ? '时未知' : pillars['hour']}',
        'dayMaster': baziExtras['dayMaster'],
        'gender': baziExtras['gender'],
        'shiShen': baziExtras['shiShen'],
        'strength': ra['strength'],
        'interactions': interactions,
        'flow': flow,
        'natalPairs': natalPairs,
        'strengthUncertainty': strengthUncertainty,
        'prunedShenSha': prunedShenSha,
        'daYunSummary': dySummary,
      };
      executedTools.add(const TianfuToolCallRecord(
        agentId: 'pruner',
        toolName: 'bazi_analyze_flow',
        arguments: {},
        resultSummary: '已提取月令主线、天干通根、盖头截脚与寒暖燥湿流通链',
        categoryBadge: '分析流通',
        displayTitle: '命主八字原局流通关系',
      ));
      executedTools.add(TianfuToolCallRecord(
        agentId: 'pruner',
        toolName: 'bazi_list_natal_pairs',
        arguments: const {},
        resultSummary: '已枚举 ${natalPairs.length} 组原局争合/冲刑藏干/半合半会关系',
        categoryBadge: '排布命盘',
        displayTitle: '原局干支刑冲合会对原局的影响',
      ));
      executedTools.add(TianfuToolCallRecord(
        agentId: 'pruner',
        toolName: 'bazi_strength_uncertainty',
        arguments: const {},
        resultSummary:
            '候选格局:${strengthUncertainty['regime']} (工具置信度${(((strengthUncertainty['toolConfidence'] as num?) ?? 0.7) * 100).round()}%)',
        categoryBadge: '检查命盘',
        displayTitle: '格局与喜忌分析',
      ));
    }

    // ---- 2. 紫微剪枝摘要 (保留十二宫完整可见性防漏宫, 叠加北派钦天生年/离心/向心四化) ----
    Map<String, dynamic> ziweiDigest = {};
    if (ziweiExtras != null) {
      const allPalaceNames = [
        '命宫', '兄弟', '夫妻', '子女', '财帛', '疾厄',
        '迁移', '仆役', '官禄', '田宅', '福德', '父母',
      ];
      final focusSet = switch (intent.topic) {
        '婚姻' => const {'命宫', '夫妻', '福德', '迁移', '子女'},
        '事业' => const {'命宫', '官禄', '财帛', '迁移'},
        '财运' => const {'命宫', '财帛', '田宅', '福德', '官禄'},
        '健康' || '灾劫' => const {'命宫', '疾厄', '迁移', '父母', '福德'},
        '家庭' => const {'命宫', '父母', '田宅', '兄弟', '福德'},
        '子女' => const {'命宫', '子女', '田宅', '夫妻'},
        '学业' => const {'命宫', '官禄', '父母', '迁移'},
        _ => const {'命宫', '夫妻', '财帛', '疾厄', '官禄', '迁移'},
      };

      final qtMatrix = ZiWeiRuleEngine.computeQinTianMatrix(ziweiExtras);
      final qtByPalace = <String, Map<String, dynamic>>{
        for (final row in ((qtMatrix['palaces'] as List?) ?? const []).cast<Map>())
          row['palace'] as String: Map<String, dynamic>.from(row),
      };

      final allPalaces = <String>[];
      for (final pname in allPalaceNames) {
        final d = ZiWeiRuleEngine.palaceDetail(ziweiExtras, pname);
        if (d.containsKey('error')) continue;
        final ms = (d['mainStars'] as List)
            .cast<Map>()
            .map((m) => '${m['star']}(${m['brightness']})')
            .join('·');
        final lucky = (d['luckyStars'] as List).cast<String>();
        final bad = (d['badStars'] as List).cast<String>();
        final borrowed = d['borrowedFromOpposite'] as Map?;

        var luckyStr = lucky.join('·');
        if (bad.length >= 2 && ms.contains('忌') && lucky.length == 1) {
          prunedCount++;
          prunedNotes.add('${d['name']}双煞会忌(Tier-1)，已降权单颗辅星${lucky.first}(Tier-3)');
          luckyStr = '${lucky.first}(弱解)';
        }

        final displayName = ZiWeiRuleEngine.displayPalaceName(d['name'] as String);
        final qtRow = qtByPalace[displayName];
        final qtParts = <String>[];
        if (qtRow != null) {
          final natal = ((qtRow['natalSiHua'] as List?) ?? const []).cast<String>();
          final lx = ((qtRow['liXinSiHua'] as List?) ?? const []).cast<String>();
          final xx = ((qtRow['xiangXinSiHua'] as List?) ?? const []).cast<String>();
          if (natal.isNotEmpty) qtParts.add('生年:${natal.join('·')}');
          if (!benchmarkMode) {
            if (lx.isNotEmpty) qtParts.add('离心↑:${lx.join('·')}');
            if (xx.isNotEmpty) qtParts.add('向心↓:${xx.join('·')}');
          }
        }

        final starMark = focusSet.contains(pname) ? '★' : '';
        allPalaces.add(
          '$starMark$displayName(${d['ganZhi']}): '
          '${ms.isEmpty ? '空宫[借${borrowed?['oppositePalace']}:${(borrowed?['stars'] as List?)?.join('·')}]' : ms}'
          '${luckyStr.isNotEmpty ? ' 吉:$luckyStr' : ''}'
          '${bad.isNotEmpty ? ' 煞:${bad.join('·')}' : ''}'
          '${qtParts.isNotEmpty ? ' [${qtParts.join(' / ')}]' : ''}',
        );
      }

      // 核心宫干飞化: 命宫 + 主题主宫
      final flyTargets = <String>{'命宫'};
      if (intent.topic == '婚姻') flyTargets.add('夫妻');
      if (intent.topic == '健康' || intent.topic == '灾劫') flyTargets.add('疾厄');
      if (intent.topic == '家庭') flyTargets.add('父母');
      if (intent.topic == '事业' || intent.topic == '学业') flyTargets.add('官禄');
      if (intent.topic == '财运') flyTargets.add('财帛');

      final keyFlights = <String>[];
      for (final fp in flyTargets) {
        final fl = ZiWeiRuleEngine.computeFlyingSiHua(ziweiExtras, fp);
        final list = ((fl['flights'] as List?) ?? const []).cast<Map>();
        for (final item in list) {
          if (item['hua'] == '化忌' || item['hua'] == '化禄') {
            keyFlights.add(item['description'] as String);
          }
        }
      }

      final qtAlerts = ((qtMatrix['keyAlerts'] as List?) ?? const []).cast<String>();
      ziweiDigest = {
        'mingPalace': ziweiExtras['mingPalace'],
        'shenPalaceZhi': ziweiExtras['shenPalaceZhi'],
        'bureau': ziweiExtras['bureau'],
        'qiYunAge': ziweiExtras['qiYunAge'],
        'daXianDirection': ziweiExtras['daXianDirection'],
        'siHua': ziweiExtras['siHua'],
        'patterns': ziweiExtras['patterns'],
        'qinTianAlerts': qtAlerts,
        'allPalaces': allPalaces,
        'keyFlights': keyFlights,
      };
      executedTools.add(TianfuToolCallRecord(
        agentId: 'pruner',
        toolName: 'ziwei_qintian_overview',
        arguments: {'palaces': flyTargets.toList()},
        resultSummary: '已排出十二宫庙旺亮度、北派钦天生年/离心/向心四化及${keyFlights.length}条核心飞化',
        categoryBadge: '查询星曜',
        displayTitle: '紫微十二宫星曜与钦天四化全盘',
      ));
    }

    // ---- 3. 奇门剪枝摘要 ----
    Map<String, dynamic> qimenDigest = {};
    if (effectiveQiMen != null) {
      final ys = QiMenRuleEngine.analyzeYongShen(effectiveQiMen, intent.topic);
      final selfP = ys['selfPalace'] as Map?;
      final selfSummary = selfP == null
          ? ''
          : '${selfP['palaceName']} ${selfP['deity']}/${selfP['star']}/${selfP['door']} '
              '${(selfP['stemPattern'] as String? ?? '').isNotEmpty ? '[${selfP['stemPattern']}] ' : ''}'
              '${(selfP['flags'] as List).isNotEmpty ? '标记:${(selfP['flags'] as List).join(',')}' : ''}';
      final ysList = ((ys['yongShen'] as List?) ?? const []).cast<Map>();
      final ysSummaries = ysList
          .map((m) =>
              '${m['role']}→${m['palaceName']}(${m['deity']}/${m['star']}/${m['door']}, '
              '${m['heavenStem']}+${m['earthStem']}, ${m['relationToSelf']}'
              '${(m['flags'] as List).isNotEmpty ? ', ${(m['flags'] as List).join('/')}' : ''})')
          .toList();

      qimenDigest = {
        'dunLabel': effectiveQiMen['dunLabel'],
        'jieQi': effectiveQiMen['jieQi'],
        'yuanName': effectiveQiMen['yuanName'],
        'xunShou': effectiveQiMen['xunShou'],
        'zhiFuStar': effectiveQiMen['zhiFuStar'],
        'zhiFuPalace': effectiveQiMen['zhiFuPalace'],
        'zhiShiDoor': effectiveQiMen['zhiShiDoor'],
        'zhiShiPalace': effectiveQiMen['zhiShiPalace'],
        'globalPatterns': effectiveQiMen['globalPatterns'],
        'selfPalaceSummary': selfSummary,
        'yongShenSummaries': ysSummaries,
      };
      executedTools.add(TianfuToolCallRecord(
        agentId: 'pruner',
        toolName: 'qimen_yongshen_analysis',
        arguments: {'topic': intent.topic},
        resultSummary: '已定位日干宫及 ${ysSummaries.length} 组奇门主题用神生克',
        categoryBadge: '奇门用神',
        displayTitle: '时家奇门${intent.topic}用神落宫分析',
      ));
    }

    // ---- 4. 目标年份岁运/三代双向叠宫深度预扫描 (零心算) ----
    Map<String, dynamic> yearComparison = {};
    final yearsToScan = intent.targetYears;
    if (yearsToScan.isNotEmpty) {
      final baziCmp = baziExtras != null
          ? BaziRuleEngine.compareCandidateYears(
              baziExtras,
              yearsToScan,
              intent.topic,
            )
          : null;
      final ziweiCmp = ziweiExtras != null
          ? ZiWeiRuleEngine.compareCandidateYears(
              ziweiExtras,
              yearsToScan,
              intent.topic,
            )
          : null;
      final qimenCmp = effectiveQiMen != null
          ? QiMenRuleEngine.compareCandidateYears(
              effectiveQiMen,
              yearsToScan,
              intent.topic,
            )
          : null;

      final baziByY = <int, Map<String, dynamic>>{
        for (final r in ((baziCmp?['rankedYears'] as List?) ?? const []))
          (r as Map)['year'] as int: Map<String, dynamic>.from(r),
      };
      final ziweiByY = <int, Map<String, dynamic>>{
        for (final r in ((ziweiCmp?['rankedYears'] as List?) ?? const []))
          (r as Map)['year'] as int: Map<String, dynamic>.from(r),
      };
      final qimenByY = <int, Map<String, dynamic>>{
        for (final r in ((qimenCmp?['rankedYears'] as List?) ?? const []))
          (r as Map)['year'] as int: Map<String, dynamic>.from(r),
      };

      final isDeepYearMode = yearsToScan.length <= 2;
      final overlayRoles = isDeepYearMode
          ? const ['命宫', '官禄', '财帛', '夫妻']
          : switch (intent.topic) {
              '婚姻' => const ['命宫', '夫妻'],
              '健康' || '灾劫' => const ['命宫', '疾厄'],
              '家庭' => const ['命宫', '父母'],
              '子女' => const ['命宫', '子女'],
              '财运' => const ['命宫', '财帛'],
              '事业' || '学业' => const ['命宫', '官禄'],
              _ => const ['命宫'],
            };

      String formatOverlayLine(Map<String, dynamic> ov, {required bool verbose}) {
        final role = ov['queriedRole'] as String? ?? '';
        final fwd = (ov['forwardLiuNianPalace'] as Map?) ?? const {};
        final rev = (ov['reverseNatalPalace'] as Map?) ?? const {};
        final fwdQt = [
          ...((fwd['natalSiHua'] as List?) ?? const []).cast<String>(),
          ...((fwd['liXinSiHua'] as List?) ?? const []).cast<String>(),
          ...((fwd['xiangXinSiHua'] as List?) ?? const []).cast<String>(),
        ];
        final revQt = [
          ...((rev['natalSiHua'] as List?) ?? const []).cast<String>(),
          ...((rev['liXinSiHua'] as List?) ?? const []).cast<String>(),
          ...((rev['xiangXinSiHua'] as List?) ?? const []).cast<String>(),
        ];
        final parts = <String>[
          '流年$role→本命${fwd['natalPalace']}(${fwd['ganZhi']},大限${fwd['daXianPalace']})${fwdQt.isNotEmpty ? '[${fwdQt.join('/')}]' : ''}',
          '本命$role→流年${rev['liuNianPalace']}(大限${rev['daXianPalace']})${revQt.isNotEmpty ? '[${revQt.join('/')}]' : ''}',
        ];
        if (verbose) {
          final linkedP = ov['linkedLiuNianFuMu'] as Map?;
          if (linkedP != null) {
            final pOut = ((linkedP['outboundFlyingSiHua'] as List?) ?? const [])
                .cast<String>()
                .where((s) => s.contains('化忌') || s.contains('直撞'))
                .toList();
            final pQt = [
              ...((linkedP['natalSiHua'] as List?) ?? const []).cast<String>(),
              ...((linkedP['liXinSiHua'] as List?) ?? const []).cast<String>(),
            ];
            parts.add(
              '流年父母→大限${linkedP['daXianPalace']}/本命${linkedP['natalPalace']}(${linkedP['ganZhi']})'
              '${pQt.isNotEmpty ? '[${pQt.join('/')}]' : ''}'
              '${pOut.isNotEmpty ? ' ${pOut.join('；')}' : ''}',
            );
          }
          final linkedJi = ov['linkedNatalJiPalace'] as Map?;
          if (linkedJi != null) {
            final inc = ((linkedJi['incomingDaXianTriggers'] as List?) ?? const []).cast<String>();
            parts.add(
              '本命生年忌宫[${linkedJi['natalPalace']}(${linkedJi['ganZhi']},流年${linkedJi['liuNianPalace']})]'
              '${inc.isNotEmpty ? '←引动:${inc.join('；')}' : ''}',
            );
          }
        }
        return parts.join(' | ');
      }

      final perYear = <Map<String, dynamic>>[];
      final compositeScores = <int, int>{};

      for (final y in yearsToScan) {
        final b = baziByY[y];
        final z = ziweiByY[y];
        final q = qimenByY[y];
        final bScore = (b?['topicScore'] as int?) ?? 0;
        final zScore = (z?['topicScore'] as int?) ?? 0;
        final qScore = (q?['topicScore'] as int?) ?? 0;
        compositeScores[y] = bScore * 2 + zScore * 2 + qScore;

        String? bDaYunDeep;
        String? bText;
        if (baziExtras != null && b != null) {
          final lnDeep = BaziRuleEngine.queryLiuNianDetail(baziExtras, y);
          final stemMechs = ((lnDeep['stemMechanisms'] as List?) ?? const []).cast<String>();
          final archHe = ((lnDeep['archHeWithDaYun'] as List?) ?? const []).cast<String>();
          final zhiNature = (lnDeep['zhiNature'] as String?) ?? '';
          final dayClash = (lnDeep['dayBranchClashNote'] as String?) ?? '';

          if (isDeepYearMode) {
            final dyDeep = BaziRuleEngine.queryDaYunDetail(baziExtras, targetYear: y);
            if (!dyDeep.containsKey('error')) {
              final dyParts = <String>[
                '${dyDeep['daYunGz']}(${dyDeep['range']}) ${dyDeep['ganShiShen']} 藏:${((dyDeep['zhiHiddenShiShen'] as List?) ?? const []).join('/')}',
                if ((dyDeep['verticalMechanism'] as String? ?? '').isNotEmpty)
                  dyDeep['verticalMechanism'] as String,
                ...((dyDeep['sanHuiWithNatal'] as List?) ?? const []).cast<String>(),
                ...((dyDeep['sanHeWithNatal'] as List?) ?? const []).cast<String>(),
                ...((dyDeep['liuHeWithNatal'] as List?) ?? const []).cast<String>(),
                ...((dyDeep['haiWithNatal'] as List?) ?? const []).cast<String>(),
              ];
              bDaYunDeep = dyParts.join('；');
            }
          }

          final dy = b['daYun'];
          final sp = (b['specialFlags'] as List).cast<String>();
          final ch = (b['dynamicChong'] as List).cast<String>();
          final he = (b['dynamicHe'] as List).cast<String>();
          final xing = (b['dynamicXing'] as List).cast<String>();
          final tr = (b['triggers'] as List).cast<String>();
          final parts = <String>[
            '大运$dy(${b['daYunShiShen']}) · 流年十神${b['liuNianShiShen']} · 喜忌分${b['favorabilityScore']}',
            if (!benchmarkMode && zhiNature.isNotEmpty) zhiNature,
            if (stemMechs.isNotEmpty) stemMechs.join('；'),
            if (archHe.isNotEmpty) archHe.join('；'),
            if (sp.isNotEmpty) '特象:${sp.join(',')}',
            if (ch.isNotEmpty) '冲:${ch.join(',')}',
            if (!benchmarkMode && dayClash.isNotEmpty) dayClash,
            if (he.isNotEmpty) '合:${he.join(',')}',
            if (xing.isNotEmpty) '刑:${xing.join(',')}',
            if (tr.isNotEmpty) '引动:${tr.join(',')}',
          ];
          bText = parts.join('；');
        }

        String? zText;
        final ziweiOverlays = <String>[];
        if (ziweiExtras != null && z != null) {
          final dx = z['daXian'] as Map?;
          final alerts = (z['stackedAlerts'] as List).cast<String>();
          final reasons = (z['topicReasons'] as List).cast<String>();
          final parts = <String>[
            if (dx != null) '大限${dx['palace']}(${dx['range']})',
            '流年命宫:${z['liuNianMingPalace']}',
            if (alerts.isNotEmpty) alerts.join('；'),
            if (reasons.isNotEmpty) '引动:${reasons.join('；')}',
          ];
          zText = parts.join(' | ');

          for (final role in overlayRoles) {
            final ov = ZiWeiRuleEngine.queryYearPalaceOverlay(ziweiExtras, y, role);
            ziweiOverlays.add(formatOverlayLine(ov, verbose: isDeepYearMode));
          }
        }

        String? qText;
        if (q != null) {
          final p = q['palace'] as Map?;
          final qr = (q['topicReasons'] as List).cast<String>();
          if (p != null) {
            qText = '流年干落${p['palaceName']}(${p['deity']}/${p['star']}/${p['door']}, '
                '${q['relationToSelf']})'
                '${qr.isNotEmpty ? '；${qr.join('，')}' : ''}';
          }
        }

        perYear.add({
          'year': y,
          'nominalAge': b?['nominalAge'] ?? z?['nominalAge'],
          'liuNianGz': b?['liuNian'] ?? z?['liuNianGanZhi'] ?? q?['liuNianGanZhi'],
          if (bDaYunDeep != null) 'baziDaYunDeep': bDaYunDeep,
          if (bText != null) 'bazi': bText,
          if (zText != null) 'ziwei': zText,
          if (ziweiOverlays.isNotEmpty) 'ziweiOverlays': ziweiOverlays,
          if (qText != null) 'qimen': qText,
          'compositeScore': compositeScores[y],
        });
      }

      final ranked = compositeScores.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      final rankSummary = ranked.map((e) => '${e.key}年(共振分${e.value})').join(' > ');

      yearComparison = {
        'perYear': perYear,
        'deterministicRankSummary': rankSummary,
        'topYear': ranked.isNotEmpty ? ranked.first.key : null,
      };
      if (baziExtras != null) {
        executedTools.add(TianfuToolCallRecord(
          agentId: 'pruner',
          toolName: 'bazi_query_liunian',
          arguments: {'years': yearsToScan, 'topic': intent.topic},
          resultSummary: '已完成 ${yearsToScan.length} 个目标年份的大运干支机制与流年岁运激荡扫描',
          categoryBadge: '查询流年',
          displayTitle: '${yearsToScan.join('/')}年大运流年干支十神与刑冲合会',
        ));
      }
      if (ziweiExtras != null) {
        executedTools.add(TianfuToolCallRecord(
          agentId: 'pruner',
          toolName: 'ziwei_query_year_overlay',
          arguments: {'years': yearsToScan, 'roles': overlayRoles},
          resultSummary: '已完成 ${yearsToScan.length} 个目标年份的紫微三代双向叠宫与飞星触发扫描',
          categoryBadge: '查询星曜',
          displayTitle: '${yearsToScan.join('/')}年流年${overlayRoles.join('/')}宫星曜及大限层级',
        ));
      }
    }

    return PrunedFeaturePack(
      intent: intent,
      boundaryWarning: boundaryWarning,
      boundaryPenalty: boundaryPenalty,
      baziDigest: baziDigest,
      ziweiDigest: ziweiDigest,
      qimenDigest: qimenDigest,
      yearComparison: yearComparison,
      executedTools: executedTools,
      prunedRulesCount: prunedCount,
      prunedRulesNotes: prunedNotes,
      benchmarkMode: benchmarkMode,
    );
  }
}
