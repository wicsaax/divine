import 'dart:convert';

import 'package:sembast/sembast.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/divination.dart';
import 'history_database_io.dart'
    if (dart.library.js_interop) 'history_database_web.dart';

const legacyHistoryKey = 'divine_history_v1';
const _dailyTarotPrefix = 'daily-tarot:';

class ChatMessage {
  final String role; // 'user' | 'assistant' | 'system'
  final String content;

  /// 推理模型 (R1 等) 的思考链, 与 content 分开存. 仅 assistant 消息使用.
  final String reasoning;

  /// 这条消息是否被打断 (流式中途断网/后台被杀等).
  /// true 时 UI 渲染"继续"按钮.
  final bool interrupted;

  const ChatMessage({
    required this.role,
    required this.content,
    this.reasoning = '',
    this.interrupted = false,
  });

  Map<String, dynamic> toJson() => {
        'role': role,
        'content': content,
        if (reasoning.isNotEmpty) 'reasoning': reasoning,
        if (interrupted) 'interrupted': true,
      };

  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(
        role: j['role'] as String,
        content: j['content'] as String,
        reasoning: (j['reasoning'] as String?) ?? '',
        interrupted: (j['interrupted'] as bool?) ?? false,
      );
}

class ReadingRecord {
  final String id;
  final DateTime ts;
  final String engineId;
  final String engineName;
  final String question;
  final DivinationResult result;
  final List<ChatMessage> messages;
  final List<String> tags;
  final String journalNote;

  bool get isDailyTarot => id.startsWith(_dailyTarotPrefix);

  ReadingRecord({
    String? id,
    DateTime? ts,
    required this.engineId,
    required this.engineName,
    required this.question,
    required this.result,
    required this.messages,
    this.tags = const [],
    this.journalNote = '',
  })  : ts = ts ?? DateTime.now(),
        id = id ?? DateTime.now().microsecondsSinceEpoch.toString();

  ReadingRecord copyWith({
    List<String>? tags,
    List<ChatMessage>? messages,
    String? journalNote,
  }) =>
      ReadingRecord(
        id: id,
        ts: ts,
        engineId: engineId,
        engineName: engineName,
        question: question,
        result: result,
        messages: messages ?? this.messages,
        tags: tags ?? this.tags,
        journalNote: journalNote ?? this.journalNote,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'ts': ts.toIso8601String(),
        'engineId': engineId,
        'engineName': engineName,
        'question': question,
        'result': result.toJson(),
        'messages': messages.map((m) => m.toJson()).toList(),
        if (tags.isNotEmpty) 'tags': tags,
        if (journalNote.isNotEmpty) 'journalNote': journalNote,
      };

  factory ReadingRecord.fromJson(Map<String, dynamic> j) => ReadingRecord(
        id: (j['id'] as String?) ?? (j['ts'] as String), // 老数据用 ts 当 id
        ts: DateTime.parse(j['ts'] as String),
        engineId: j['engineId'] as String,
        engineName: j['engineName'] as String,
        question: j['question'] as String,
        result: DivinationResult.fromJson(j['result'] as Map<String, dynamic>),
        messages: (j['messages'] as List)
            .map((m) => ChatMessage.fromJson(m as Map<String, dynamic>))
            .toList(),
        tags: ((j['tags'] as List?) ?? const []).cast<String>(),
        journalNote: (j['journalNote'] as String?) ?? '',
      );
}

class HistoryStore {
  HistoryStore(this._open);

  static final instance = HistoryStore(openHistoryDatabase);
  static final _records = stringMapStoreFactory.store('readings');
  static final _migration = StoreRef<String, bool>('migrations').record('v1');

  final Future<Database> Function() _open;
  Future<Database>? _pendingDatabase;

  Future<Database> get _database => _pendingDatabase ??= _openAndMigrate();

  Future<Database> _openAndMigrate() async {
    Database? database;
    try {
      final prefs = await SharedPreferences.getInstance();
      database = await _open();
      await database.transaction((txn) async {
        if (await _migration.get(txn) == true) return;
        await _insertMissing(
            txn, _recoverLegacyRecords(prefs.get(legacyHistoryKey)));
        await _migration.put(txn, true);
      });
      return database;
    } catch (_) {
      await database?.close();
      _pendingDatabase = null;
      rethrow;
    }
  }

  Future<List<ReadingRecord>> loadAll() async {
    final records = await _records.find(await _database);
    return records
        .map((record) => ReadingRecord.fromJson(record.value))
        .toList()
      ..sort((a, b) => a.ts.compareTo(b.ts));
  }

  Future<ReadingRecord> drawDailyTarot(
    DateTime day,
    Future<DivinationResult> Function() draw,
  ) async {
    final db = await _database;
    final record = _records.record(_dailyTarotId(day));
    return db.transaction((txn) async {
      final existing = await record.get(txn);
      if (existing != null) return ReadingRecord.fromJson(existing);
      final result = await draw();
      final reading = ReadingRecord(
        id: record.key,
        ts: day,
        engineId: result.engineId,
        engineName: result.engineName,
        question: '',
        result: result,
        messages: const [],
      );
      await record.put(txn, reading.toJson());
      return reading;
    });
  }

  String _dailyTarotId(DateTime day) =>
      '$_dailyTarotPrefix${day.toLocal().toIso8601String().split('T').first}';

  Future<void> append(ReadingRecord record) async {
    await _records.record(record.id).put(await _database, record.toJson());
  }

  Future<int> merge(List<ReadingRecord> readings) async {
    final db = await _database;
    return db.transaction((txn) => _insertMissing(txn, readings));
  }

  Future<int> _insertMissing(
    Transaction txn,
    Iterable<ReadingRecord> readings,
  ) async {
    var inserted = 0;
    for (final reading in readings) {
      final record = _records.record(reading.id);
      if (await record.get(txn) == null) {
        await record.put(txn, reading.toJson());
        inserted++;
      }
    }
    return inserted;
  }

  Future<void> deleteById(String id) async {
    await _records.record(id).delete(await _database);
  }

  Future<void> clear() async {
    await _records.delete(await _database);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(legacyHistoryKey);
  }
}

List<ReadingRecord> decodeReadingRecords(Object? data) {
  if (data is! List) throw const FormatException('Invalid reading list');
  return data.map(_decodeReadingRecord).toList();
}

ReadingRecord _decodeReadingRecord(Object? data) {
  final record = ReadingRecord.fromJson(Map<String, dynamic>.from(data as Map));
  if (record.id.isEmpty || record.engineId != record.result.engineId) {
    throw const FormatException('Invalid reading record');
  }
  // Check the list elements before starting the database write.
  jsonEncode(record.toJson());
  return record;
}

Iterable<ReadingRecord> _recoverLegacyRecords(Object? raw) sync* {
  if (raw is! String || raw.isEmpty) return;
  final Object? data;
  try {
    data = jsonDecode(raw);
  } on FormatException {
    return;
  }
  if (data is! List) return;
  // Keep the original preference so malformed entries remain recoverable.
  for (final row in data) {
    try {
      yield _decodeReadingRecord(row);
    } on FormatException {
      continue;
    } on TypeError {
      continue;
    }
  }
}
