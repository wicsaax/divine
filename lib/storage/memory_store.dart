// 跨会话长期记忆与人生时间轴存储（「我的记忆 / My Memory」）.
// 按命主 profileId 隔离保存：手动添加的前事节点 + 对话自动提炼的背景记忆 + 预测时间轴节点.

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'homeos_sync.dart';

const String _kMemoryKey = 'divine_memory_v1';

class MemoryEvent {
  final String id;
  final String profileId;
  /// 展示日期标签，例如 '2025-06' / '2027年' / '2026-12-21'
  final String dateLabel;
  /// 可选排序年份（用于时间轴按时间倒序排列）
  final int? year;
  final String title;
  final String detail;
  /// 'manual' | 'conversation' | 'prediction'
  final String source;
  final DateTime createdAt;

  MemoryEvent({
    String? id,
    required this.profileId,
    required this.dateLabel,
    this.year,
    required this.title,
    this.detail = '',
    this.source = 'manual',
    DateTime? createdAt,
  })  : id = id ?? DateTime.now().microsecondsSinceEpoch.toString(),
        createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'id': id,
        'profileId': profileId,
        'dateLabel': dateLabel,
        if (year != null) 'year': year,
        'title': title,
        if (detail.isNotEmpty) 'detail': detail,
        'source': source,
        'createdAt': createdAt.toIso8601String(),
      };

  factory MemoryEvent.fromJson(Map<String, dynamic> j) => MemoryEvent(
        id: (j['id'] as String?) ?? '',
        profileId: (j['profileId'] as String?) ?? '',
        dateLabel: (j['dateLabel'] as String?) ?? '',
        year: j['year'] as int?,
        title: (j['title'] as String?) ?? '',
        detail: (j['detail'] as String?) ?? '',
        source: (j['source'] as String?) ?? 'manual',
        createdAt: DateTime.tryParse((j['createdAt'] as String?) ?? '') ??
            DateTime.now(),
      );
}

class MemoryStore {
  static Future<List<MemoryEvent>> loadAll() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kMemoryKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .whereType<Map>()
          .map((e) => MemoryEvent.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<List<MemoryEvent>> loadForProfile(String profileId) async {
    final all = await loadAll();
    final list = all.where((e) => e.profileId == profileId).toList();
    list.sort((a, b) {
      final ay = a.year ?? a.createdAt.year;
      final by = b.year ?? b.createdAt.year;
      if (by != ay) return by.compareTo(ay);
      return b.createdAt.compareTo(a.createdAt);
    });
    return list;
  }

  static Future<void> save(MemoryEvent event) async {
    final all = await loadAll();
    final idx = all.indexWhere((e) => e.id == event.id);
    if (idx >= 0) {
      all[idx] = event;
    } else {
      all.add(event);
    }
    if (all.length > 300) {
      all.removeRange(0, all.length - 300);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kMemoryKey,
      jsonEncode(all.map((e) => e.toJson()).toList()),
    );
    HomeOsSyncService.instance.pushMemory(event);
  }

  static Future<void> delete(String id) async {
    final all = await loadAll();
    all.removeWhere((e) => e.id == id);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kMemoryKey,
      jsonEncode(all.map((e) => e.toJson()).toList()),
    );
    HomeOsSyncService.instance.pushDeleteMemory(id);
  }

  /// 将某命主的记忆组装为紧凑 Prompt 锚点，供 Agent 跨会话参考。
  static Future<String> buildPromptContext(String? profileId) async {
    if (profileId == null || profileId.isEmpty) return '';
    final list = await loadForProfile(profileId);
    if (list.isEmpty) return '';
    final buf = StringBuffer();
    for (final ev in list.take(12)) {
      final tag = switch (ev.source) {
        'prediction' => '[前序推演节点]',
        'conversation' => '[对话记忆]',
        _ => '[命主自述]',
      };
      final detail = ev.detail.isNotEmpty ? '：${ev.detail}' : '';
      buf.writeln('- ${ev.dateLabel} $tag ${ev.title}$detail');
    }
    return buf.toString().trim();
  }
}
