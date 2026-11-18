import 'package:flutter_test/flutter_test.dart';

import 'package:divine/core/astrology_cities.dart';
import 'package:divine/core/bazi.dart';
import 'package:divine/core/biblio.dart';
import 'package:divine/core/dream.dart';
import 'package:divine/core/geomancy.dart';
import 'package:divine/core/horoscope.dart';
import 'package:divine/core/maya.dart';
import 'package:divine/core/ziwei.dart';
import 'package:divine/core/generic.dart';
import 'package:divine/core/iching.dart';
import 'package:divine/core/lenormand.dart';
import 'package:divine/core/numerology.dart';
import 'package:divine/core/ogham.dart';
import 'package:divine/core/plum.dart';
import 'package:divine/core/runes.dart';
import 'package:divine/core/solar_time.dart';
import 'package:divine/core/tarot.dart';
import 'package:divine/core/yesno.dart';

void main() {
  group('static data integrity', () {
    test('tarot deck has 78 cards', () {
      expect(tarotDeck.length, 78);
    });

    test('elder futhark has 24 runes', () {
      expect(elderFuthark.length, 24);
    });

    test('iching has 64 hexagrams with unique binaries', () {
      expect(hexagrams.length, 64);
      final binaries = hexagrams.map((h) => h.binary).toSet();
      expect(binaries.length, 64);
    });
  });

  group('engines run end-to-end', () {
    test('tarot all spreads', () {
      final e = TarotEngine();
      for (final v in e.variants) {
        final r = e.perform(variantKey: v.key);
        expect(r.items.isNotEmpty, true);
      }
    });

    test('iching coin', () {
      final r = IChingEngine().perform(variantKey: 'coin');
      expect(r.items.length, 6);
      expect(r.extras['originalNumber'], inInclusiveRange(1, 64));
    });

    test('runes all spreads', () {
      final e = RunesEngine();
      for (final v in e.variants) {
        final r = e.perform(variantKey: v.key);
        expect(r.items.isNotEmpty, true);
      }
    });

    test('plum blossom produces valid hexagram + change', () {
      final r = PlumBlossomEngine().perform(variantKey: 'random');
      expect(r.extras['originalNumber'], inInclusiveRange(1, 64));
      expect(r.extras['derivedNumber'], inInclusiveRange(1, 64));
      expect(r.extras['changingYao'], inInclusiveRange(1, 6));
    });

    test('numerology computes life path from valid birthdate', () {
      final r = NumerologyEngine()
          .perform(variantKey: 'life_path', inputs: {'birthdate': '1990-06-15'});
      // 1+9+9+0 + 6 + 1+5 = 31 → 4
      expect(r.extras['lifePath'], 4);
    });

    test('numerology rejects bad input', () {
      expect(
        () => NumerologyEngine().perform(variantKey: 'life_path', inputs: {'birthdate': 'oops'}),
        throwsArgumentError,
      );
    });

    test('lenormand both spreads', () {
      final e = LenormandEngine();
      for (final v in e.variants) {
        final r = e.perform(variantKey: v.key);
        expect(r.items.isNotEmpty, true);
      }
    });

    test('yesno all variants produce a tendency', () {
      final e = YesNoEngine();
      for (final v in e.variants) {
        final r = e.perform(variantKey: v.key);
        expect(r.extras['tendency'], isNotNull);
      }
    });

    test('biblio gives a reference for every variant', () {
      final e = BiblioEngine();
      for (final v in e.variants) {
        final r = e.perform(variantKey: v.key);
        expect(r.extras['reference'], isNotNull);
      }
    });

    test('ogham all spreads', () {
      final e = OghamEngine();
      for (final v in e.variants) {
        final r = e.perform(variantKey: v.key);
        expect(r.items.isNotEmpty, true);
      }
    });

    test('generic engine returns variant info', () {
      final e = GenericEngine();
      for (final v in e.variants) {
        final r = e.perform(variantKey: v.key);
        expect(r.variantName, v.name);
      }
    });

    test('bazi computes four pillars from real lunar calendar', () {
      final e = BaziEngine();
      final r = e.perform(variantKey: 'overall', inputs: {
        'birthdate': '1990-06-15',
        'birthtime': '14:30',
        'gender': '男',
      });
      expect(r.items.length, 4);
      final pillars = r.extras['pillars'] as Map;
      expect((pillars['year'] as String).length, 2);
      expect((pillars['day'] as String).length, 2);
      expect((r.extras['dayMaster'] as String).length, 1);
    });

    test('ziwei produces 12 palaces with 14 main stars', () {
      final e = ZiWeiEngine();
      final r = e.perform(variantKey: 'overall', inputs: {
        'birthdate': '1990-06-15',
        'birthtime': '14:30',
        'gender': '男',
      });
      // 12 palace items
      expect(r.items.length, 12);
      final palaces = (r.extras['palaces'] as List).cast<Map>();
      // 14 main stars total across all palaces
      final allStars = palaces.expand((p) => (p['stars'] as List)).toList();
      expect(allStars.length, 14);
      // Each palace 干支 should be 2 chars
      for (final p in palaces) {
        expect((p['ganZhi'] as String).length, 2);
      }
      // Five-element bureau should be one of the 5
      expect(
        r.extras['bureau'],
        isIn(['水二局', '木三局', '金四局', '土五局', '火六局']),
      );
    });

    test('ziwei requires birth time', () {
      final e = ZiWeiEngine();
      expect(
        () => e.perform(variantKey: 'overall', inputs: {
          'birthdate': '1990-06-15',
        }),
        throwsArgumentError,
      );
    });

    test('bazi handles unknown birth time', () {
      final e = BaziEngine();
      final r = e.perform(variantKey: 'overall', inputs: {
        'birthdate': '1990-06-15',
      });
      final pillars = r.extras['pillars'] as Map;
      expect(pillars['hour'], '');
    });

    test('maya tzolkin produces sign + tone', () {
      final e = MayaTzolkinEngine();
      final r = e.perform(variantKey: 'birth', inputs: {
        'birthdate': '1990-06-15',
      });
      expect(r.items.length, 2);
      expect(r.extras['signIdx'], inInclusiveRange(0, 19));
      expect(r.extras['tone'], inInclusiveRange(1, 13));
    });

    test('geomancy produces full 15-figure chart', () {
      final e = GeomancyEngine();
      final r = e.perform(variantKey: 'standard');
      // 4 母 + 4 女 + 4 侄 + 2 见证 + 1 判官 = 15
      expect(r.items.length, 15);
      expect(r.extras['judge'], isNotNull);
    });

    test('dream engine variants all run', () {
      final e = DreamEngine();
      for (final v in e.variants) {
        final r = e.perform(variantKey: v.key);
        expect(r.variantName, v.name);
      }
    });

    test('zhou classic dream lookup matches symbols', () {
      final e = DreamEngine();
      final r = e.perform(
        variantKey: 'zhou_classic',
        inputs: {'question': '昨晚梦见一条大蛇游过水面, 还有掉牙'},
      );
      // 蛇 + 水 + 牙 三个都应该命中
      expect(r.items.length, greaterThanOrEqualTo(3));
    });

    test('horoscope from birthdate derives correct sign', () {
      final e = HoroscopeEngine();
      final r = e.perform(variantKey: 'today', inputs: {'birthdate': '1990-06-15'});
      expect(r.extras['signZh'], '双子座');
    });

    test('horoscope from sign name works', () {
      final e = HoroscopeEngine();
      final r = e.perform(variantKey: 'today', inputs: {'sign': '巨蟹座'});
      expect(r.extras['signZh'], '巨蟹座');
    });
  });

  group('真太阳时修正', () {
    test('乌鲁木齐 ~87°E 在 UTC+8 (中心 120°E) → 约 -132 分钟', () {
      // 经度: 87.6168, 时区中心 120, 差 -32.38°, × 4 = -129.5 min.
      // 加均时差 (6 月 15 日 EoT ≈ 0 分钟附近), 合计约 -130 min.
      final urumqi = findCity('乌鲁木齐')!;
      final c = correctToSolarTime(DateTime.utc(1993, 6, 15, 12, 0), urumqi);
      expect(c.applied, true);
      expect(c.city, '乌鲁木齐');
      // 经度部分约 -129.5
      expect(c.longitudeMinutes, closeTo(-129.5, 1.0));
      // 总修正容许 ±3 分钟 (EoT 估算误差)
      expect(c.offsetMinutes, closeTo(-130, 3));
    });

    test('杭州 ~120°E 在 UTC+8 (中心 120°E) → 经度部分 ~0, 仅剩 EoT', () {
      final hz = findCity('杭州')!;
      final c = correctToSolarTime(DateTime.utc(1993, 6, 15, 12, 0), hz);
      expect(c.applied, true);
      expect(c.longitudeMinutes, closeTo(0.6, 1.0));
      expect(c.offsetMinutes.abs(), lessThan(5));
    });

    test('马德里 ~-3.7°W 在 UTC+1 (中心 15°E) → 约 -75 分钟', () {
      // 马德里不在城市库, 用坐标格式
      final mad = parseLatLon('40.4168,-3.7038,1.0')!;
      final c = correctToSolarTime(DateTime(1990, 6, 15, 12, 0), mad);
      expect(c.longitudeMinutes, closeTo(-74.8, 1.0));
    });

    test('没填出生地 → 不修正', () {
      final c = correctFromInputs(
        year: 1990, month: 6, day: 15, hour: 14, minute: 30,
        birthplace: '',
      );
      expect(c.applied, false);
      expect(c.offsetMinutes, 0);
      expect(c.corrected, c.original);
    });

    test('出生地是垃圾字符串 → 不修正, note 解释', () {
      final c = correctFromInputs(
        year: 1990, month: 6, day: 15, hour: 14, minute: 30,
        birthplace: '@#%! 火星',
      );
      expect(c.applied, false);
      expect(c.note, contains('未识别'));
    });

    test('修正可跨日: 乌鲁木齐 00:30 → 前一天 22:20 左右', () {
      final urumqi = findCity('乌鲁木齐')!;
      final c = correctToSolarTime(DateTime.utc(1993, 6, 15, 0, 30), urumqi);
      // 1993-06-15 00:30 - 130min = 1993-06-14 22:20
      expect(c.corrected.day, 14);
      expect(c.corrected.hour, 22);
      expect(c.corrected.minute, closeTo(20, 3));
    });

    test('bazi 引擎在填了出生地时把 solarCorrection.applied 标 true', () {
      final r = BaziEngine().perform(variantKey: 'overall', inputs: {
        'birthdate': '1990-06-15',
        'birthtime': '14:30',
        'birthplace': '杭州',
        'gender': '男',
      });
      final sc = r.extras['solarCorrection'] as Map;
      expect(sc['applied'], true);
      expect(sc['city'], '杭州');
    });

    test('bazi 引擎在没填出生地时不修正', () {
      final r = BaziEngine().perform(variantKey: 'overall', inputs: {
        'birthdate': '1990-06-15',
        'birthtime': '14:30',
        'gender': '男',
      });
      final sc = r.extras['solarCorrection'] as Map;
      expect(sc['applied'], false);
      expect(sc['offsetMinutes'], 0);
    });
  });
}
