import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:divine/core/astrology.dart';
import 'package:divine/core/bazi.dart';
import 'package:divine/core/bazi_rules.dart';
import 'package:divine/core/biblio.dart';
import 'package:divine/core/divination.dart';
import 'package:divine/core/dream.dart';
import 'package:divine/core/generic.dart';
import 'package:divine/core/geomancy.dart';
import 'package:divine/core/horoscope.dart';
import 'package:divine/core/iching.dart';
import 'package:divine/core/lenormand.dart';
import 'package:divine/core/maya.dart';
import 'package:divine/core/numerology.dart';
import 'package:divine/core/ogham.dart';
import 'package:divine/core/plum.dart';
import 'package:divine/core/qimen.dart';
import 'package:divine/core/runes.dart';
import 'package:divine/core/solar_time.dart';
import 'package:divine/core/tarot.dart';
import 'package:divine/core/tianfu_engine.dart';
import 'package:divine/core/yesno.dart';
import 'package:divine/core/ziwei.dart';
import 'package:divine/core/ziwei_rules.dart';
import 'package:divine/llm/config.dart';
import 'package:divine/main.dart';
import 'package:divine/storage/app_settings.dart';
import 'package:divine/storage/history.dart';
import 'package:divine/storage/prompt_store.dart';
import 'package:divine/tianfu/atomic_tools.dart';
import 'package:divine/tianfu/confidence.dart';
import 'package:divine/tianfu/distilled_prompt.dart';
import 'package:divine/tianfu/harness_orchestrator.dart';
import 'package:divine/tianfu/models.dart';
import 'package:divine/tianfu/rule_pruner.dart';
import 'package:divine/ui/screens/home_screen.dart';
import 'package:divine/ui/widgets/qimen_chart_widget.dart';
import 'package:divine/ui/widgets/tianfu_trace_panel.dart';
import 'package:divine/ui/widgets/tianfu_tri_chart_widget.dart';

void main() {
  group('ZiWei MingLi-Bench 边界校准与 32 命例零误差对齐', () {
    test('内置关键边界命例: 闰月15日分界 (case_7)、晚子时 (case_9/case_28)、立春后春节前 (case_31)', () {
      final zw = ZiWeiEngine();

      // case_7: 1984-12-09 17:00 (闰十月十七, 应按十一月安命在卯, 火六局, 紫微在卯)
      final r7 = zw.perform(variantKey: 'overall', inputs: {
        'birthdate': '1984-12-09',
        'birthtime': '17:00',
        'gender': '女',
      });
      expect(r7.extras['mingPalace'], endsWith('卯'));
      expect(r7.extras['bureau'], '火六局');
      expect(r7.extras['ziWeiZhi'], '卯');

      // case_9: 1966-10-18 23:15 (晚子时, 命宫戌, 木三局, 紫微在卯)
      final r9 = zw.perform(variantKey: 'overall', inputs: {
        'birthdate': '1966-10-18',
        'birthtime': '23:15',
        'gender': '女',
      });
      expect(r9.extras['isLateZi'], true);
      expect(r9.extras['mingPalace'], endsWith('戌'));
      expect(r9.extras['bureau'], '木三局');
      expect(r9.extras['ziWeiZhi'], '卯');

      // case_28: 1993-04-08 23:34 (晚子时, 命宫辰, 土五局, 紫微在未)
      final r28 = zw.perform(variantKey: 'overall', inputs: {
        'birthdate': '1993-04-08',
        'birthtime': '23:34',
        'gender': '男',
      });
      expect(r28.extras['mingPalace'], endsWith('辰'));
      expect(r28.extras['bureau'], '土五局');
      expect(r28.extras['ziWeiZhi'], '未');

      // case_31: 1988-02-15 16:00 (立春后春节前, 农历仍为丁卯年, 命宫巳, 火六局)
      final r31 = zw.perform(variantKey: 'overall', inputs: {
        'birthdate': '1988-02-15',
        'birthtime': '16:00',
        'gender': '男',
      });
      expect(r31.extras['yearGanZhi'], '丁卯');
      expect(r31.extras['mingPalace'], endsWith('巳'));
      expect(r31.extras['bureau'], '火六局');
    });

    test('若本地存在 MingLi-Bench fortune_api_results.json 则全量校验 32 命例 384 宫 14 主星与 10 辅煞星 0 误差', () {
      final f = File('benchmark/mingli_bench/fortune_api_results.json');
      if (!f.existsSync()) return;
      final list = jsonDecode(f.readAsStringSync()) as List;
      expect(list.length, 32);

      const checkedMinorStars = {
        '左辅', '右弼', '文昌', '文曲', '天魁', '天钺',
        '擎羊', '陀罗', '地空', '地劫',
      };

      final zw = ZiWeiEngine();
      int metaMismatches = 0;
      int palaceStarMismatches = 0;
      for (final item in list.cast<Map<String, dynamic>>()) {
        final bi = (item['birth_info'] as Map).cast<String, dynamic>();
        final d = ((item['api_response'] as Map)['data'] as Map)['data']
            as Map<String, dynamic>;
        final y = bi['year'] as int;
        final m = (bi['month'] as int).toString().padLeft(2, '0');
        final day = (bi['day'] as int).toString().padLeft(2, '0');
        final h = (bi['hour'] as int).toString().padLeft(2, '0');
        final min = (bi['minute'] as int).toString().padLeft(2, '0');

        final res = zw.perform(variantKey: 'overall', inputs: {
          'birthdate': '$y-$m-$day',
          'birthtime': '$h:$min',
          'gender': (bi['gender'] as String?) ?? '',
        });
        final expectedSoul = d['earthlyBranchOfSoulPalace'] as String;
        final expectedBody = d['earthlyBranchOfBodyPalace'] as String;
        final expectedBureau = d['fiveElementsClass'] as String;
        final palaces = (d['palaces'] as List).cast<Map<String, dynamic>>();
        final zwPalace = palaces.firstWhere(
          (p) => ((p['majorStars'] as List?) ?? const [])
              .any((s) => (s as Map)['name'] == '紫微'),
        );
        final expectedZwZhi = zwPalace['earthlyBranch'] as String;

        if (!(res.extras['mingPalace'] as String).endsWith(expectedSoul) ||
            res.extras['shenPalaceZhi'] != expectedBody ||
            res.extras['bureau'] != expectedBureau ||
            res.extras['ziWeiZhi'] != expectedZwZhi) {
          metaMismatches++;
        }

        // 全量校验 12 宫 (32 x 12 = 384 宫) 全部 14 主星 + 10 辅煞星
        final oursByZhi = <String, Map<String, dynamic>>{
          for (final p in (res.extras['palaces'] as List).cast<Map<String, dynamic>>())
            p['zhi'] as String: p,
        };
        for (final ep in palaces) {
          final zhi = ep['earthlyBranch'] as String;
          final op = oursByZhi[zhi];
          if (op == null) {
            palaceStarMismatches++;
            continue;
          }
          final expectedMajor = ((ep['majorStars'] as List?) ?? const [])
              .map((s) => (s as Map)['name'] as String)
              .toSet();
          final actualMajor = ((op['stars'] as List?) ?? const [])
              .cast<String>()
              .map(ZiWeiRuleEngine.stripSiHua)
              .toSet();
          if (expectedMajor.length != actualMajor.length ||
              !expectedMajor.containsAll(actualMajor)) {
            palaceStarMismatches++;
          }

          final expectedMinor = ((ep['minorStars'] as List?) ?? const [])
              .map((s) => (s as Map)['name'] as String)
              .where(checkedMinorStars.contains)
              .toSet();
          final actualMinor = {
            ...((op['luckyStars'] as List?) ?? const [])
                .cast<String>()
                .map(ZiWeiRuleEngine.stripSiHua),
            ...((op['badStars'] as List?) ?? const [])
                .cast<String>()
                .map(ZiWeiRuleEngine.stripSiHua),
          }.where(checkedMinorStars.contains).toSet();
          if (expectedMinor.length != actualMinor.length ||
              !expectedMinor.containsAll(actualMinor)) {
            palaceStarMismatches++;
          }
        }
      }
      expect(metaMismatches, 0);
      expect(palaceStarMismatches, 0);
    });
  });

  group('Tianfu 真实思考链黄金标例 1:1 对齐 (1996-09-01 04:00 男命 · 丙子丙申辛丑庚寅)', () {
    test('八字流通/争合/寅申藏干/病药/己亥大运/2027丁未流年全量对齐', () {
      final bz = BaziEngine().perform(variantKey: 'overall', inputs: {
        'birthdate': '1996-09-01',
        'birthtime': '04:00',
        'gender': '男',
      });
      final pillars = (bz.extras['pillars'] as Map).cast<String, dynamic>();
      expect(pillars['year'], '丙子');
      expect(pillars['month'], '丙申');
      expect(pillars['day'], '辛丑');
      expect(pillars['hour'], '庚寅');

      // 1. 原局流通 + 天干通根表
      final flow = BaziRuleEngine.analyzeFlow(bz.extras);
      expect(flow['monthCommand'], contains('申月'));
      expect(flow['climateBalance'], contains('寒湿'));
      final mechs = (flow['pillarMechanics'] as List).cast<Map>();
      final hourMech = mechs.firstWhere((m) => m['pillar'] == '时柱');
      expect(hourMech['verticalRelation'], contains('盖头'));
      final dayMech = mechs.firstWhere((m) => m['pillar'] == '日柱');
      expect(dayMech['earthNature'], contains('湿土'));
      final stemRoots = (flow['stemRoots'] as List).cast<Map>();
      final yearBingRoot = stemRoots.firstWhere((r) => r['pillar'] == '年柱');
      expect(yearBingRoot['rootStatus'], '根气受制/受冲');
      expect((yearBingRoot['roots'] as List).join('；'), contains('寅中丙'));

      // 1b. 非确定性强弱工具置信度评估
      final su = BaziRuleEngine.evaluateStrengthWithUncertainty(bz.extras);
      expect((su['toolConfidence'] as double), inInclusiveRange(0.60, 0.85));
      expect((su['regime'] as String).isNotEmpty, true);

      // 4b. 大运与流年细粒度原子工具拆解 (1:1 对齐真实天府胶囊)
      final dyAtoms = BaziRuleEngine.decomposeDaYunAtomicCalls(bz.extras, 2027);
      final dyTitles = dyAtoms.map((e) => e['title'] as String).toList();
      expect(dyTitles, containsAll(['己亥大运干支十神配置', '大运亥与原局寅相合', '大运亥与原局三会水局']));
      final lnAtoms = BaziRuleEngine.decomposeLiuNianAtomicCalls(bz.extras, 2027);
      final lnTitles = lnAtoms.map((e) => e['title'] as String).toList();
      expect(lnTitles, containsAll(['丁未流年干支十神配置', '未丑相冲的刑冲关系']));
      final zwDesc = TianfuToolRegistry.describeToolCall(
        'ziwei_query_year_overlay',
        {'year': 2027, 'palace_role': '官禄'},
      );
      expect(zwDesc.$1, '查询星曜');
      expect(zwDesc.$2, '2027流年官禄宫星曜及大限层级');
      final relIntent = RulePruner.extractQueryIntent(
        '明年运势如何？',
        birthYear: 1996,
        referenceYear: 2026,
      );
      expect(relIntent.targetYears, [2027]);

      // 大限区间 (43-52岁) 不误注入 52 岁伪年份; "现时" 自动锚定 referenceYear
      final rangeIntent = RulePruner.extractQueryIntent(
        '在丙辰大限（43-52岁），命主在哪一年出国创业？\nA. 2015\nB. 2017\nC. 2018\nD. 2019',
        birthYear: 1973,
        referenceYear: 2025,
      );
      expect(rangeIntent.targetYears, [2015, 2017, 2018, 2019]);

      final nowIntent = RulePruner.extractQueryIntent(
        '命主现时的婚姻状况如何？',
        birthYear: 1986,
        referenceYear: 2025,
      );
      expect(nowIntent.targetYears, [2025]);

      // 2. 原局成对干支作用 (争合 / 寅申冲+藏干暗战 / 子丑合偏水 / 申子半合 / 子丑半会 / 申寅半刑)
      final pairs = BaziRuleEngine.enumeratePairInteractions(bz.extras);
      final pairKeys = pairs.map((p) => p['pairKey'] as String).toList();
      expect(pairKeys, containsAll(['丙辛争合', '寅申相冲', '子丑相合', '申子半合', '子丑半会', '申寅半刑']));
      final zhengHe = pairs.firstWhere((p) => p['pairKey'] == '丙辛争合');
      expect(zhengHe['trulyTransforms'], false);
      final yinShen = pairs.firstWhere((p) => p['pairKey'] == '寅申相冲');
      final battles = (yinShen['hiddenStemBattles'] as List).cast<String>().join('；');
      expect(battles, contains('申中壬'));
      expect(battles, contains('寅中丙'));
      final ziChou = pairs.firstWhere((p) => p['pairKey'] == '子丑相合');
      expect(ziChou['effect'], contains('偏水'));

      // 3. 格局病药与过旺边界
      final by = BaziRuleEngine.checkPatternAndBingYao(bz.extras);
      expect(by['mainPattern'], contains('金旺用水泄秀'));
      expect(by['purity'], contains('中等清局'));
      expect((by['boundaryConditions'] as List).join('；'), contains('伤官见官'));

      // 4. 己亥大运机制 (偏印制伤 / 亥子丑三会水局 / 寅亥六合 / 申亥相害)
      final dy = BaziRuleEngine.queryDaYunDetail(bz.extras, targetYear: 2027);
      expect(dy['daYunGz'], '己亥');
      expect(dy['verticalMechanism'], contains('偏印制伤官'));
      expect((dy['sanHuiWithNatal'] as List).join('；'), contains('亥子丑三会水局'));
      expect((dy['liuHeWithNatal'] as List).join('；'), contains('寅亥六合'));
      expect((dy['haiWithNatal'] as List).join('；'), contains('申亥相害'));

      // 5. 2027 丁未流年机制 (官杀混杂 / 丁生未中己呼应大运 / 燥土 / 亥未拱木 / 未丑相冲)
      final ln = BaziRuleEngine.queryLiuNianDetail(bz.extras, 2027);
      expect(ln['liuNian'], '丁未');
      expect((ln['stemMechanisms'] as List).join('；'), contains('官杀混杂'));
      expect((ln['stemMechanisms'] as List).join('；'), contains('偏印'));
      expect(ln['zhiNature'], contains('燥土'));
      expect((ln['archHeWithDaYun'] as List).join('；'), contains('木'));
      expect(ln['dayBranchClashNote'], contains('直冲日支丑'));
    });

    test('紫微北派钦天四化(生年/离心/向心)与 2027 流年三代双向叠宫 1:1 对齐', () {
      final zw = ZiWeiEngine().perform(variantKey: 'overall', inputs: {
        'birthdate': '1996-09-01',
        'birthtime': '04:00',
        'gender': '男',
      });
      expect(zw.extras['mingPalace'], '甲午');
      expect(zw.extras['bureau'], '金四局');

      final qt = ZiWeiRuleEngine.computeQinTianMatrix(zw.extras);
      final byPalace = <String, Map<String, dynamic>>{
        for (final row in (qt['palaces'] as List).cast<Map>())
          row['palace'] as String: Map<String, dynamic>.from(row),
      };

      // 夫妻(壬辰): 天机/天梁/右弼; 天机生年权、天梁离心禄、右弼向心科、天机向心忌
      final fq = byPalace['夫妻']!;
      expect(fq['ganZhi'], '壬辰');
      expect(fq['mainStars'], containsAll(['天机', '天梁']));
      expect(fq['luckyStars'], contains('右弼'));
      expect(fq['natalSiHua'], contains('天机生年权'));
      expect(fq['liXinSiHua'], contains('天梁离心禄'));
      expect(fq['xiangXinSiHua'], containsAll(['右弼向心科', '天机向心忌']));

      // 财帛(庚寅): 太阳/巨门; 太阳离心禄
      final cb = byPalace['财帛']!;
      expect(cb['ganZhi'], '庚寅');
      expect(cb['mainStars'], containsAll(['太阳', '巨门']));
      expect(cb['liXinSiHua'], contains('太阳离心禄'));

      // 官禄(戊戌): 左辅向心科
      final gl = byPalace['官禄']!;
      expect(gl['ganZhi'], '戊戌');
      expect(gl['xiangXinSiHua'], contains('左辅向心科'));

      // 田宅(丁酉): 廉贞/破军; 廉贞生年忌
      final tz = byPalace['田宅']!;
      expect(tz['ganZhi'], '丁酉');
      expect(tz['mainStars'], containsAll(['廉贞', '破军']));
      expect(tz['natalSiHua'], contains('廉贞生年忌'));

      // 福德(丙申): 文昌生年科 + 文昌离心科
      final fd = byPalace['福德']!;
      expect(fd['ganZhi'], '丙申');
      expect(fd['natalSiHua'], contains('文昌生年科'));
      expect(fd['liXinSiHua'], contains('文昌离心科'));

      // 2027 双向叠宫 (命宫 / 官禄 / 财帛 / 夫妻)
      final ovMing = ZiWeiRuleEngine.queryYearPalaceOverlay(zw.extras, 2027, '命宫');
      expect((ovMing['forwardLiuNianPalace'] as Map)['natalPalace'], '父母');
      expect((ovMing['linkedLiuNianFuMu'] as Map)['natalPalace'], '福德');
      expect((ovMing['linkedLiuNianFuMu'] as Map)['daXianPalace'], '命宫');
      expect(
        ((ovMing['linkedLiuNianFuMu'] as Map)['outboundFlyingSiHua'] as List).join('；'),
        contains('廉贞化忌'),
      );
      final linkedJi = ovMing['linkedNatalJiPalace'] as Map;
      expect(linkedJi['natalPalace'], '田宅');
      expect(linkedJi['liuNianPalace'], '福德');
      expect(
        (linkedJi['incomingDaXianTriggers'] as List).join('；'),
        allOf(contains('大限夫妻'), contains('廉贞化禄'), contains('破军化权')),
      );

      final ovGuan = ZiWeiRuleEngine.queryYearPalaceOverlay(zw.extras, 2027, '官禄');
      expect((ovGuan['forwardLiuNianPalace'] as Map)['natalPalace'], contains('交友'));
      expect((ovGuan['reverseNatalPalace'] as Map)['liuNianPalace'], '田宅');

      final ovCai = ZiWeiRuleEngine.queryYearPalaceOverlay(zw.extras, 2027, '财帛');
      expect((ovCai['forwardLiuNianPalace'] as Map)['natalPalace'], '子女');
      expect((ovCai['reverseNatalPalace'] as Map)['liuNianPalace'], '疾厄');

      final ovFuQi = ZiWeiRuleEngine.queryYearPalaceOverlay(zw.extras, 2027, '夫妻');
      expect((ovFuQi['forwardLiuNianPalace'] as Map)['natalPalace'], '兄弟');
      expect((ovFuQi['reverseNatalPalace'] as Map)['liuNianPalace'], '子女');

      // 模式 2 蒸馏包同步包含 2027 全部深度信息
      final tri = TianfuEngine().perform(variantKey: 'timing', inputs: {
        'birthdate': '1996-09-01',
        'birthtime': '04:00',
        'gender': '男',
      });
      final bundle = TianfuDistilledBuilder.build(
        result: tri,
        question: '2027年整体运势怎么样？',
      );
      expect(bundle.userPrompt, contains('丙辛争合'));
      expect(bundle.userPrompt, contains('亥子丑三会水局'));
      expect(bundle.userPrompt, contains('官杀混杂'));
      expect(bundle.userPrompt, contains('廉贞生年忌'));
      expect(bundle.userPrompt, contains('流年父母→大限命宫/本命福德'));
    });
  });

  group('八字 / 紫微 / 奇门规则引擎确定性测试', () {
    test('BaziRuleEngine 旺衰、刑冲、目标年与候选年比对', () {
      final res = BaziEngine().perform(variantKey: 'overall', inputs: {
        'birthdate': '1974-04-28',
        'birthtime': '16:40',
        'gender': '男',
      });
      final ra = res.extras['ruleAnalysis'] as Map<String, dynamic>;
      expect(ra['strength'], isNotNull);
      final y1996 = BaziRuleEngine.analyzeTargetYear(res.extras, 1996);
      expect(y1996['liuNian'], '丙子');
      final cmp = BaziRuleEngine.compareCandidateYears(
        res.extras,
        [1999, 2002, 2006],
        '婚姻',
      );
      expect((cmp['rankedYears'] as List).length, 3);
      expect(cmp['topYear'], isIn([1999, 2002, 2006]));
    });

    test('ZiWeiRuleEngine 三方四正、宫干飞化与三代四化叠宫', () {
      final res = ZiWeiEngine().perform(variantKey: 'overall', inputs: {
        'birthdate': '1974-04-28',
        'birthtime': '16:40',
        'gender': '男',
      });
      final sf = ZiWeiRuleEngine.getSanFangSiZheng(res.extras, '命宫');
      expect(sf['focusPalace'], '命宫');
      final fly = ZiWeiRuleEngine.computeFlyingSiHua(res.extras, '夫妻');
      expect((fly['flights'] as List).length, 4);
      final y2008 = ZiWeiRuleEngine.analyzeTargetYear(res.extras, 2008);
      expect(y2008['liuNianGanZhi'], '戊子');
      expect(y2008['liuNianSiHua'], isNotEmpty);
    });

    test('QiMenEngine 时家转盘拆补法阳遁/阴遁排盘与用神查询', () {
      final qm = QiMenEngine();
      // 冬至后阳遁示例
      final rYang = qm.perform(variantKey: 'destiny', inputs: {
        'birthdate': '1990-01-15',
        'birthtime': '10:30',
        'gender': '男',
      });
      expect(rYang.extras['isYangDun'], true);
      expect(rYang.extras['juNumber'], inInclusiveRange(1, 9));
      expect((rYang.extras['palaces'] as List).length, 9);

      // 夏至后阴遁示例
      final rYin = qm.perform(variantKey: 'destiny', inputs: {
        'birthdate': '1990-07-15',
        'birthtime': '14:30',
        'gender': '女',
      });
      expect(rYin.extras['isYangDun'], false);
      expect(rYin.extras['juNumber'], inInclusiveRange(1, 9));

      final ys = QiMenRuleEngine.analyzeYongShen(rYin.extras, '婚姻');
      expect((ys['yongShen'] as List).isNotEmpty, true);
    });
  });

  group('Tianfu 原子工具、规则剪枝、置信度与协议层测试', () {
    test('TianfuToolRegistry 35 个原子工具全量可执行且按流派动态裁剪', () {
      expect(TianfuToolRegistry.allToolNames().length, 35);

      final tri = TianfuEngine().perform(variantKey: 'timing', inputs: {
        'birthdate': '1974-04-28',
        'birthtime': '16:40',
        'gender': '男',
        'question': '此命何年结婚？ A.1999 B.2002 C.2006 D.单身',
      });
      final charts = TianfuDistilledBuilder.extractCharts(tri);
      final reg = TianfuToolRegistry(
        baziExtras: charts.bazi,
        ziweiExtras: charts.ziwei,
        qimenExtras: charts.qimen,
      );

      expect(reg.toolsForScope('bazi').length, 19);
      expect(reg.toolsForScope('ziwei').length, 15);
      expect(reg.toolsForScope('qimen').length, 11);
      expect(TianfuToolRegistry.allProgressiveToolNames().length, 10);

      for (final name in [
        ...TianfuToolRegistry.allToolNames(),
        ...TianfuToolRegistry.allProgressiveToolNames(),
      ]) {
        final args = <String, dynamic>{
          'year': 2006,
          'years': [1999, 2002, 2006],
          'topic': '婚姻',
          'relative': '父亲',
          'palace': '夫妻',
          'palace_role': '命宫',
          'from_palace': '命宫',
          'pair': '寅申相冲',
          'palace_num': 4,
          'palace_a': 1,
          'palace_b': 9,
          'stem': '乙',
        };
        final out = reg.execute(name, args);
        expect(out.containsKey('error'), false, reason: 'tool $name failed: $out');
      }
    });

    test('RulePruner 自动提取选项年份并生成模式 2 蒸馏包', () {
      final tri = TianfuEngine().perform(variantKey: 'timing', inputs: {
        'birthdate': '1974-04-28',
        'birthtime': '16:40',
        'gender': '男',
      });
      final bundle = TianfuDistilledBuilder.build(
        result: tri,
        question: '此命何年结婚？\nA. 1999\nB. 2002\nC. 2006\nD. 到2022年为止单身',
        benchmarkMode: true,
      );
      expect(bundle.featurePack.intent.topic, '婚姻');
      expect(bundle.featurePack.intent.targetYears, containsAll([1999, 2002, 2006]));
      expect(bundle.trace.mode, TianfuInferenceMode.distilled);
      expect(bundle.trace.overallConfidence, inInclusiveRange(0.30, 0.94));
      expect(bundle.userPrompt, contains('1999年'));
      expect(bundle.userPrompt, contains('2006年'));
    });

    test('checkHourBoundaryRisk 检出跨时辰与临近交界风险并压低置信度', () {
      final corr = correctFromInputs(
        year: 1990,
        month: 6,
        day: 15,
        hour: 13,
        minute: 5,
        birthplace: '乌鲁木齐',
      );
      final risk = checkHourBoundaryRisk(
        clockTime: DateTime(1990, 6, 15, 13, 5),
        correction: corr,
        rawPlace: '乌鲁木齐',
      );
      expect(risk.hasRisk, true);
      expect(risk.confidencePenalty, greaterThan(0));

      final c1 = ConfidenceQuantifier.quantifyDistilled(
        hasBazi: true,
        hasZiWei: true,
        hasQiMen: true,
        timeKnown: true,
        genderKnown: true,
        boundaryPenalty: 0.0,
        targetYearsCount: 1,
        prunedRulesCount: 2,
      );
      final c2 = ConfidenceQuantifier.quantifyDistilled(
        hasBazi: true,
        hasZiWei: true,
        hasQiMen: true,
        timeKnown: true,
        genderKnown: true,
        boundaryPenalty: 0.10,
        targetYearsCount: 1,
        prunedRulesCount: 2,
      );
      expect(c2.overallConfidence, lessThan(c1.overallConfidence));
    });

    test('LLMProtocol 支持 tools 请求体与 tool_calls 响应解析及 ChatMessage 序列化', () {
      final cfg = LLMConnectionOptions(
        model: 'deepseek-flash',
        apiKey: 'test-key',
      );
      final body = LLMProtocol.buildRequestBody(
        cfg,
        [
          {'role': 'user', 'content': 'test'},
        ],
        stream: false,
        reasoningEffortOverride: ReasoningEffort.off,
        tools: const [
          {
            'type': 'function',
            'function': {'name': 'bazi_analyze_year', 'parameters': {}},
          },
        ],
        toolChoice: 'auto',
      );
      expect(body['thinking'], {'type': 'disabled'});
      expect(body['tools'], isNotEmpty);
      expect(body['tool_choice'], 'auto');

      final parsed = LLMProtocol.parseCompletionJson({
        'choices': [
          {
            'finish_reason': 'tool_calls',
            'message': {
              'role': 'assistant',
              'content': '',
              'reasoning_content': 'check year',
              'tool_calls': [
                {
                  'id': 'call_1',
                  'type': 'function',
                  'function': {
                    'name': 'bazi_analyze_year',
                    'arguments': '{"year": 2006}',
                  },
                },
              ],
            },
          },
        ],
      });
      expect(parsed.hasToolCalls, true);
      expect(parsed.toolCalls.first.name, 'bazi_analyze_year');
      expect(parsed.toolCalls.first.parsedArguments['year'], 2006);
      expect(parsed.toAssistantMessage()['reasoning_content'], 'check year');

      // ChatMessage tianfuTrace 往返序列化
      const msg = ChatMessage(
        role: 'assistant',
        content: '结论',
        tianfuTrace: {'mode': 'harness', 'overallConfidence': 0.82},
      );
      final rt = ChatMessage.fromJson(msg.toJson());
      expect(rt.tianfuTrace?['mode'], 'harness');
    });
  });

  group('UI 组件冒烟渲染测试', () {
    testWidgets('QiMenChartWidget / TianfuTriChartWidget / TianfuTracePanel 正常渲染',
        (tester) async {
      final tri = TianfuEngine().perform(variantKey: 'overall', inputs: {
        'birthdate': '1990-06-15',
        'birthtime': '14:30',
        'gender': '男',
      });
      final bundle = TianfuDistilledBuilder.build(
        result: tri,
        question: '2026年事业走势如何？',
      );

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                TianfuTriChartWidget(
                  extras: tri.extras,
                  accent: const Color(0xFF7A4E1D),
                ),
                QiMenChartWidget(
                  chart: (tri.extras['qimen'] as Map).cast<String, dynamic>(),
                  accent: const Color(0xFF1F6E66),
                ),
                TianfuTracePanel(
                  trace: bundle.trace,
                  accent: const Color(0xFF7A4E1D),
                  initialExpanded: true,
                ),
              ],
            ),
          ),
        ),
      ));

      expect(find.text('紫微斗数'), findsOneWidget);
      expect(find.text('八字奇门'), findsOneWidget);
      expect(find.text('分析报告'), findsOneWidget);
      expect(find.textContaining('值符：'), findsAtLeastNWidgets(1));
      expect(find.textContaining('置信度'), findsAtLeastNWidgets(1));
    });

    test('紫微 6 颗经典杂曜与大限区间精确对齐 1996-09-01 04:00 男命标例', () {
      final zw = ZiWeiEngine().perform(
        variantKey: 'overall',
        inputs: const {
          'birthdate': '1996-09-01',
          'birthtime': '04:00',
          'gender': '男',
        },
      );
      final palaces = (zw.extras['palaces'] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      Map<String, dynamic> byZhi(String z) =>
          palaces.firstWhere((p) => p['zhi'] == z);

      expect(byZhi('巳')['minorStars'], contains('禄存'));
      expect(byZhi('寅')['minorStars'], contains('天马'));
      expect(byZhi('卯')['minorStars'], containsAll(['红鸾', '天刑']));
      expect(byZhi('酉')['minorStars'], contains('天喜'));
      expect(byZhi('未')['minorStars'], contains('天姚'));

      expect(byZhi('午')['daXianRange'], '4-13');
      expect(byZhi('未')['daXianRange'], '14-23');
      expect(byZhi('申')['daXianRange'], '24-33');
      expect(byZhi('酉')['daXianRange'], '34-43');
    });

    test('实时奇门决策路由、休假用神对照、定数工具与本周逐日应期扫描 (2026-12-21)', () {
      // 1. 路由判定准确区分近期奇门决策 vs 流年 vs 原局 vs benchmark
      final qmIntent = RulePruner.extractQueryIntent(
        '这周想休假，休几天，什么时候休假合适',
        birthYear: 1996,
        referenceYear: 2026,
      );
      expect(qmIntent.isRealtimeQiMenDecision, isTrue);
      expect(qmIntent.targetYears, isEmpty);

      final yrIntent = RulePruner.extractQueryIntent(
        '2027年如何',
        birthYear: 1996,
        referenceYear: 2026,
      );
      expect(yrIntent.isRealtimeQiMenDecision, isFalse);
      expect(yrIntent.targetYears, [2027]);

      final benchIntent = RulePruner.extractQueryIntent(
        '这周想休假，休几天，什么时候休假合适',
        birthYear: 1996,
        referenceYear: 2026,
        benchmarkMode: true,
      );
      expect(benchIntent.isRealtimeQiMenDecision, isFalse);

      // 2. 2026-12-21 14:00 (丙午 庚子 己巳 辛未) 实时奇门排盘 + 决策分析 + 定数 + 本周逐日扫描
      final refDt = DateTime(2026, 12, 21, 14, 0);
      final qmChart = QiMenRuleEngine.buildChart(
        dateTime: refDt,
        gender: '男',
        isDestinyChart: false,
      );
      expect(qmChart['monthCommandLabel'], '子月水旺');
      expect(qmChart['horseBranch'], '巳');
      expect(qmChart['horsePalace'], 4);
      expect(qmChart['hourVoidBranches'], containsAll(['戌', '亥']));

      final full = QiMenRuleEngine.inspectFullChart(qmChart);
      expect(full['overallTone'], contains('平稳'));

      final dec = QiMenRuleEngine.analyzeDecisionPalaces(
        qmChart,
        '这周想休假，休几天，什么时候休假合适',
      );
      expect(dec['useGodName'], '休门');
      expect(dec['selfDayGan'], '己');
      expect((dec['useGodPalace'] as Map)['door'], '休门');
      expect((dec['comparison'] as Map)['relationSummary'], isNotEmpty);

      final qty = QiMenRuleEngine.estimateQuantity(
        qmChart,
        question: '休几天',
      );
      expect((qty['referenceNumbers'] as List), isNotEmpty);

      final timing = QiMenRuleEngine.estimateTimingAndScanWindow(
        qmChart,
        referenceTime: refDt,
        question: '这周想休假，休几天，什么时候休假合适',
      );
      final daily = (timing['dailyScan'] as List).cast<Map>();
      expect(daily.length, 7); // 周一 12-21 至 周日 12-27
      final hits = (timing['hitDays'] as List).cast<Map>();
      // 12-26 甲戌日应命中时空/日空填实 (戌空)
      expect(
        hits.any((h) =>
            h['date'] == '2026-12-26' &&
            (h['triggers'] as List).any((t) => t.toString().contains('填实'))),
        isTrue,
      );
    });

    test('三轮动态命盘累积合并 (原局 → 2027 丁未/己亥 → 实时奇门) 与结构化报告解析', () {
      final res = TianfuEngine().perform(
        variantKey: 'overall',
        inputs: const {
          'birthdate': '1996-09-01',
          'birthtime': '04:00',
          'gender': '男',
        },
      );
      final charts = TianfuDistilledBuilder.extractCharts(res);

      // Turn 1: 原局
      final s1 = TianfuDistilledBuilder.buildLiveChartState(
        baziExtras: charts.bazi,
        ziweiExtras: charts.ziwei,
      );
      expect(s1.activeYear, isNull);
      expect(s1.activeLiuNianGz, isNull);
      expect(s1.badgeLabel, '原局');

      // Turn 2: 2027 流年
      final s2 = s1.mergeWith(TianfuDistilledBuilder.buildLiveChartState(
        baziExtras: charts.bazi,
        ziweiExtras: charts.ziwei,
        activeYear: 2027,
      ));
      expect(s2.activeYear, 2027);
      expect(s2.activeLiuNianGz, '丁未');
      expect(s2.activeLiuNianShiShen, '七杀');
      expect(s2.activeDaYunGz, '己亥');
      expect(s2.activeDaYunShiShen, '偏印');
      expect(s2.activeZiWeiLiuNianZhi, '未');

      // Turn 3: 实时奇门 (应保留 Turn 2 的丁未/己亥列，同时挂上实时奇门盘)
      final liveQm = QiMenRuleEngine.buildChart(
        dateTime: DateTime(2026, 12, 21, 14, 0),
        gender: '男',
        isDestinyChart: false,
      );
      final dec = QiMenRuleEngine.analyzeDecisionPalaces(liveQm, '这周想休假');
      final s3 = s2.mergeWith(TianfuDistilledBuilder.buildLiveChartState(
        baziExtras: charts.bazi,
        ziweiExtras: charts.ziwei,
        liveQiMenChart: liveQm,
        qimenDecision: dec,
      ));
      expect(s3.activeYear, 2027);
      expect(s3.activeLiuNianGz, '丁未');
      expect(s3.activeDaYunGz, '己亥');
      expect(s3.liveQiMenChart, isNotNull);
      expect(s3.qimenUseGodName, '休门');

      // JSON round-trip
      final restored = TianfuLiveChartState.fromJson(s3.toJson());
      expect(restored.activeLiuNianGz, '丁未');
      expect(restored.activeDaYunGz, '己亥');
      expect(restored.qimenUseGodName, '休门');

      // 结构化报告解析器
      const sampleReport = '''
按八字流年口径，2027年是丁未年，仍在己亥大运里。

主判断
2027年外部要求会明显增加，专业输出会被直接检验。
把握：较高。
盘面依据：丁火七杀透干，官杀并见；紫微流年命宫在本命父母宫。
现实表现：项目交付、考核、合同节点压力上升。
成立条件：2027丁未年内。
分辨迹象：若感到方案反复改、被盯着，则成立。

备选判断
2027年不宜冲动做大决定。
把握：中等。
盘面依据：未丑冲日支，田宅廉贞忌被引动。
现实表现：反复权衡搬家或换方向。

2027年行动方向
事业：守专业、稳身份。
钱财：大额投资谨慎。
''';
      final parsed = TianfuReportParser.parse(
        content: sampleReport,
        turnLabel: '第2轮 · 2027 丁未',
        question: '2027年如何',
      );
      expect(parsed.mainJudgments.length, 1);
      expect(parsed.mainJudgments.first.confidence, '较高');
      expect(parsed.mainJudgments.first.basis, contains('丁火七杀'));
      expect(parsed.altJudgments.length, 1);
      expect(parsed.actionDirections.length, 2);
    });

    testWidgets('三 Tab 动态命盘切换 (紫微钦天 / 八字流年大运+奇门 / 分析报告)', (tester) async {
      final res = TianfuEngine().perform(
        variantKey: 'overall',
        inputs: const {
          'birthdate': '1996-09-01',
          'birthtime': '04:00',
          'gender': '男',
        },
      );
      final charts = TianfuDistilledBuilder.extractCharts(res);
      final liveQm = QiMenRuleEngine.buildChart(
        dateTime: DateTime(2026, 12, 21, 14, 0),
        gender: '男',
        isDestinyChart: false,
      );
      final dec = QiMenRuleEngine.analyzeDecisionPalaces(liveQm, '这周想休假');
      final liveState = TianfuDistilledBuilder.buildLiveChartState(
        baziExtras: charts.bazi,
        ziweiExtras: charts.ziwei,
        activeYear: 2027,
      ).mergeWith(TianfuDistilledBuilder.buildLiveChartState(
        baziExtras: charts.bazi,
        ziweiExtras: charts.ziwei,
        liveQiMenChart: liveQm,
        qimenDecision: dec,
      ));

      final entry = TianfuReportParser.parse(
        content: '主判断\n本周能休，倾向休2天。\n把握：较高。\n盘面依据：休门落兑宫相。\n现实表现：周四周五休最稳。\n行动方向\n周二开口，周四开始休。',
        turnLabel: '第3轮 · 实时奇门',
        question: '这周想休假',
      );

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: TianfuTriChartWidget(
              extras: res.extras,
              accent: const Color(0xFF7A4E1D),
              liveState: liveState,
              reportEntries: [entry],
            ),
          ),
        ),
      ));

      // 默认在「八字奇门」Tab: 动态出现 流年 / 大运 列与实时奇门
      expect(find.text('流年'), findsOneWidget);
      expect(find.text('大运'), findsOneWidget);
      expect(find.text('七杀'), findsAtLeastNWidgets(1));
      expect(find.text('偏印'), findsAtLeastNWidgets(1));
      expect(find.textContaining('实时奇门'), findsAtLeastNWidgets(1));

      // 切到「紫微斗数」Tab: 可见 A/B/C/D 徽标与大限年龄区间
      await tester.tap(find.text('紫微斗数'));
      await tester.pumpAndSettle();
      expect(find.text('4-13'), findsOneWidget);
      expect(find.text('A'), findsOneWidget);
      expect(find.text('D'), findsOneWidget);

      // 切到「分析报告」Tab: 可见主判断卡片与行动方向
      await tester.tap(find.text('分析报告'));
      await tester.pumpAndSettle();
      expect(find.text('主判断'), findsOneWidget);
      expect(find.text('行动方向'), findsOneWidget);
      expect(find.textContaining('本周能休'), findsOneWidget);
    });

    testWidgets('TianfuTracePanel 模块化阶段时间轴 (stages) 序列化与渲染测试', (tester) async {
      const staged = TianfuHarnessTrace(
        mode: TianfuInferenceMode.harness,
        topic: '综合',
        extractedYears: [2027],
        consensusScore: 0.82,
        overallConfidence: 0.85,
        confidenceLevel: '高置信度',
        thinkingSeconds: 42,
        stages: [
          TianfuThinkingStage(
            stageId: 'bazi_dayun',
            stageTitle: '大运底色推演',
            tools: [
              TianfuToolCallRecord(
                agentId: 'bazi',
                toolName: 'bazi_dayun_config',
                arguments: {'year': 2027},
                resultSummary: '己亥大运',
                categoryBadge: '查询大运',
                displayTitle: '己亥大运干支十神配置',
              ),
            ],
            analysis: '2027年落在己亥大运，亥子丑三会水局放大泄秀路线。',
          ),
          TianfuThinkingStage(
            stageId: 'bazi_liunian',
            stageTitle: '流年干支动象推演',
            tools: [
              TianfuToolCallRecord(
                agentId: 'bazi',
                toolName: 'bazi_liunian_config',
                arguments: {'year': 2027},
                resultSummary: '丁未流年',
                categoryBadge: '查询流年',
                displayTitle: '丁未流年干支十神配置',
              ),
            ],
            analysis: '2027丁未年官杀并见，未丑冲日支。',
          ),
          TianfuThinkingStage(
            stageId: 'ziwei_liunian',
            stageTitle: '紫微流年三代叠宫合参',
            tools: [
              TianfuToolCallRecord(
                agentId: 'ziwei',
                toolName: 'ziwei_query_year_overlay',
                arguments: {'year': 2027, 'palace_role': '命宫'},
                resultSummary: '流年命宫落父母宫',
                categoryBadge: '查询星曜',
                displayTitle: '2027流年命宫星曜及大限层级',
              ),
            ],
            analysis: '流年命宫落本命父母宫，田宅廉贞生年忌被引动。',
          ),
        ],
      );

      final roundTrip = TianfuHarnessTrace.fromJson(staged.toJson());
      expect(roundTrip.stages.length, 3);
      expect(roundTrip.totalToolCalls, 3);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: TianfuTracePanel(
              trace: roundTrip,
              accent: const Color(0xFF7A4E1D),
              initialExpanded: true,
            ),
          ),
        ),
      ));

      expect(find.textContaining('思考了 42 秒'), findsOneWidget);
      expect(find.text('己亥大运干支十神配置'), findsOneWidget);
      expect(find.text('2027流年命宫星曜及大限层级'), findsOneWidget);
    });

    test('v2.2.1 观象台品牌命名、零「命主」提示词规范与独立 API Key 配置校验', () {
      expect(TianfuInferenceMode.harness.labelZh, '深度推演');
      expect(TianfuInferenceMode.distilled.labelZh, '快速问答');
      expect(TianfuEngine().nameZh.contains('天府'), isFalse);

      final res = TianfuEngine().perform(variantKey: 'overall', inputs: {
        'birthdate': '1996-09-01',
        'birthtime': '04:00',
        'gender': '男',
      });
      final bundle = TianfuDistilledBuilder.build(
        result: res,
        question: '看看我的八字',
      );
      expect(bundle.systemPrompt, contains('严禁使用「命主」二字'));
      expect(bundle.userPrompt, contains('严禁使用「命主」二字'));

      final emptyCfg = LLMConnectionOptions(
        endpoint: defaultDeepSeekEndpoint,
        model: defaultDeepSeekModel,
        apiKey: '',
      );
      expect(emptyCfg.isReady, isFalse);

      final directCfg = LLMConnectionOptions(
        endpoint: defaultDeepSeekEndpoint,
        model: defaultDeepSeekModel,
        apiKey: 'sk-1234567890abcdef',
      );
      expect(directCfg.isReady, isTrue);
      expect(directCfg.maskedKey, 'sk-1...cdef');
    });

    testWidgets('v2.2.0 观象台主工作台、两档模式与「随手一占」5 种精选工具验收',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      for (final e in <DivinationEngine>[
        TianfuEngine(),
        TarotEngine(),
        LenormandEngine(),
        IChingEngine(),
        PlumBlossomEngine(),
        HoroscopeEngine(),
        BaziEngine(),
        ZiWeiEngine(),
        QiMenEngine(),
        AstrologyEngine(),
        NumerologyEngine(),
        RunesEngine(),
        OghamEngine(),
        GeomancyEngine(),
        MayaTzolkinEngine(),
        BiblioEngine(),
        DreamEngine(),
        YesNoEngine(),
        GenericEngine(),
      ]) {
        DivinationRegistry.register(e);
      }

      // 宽屏模式（平板/桌面端）直接呈现三栏对话+实时命盘工作台，零「命主」/「天府」字样
      tester.view.physicalSize = const Size(1280, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(MaterialApp(
        home: HomeScreen(config: LLMConfig()),
      ));
      await tester.pumpAndSettle();

      expect(find.text('观象台'), findsWidgets);
      expect(find.text('知时、知势、知止'), findsOneWidget);
      expect(find.text('近期决策'), findsOneWidget);
      expect(find.text('命途推演'), findsOneWidget);
      expect(find.text('双人合盘'), findsOneWidget);
      expect(find.text('我的记忆'), findsOneWidget);
      expect(find.text('我的关注'), findsOneWidget);
      expect(find.text('随手一占'), findsWidgets);
      expect(find.text('深度推演'), findsOneWidget);
      expect(find.text('快速问答'), findsOneWidget);
      expect(find.textContaining('天府'), findsNothing);
      expect(find.textContaining('命主'), findsNothing);
      expect(find.textContaining('HomeOS'), findsNothing);

      // 点击右上角展开命盘图标后，右侧悬浮抽屉呈现三页签
      await tester.tap(find.byTooltip('展开命盘'));
      await tester.pumpAndSettle();
      expect(find.text('紫微斗数'), findsOneWidget);
      expect(find.text('八字奇门'), findsOneWidget);
      expect(find.text('分析报告'), findsOneWidget);

      // 进入「随手一占」应精准展示精选 5 种轻占卜，绝不重复八字/紫微/奇门
      await tester.tap(find.text('随手一占').first);
      await tester.pumpAndSettle();

      expect(find.text('5 种'), findsOneWidget);
      expect(find.text('是否占卜'), findsOneWidget);
      expect(find.text('塔罗'), findsOneWidget);
      expect(find.text('周易六爻'), findsOneWidget);
      expect(find.text('梅花易数'), findsOneWidget);
      expect(find.text('解梦'), findsOneWidget);
      expect(find.text('八字'), findsNothing);
      expect(find.text('紫微斗数'), findsNothing);
      expect(find.text('奇门遁甲'), findsNothing);
    });

    test('v1.1.0 真·自主 Function Calling 多轮 ReAct 循环、DeepSeek 思考回传与实时命盘联动',
        () async {
      final res = TianfuEngine().perform(variantKey: 'overall', inputs: {
        'birthdate': '1996-09-01',
        'birthtime': '04:00',
        'gender': '男',
      });

      final capturedBodies = <Map<String, dynamic>>[];
      var callNo = 0;

      http.StreamedResponse sseResp(List<Map<String, dynamic>> chunks) {
        final lines = StringBuffer();
        for (final c in chunks) {
          lines.writeln('data: ${jsonEncode(c)}');
        }
        lines.writeln('data: [DONE]');
        return http.StreamedResponse(
          Stream<List<int>>.value(utf8.encode(lines.toString())),
          200,
          headers: {'content-type': 'text/event-stream'},
        );
      }

      final mockClient = MockClient.streaming((req, bodyStream) async {
        final rawBody = await bodyStream.bytesToString();
        capturedBodies.add(jsonDecode(rawBody) as Map<String, dynamic>);
        callNo++;

        if (callNo == 1) {
          // 第 1 轮：模型自主思考并并发调用大运 + 流年工具
          return sseResp([
            {
              'choices': [
                {'delta': {'reasoning_content': '先查2027年大运与流年干支'}, 'finish_reason': null}
              ]
            },
            {
              'choices': [
                {
                  'delta': {
                    'tool_calls': [
                      {
                        'index': 0,
                        'id': 'call_dy_1',
                        'type': 'function',
                        'function': {'name': 'bazi_query_dayun', 'arguments': '{"ye'}
                      }
                    ]
                  },
                  'finish_reason': null
                }
              ]
            },
            {
              'choices': [
                {
                  'delta': {
                    'tool_calls': [
                      {
                        'index': 0,
                        'function': {'arguments': 'ar":2027}'}
                      },
                      {
                        'index': 1,
                        'id': 'call_ln_2',
                        'type': 'function',
                        'function': {'name': 'bazi_query_liunian', 'arguments': '{"year":2027}'}
                      }
                    ]
                  },
                  'finish_reason': 'tool_calls'
                }
              ]
            },
          ]);
        }

        if (callNo == 2) {
          // 第 2 轮：模型读完八字工具返回后，继续追调紫微叠宫 + 实时奇门起局
          return sseResp([
            {
              'choices': [
                {'delta': {'reasoning_content': '再核查紫微流年官禄并起实时奇门'}, 'finish_reason': null}
              ]
            },
            {
              'choices': [
                {
                  'delta': {
                    'tool_calls': [
                      {
                        'index': 0,
                        'id': 'call_zw_3',
                        'type': 'function',
                        'function': {
                          'name': 'ziwei_query_year_overlay',
                          'arguments': '{"year":2027,"palace_role":"官禄"}'
                        }
                      },
                      {
                        'index': 1,
                        'id': 'call_qm_4',
                        'type': 'function',
                        'function': {
                          'name': 'qimen_cast_live_chart',
                          'arguments': '{"question":"这周休假"}'
                        }
                      }
                    ]
                  },
                  'finish_reason': 'tool_calls'
                }
              ]
            },
          ]);
        }

        // 第 3 轮：证据收齐，直接流式输出最终报告
        return sseResp([
          {
            'choices': [
              {'delta': {'content': '主判断\n2027年为丁未流年。'}, 'finish_reason': 'stop'}
            ]
          },
        ]);
      });

      final cfg = LLMConnectionOptions(
        endpoint: 'https://api.deepseek.com/v1',
        model: 'deepseek-flash',
        apiKey: 'sk-test-mock',
      );

      final contentBuf = StringBuffer();
      TianfuHarnessTrace? lastTrace;
      await for (final ev in TianfuHarnessOrchestrator.runStream(
        config: cfg,
        result: res,
        question: '2027年如何，顺便看这周休假',
        referenceDateTime: DateTime(2026, 12, 21, 14, 0),
        reasoningDepth: 'low',
        httpClient: mockClient,
      )) {
        if (ev.kind == TianfuEventKind.trace && ev.trace != null) {
          lastTrace = ev.trace;
        } else if (ev.kind == TianfuEventKind.chunk &&
            ev.chunk?.type == LLMChunkType.content) {
          contentBuf.write(ev.chunk!.text);
        }
      }

      // 1. 确实发起了 3 轮独立 LLM 请求，且首轮真正传了 24 个 tools schema
      expect(capturedBodies.length, 3);
      final sentTools = (capturedBodies[0]['tools'] as List);
      expect(sentTools.length, 24);

      // 2. 第 2 轮请求必须带回第 1 轮 assistant(reasoning_content + tool_calls) 与 2 条真实 tool JSON
      final r2Msgs = (capturedBodies[1]['messages'] as List).cast<Map>();
      final r2Asst = r2Msgs.firstWhere((m) => m['role'] == 'assistant');
      expect(r2Asst['reasoning_content'], '先查2027年大运与流年干支');
      expect((r2Asst['tool_calls'] as List).length, 2);
      final r2Tools = r2Msgs.where((m) => m['role'] == 'tool').toList();
      expect(r2Tools.length, 2);
      expect(r2Tools[0]['content'].toString(), contains('己亥'));
      expect(r2Tools[1]['content'].toString(), contains('丁未'));

      // 3. 第 3 轮请求累计携带全部 4 条真实 role:"tool" 返回
      final r3Tools = (capturedBodies[2]['messages'] as List)
          .cast<Map>()
          .where((m) => m['role'] == 'tool')
          .toList();
      expect(r3Tools.length, 4);

      // 4. Trace 与实时命盘已由真实工具调用自动更新
      expect(lastTrace, isNotNull);
      expect(lastTrace!.totalToolCalls, 4);
      expect(lastTrace.liveChartState?.activeYear, 2027);
      expect(lastTrace.liveChartState?.activeLiuNianGz, '丁未');
      expect(lastTrace.liveChartState?.activeDaYunGz, '己亥');
      expect(lastTrace.liveChartState?.liveQiMenChart, isNotNull);
      expect(contentBuf.toString(), contains('丁未流年'));
    });

    test('v2.0: 隔离 Multi-Sub-Agent 工具范围、合盘对比与八字刑冲弧线叠加', () {
      final res = TianfuEngine().perform(
        variantKey: 'overall',
        inputs: const {
          'birthdate': '1996-09-01',
          'birthtime': '04:00',
          'gender': '男',
        },
      );
      final charts = TianfuDistilledBuilder.extractCharts(res);
      const partner = PartnerSpec(
        name: '林某',
        birthYearOnly: 1998,
        gender: '女',
        relation: '恋人',
      );
      final reg = TianfuToolRegistry(
        baziExtras: charts.bazi,
        ziweiExtras: charts.ziwei,
        qimenExtras: charts.qimen,
        gender: '男',
        partner: partner,
      );

      // 1. 严格作用域工具隔离
      final baziNames = reg
          .toolsForIsolatedSubAgent('bazi')
          .map((t) => (t['function'] as Map)['name'] as String)
          .toList();
      final ziweiNames = reg
          .toolsForIsolatedSubAgent('ziwei')
          .map((t) => (t['function'] as Map)['name'] as String)
          .toList();
      final qimenNames = reg
          .toolsForIsolatedSubAgent('qimen')
          .map((t) => (t['function'] as Map)['name'] as String)
          .toList();

      expect(baziNames.every((n) => n.startsWith('bazi_')), isTrue);
      expect(baziNames, contains('bazi_compatibility_compare'));
      expect(ziweiNames.every((n) => n.startsWith('ziwei_')), isTrue);
      expect(qimenNames.every((n) => n.startsWith('qimen_')), isTrue);

      // 2. 双人合盘工具（仅出生年模式 & 完整生辰模式）
      final yrCmp = reg.execute('bazi_compatibility_compare', {'relation': '恋人'});
      expect(yrCmp['mode'], 'birth_year_only');
      expect(yrCmp['partnerYearGanZhi'], '戊寅');

      final regFull = TianfuToolRegistry(
        baziExtras: charts.bazi,
        partner: const PartnerSpec(
          name: '陈某',
          birthDate: '1998-05-12',
          birthTime: '10:30',
          gender: '女',
          relation: '配偶',
        ),
      );
      final fullCmp =
          regFull.execute('bazi_compatibility_compare', {'relation': '配偶'});
      expect(fullCmp['mode'], 'full_chart');
      expect(fullCmp['tenGodView'].toString(), isNotEmpty);

      // 3. 八字刑冲合会虚线弧提取
      final clashArcs = TianfuToolRegistry.extractBaziRelationOverlays(
        toolName: 'bazi_pair_effect',
        args: const {'pair': '寅申相冲'},
        baziExtras: charts.bazi,
      );
      expect(clashArcs.length, 1);
      expect(clashArcs.first.row, 'zhi');
      expect(clashArcs.first.label, '冲');
      expect({clashArcs.first.colA, clashArcs.first.colB}, {'month', 'hour'});

      final contestArcs = TianfuToolRegistry.extractBaziRelationOverlays(
        toolName: 'bazi_pair_effect',
        args: const {'pair': '丙辛争合'},
        baziExtras: charts.bazi,
      );
      expect(contestArcs.length, 2);
      expect(contestArcs.every((a) => a.row == 'gan' && a.label == '合'), isTrue);

      final lnArcs = TianfuToolRegistry.extractBaziRelationOverlays(
        toolName: 'bazi_query_liunian',
        args: const {'year': 2027},
        baziExtras: charts.bazi,
        daYunGz: '己亥',
        liuNianGz: '丁未',
      );
      expect(lnArcs.any((a) => a.colA == 'liunian' && a.colB == 'day' && a.label == '冲'), isTrue);

      final dyArcs = TianfuToolRegistry.extractBaziRelationOverlays(
        toolName: 'bazi_query_dayun',
        args: const {'year': 2027},
        baziExtras: charts.bazi,
        daYunGz: '己亥',
        liuNianGz: '丁未',
      );
      expect(dyArcs.any((a) => a.colA == 'dayun' && a.colB == 'hour' && a.label == '合'), isTrue);
    });

    test('v2.0: Pro Medium 三波次隔离 Sub-Agent + 步进快照 + 追问标记剥离', () async {
      final res = TianfuEngine().perform(
        variantKey: 'overall',
        inputs: const {
          'birthdate': '1996-09-01',
          'birthtime': '04:00',
          'gender': '男',
        },
      );

      final capturedBodies = <Map<String, dynamic>>[];
      var callNo = 0;

      http.StreamedResponse sseResp(List<Map<String, dynamic>> chunks) {
        final lines = StringBuffer();
        for (final c in chunks) {
          lines.writeln('data: ${jsonEncode(c)}');
        }
        lines.writeln('data: [DONE]');
        return http.StreamedResponse(
          Stream<List<int>>.value(utf8.encode(lines.toString())),
          200,
          headers: {'content-type': 'text/event-stream'},
        );
      }

      final mockClient = MockClient.streaming((req, bodyStream) async {
        final body = jsonDecode(await bodyStream.bytesToString()) as Map<String, dynamic>;
        capturedBodies.add(body);
        callNo++;

        if (callNo == 1) {
          // Wave 1 (bazi) Round 1: call bazi_pair_effect(寅申相冲)
          return sseResp([
            {
              'choices': [
                {
                  'delta': {
                    'tool_calls': [
                      {
                        'index': 0,
                        'id': 'b1',
                        'type': 'function',
                        'function': {
                          'name': 'bazi_pair_effect',
                          'arguments': '{"pair":"寅申相冲"}'
                        }
                      }
                    ]
                  },
                  'finish_reason': 'tool_calls'
                }
              ]
            },
          ]);
        }
        if (callNo == 2) {
          // Wave 1 (bazi) Round 2: wave summary
          return sseResp([
            {
              'choices': [
                {'delta': {'content': '八字原局寅申相冲，财根不稳。'}, 'finish_reason': 'stop'}
              ]
            },
          ]);
        }
        if (callNo == 3) {
          // Wave 2 (ziwei) Round 1: query 2027 命宫
          return sseResp([
            {
              'choices': [
                {
                  'delta': {
                    'tool_calls': [
                      {
                        'index': 0,
                        'id': 'z1',
                        'type': 'function',
                        'function': {
                          'name': 'ziwei_query_year_overlay',
                          'arguments': '{"year":2027,"palace_role":"命宫"}'
                        }
                      }
                    ]
                  },
                  'finish_reason': 'tool_calls'
                }
              ]
            },
          ]);
        }
        if (callNo == 4) {
          // Wave 2 (ziwei) Round 2: wave summary
          return sseResp([
            {
              'choices': [
                {'delta': {'content': '紫微2027流年命宫叠父母宫。'}, 'finish_reason': 'stop'}
              ]
            },
          ]);
        }
        // Wave 3 (merge): split FOLLOWUPS marker across chunks to verify streaming filter
        return sseResp([
          {
            'choices': [
              {'delta': {'content': '主判断\n2027外部压力上升。\n<!--FOLL'}, 'finish_reason': null}
            ]
          },
          {
            'choices': [
              {'delta': {'content': 'OWUPS:2027哪月最紧|适合换工作吗|看看本周休假-->'}, 'finish_reason': 'stop'}
            ]
          },
        ]);
      });

      final cfg = LLMConnectionOptions(
        endpoint: 'https://api.deepseek.com/v1',
        model: 'deepseek-flash',
        apiKey: 'sk-test-mock',
      );

      final contentBuf = StringBuffer();
      TianfuHarnessTrace? lastTrace;
      await for (final ev in TianfuHarnessOrchestrator.runStream(
        config: cfg,
        result: res,
        question: '2027年如何',
        reasoningDepth: 'medium',
        scenario: TianfuScenario.lifeTracking,
        referenceDateTime: DateTime(2026, 12, 21, 14, 0),
        httpClient: mockClient,
      )) {
        if (ev.kind == TianfuEventKind.trace && ev.trace != null) {
          lastTrace = ev.trace;
        } else if (ev.kind == TianfuEventKind.chunk &&
            ev.chunk?.type == LLMChunkType.content) {
          contentBuf.write(ev.chunk!.text);
        }
      }

      // 校验 Wave 1 只看到 bazi_* 工具，Wave 2 只看到 ziwei_* 工具
      final w1Tools = (capturedBodies[0]['tools'] as List)
          .map((t) => ((t as Map)['function'] as Map)['name'] as String)
          .toList();
      final w2Tools = (capturedBodies[2]['tools'] as List)
          .map((t) => ((t as Map)['function'] as Map)['name'] as String)
          .toList();
      expect(w1Tools.every((n) => n.startsWith('bazi_')), isTrue);
      expect(w2Tools.every((n) => n.startsWith('ziwei_')), isTrue);

      // 校验最终输出剥离了 FOLLOWUPS 标记且解析出 3 条追问
      expect(contentBuf.toString(), contains('2027外部压力上升'));
      expect(contentBuf.toString(), isNot(contains('FOLLOWUPS')));
      expect(lastTrace!.followUpSuggestions, ['2027哪月最紧', '适合换工作吗', '看看本周休假']);

      // 校验生成了 4 帧步进快照: init -> bazi_pair_effect(冲弧线) -> ziwei_query_year_overlay(2027) -> report
      expect(lastTrace.chartSteps.length, 4);
      expect(lastTrace.chartSteps[1].liveState.baziHighlights.first.label, '冲');
      expect(lastTrace.chartSteps[2].liveState.preferredTab, 'ziwei');
      expect(lastTrace.chartSteps[2].liveState.activeYear, 2027);
      expect(lastTrace.chartSteps[3].categoryTag, 'Report');

      // JSON 往返序列化兼容
      final roundTrip = TianfuHarnessTrace.fromJson(lastTrace.toJson());
      expect(roundTrip.chartSteps.length, 4);
      expect(roundTrip.followUpSuggestions.length, 3);
      expect(roundTrip.chartSteps[1].liveState.baziHighlights.first.label, '冲');
    });

    testWidgets('v2.0.1: 390x844 窄屏长档案名暗黑/浅白双主题零溢出零报错', (tester) async {
      final longProfilesJson = jsonEncode([
        {
          'id': 'p_long',
          'name': '非常长的测试命主档案名称用于验证窄屏防溢出',
          'gender': '男',
          'birthDate': '1996-09-01',
          'birthTime': '04:00',
          'createdAt': '2026-12-22T00:00:00.000Z',
        }
      ]);
      for (final mode in [AppThemeMode.dark, AppThemeMode.light]) {
        SharedPreferences.setMockInitialValues({
          'app_theme_mode': mode.index,
          'birth_profiles_v1': longProfilesJson,
          'app_active_profile_id': 'p_long',
        });
        await AppSettings.instance.load();
        await PromptStore.instance.load();

        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final errors = <FlutterErrorDetails>[];
        final prev = FlutterError.onError;
        FlutterError.onError = errors.add;
        try {
          await tester.pumpWidget(DivineApp(initialConfig: LLMConfig()));
          await tester.pumpAndSettle();
        } finally {
          FlutterError.onError = prev;
        }
        expect(errors, isEmpty,
            reason: 'Theme $mode threw FlutterError: ${errors.map((e) => e.exceptionAsString()).join(" | ")}');
        expect(find.text('知时、知势、知止'), findsOneWidget);
      }
    });

    test('v2.2.1: 离线独立版容错 JSON 解析（缺少 drawnAt / positionHint 仍可无损加载）', () {
      final parsed = ReadingRecord.fromJson({
        'id': 'local_sess_1',
        'ts': '2026-12-22T09:30:00',
        'engineId': 'tarot',
        'engineName': '塔罗',
        'question': '本周工作顺利吗',
        'favorite': true,
        'result': {
          'engineId': 'tarot',
          'engineName': '塔罗',
          'variantKey': 'overall',
          'variantName': '三牌阵',
          'items': [
            {'position': '现状', 'name': '太阳', 'detail': '能量积极'}
          ],
          'extras': {'profileId': 'p1'},
        },
        'messages': [
          {'role': 'user', 'content': '本周工作顺利吗'},
          {'role': 'assistant', 'content': '整体顺利推进。'},
        ],
      });
      expect(parsed.id, 'local_sess_1');
      expect(parsed.favorite, isTrue);
      expect(parsed.result.items.first.positionHint, '能量积极');
      expect(parsed.messages.length, 2);
    });

    test('v2.3.0: 流月/流日/终身奇门/紫微双人合盘/自化质变/同组象意/星曜象意工具全链路确定性验证', () {
      final bz = BaziEngine().perform(variantKey: 'overall', inputs: {
        'birthdate': '1996-09-01',
        'birthtime': '04:00',
        'gender': '男',
      });
      final zw = ZiWeiEngine().perform(variantKey: 'overall', inputs: {
        'birthdate': '1996-09-01',
        'birthtime': '04:00',
        'gender': '男',
      });
      final reg = TianfuToolRegistry(
        baziExtras: bz.extras,
        ziweiExtras: zw.extras,
        gender: '男',
        partner: const PartnerSpec(
          name: '测试对象',
          relation: '伴侣',
          gender: '女',
          birthDate: '1997-04-12',
          birthTime: '14:20',
        ),
      );

      final lm = reg.execute('bazi_query_liumonth', {'year': 2027});
      expect((lm['months'] as List).length, 12);

      final ld = reg.execute('bazi_query_liuday', {'date': '2026-12-22', 'days': 3});
      expect((ld['days'] as List).length, 3);

      final bqm = reg.execute('qimen_birth_chart', {});
      expect(bqm['type'], 'lifelong_birth_qimen');
      expect((bqm['dunLabel'] as String).isNotEmpty, isTrue);

      final zm = reg.execute('ziwei_query_month_overlay', {'year': 2027, 'month': 5, 'palace_role': '官禄'});
      expect((zm['fourLayerOverlay'] as Map)['natalPalace'], isNotEmpty);

      final qc = reg.execute('ziwei_quality_change', {});
      expect(qc['qualityChanges'], isA<List>());

      final sg = reg.execute('ziwei_same_group_effect', {});
      expect((sg['summary'] as String), contains('同宫同组'));

      final si = reg.execute('ziwei_get_star_imagery', {'palace_role': '夫妻'});
      expect((si['starDetails'] as List).isNotEmpty, isTrue);

      final syn = reg.execute('ziwei_synastry_compare', {'year': 2027});
      expect(syn['mode'], 'full_double_chart');
      expect((syn['yearSync'] as Map)['year'], 2027);
    });
  });
}
