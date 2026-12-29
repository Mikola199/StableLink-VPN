import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// A deliberately small, local-only diagnostic journal.
/// Callers provide fixed event codes, never exception text or user input.
class LocalEventLog {
  LocalEventLog({this._store});

  static const String _storageKey = 'diagnostics.events.v1';
  static const int maxEntries = 100;
  static const int maxAgeDays = 14;
  static const int maxSerializedCharacters = 32 * 1024;

  SharedPreferences? _store;
  Future<void> _operationQueue = Future<void>.value();

  Future<SharedPreferences> get _preferences async =>
      _store ??= await SharedPreferences.getInstance();

  /// Runs journal operations sequentially and keeps the queue usable after
  /// an individual operation fails.
  Future<T> _serialize<T>(Future<T> Function() operation) {
    final result = _operationQueue.then((_) => operation());

    _operationQueue = result.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {},
    );

    return result;
  }

  Future<List<DiagnosticEvent>> readEvents({DateTime? now}) {
    return _serialize(() => _readEvents(now: now));
  }

  Future<List<DiagnosticEvent>> _readEvents({DateTime? now}) async {
    final prefs = await _preferences;
    final String? raw;

    try {
      raw = prefs.getString(_storageKey);
    } on TypeError {
      // A value of the wrong SharedPreferences type is treated as corrupt.
      await prefs.remove(_storageKey);
      return const [];
    }

    if (raw == null || raw.isEmpty) return const [];

    if (raw.length > maxSerializedCharacters) {
      await prefs.remove(_storageKey);
      return const [];
    }

    final Object? decoded;

    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      await prefs.remove(_storageKey);
      return const [];
    }

    if (decoded is! List) {
      await prefs.remove(_storageKey);
      return const [];
    }

    // Treat each stored record independently. One malformed item must not
    // destroy valid diagnostic history belonging to the same journal.
    final validEvents = <DiagnosticEvent>[];
    var discardedInvalidRecord = false;

    for (final Object? item in decoded) {
      final event = _tryParseEvent(item);

      if (event == null) {
        discardedInvalidRecord = true;
      } else {
        validEvents.add(event);
      }
    }

    final cutoff = (now ?? DateTime.now()).toUtc().subtract(
      const Duration(days: maxAgeDays),
    );

    final retainedByAge = validEvents
        .where((event) => !event.timestamp.isBefore(cutoff))
        .toList();

    retainedByAge.sort((a, b) => b.timestamp.compareTo(a.timestamp));

    // Enforce the cap while reading, including data written by older
    // app versions or externally corrupted preferences.
    final retained = retainedByAge.take(maxEntries).toList();

    final shouldRewrite =
        discardedInvalidRecord ||
        retainedByAge.length != validEvents.length ||
        retained.length != retainedByAge.length;

    if (shouldRewrite) {
      await _write(retained);
    }

    return List.unmodifiable(retained);
  }

  Future<void> record(DiagnosticEventCode code, {DateTime? now}) {
    return _serialize(() => _record(code, now: now));
  }

  Future<void> _record(DiagnosticEventCode code, {DateTime? now}) async {
    final events = await _readEvents(now: now);

    final updated = [
      DiagnosticEvent(code: code, timestamp: (now ?? DateTime.now()).toUtc()),
      ...events,
    ].take(maxEntries).toList();

    await _write(updated);
  }

  Future<void> clear() {
    return _serialize(_clear);
  }

  Future<void> _clear() async {
    await (await _preferences).remove(_storageKey);
  }

  Future<void> _write(List<DiagnosticEvent> events) async {
    final prefs = await _preferences;
    final serialized = jsonEncode(
      events.map((event) => event.toJson()).toList(),
    );

    if (serialized.length > maxSerializedCharacters) {
      throw StateError('Diagnostic journal exceeds the serialized-size limit.');
    }

    await prefs.setString(_storageKey, serialized);
  }
}

DiagnosticEvent? _tryParseEvent(Object? value) {
  if (value is! Map<String, dynamic>) return null;

  try {
    return DiagnosticEvent.fromJson(value);
  } on FormatException {
    return null;
  } on TypeError {
    return null;
  }
}

enum DiagnosticEventCode {
  appStarted,
  preferencesLoadFailed,
  preferencesSaveFailed,
  platformInitializationFailed,
  platformStreamFailed,
  platformReportedConnectionError,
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
    const allowedKeys = {'code', 'timestamp'};

    if (json.length != allowedKeys.length ||
        !json.keys.toSet().containsAll(allowedKeys)) {
      throw const FormatException('Invalid diagnostic event schema');
    }

    final codeName = json['code'];
    final timestampText = json['timestamp'];

    if (codeName is! String || timestampText is! String) {
      throw const FormatException('Invalid diagnostic event');
    }

    final code = DiagnosticEventCode.values.where(
      (item) => item.name == codeName,
    );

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
    DiagnosticEventCode.platformInitializationFailed =>
      'Ошибка инициализации платформы',
    DiagnosticEventCode.platformStreamFailed =>
      'Ошибка системного потока состояния',
    DiagnosticEventCode.platformReportedConnectionError =>
      'Платформа сообщила об ошибке соединения',
    DiagnosticEventCode.connectionRequestFailed => 'Ошибка запроса соединения',
    DiagnosticEventCode.disconnectionRequestFailed =>
      'Ошибка запроса отключения',
  };
}
