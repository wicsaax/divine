import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:divine/core/astrology_cities.dart';
import 'package:divine/core/bazi.dart';
import 'package:divine/core/solar_time.dart';
import 'package:divine/core/tarot.dart';
import 'package:divine/llm/client.dart';
import 'package:divine/llm/config.dart';
import 'package:divine/storage/backup.dart';
import 'package:divine/storage/history.dart';
import 'package:divine/storage/profile.dart';

final _tarot = TarotEngine();

ReadingRecord _reading(String id, {String note = ''}) => ReadingRecord(
      id: id,
      result: _tarot.perform(variantKey: 'single'),
      engineId: 'tarot',
      engineName: _tarot.nameZh,
      question: '',
      messages: const [],
      journalNote: note,
    );

String _streamEvent(Object event) => 'data: ${jsonEncode(event)}\n\n';

Stream<LLMChunk> _mockStream(List<String> frames) => http.runWithClient(
      () {
        final controller = StreamController<LLMChunk>();
        final sub =
            LLMClient.streamChat(LLMConfig(apiKey: 'test-value'), const [])
                .listen(controller.add,
                    onError: controller.addError, onDone: controller.close);
        controller.onCancel = sub.cancel;
        return controller.stream;
      },
      () => MockClient.streaming((request, bodyStream) async {
        return http.StreamedResponse(
          Stream.fromIterable(frames.map(utf8.encode)),
          200,
          request: request,
        );
      }),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('daily tarot and history', () {
    late Database database;
    late HistoryStore history;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      database =
          await newDatabaseFactoryMemory().openDatabase('test_history.db');
      history = HistoryStore(() async => database);
    });

    tearDown(() => database.close());

    test('migrates legacy rows once and retains more than 100 readings',
        () async {
      final legacy = _reading('legacy');
      final data = legacy.toJson()..remove('id');
      SharedPreferences.setMockInitialValues({
        legacyHistoryKey: jsonEncode([data]),
      });
      final migratedId = legacy.ts.toIso8601String();
      expect((await history.loadAll()).single.id, migratedId);
      await history
          .merge(List.generate(105, (index) => _reading('row-$index')));
      expect(await history.loadAll(), hasLength(106));
      await history.deleteById(migratedId);
      final reopened = HistoryStore(() async => database);
      expect(await reopened.loadAll(), hasLength(105));
    });

    test('one daily draw survives a second access and keeps its journal',
        () async {
      var draws = 0;
      final day = DateTime(2026, 11, 18, 10);
      Future<ReadingRecord> draw(DateTime date) =>
          history.drawDailyTarot(date, () async {
            draws++;
            return _tarot.perform(variantKey: 'single');
          });

      final first = await Future.wait(
          [draw(day), draw(day.add(const Duration(hours: 2)))]);
      expect(draws, 1);
      expect(first.first.id, first.last.id);
      expect(first.first.result.toJson(), first.last.result.toJson());
      await history.append(first.first.copyWith(journalNote: '复盘一下'));
      expect((await draw(day)).journalNote, '复盘一下');
      expect(draws, 1);
      final tomorrow = await draw(day.add(const Duration(days: 1)));
      expect(tomorrow.id, isNot(first.first.id));
      expect(await history.loadAll(), hasLength(2));
    });

    test('a malformed legacy row leaves the other rows usable', () async {
      final legacy = jsonEncode([
        _reading('valid').toJson(),
        {'id': 'bad'}
      ]);
      SharedPreferences.setMockInitialValues({legacyHistoryKey: legacy});
      expect((await history.loadAll()).single.id, 'valid');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(legacyHistoryKey), legacy);
    });

    test('merges 0.5 backups and keeps existing history, profiles and settings',
        () async {
      await history.append(_reading('same', note: 'existing'));
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('app_locale', 'zh');
      await ProfileStore.save(BirthProfile(id: 'same', name: 'existing'));

      final backup = Backup.decode(jsonEncode({
        'version': '0.5',
        'data': {
          legacyHistoryKey: jsonEncode([
            _reading('same', note: 'incoming').toJson(),
            _reading('new', note: 'imported').toJson(),
          ]),
          'birth_profiles_v1': jsonEncode([
            BirthProfile(id: 'same', name: 'incoming').toJson(),
            BirthProfile(id: 'new', name: 'added').toJson(),
          ]),
          'app_locale': 'en',
          'llm_api_key': 'excluded',
        },
      }));
      expect(await backup.mergeInto(history), 1);
      expect(await backup.mergeInto(history), 0);
      expect(prefs.getString('app_locale'), 'zh');
      expect(prefs.containsKey('llm_api_key'), isFalse);
      expect((await ProfileStore.loadAll()).map((p) => p.name),
          ['existing', 'added']);

      final exported = Backup.decode(await Backup.export(history));
      expect({
        for (final row in exported.readings) row.id: row.journalNote
      }, {
        'same': 'existing',
        'new': 'imported',
      });
    });

    test('empty or failed imports preserve pre-existing data', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('app_locale', 'zh');
      await ProfileStore.save(BirthProfile(id: 'existing', name: 'local'));
      await history.append(_reading('existing'));

      expect(
          await Backup.decode('{"version":1,"data":{},"history":[]}')
              .mergeInto(history),
          0);
      expect(() => Backup.decode('{"version":1,"data":{},"history":[{}]}'),
          throwsA(anything));
      final backup = Backup.decode(jsonEncode({
        'version': 1,
        'data': {
          'app_locale': 'en',
          'app_save_history': false,
          'birth_profiles_v1':
              jsonEncode([BirthProfile(id: 'new', name: 'new').toJson()]),
        },
        'history': [_reading('new').toJson()],
      }));
      final failing =
          HistoryStore(() async => throw StateError('disk failure'));
      await expectLater(backup.mergeInto(failing), throwsStateError);
      expect(prefs.getString('app_locale'), 'zh');
      expect(prefs.containsKey('app_save_history'), isFalse);
      expect((await ProfileStore.loadAll()).single.id, 'existing');
      expect((await history.loadAll()).single.id, 'existing');
    });
  });

  group('historical birth times', () {
    test('New York offsets are based on the entered birth date', () {
      final ny = findCity('New York')!;
      final winter = DateTime.utc(2000, 1, 15, 12);
      final summer = DateTime.utc(2000, 7, 15, 12);
      expect(
          winter.subtract(ny.offsetAt(winter)), DateTime.utc(2000, 1, 15, 17));
      expect(
          summer.subtract(ny.offsetAt(summer)), DateTime.utc(2000, 7, 15, 16));
      expect(correctToSolarTime(summer, ny).note, contains('UTC-04:00'));
    });

    test('clock changes are explicit and fixed offsets resolve ambiguous times',
        () {
      final ny = findCity('New York')!;
      expect(() => ny.offsetAt(DateTime.utc(2024, 3, 10, 2, 30)),
          throwsArgumentError);
      final repeated = DateTime.utc(2024, 11, 3, 1, 30);
      expect(() => ny.offsetAt(repeated), throwsArgumentError);
      final first = parseLatLon('40.71,-74.01,-4')!;
      expect(repeated.subtract(first.offsetAt(repeated)),
          DateTime.utc(2024, 11, 3, 5, 30));
      expect(
          parseLatLon('40.71,-74.01,America/New_York')!.timeZone, ny.timeZone);
    });

    test('BaZi handles historical daylight saving in China and validates dates',
        () {
      final bazi = BaziEngine();
      final result = bazi.perform(variantKey: 'overall', inputs: {
        'birthdate': '1990-06-15',
        'birthtime': '12:00',
        'birthplace': '上海',
      });
      expect(result.extras['solarCorrection']['note'], contains('UTC+09:00'));
      expect(
          () => bazi.perform(variantKey: 'overall', inputs: {
                'birthdate': '2000-02-30',
                'birthtime': '12:00',
              }),
          throwsArgumentError);
    });
  });

  group('AI stream termination', () {
    final firstChunk = _streamEvent({
      'choices': [
        {
          'delta': {'content': 'partial'}
        }
      ],
    });

    test(
        'EOF without a terminal signal preserves partial content and emits an error',
        () async {
      await expectLater(
          _mockStream([firstChunk]).map((chunk) => chunk.text),
          emitsInOrder(
              ['partial', emitsError(isA<LLMException>()), emitsDone]));
    });

    test('a stop reason completes a stream that omits the optional DONE event',
        () async {
      final terminal = _streamEvent({
        'choices': [
          {'finish_reason': 'stop', 'delta': {}}
        ],
      });
      await expectLater(
          _mockStream([firstChunk, terminal]).map((chunk) => chunk.text),
          emitsInOrder(['partial', emitsDone]));
    });

    test('length limits remain resumable even when DONE arrives', () async {
      final terminal = _streamEvent({
        'choices': [
          {'finish_reason': 'length'}
        ],
      });
      await expectLater(
          _mockStream([firstChunk, terminal, 'data: [DONE]\n\n'])
              .map((chunk) => chunk.text),
          emitsInOrder(
              ['partial', emitsError(isA<LLMException>()), emitsDone]));
    });
  });
}
