// 天府三式合参引擎 (Tianfu Tri-Core Engine — 纯 Dart, 零 Flutter 依赖).
//
// 一次生辰输入同时排出:
//   1. 子平八字 (四柱 + 十神 + 旺衰喜用 + 刑冲合害 + 大运)
//   2. 紫微斗数 (对齐正月初一/闰月分界/晚子时标准 12 宫 + 14 主星亮度 + 六吉六煞 + 四化 + 大限)
//   3. 奇门遁甲 (时家转盘拆补法终身命局九宫 + 八神九星八门 + 用神生克)
// 并支持在解读阶段自由切换:
//   - 模式 2「⚡ 蒸馏极速」: 单次高密度规则剪枝 + 候选年份预扫描 + 三阶互证流式输出
//   - 模式 1「🧠 天府大师」: 八字/紫微/奇门多 Sub-Agent 并行调用 35 个原子工具 + 冲突裁决 + 置信度量化.

import '../tianfu/distilled_prompt.dart';
import '../tianfu/rule_pruner.dart';
import 'bazi.dart';
import 'divination.dart';
import 'qimen.dart';
import 'ziwei.dart';

class TianfuEngine extends DivinationEngine {
  @override
  String get id => 'tianfu';
  @override
  String get nameZh => '天府合参';
  @override
  String get nameEn => 'Tianfu Tri-Core';
  @override
  String get emoji => '🏛️';
  @override
  String get tagline => '八字×紫微×奇门 · 双模蒸馏';
  @override
  String get description =>
      '蒸馏复刻 Tianfu Agent 核心架构：一次输入同步排定子平八字、紫微斗数与奇门遁甲三盘，'
      '内置 35 个确定性原子规则工具、三级冲突规则剪枝与全链路置信度量化。'
      '解读时可一键切换「⚡ 蒸馏极速（单次互证）」或「🧠 天府大师（多子智能体工具链）」。';

  @override
  int? get accentColorHex => 0xFF7A4E1D;

  @override
  bool get hasStandaloneResult => true;

  @override
  String get systemPrompt =>
      '你是「天府 Agent」三式合参引擎，融合子平八字、紫微斗数与时家奇门遁甲，信奉“像大师一样思考，像工程师一样交付”。\n'
      '1. 严格采信确定性排盘与原子规则计算结果，禁止自行重排干支、宫位或四化。\n'
      '2. 以八字定体用大势与岁运应期、紫微定宫位人事与三代四化、奇门定空间阻力与用神生克，完成交叉验证与冲突剪枝。\n'
      '3. 输出包含置信度量化、主干证据链、分歧解释与可执行建议的结构化中文报告，不使用 emoji。';

  @override
  List<DivinationVariant> get variants => const [
        DivinationVariant(
          key: 'overall',
          name: '全景命局合参',
          description: '八字体用 + 紫微格局 + 奇门终身局三核综合定性。',
        ),
        DivinationVariant(
          key: 'timing',
          name: '流年应期决断',
          description: '聚焦指定年份或候选年份的三核岁运、三代四化与流年干共振比对。',
        ),
        DivinationVariant(
          key: 'career',
          name: '事业财运深推',
          description: '联查财官印格局、官禄财帛飞化与奇门开门生门生克。',
        ),
        DivinationVariant(
          key: 'relation',
          name: '婚恋六亲互证',
          description: '联查夫妻宫配偶星、紫微夫妻福德飞化与奇门六合乙庚格局。',
        ),
      ];

  @override
  List<InputField> get inputs => const [
        InputField(
          key: 'birthdate',
          label: '公历出生日期',
          hint: 'YYYY-MM-DD, 例: 1990-06-15',
          type: InputFieldType.date,
          required: true,
        ),
        InputField(
          key: 'birthtime',
          label: '出生时辰 (强烈建议填写)',
          hint: 'HH:MM, 例: 14:30 (填全可解锁紫微斗数 + 三核满血合参)',
          type: InputFieldType.text,
        ),
        InputField(
          key: 'birthplace',
          label: '出生地点 (可选 · 真太阳时)',
          hint: '例: 杭州 / 香港 / 31.23,121.47 (留空按钟表时间)',
          type: InputFieldType.location,
        ),
        InputField(
          key: 'gender',
          label: '性别',
          hint: '男 / 女',
          type: InputFieldType.text,
        ),
      ];

  @override
  DivinationResult perform({
    required String variantKey,
    Map<String, String> inputs = const {},
  }) {
    final variantName = variants
        .firstWhere((v) => v.key == variantKey, orElse: () => variants.first)
        .name;
    final birthdate = (inputs['birthdate'] ?? '').trim();
    final birthtime = (inputs['birthtime'] ?? '').trim();
    final birthplace = (inputs['birthplace'] ?? '').trim();
    final gender = (inputs['gender'] ?? '').trim();
    final question = (inputs['question'] ?? '').trim();

    // 1. 子平八字
    final baziVar = switch (variantKey) {
      'career' => 'career',
      'relation' => 'relation',
      _ => 'overall',
    };
    final baziRes = BaziEngine().perform(variantKey: baziVar, inputs: inputs);

    // 2. 紫微斗数 (需有效出生时辰)
    DivinationResult? ziweiRes;
    if (birthtime.isNotEmpty &&
        RegExp(r'^(\d{1,2})\D(\d{1,2})').hasMatch(birthtime)) {
      final zwVar = switch (variantKey) {
        'career' => 'career',
        'relation' => 'relation',
        _ => 'overall',
      };
      ziweiRes = ZiWeiEngine().perform(variantKey: zwVar, inputs: inputs);
    }

    // 3. 奇门遁甲终身局
    final qmVar = switch (variantKey) {
      'career' => 'career',
      'relation' => 'relation',
      _ => 'destiny',
    };
    final qimenRes = QiMenEngine().perform(variantKey: qmVar, inputs: inputs);

    // 4. 规则剪枝预摘要
    final pack = RulePruner.buildPrunedFeaturePack(
      question: question,
      baziExtras: baziRes.extras,
      ziweiExtras: ziweiRes?.extras,
      qimenExtras: qimenRes.extras,
      fallbackFocus: variantName,
    );

    final baziPillars = baziRes.extras['pillars'] as Map;
    final baziRa = baziRes.extras['ruleAnalysis'] as Map?;
    final baziSt = baziRa?['strength'] as Map?;

    final items = <DivinationItem>[
      DivinationItem(
        position: '子平八字',
        positionHint: '体用格局 · 岁运应期',
        name:
            '${baziPillars["year"]} ${baziPillars["month"]} ${baziPillars["day"]} ${(baziPillars["hour"] as String).isEmpty ? "—" : baziPillars["hour"]}',
        subtitle:
            '日主${baziRes.extras["dayMaster"]} · ${baziSt?["level"] ?? ""} · 喜用${(baziSt?["favorableElements"] as List?)?.join("/") ?? ""}',
        keywords: [
          if (baziSt?['pattern'] != null) baziSt!['pattern'] as String,
        ],
      ),
      if (ziweiRes != null)
        DivinationItem(
          position: '紫微斗数',
          positionHint: '十二宫象 · 三代四化',
          name: '命宫 ${ziweiRes.extras["mingPalace"]} · ${ziweiRes.extras["bureau"]}',
          subtitle:
              '紫微在${ziweiRes.extras["ziWeiZhi"]} · 身宫${ziweiRes.extras["shenPalaceZhi"]} · 四化${(ziweiRes.extras["siHua"] as Map).entries.map((e) => "${e.value}${e.key}").join(" ")}',
          keywords: ((ziweiRes.extras['patterns'] as List?) ?? const [])
              .cast<String>()
              .take(2)
              .toList(),
        )
      else
        const DivinationItem(
          position: '紫微斗数',
          positionHint: '需出生时辰解锁',
          name: '未排紫微 (时辰未填)',
          subtitle: '当前以八字 + 奇门双核参看，补充出生时辰可开启三核满血互证',
        ),
      DivinationItem(
        position: '奇门遁甲',
        positionHint: '洛书九宫 · 空间生克',
        name:
            '${qimenRes.extras["dunLabel"]} · ${qimenRes.extras["zhiFuStar"]}/${qimenRes.extras["zhiShiDoor"]}',
        subtitle:
            '${qimenRes.extras["jieQi"]}${qimenRes.extras["yuanName"]} · 旬首${qimenRes.extras["xunShou"]} · 值符${qimenRes.extras["zhiFuPalace"]}宫',
        keywords: ((qimenRes.extras['globalPatterns'] as List?) ?? const [])
            .cast<String>(),
      ),
    ];

    return DivinationResult(
      engineId: id,
      engineName: nameZh,
      variantKey: variantKey,
      variantName: variantName,
      items: items,
      extras: {
        'birthdate': birthdate,
        'birthtime': birthtime,
        'birthplace': birthplace,
        'gender': gender,
        'focus': variantName,
        'bazi': baziRes.extras,
        if (ziweiRes != null) 'ziwei': ziweiRes.extras,
        'qimen': qimenRes.extras,
        'solarCorrection': baziRes.extras['solarCorrection'],
        'boundaryWarning': pack.boundaryWarning ?? '',
        'prunedRulesCount': pack.prunedRulesCount,
        'prunedPreview': pack.toCompactContext(),
      },
    );
  }

  @override
  String buildUserPrompt({
    required String question,
    required DivinationResult result,
  }) {
    // 默认回落到模式 2 蒸馏提示词 (在 ReadingScreen 中会按用户选定模式走极速或天府大师编排)
    return TianfuDistilledBuilder.build(
      result: result,
      question: question,
    ).userPrompt;
  }

  @override
  String summarize(DivinationResult result) {
    final ex = result.extras;
    final bazi = ex['bazi'] as Map?;
    final zw = ex['ziwei'] as Map?;
    final qm = ex['qimen'] as Map?;
    final parts = <String>[
      if (bazi != null) '日主${bazi["dayMaster"]}',
      if (zw != null) '${zw["bureau"]}',
      if (qm != null) '${qm["dunLabel"]}',
    ];
    return parts.isEmpty ? result.variantName : parts.join(' · ');
  }
}
