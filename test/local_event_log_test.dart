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
    expect((jsonDecode(raw) as List).single.keys.toSet(), {'code', 'timestamp'});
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
    expect((await log.readEvents(now: start.add(const Duration(hours: 2)))).length,
        LocalEventLog.maxEntries);
  });

  test('expires events older than 14 days', () async {
    final log = LocalEventLog();
    final now = DateTime.utc(2026, 12, 17);
    await log.record(DiagnosticEventCode.appStarted,
        now: now.subtract(const Duration(days: 15)));
    await log.record(DiagnosticEventCode.preferencesSaveFailed, now: now);

    final events = await log.readEvents(now: now);
    expect(events, hasLength(1));
    expect(events.single.code, DiagnosticEventCode.preferencesSaveFailed);
  });

  test('clear removes the journal', () async {
    final log = LocalEventLog();
    await log.record(DiagnosticEventCode.appStarted);
    await log.clear();
    expect(await log.readEvents(), isEmpty);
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
