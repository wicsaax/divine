// 纯 Dart MingLi-Bench 实测跑分器 (复用 package:divine 同一套排盘/剪枝/多智能体代码).
//
// 用法示例:
//   dart run tool/mingli_bench_runner.dart --mode all --year 2025 --concurrency 4
//   dart run tool/mingli_bench_runner.dart --mode distilled --year 2025 --limit 20
//   dart run tool/mingli_bench_runner.dart --mode harness --year 2025 --limit 20
//
// 环境变量 (绝不硬编码或打印密钥):
//   DEEPSEEK_API_KEY 或 OPENAI_API_KEY (必填)
//   LLM_BASE_URL (默认 https://api.deepseek.com/v1)
//   LLM_MODEL    (默认 deepseek-flash)

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:divine/core/tianfu_engine.dart';
import 'package:divine/llm/protocol.dart';
import 'package:divine/tianfu/distilled_prompt.dart';
import 'package:divine/tianfu/harness_orchestrator.dart';
import 'package:divine/tianfu/models.dart';

class _BenchArgs {
  String mode = 'all'; // vanilla | distilled | harness | waves | all
  int? year;
  int? limit;
  int concurrency = 4;
  int rounds = 1; // 1 = 单轮; 3/5 = 官方 Majority Vote
  bool shuffleOptions = false;
  String dataPath = 'benchmark/mingli_bench/data.json';
  String fortunePath = 'benchmark/mingli_bench/fortune_api_results.json';
  String outDir = 'benchmark/results';
  String effort = 'auto'; // off | low | high | auto
}

_BenchArgs _parseArgs(List<String> args) {
  final a = _BenchArgs();
  for (var i = 0; i < args.length; i++) {
    String? next() => i + 1 < args.length ? args[++i] : null;
    switch (args[i]) {
      case '--mode':
        a.mode = next() ?? 'all';
      case '--year':
        a.year = int.tryParse(next() ?? '');
      case '--limit':
        a.limit = int.tryParse(next() ?? '');
      case '--concurrency':
        a.concurrency = (int.tryParse(next() ?? '') ?? 4).clamp(1, 16);
      case '--rounds':
        a.rounds = (int.tryParse(next() ?? '') ?? 1).clamp(1, 7);
      case '--shuffle-options':
        a.shuffleOptions = true;
      case '--data':
        a.dataPath = next() ?? a.dataPath;
      case '--fortune':
        a.fortunePath = next() ?? a.fortunePath;
      case '--out':
        a.outDir = next() ?? a.outDir;
      case '--effort':
        a.effort = next() ?? a.effort;
    }
  }
  return a;
}

int _inferBenchmarkYear(Map<String, dynamic> q) {
  final by = q['benchmark_year'];
  if (by is int) return by;
  final qn = (q['question_number'] as int?) ?? 1;
  return 2022 + ((qn - 1) ~/ 40);
}

/// 严格从回复末尾逆向提取 A/B/C/D, 避免误抓分析排除过程里的字母.
String? extractChoiceAnswer(String raw) {
  final cleaned = raw
      .trim()
      .replaceAll(RegExp(r'[\*_`]+'), '')
      .replaceAll(RegExp(r'["“”‘’「」『』（）\(\)\[\]【】<>《》]'), '');
  if (cleaned.isEmpty) return null;

  final patterns = [
    RegExp(r'最终答案[为是：:\s]*([A-Da-d])'),
    RegExp(r'正确答案[为是：:\s]*([A-Da-d])'),
    RegExp(r'答案[为是：:\s]*([A-Da-d])'),
    RegExp(r'选择[：:\s]*([A-Da-d])'),
    RegExp(r'选[：:\s]*([A-Da-d])'),
  ];
  for (final re in patterns) {
    final matches = re.allMatches(cleaned).toList();
    if (matches.isNotEmpty) {
      return matches.last.group(1)!.toUpperCase();
    }
  }

  // 回退: 检查最后三行中独立出现的单字母选项
  final lines = cleaned.split('\n').reversed.take(4);
  for (final line in lines) {
    final m = RegExp(r'(?:^|\s)([A-Da-d])(?:\.|、|\s|$)').firstMatch(line.trim());
    if (m != null) return m.group(1)!.toUpperCase();
  }
  return null;
}

String _formatOptions(List<Map<String, dynamic>> options) {
  final buf = StringBuffer();
  for (final o in options) {
    buf.writeln('${o["letter"]}. ${o["text"]}');
  }
  return buf.toString().trimRight();
}

/// 严格复现 MingLi-Bench 官方 `--cot --astro` 基线提示词.
String _buildVanillaPrompt(
  Map<String, dynamic> q,
  Map<String, dynamic>? fortuneCase,
) {
  final bi = (q['birth_info'] as Map).cast<String, dynamic>();
  final buf = StringBuffer();
  buf.writeln('以下是一道关于中国传统命理的题目。');
  buf.writeln();
  buf.writeln('命主信息：');
  buf.writeln(bi['raw'] ?? bi.toString());
  buf.writeln(
    '结合中国传统命理学（包括但不限于四柱八字、紫微斗数等），请先分析推理过程，然后给出答案。'
    '最后用\'答案：X\'的格式给出你的选择（X为A、B、C或D）。',
  );

  final chart = ((fortuneCase?['api_response'] as Map?)?['data'] as Map?)?['data']
      as Map<String, dynamic>?;
  if (chart != null) {
    buf.writeln();
    buf.writeln('八字命盘信息：');
    buf.writeln('八字：${chart["chineseDate"] ?? "未知"}');
    buf.writeln('时辰：${chart["time"] ?? "未知"}');
    buf.writeln('五行局：${chart["fiveElementsClass"] ?? "未知"}');
    buf.writeln('生肖：${chart["zodiac"] ?? "未知"}');
    buf.writeln();
    buf.writeln('紫微命盘信息：');
    buf.writeln('十二宫位星曜分布：');
    const order = [
      '命宫', '兄弟', '夫妻', '子女', '财帛', '疾厄',
      '迁移', '仆役', '官禄', '田宅', '福德', '父母',
    ];
    final byName = <String, String>{};
    for (final p in ((chart['palaces'] as List?) ?? const []).cast<Map>()) {
      final name = p['name'] as String?;
      if (name == null) continue;
      final stars = [
        ...((p['majorStars'] as List?) ?? const [])
            .map((s) => (s as Map)['name']?.toString() ?? ''),
        ...((p['minorStars'] as List?) ?? const [])
            .map((s) => (s as Map)['name']?.toString() ?? ''),
      ].where((s) => s.isNotEmpty).toList();
      if (stars.isNotEmpty) byName[name] = stars.join(' ');
    }
    for (final p in order) {
      if (byName.containsKey(p)) buf.writeln('$p：${byName[p]}');
    }
  }

  buf.writeln();
  buf.writeln('问题：${q["question"]}');
  buf.writeln();
  buf.writeln('选项：');
  buf.writeln(_formatOptions((q['options'] as List).cast<Map<String, dynamic>>()));
  return buf.toString();
}

Map<String, String> _birthInfoToInputs(Map<String, dynamic> bi) {
  final y = bi['year'];
  final m = bi['month'];
  final d = bi['day'];
  final h = bi['hour'];
  final min = bi['minute'];
  final dateStr = (y != null && m != null && d != null)
      ? '$y-${m.toString().padLeft(2, "0")}-${d.toString().padLeft(2, "0")}'
      : '';
  final timeStr = (h != null && min != null)
      ? '${h.toString().padLeft(2, "0")}:${min.toString().padLeft(2, "0")}'
      : '';
  return {
    'birthdate': dateStr,
    'birthtime': timeStr,
    // MingLi-Bench 赛题使用钟表标准时排盘 (对齐官方 iztro), 不额外按国名漂移
    'birthplace': '',
    'gender': (bi['gender'] as String?) ?? '',
  };
}

Future<Map<String, dynamic>> _evalOneSingle({
  required String mode,
  required Map<String, dynamic> q,
  required Map<String, dynamic>? fortuneCase,
  required LLMConnectionOptions cfg,
  required double temp,
}) async {
  final sw = Stopwatch()..start();
  final qid = q['id'] as String;
  final caseId = q['case_id']?.toString() ?? 'unknown';
  final cat = (q['category'] as String?) ?? '综合';
  final gold = (q['answer'] as String).trim().toUpperCase();
  final options = (q['options'] as List).cast<Map<String, dynamic>>();
  final fullQuestionText =
      '问题：${q['question']}\n选项：\n${_formatOptions(options)}';

  String responseText = '';
  String? predicted;
  String? error;
  int toolCalls = 0;
  double? confidence;

  final benchYear = _inferBenchmarkYear(q);
  final maxTok = (cfg.model == 'deepseek-flash' || cfg.model == 'deepseek-v4-pro')
      ? 16384
      : 8192;

  try {
    if (mode == 'vanilla') {
      final prompt = _buildVanillaPrompt(q, fortuneCase);
      final resp = await LLMProtocol.completeChat(
        cfg,
        [
          {'role': 'user', 'content': prompt},
        ],
        maxTokensOverride: maxTok,
        temperatureOverride: temp,
        timeout: const Duration(seconds: 180),
      );
      responseText = resp.content;
    } else {
      final inputs = _birthInfoToInputs(
        (q['birth_info'] as Map).cast<String, dynamic>(),
      );
      final triResult = TianfuEngine().perform(
        variantKey: 'timing',
        inputs: {...inputs, 'question': fullQuestionText},
      );

      if (mode == 'distilled') {
        final bundle = TianfuDistilledBuilder.build(
          result: triResult,
          question: fullQuestionText,
          benchmarkMode: true,
          referenceYear: benchYear,
        );
        toolCalls = bundle.trace.totalToolCalls;
        confidence = bundle.trace.overallConfidence;
        final resp = await LLMProtocol.completeChat(
          cfg,
          [
            {'role': 'system', 'content': bundle.systemPrompt},
            {'role': 'user', 'content': bundle.userPrompt},
          ],
          maxTokensOverride: maxTok,
          temperatureOverride: temp,
          timeout: const Duration(seconds: 180),
        );
        responseText = resp.content;
      } else if (mode == 'harness') {
        final res = await TianfuHarnessOrchestrator.runComplete(
          config: cfg,
          result: triResult,
          question: fullQuestionText,
          benchmarkMode: true,
          temperatureOverride: temp,
          referenceYear: benchYear,
        );
        toolCalls = res.trace.totalToolCalls;
        confidence = res.trace.overallConfidence;
        responseText = res.content;
      } else if (mode == 'waves') {
        final buf = StringBuffer();
        TianfuHarnessTrace? lastTrace;
        final waveQ =
            '这是一道传统命理单选题（评测基线年份：$benchYear年）。\n'
            '$fullQuestionText\n\n'
            '请结合工具核查的八字与紫微北派钦天四化/三代叠宫证据逐项排除，并在全文最末尾另起一行严格输出：答案：X（X 为 A/B/C/D 之一）。';
        await for (final ev in TianfuHarnessOrchestrator.runStream(
          config: cfg,
          result: triResult,
          question: waveQ,
          benchmarkMode: true,
          referenceDateTime: DateTime(benchYear, 6, 15, 12, 0),
          reasoningDepth: 'medium',
          scenario: TianfuScenario.lifeTracking,
          proactiveQuestions: false,
        )) {
          if (ev.kind == TianfuEventKind.chunk &&
              ev.chunk!.type == LLMChunkType.content) {
            buf.write(ev.chunk!.text);
          } else if (ev.kind == TianfuEventKind.trace && ev.trace != null) {
            lastTrace = ev.trace;
          }
        }
        toolCalls = lastTrace?.totalToolCalls ?? 0;
        confidence = lastTrace?.overallConfidence;
        responseText = buf.toString();
      }
    }
    predicted = extractChoiceAnswer(responseText);
  } catch (e) {
    error = e.toString();
  }

  sw.stop();
  final correct = predicted != null && predicted == gold;
  return {
    'id': qid,
    'caseId': caseId,
    'category': cat,
    'year': _inferBenchmarkYear(q),
    'gold': gold,
    'predicted': predicted,
    'correct': correct,
    'durationMs': sw.elapsedMilliseconds,
    'toolCalls': toolCalls,
    if (confidence != null) 'confidence': confidence,
    if (error != null) 'error': error,
    'responseTail': responseText.length > 300
        ? responseText.substring(responseText.length - 300)
        : responseText,
  };
}

Future<Map<String, dynamic>> _evalOne({
  required String mode,
  required Map<String, dynamic> q,
  required Map<String, dynamic>? fortuneCase,
  required LLMConnectionOptions cfg,
  required int rounds,
}) async {
  if (rounds <= 1) {
    return _evalOneSingle(
      mode: mode,
      q: q,
      fortuneCase: fortuneCase,
      cfg: cfg,
      temp: 0.0,
    );
  }
  final voteTemp = cfg.reasoningEffort == ReasoningEffort.off ? 0.35 : 0.0;
  final runs = await Future.wait([
    for (var r = 0; r < rounds; r++)
      _evalOneSingle(
        mode: mode,
        q: q,
        fortuneCase: fortuneCase,
        cfg: cfg,
        temp: voteTemp,
      ),
  ]);
  final counts = <String, int>{};
  final votes = <String>[];
  for (final r in runs) {
    final p = r['predicted'] as String?;
    votes.add(p ?? 'NONE');
    if (p != null) counts[p] = (counts[p] ?? 0) + 1;
  }
  String? majorityPred;
  int bestCount = 0;
  for (final e in counts.entries) {
    if (e.value > bestCount) {
      bestCount = e.value;
      majorityPred = e.key;
    }
  }
  final first = runs.first;
  final gold = first['gold'] as String;
  final totalMs = runs.fold<int>(0, (s, r) => s + (r['durationMs'] as int));
  final anyErr = runs.where((r) => r['error'] != null).length;
  return {
    ...first,
    'predicted': majorityPred,
    'correct': majorityPred != null && majorityPred == gold,
    'votes': votes,
    'durationMs': totalMs,
    if (anyErr > 0) 'roundErrors': anyErr,
  };
}

Future<Map<String, dynamic>> _runMode({
  required String mode,
  required List<Map<String, dynamic>> questions,
  required Map<String, Map<String, dynamic>> fortuneMap,
  required LLMConnectionOptions cfg,
  required int concurrency,
  required int rounds,
}) async {
  final sw = Stopwatch()..start();
  final results = List<Map<String, dynamic>?>.filled(questions.length, null);
  var nextIdx = 0;
  var completed = 0;
  var correctSoFar = 0;

  Future<void> worker() async {
    while (true) {
      final idx = nextIdx++;
      if (idx >= questions.length) break;
      final q = questions[idx];
      final res = await _evalOne(
        mode: mode,
        q: q,
        fortuneCase: fortuneMap[q['case_id']],
        cfg: cfg,
        rounds: rounds,
      );
      results[idx] = res;
      completed++;
      if (res['correct'] == true) correctSoFar++;
      final votesSuffix =
          res['votes'] != null ? ' votes=${(res['votes'] as List).join('/')}' : '';
      stdout.writeln(
        '[$mode] $completed/${questions.length} ${res['id']} (${res['category']}) '
        'pred=${res['predicted'] ?? 'NONE'} gold=${res['gold']}$votesSuffix '
        '${res['correct'] == true ? 'OK' : 'MISS'} '
        '(${(res['durationMs'] as int) ~/ 1000}s, acc=${(correctSoFar * 100 / completed).toStringAsFixed(1)}%)'
        '${res['error'] != null ? ' ERR=${res['error']}' : ''}',
      );
    }
  }

  await Future.wait([for (var i = 0; i < concurrency; i++) worker()]);
  sw.stop();

  final finalList = results.cast<Map<String, dynamic>>();
  final total = finalList.length;
  final correct = finalList.where((r) => r['correct'] == true).length;
  final nones = finalList.where((r) => r['predicted'] == null).length;
  final errors = finalList.where((r) => r['error'] != null).length;
  final avgMs = total > 0
      ? finalList.fold<int>(0, (s, r) => s + (r['durationMs'] as int)) ~/ total
      : 0;

  // 官方截尾均值准确率 (Trimmed Mean Accuracy): 按 case_id 分组，去除得分最高和最低的 2 个案例后计算
  final byCase = <String, List<Map<String, dynamic>>>{};
  for (final r in finalList) {
    final cid = (r['caseId'] as String?) ?? 'unknown';
    byCase.putIfAbsent(cid, () => []).add(r);
  }
  int trimmedCorrect = correct;
  int trimmedTotal = total;
  if (byCase.length >= 4) {
    final caseScores = byCase.entries.map((e) {
      final cOk = e.value.where((x) => x['correct'] == true).length;
      return (id: e.key, ok: cOk, total: e.value.length, acc: cOk / e.value.length);
    }).toList()
      ..sort((a, b) => a.acc.compareTo(b.acc));
    final middle = caseScores.sublist(1, caseScores.length - 1);
    trimmedCorrect = middle.fold<int>(0, (s, x) => s + x.ok);
    trimmedTotal = middle.fold<int>(0, (s, x) => s + x.total);
  }

  final byCat = <String, Map<String, dynamic>>{};
  for (final r in finalList) {
    final c = r['category'] as String;
    byCat.putIfAbsent(c, () => {'total': 0, 'correct': 0});
    byCat[c]!['total'] = (byCat[c]!['total'] as int) + 1;
    if (r['correct'] == true) {
      byCat[c]!['correct'] = (byCat[c]!['correct'] as int) + 1;
    }
  }
  for (final e in byCat.values) {
    e['accuracy'] = (e['correct'] as int) / (e['total'] as int);
  }

  return {
    'mode': mode,
    'model': cfg.model,
    'effort': cfg.reasoningEffort.name,
    'rounds': rounds,
    'total': total,
    'correct': correct,
    'nones': nones,
    'errors': errors,
    'accuracy': total > 0 ? correct / total : 0.0,
    'trimmedCorrect': trimmedCorrect,
    'trimmedTotal': trimmedTotal,
    'trimmedAccuracy': trimmedTotal > 0 ? trimmedCorrect / trimmedTotal : 0.0,
    'avgDurationMs': avgMs,
    'totalDurationMs': sw.elapsedMilliseconds,
    'categoryStats': byCat,
    'results': finalList,
  };
}

Future<void> main(List<String> rawArgs) async {
  final args = _parseArgs(rawArgs);
  final env = Platform.environment;
  final apiKey = (env['DEEPSEEK_API_KEY'] ?? env['OPENAI_API_KEY'] ?? '').trim();
  if (apiKey.isEmpty) {
    stderr.writeln('ERROR: 请设置 DEEPSEEK_API_KEY 或 OPENAI_API_KEY 环境变量。');
    exitCode = 2;
    return;
  }

  final endpoint = (env['LLM_BASE_URL'] ?? defaultDeepSeekEndpoint).trim();
  final model = (env['LLM_MODEL'] ?? defaultDeepSeekModel).trim();
  final effort = ReasoningEffort.fromStorage(args.effort);

  final cfg = LLMConnectionOptions(
    endpoint: endpoint,
    model: model,
    apiKey: apiKey,
    temperature: 0.0,
    maxTokens: 8192,
    reasoningEffort: effort,
  );

  final dataFile = File(args.dataPath);
  if (!dataFile.existsSync()) {
    stderr.writeln('ERROR: 找不到数据集文件 ${args.dataPath}');
    exitCode = 2;
    return;
  }

  final rawData =
      jsonDecode(dataFile.readAsStringSync()) as Map<String, dynamic>;
  var questions = ((rawData['questions'] as List?) ?? const [])
      .map((e) => Map<String, dynamic>.from(e as Map))
      .where((q) => q['has_answer'] != false && (q['answer'] as String?) != null)
      .toList();

  if (args.year != null) {
    questions =
        questions.where((q) => _inferBenchmarkYear(q) == args.year).toList();
  }
  if (args.limit != null && args.limit! < questions.length) {
    questions = questions.sublist(0, args.limit!);
  }

  if (args.shuffleOptions) {
    final rng = Random(42);
    for (final q in questions) {
      final opts = (q['options'] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      final origAns = q['answer'] as String;
      final texts = opts.map((o) => o['text'] as String).toList();
      final origAnsText = opts.firstWhere((o) => o['letter'] == origAns)['text'];
      texts.shuffle(rng);
      final newOpts = <Map<String, dynamic>>[];
      String newAns = origAns;
      for (var i = 0; i < texts.length; i++) {
        final letter = String.fromCharCode(65 + i);
        newOpts.add({'letter': letter, 'text': texts[i]});
        if (texts[i] == origAnsText) newAns = letter;
      }
      q['options'] = newOpts;
      q['answer'] = newAns;
    }
  }

  final fortuneMap = <String, Map<String, dynamic>>{};
  final fFile = File(args.fortunePath);
  if (fFile.existsSync()) {
    final list = jsonDecode(fFile.readAsStringSync()) as List;
    for (final item in list.cast<Map>()) {
      final cid = item['case_id']?.toString();
      if (cid != null) fortuneMap[cid] = Map<String, dynamic>.from(item);
    }
  }

  final modes = args.mode == 'all'
      ? const ['vanilla', 'distilled', 'harness']
      : [args.mode];

  stdout.writeln(
    '=== MingLi-Bench Runner | model=$model | effort=${effort.name} | rounds=${args.rounds} | '
    'year=${args.year ?? 'all'} | count=${questions.length} | modes=${modes.join(',')} ===',
  );

  final outDir = Directory(args.outDir);
  if (!outDir.existsSync()) outDir.createSync(recursive: true);

  final summaries = <Map<String, dynamic>>[];
  for (final m in modes) {
    final stats = await _runMode(
      mode: m,
      questions: questions,
      fortuneMap: fortuneMap,
      cfg: cfg,
      concurrency: args.concurrency,
      rounds: args.rounds,
    );
    summaries.add(stats);
    final outFile = File(
      '${args.outDir}/${m}_y${args.year ?? 'all'}_n${questions.length}_r${args.rounds}.json',
    );
    outFile.writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert(stats),
    );
    stdout.writeln(
      '>>> [$m] DONE: Overall ${(stats['accuracy'] * 100).toStringAsFixed(2)}% '
      '(${stats['correct']}/${stats['total']}) | '
      'Trimmed ${(stats['trimmedAccuracy'] * 100).toStringAsFixed(2)}% '
      '(${stats['trimmedCorrect']}/${stats['trimmedTotal']}) | '
      'none=${stats['nones']}, errors=${stats['errors']}, '
      'avg=${(stats['avgDurationMs'] as int) ~/ 1000}s',
    );
  }

  stdout.writeln('\n=== 对比汇总 ===');
  for (final s in summaries) {
    stdout.writeln(
      '${(s['mode'] as String).padRight(10)} | '
      'Overall: ${(s['accuracy'] * 100).toStringAsFixed(2)}% (${s['correct']}/${s['total']}) | '
      'Trimmed: ${(s['trimmedAccuracy'] * 100).toStringAsFixed(2)}% (${s['trimmedCorrect']}/${s['trimmedTotal']}) | '
      'None: ${s['nones']} | Avg: ${((s['avgDurationMs'] as int) / 1000).toStringAsFixed(1)}s | Err: ${s['errors']}',
    );
  }
}
