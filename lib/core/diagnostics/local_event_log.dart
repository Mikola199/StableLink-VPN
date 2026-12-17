import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// A deliberately small, local-only diagnostic journal.
/// Callers provide fixed event codes, never exception text or user input.
class LocalEventLog {
  LocalEventLog({SharedPreferences? store}) : _store = store;

  static const String _storageKey = 'diagnostics.events.v1';
  static const int maxEntries = 100;
  static const int maxAgeDays = 14;

  SharedPreferences? _store;

  Future<SharedPreferences> get _preferences async =>
      _store ??= await SharedPreferences.getInstance();

  Future<List<DiagnosticEvent>> readEvents({DateTime? now}) async {
    final prefs = await _preferences;
    final raw = prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) return const [];

    final List<DiagnosticEvent> events;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      events = decoded
          .whereType<Map<String, dynamic>>()
          .map(DiagnosticEvent.fromJson)
          .toList();
    } on FormatException {
      await prefs.remove(_storageKey);
      return const [];
    } on TypeError {
      await prefs.remove(_storageKey);
      return const [];
    }

    final cutoff = (now ?? DateTime.now()).toUtc().subtract(
          const Duration(days: maxAgeDays),
        );
    final retained = events
        .where((event) => !event.timestamp.isBefore(cutoff))
        .toList()
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    if (retained.length != events.length) {
      await _write(retained);
    }
    return List.unmodifiable(retained);
  }

  Future<void> record(DiagnosticEventCode code, {DateTime? now}) async {
    final events = await readEvents(now: now);
    final updated = [
      DiagnosticEvent(code: code, timestamp: (now ?? DateTime.now()).toUtc()),
      ...events,
    ].take(maxEntries).toList();
    await _write(updated);
  }

  Future<void> clear() async => (await _preferences).remove(_storageKey);

  Future<void> _write(List<DiagnosticEvent> events) async {
    final prefs = await _preferences;
    await prefs.setString(
      _storageKey,
      jsonEncode(events.map((event) => event.toJson()).toList()),
    );
  }
}

enum DiagnosticEventCode {
  appStarted,
  preferencesLoadFailed,
  preferencesSaveFailed,
  platformInitializationFailed,
  platformStreamFailed,
  connectionRequestFailed,
  disconnectionRequestFailed,
}

class DiagnosticEvent {
  const DiagnosticEvent({required this.code, required this.timestamp});

  final DiagnosticEventCode code;
  final DateTime timestamp;

  Map<String, Object> toJson() => {
        'code': code.name,
        'timestamp': timestamp.toUtc().toIso8601String(),
      };

  factory DiagnosticEvent.fromJson(Map<String, dynamic> json) {
    final codeName = json['code'];
    final timestampText = json['timestamp'];
    if (codeName is! String || timestampText is! String) {
      throw const FormatException('Invalid diagnostic event');
    }
    final code = DiagnosticEventCode.values.where((item) => item.name == codeName);
    final timestamp = DateTime.tryParse(timestampText);
    if (code.isEmpty || timestamp == null) {
      throw const FormatException('Invalid diagnostic event');
    }
    return DiagnosticEvent(code: code.first, timestamp: timestamp.toUtc());
  }

  String get displayLabel => switch (code) {
        DiagnosticEventCode.appStarted => 'Приложение запущено',
        DiagnosticEventCode.preferencesLoadFailed => 'Ошибка чтения настроек',
        DiagnosticEventCode.preferencesSaveFailed => 'Ошибка сохранения настроек',
        DiagnosticEventCode.platformInitializationFailed => 'Ошибка инициализации платформы',
        DiagnosticEventCode.platformStreamFailed => 'Ошибка системного потока состояния',
        DiagnosticEventCode.connectionRequestFailed => 'Ошибка запроса соединения',
        DiagnosticEventCode.disconnectionRequestFailed => 'Ошибка запроса отключения',
      };
}
