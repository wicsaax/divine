// 每日分析与持续事件追踪存储（「我的关注 / My Focus · Daily Analysis」）.
// 按命主 profileId 保存追踪事件、追踪天数及按日期缓存的每日运势简报.

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'homeos_sync.dart';

const String _kFocusKey = 'divine_focus_v1';

class DailyFocusBrief {
  final String dateKey; // YYYY-MM-DD
  final String ganZhiDay;
  final String summary;
  final List<String> bullets;
  final String caution;
  final DateTime generatedAt;

  DailyFocusBrief({
    required this.dateKey,
    required this.ganZhiDay,
    required this.summary,
    this.bullets = const [],
    this.caution = '',
    DateTime? generatedAt,
  }) : generatedAt = generatedAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'dateKey': dateKey,
        'ganZhiDay': ganZhiDay,
        'summary': summary,
        'bullets': bullets,
        if (caution.isNotEmpty) 'caution': caution,
        'generatedAt': generatedAt.toIso8601String(),
      };

  factory DailyFocusBrief.fromJson(Map<String, dynamic> j) => DailyFocusBrief(
        dateKey: (j['dateKey'] as String?) ?? '',
        ganZhiDay: (j['ganZhiDay'] as String?) ?? '',
        summary: (j['summary'] as String?) ?? '',
        bullets: ((j['bullets'] as List?) ?? const []).cast<String>(),
        caution: (j['caution'] as String?) ?? '',
        generatedAt: DateTime.tryParse((j['generatedAt'] as String?) ?? '') ??
            DateTime.now(),
      );
}

class FocusTracker {
  final String id;
  final String profileId;
  final String title;
  final String category; // 事业 | 投资 | 感情 | 健康 | 学业 | 其他
  final String description;
  final int durationDays;
  final DateTime createdAt;
  final Map<String, DailyFocusBrief> dailyBriefs;

  FocusTracker({
    String? id,
    required this.profileId,
    required this.title,
    this.category = '事业',
    this.description = '',
    this.durationDays = 30,
    DateTime? createdAt,
    this.dailyBriefs = const {},
  })  : id = id ?? DateTime.now().microsecondsSinceEpoch.toString(),
        createdAt = createdAt ?? DateTime.now();

  FocusTracker copyWith({
    String? title,
    String? category,
    String? description,
    int? durationDays,
    Map<String, DailyFocusBrief>? dailyBriefs,
  }) =>
      FocusTracker(
        id: id,
        profileId: profileId,
        title: title ?? this.title,
        category: category ?? this.category,
        description: description ?? this.description,
        durationDays: durationDays ?? this.durationDays,
        createdAt: createdAt,
        dailyBriefs: dailyBriefs ?? this.dailyBriefs,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'profileId': profileId,
        'title': title,
        'category': category,
        'description': description,
        'durationDays': durationDays,
        'createdAt': createdAt.toIso8601String(),
        'dailyBriefs': dailyBriefs.map((k, v) => MapEntry(k, v.toJson())),
      };

  factory FocusTracker.fromJson(Map<String, dynamic> j) {
    final rawBriefs = (j['dailyBriefs'] as Map?) ?? const {};
    final briefs = <String, DailyFocusBrief>{};
    rawBriefs.forEach((k, v) {
      if (v is Map) {
        briefs[k.toString()] =
            DailyFocusBrief.fromJson(Map<String, dynamic>.from(v));
      }
    });
    return FocusTracker(
      id: (j['id'] as String?) ?? '',
      profileId: (j['profileId'] as String?) ?? '',
      title: (j['title'] as String?) ?? '',
      category: (j['category'] as String?) ?? '事业',
      description: (j['description'] as String?) ?? '',
      durationDays: (j['durationDays'] as int?) ?? 30,
      createdAt: DateTime.tryParse((j['createdAt'] as String?) ?? '') ??
          DateTime.now(),
      dailyBriefs: briefs,
    );
  }
}

class FocusStore {
  static Future<List<FocusTracker>> loadAll() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kFocusKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .whereType<Map>()
          .map((e) => FocusTracker.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<List<FocusTracker>> loadForProfile(String profileId) async {
    final all = await loadAll();
    return all.where((e) => e.profileId == profileId).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  static Future<void> save(FocusTracker tracker) async {
    final all = await loadAll();
    final idx = all.indexWhere((e) => e.id == tracker.id);
    if (idx >= 0) {
      all[idx] = tracker;
    } else {
      all.add(tracker);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kFocusKey,
      jsonEncode(all.map((e) => e.toJson()).toList()),
    );
    HomeOsSyncService.instance.pushFocus(tracker);
  }

  static Future<void> delete(String id) async {
    final all = await loadAll();
    all.removeWhere((e) => e.id == id);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kFocusKey,
      jsonEncode(all.map((e) => e.toJson()).toList()),
    );
    HomeOsSyncService.instance.pushDeleteFocus(id);
  }
}
