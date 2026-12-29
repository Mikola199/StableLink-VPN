import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stablelink_vpn/core/diagnostics/app_error_reporter.dart';
import 'package:stablelink_vpn/core/diagnostics/local_event_log.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('stores only fixed event codes and timestamps', () async {
    final log = LocalEventLog();
    final timestamp = DateTime.utc(2026, 12, 17, 12);

    await log.record(DiagnosticEventCode.appStarted, now: timestamp);

    final store = await SharedPreferences.getInstance();
    final raw = store.getString('diagnostics.events.v1')!;

    expect(raw, contains('appStarted'));
    expect(raw, isNot(contains('password')));
    expect(raw, isNot(contains('token')));
    expect((jsonDecode(raw) as List).single.keys.toSet(), {
      'code',
      'timestamp',
    });
  });

  test('caps journal at 100 entries', () async {
    final log = LocalEventLog();
    final start = DateTime.utc(2026, 12, 17);

    for (var i = 0; i < 105; i++) {
      await log.record(
        DiagnosticEventCode.appStarted,
        now: start.add(Duration(minutes: i)),
      );
    }

    expect(
      (await log.readEvents(now: start.add(const Duration(hours: 2)))).length,
      LocalEventLog.maxEntries,
    );
  });

  test('expires events older than 14 days', () async {
    final log = LocalEventLog();
    final now = DateTime.utc(2026, 12, 17);

    await log.record(
      DiagnosticEventCode.appStarted,
      now: now.subtract(const Duration(days: 15)),
    );
    await log.record(DiagnosticEventCode.preferencesSaveFailed, now: now);

    final events = await log.readEvents(now: now);

    expect(events, hasLength(1));
    expect(events.single.code, DiagnosticEventCode.preferencesSaveFailed);
  });

  test('skips malformed records without deleting valid history', () async {
    final store = await SharedPreferences.getInstance();

    await store.setString(
      'diagnostics.events.v1',
      jsonEncode([
        {'code': 'appStarted', 'timestamp': '2026-12-17T12:00:00.000Z'},
        {'code': 'unknownEvent', 'timestamp': '2026-12-17T12:01:00.000Z'},
        {'code': 'preferencesSaveFailed', 'timestamp': 'not-a-date'},
        {
          'code': 'appStarted',
          'timestamp': '2026-12-17T12:02:00.000Z',
          'password': 'must-not-be-retained',
        },
        'not-an-object',
        null,
        {
          'code': 'preferencesLoadFailed',
          'timestamp': '2026-12-17T11:00:00.000Z',
        },
      ]),
    );

    final log = LocalEventLog(store: store);
    final events = await log.readEvents(now: DateTime.utc(2026, 12, 17, 13));

    expect(events, hasLength(2));
    expect(events.first.code, DiagnosticEventCode.appStarted);
    expect(events.last.code, DiagnosticEventCode.preferencesLoadFailed);

    final sanitized =
        jsonDecode(store.getString('diagnostics.events.v1')!) as List;

    expect(sanitized, hasLength(2));
    expect(jsonEncode(sanitized), isNot(contains('password')));

    for (final item in sanitized) {
      expect((item as Map).keys.toSet(), {'code', 'timestamp'});
    }
  });

  test('trims legacy journals above the record cap when reading', () async {
    final store = await SharedPreferences.getInstance();
    final start = DateTime.utc(2026, 12, 17);

    final legacyEvents = List.generate(
      125,
      (index) => {
        'code': 'appStarted',
        'timestamp': start.add(Duration(minutes: index)).toIso8601String(),
      },
    );

    await store.setString('diagnostics.events.v1', jsonEncode(legacyEvents));

    final log = LocalEventLog(store: store);
    final events = await log.readEvents(
      now: start.add(const Duration(hours: 3)),
    );

    expect(events, hasLength(LocalEventLog.maxEntries));

    final persisted =
        jsonDecode(store.getString('diagnostics.events.v1')!) as List;

    expect(persisted, hasLength(LocalEventLog.maxEntries));
    expect(events.first.timestamp, start.add(const Duration(minutes: 124)));
  });

  test('removes a journal stored with the wrong preference type', () async {
    final store = await SharedPreferences.getInstance();

    await store.setBool('diagnostics.events.v1', true);

    final log = LocalEventLog(store: store);

    expect(await log.readEvents(), isEmpty);
    expect(store.getKeys(), isNot(contains('diagnostics.events.v1')));
  });

  test('removes a journal exceeding the serialized-size limit', () async {
    final store = await SharedPreferences.getInstance();

    await store.setString(
      'diagnostics.events.v1',
      List<String>.filled(
        LocalEventLog.maxSerializedCharacters + 1,
        ' ',
      ).join(),
    );

    final log = LocalEventLog(store: store);

    expect(await log.readEvents(), isEmpty);
    expect(store.getString('diagnostics.events.v1'), isNull);
  });

  test('removes an invalid top-level journal payload', () async {
    final store = await SharedPreferences.getInstance();

    await store.setString('diagnostics.events.v1', '{broken-json');

    final log = LocalEventLog(store: store);

    expect(await log.readEvents(), isEmpty);
    expect(store.getString('diagnostics.events.v1'), isNull);
  });

  test('clear removes the journal', () async {
    final log = LocalEventLog();

    await log.record(DiagnosticEventCode.appStarted);
    await log.clear();

    expect(await log.readEvents(), isEmpty);
  });

  test('preserves all events from concurrent record calls', () async {
    final log = LocalEventLog();
    final start = DateTime.utc(2026, 12, 17);

    await Future.wait([
      for (var i = 0; i < 20; i++)
        log.record(
          DiagnosticEventCode.values[i % DiagnosticEventCode.values.length],
          now: start.add(Duration(seconds: i)),
        ),
    ]);

    final events = await log.readEvents(
      now: start.add(const Duration(minutes: 1)),
    );

    expect(events, hasLength(20));
    expect(events.map((event) => event.timestamp).toSet(), hasLength(20));
  });

  test('executes record and clear in invocation order', () async {
    final log = LocalEventLog();
    final firstTimestamp = DateTime.utc(2026, 12, 17, 12);
    final lastTimestamp = DateTime.utc(2026, 12, 17, 13);

    final firstRecord = log.record(
      DiagnosticEventCode.appStarted,
      now: firstTimestamp,
    );
    final clear = log.clear();
    final lastRecord = log.record(
      DiagnosticEventCode.preferencesSaveFailed,
      now: lastTimestamp,
    );

    await Future.wait([firstRecord, clear, lastRecord]);

    final events = await log.readEvents(now: lastTimestamp);

    expect(events, hasLength(1));
    expect(events.single.code, DiagnosticEventCode.preferencesSaveFailed);
    expect(events.single.timestamp, lastTimestamp);
  });

  test('keeps serialized journal within the size limit after writes', () async {
    final log = LocalEventLog();
    final start = DateTime.utc(2026, 12, 17);

    for (var i = 0; i < LocalEventLog.maxEntries; i++) {
      await log.record(
        DiagnosticEventCode.platformReportedConnectionError,
        now: start.add(Duration(seconds: i)),
      );
    }

    final store = await SharedPreferences.getInstance();
    final raw = store.getString('diagnostics.events.v1')!;

    expect(
      raw.length,
      lessThanOrEqualTo(LocalEventLog.maxSerializedCharacters),
    );
    expect((jsonDecode(raw) as List), hasLength(LocalEventLog.maxEntries));
  });

  test('error reporter records safe code without exception payload', () async {
    final log = LocalEventLog();
    final reporter = AppErrorReporter(log);

    await reporter.preferencesSaveFailed();

    final events = await log.readEvents();

    expect(events, hasLength(1));
    expect(events.single.code, DiagnosticEventCode.preferencesSaveFailed);
  });
}
