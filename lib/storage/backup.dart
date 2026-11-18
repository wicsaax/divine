import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'history.dart';
import 'profile.dart';
import 'prompt_store.dart';

const _profilesKey = 'birth_profiles_v1';
const _promptsKey = 'custom_prompts_v1';
const _activePromptPrefix = 'custom_prompt_active_';

// The backup format includes app preferences and excludes secure storage.
const _preferenceTypes = <String, Type>{
  'app_locale': String,
  'app_theme_mode': int,
  'app_font_scale': double,
  'app_fg_notification': bool,
  'app_streaming': bool,
  'app_save_history': bool,
  'app_default_engine': String,
  'llm_endpoint': String,
  'llm_model': String,
  'llm_temperature': double,
  'llm_max_tokens': int,
};

class Backup {
  Backup._(this.readings, this.profiles, this.prompts, this._preferences);

  final List<ReadingRecord> readings;
  final List<BirthProfile> profiles;
  final List<CustomPrompt> prompts;
  final Map<String, Object> _preferences;

  int get preferenceCount => _preferences.length;

  factory Backup.decode(String source) {
    final root = Map<String, dynamic>.from(jsonDecode(source) as Map);
    final data = Map<String, dynamic>.from(root['data'] as Map);
    final Object? history = switch (root['version']) {
      1 => root['history'],
      '0.5' => _legacyList(data[legacyHistoryKey]),
      _ => throw const FormatException('Unsupported backup version'),
    };
    final readings = decodeReadingRecords(history);
    return Backup._(
      readings,
      _decodeEntities(data[_profilesKey], BirthProfile.fromJson),
      _decodeEntities(data[_promptsKey], CustomPrompt.fromJson),
      _validatedPreferences(data),
    );
  }

  static Future<String> export(HistoryStore history) async {
    final prefs = await SharedPreferences.getInstance();
    final data = <String, Object?>{
      for (final key in prefs.getKeys())
        if (key == _profilesKey || key == _promptsKey || _isPreference(key))
          key: prefs.get(key),
    };
    final readings = await history.loadAll();
    return const JsonEncoder.withIndent('  ').convert({
      'version': 1,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'data': data,
      'history': readings.map((reading) => reading.toJson()).toList(),
    });
  }

  Future<int> mergeInto(HistoryStore history) async {
    final prefs = await SharedPreferences.getInstance();
    final localProfiles = _decodeEntities(
      prefs.getString(_profilesKey),
      BirthProfile.fromJson,
    );
    final localPrompts = _decodeEntities(
      prefs.getString(_promptsKey),
      CustomPrompt.fromJson,
    );
    final localProfileIds = localProfiles.map((profile) => profile.id).toSet();
    final promptsById = {for (final prompt in localPrompts) prompt.id: prompt};
    final newProfiles =
        profiles.where((p) => localProfileIds.add(p.id)).toList();
    final newPrompts =
        prompts.where((p) => !promptsById.containsKey(p.id)).toList();
    for (final prompt in newPrompts) {
      promptsById[prompt.id] = prompt;
    }

    final updates = <String, Object>{
      for (final entry in _preferences.entries)
        if (!prefs.containsKey(entry.key) &&
            (!_isActivePrompt(entry.key) ||
                promptsById[entry.value]?.engineId ==
                    entry.key.substring(_activePromptPrefix.length)))
          entry.key: entry.value,
      if (newProfiles.isNotEmpty)
        _profilesKey: jsonEncode([
          for (final p in [...localProfiles, ...newProfiles]) p.toJson(),
        ]),
      if (newPrompts.isNotEmpty)
        _promptsKey:
            jsonEncode(promptsById.values.map((p) => p.toJson()).toList()),
    };

    final previous = <String, Object?>{};
    try {
      for (final entry in updates.entries) {
        previous[entry.key] = prefs.get(entry.key);
        await _writePreference(prefs, entry.key, entry.value);
      }
      return await history.merge(readings);
    } catch (_) {
      Object? rollbackError;
      for (final entry in previous.entries.toList().reversed) {
        try {
          await _writePreference(prefs, entry.key, entry.value);
        } catch (error) {
          rollbackError ??= error;
        }
      }
      if (rollbackError != null) {
        throw StateError('Backup rollback failed: $rollbackError');
      }
      rethrow;
    }
  }
}

Object? _legacyList(Object? value) =>
    value == null || value == '' ? const [] : jsonDecode(value as String);

List<T> _decodeEntities<T>(
    Object? value, T Function(Map<String, dynamic>) read) {
  final entries = _legacyList(value) as List;
  return [
    for (final entry in entries) read(Map<String, dynamic>.from(entry as Map))
  ];
}

bool _isActivePrompt(String key) => key.startsWith(_activePromptPrefix);

bool _isPreference(String key) =>
    _preferenceTypes.containsKey(key) || _isActivePrompt(key);

Map<String, Object> _validatedPreferences(Map<String, dynamic> data) {
  final result = <String, Object>{};
  for (final entry in data.entries.where((entry) => _isPreference(entry.key))) {
    final value = entry.value;
    final type = _preferenceTypes[entry.key] ?? String;
    if (type == String && value is String ||
        type == bool && value is bool ||
        type == int && value is int) {
      result[entry.key] = value as Object;
    } else if (type == double && value is num && value.isFinite) {
      result[entry.key] = value.toDouble();
    } else {
      throw FormatException('Invalid preference: ${entry.key}');
    }
    if (entry.key == 'app_font_scale' && (value as num) <= 0) {
      throw const FormatException('Invalid font scale');
    }
  }
  return result;
}

Future<void> _writePreference(
    SharedPreferences prefs, String key, Object? value) async {
  final saved = await switch (value) {
    null => prefs.remove(key),
    String() => prefs.setString(key, value),
    bool() => prefs.setBool(key, value),
    int() => prefs.setInt(key, value),
    double() => prefs.setDouble(key, value),
    _ => throw StateError('Unsupported preference: $key'),
  };
  if (!saved) throw StateError('Unable to save $key');
}
