import 'local_event_log.dart';

/// Maps internal failures to fixed, non-sensitive event codes.
/// Raw exceptions, stack traces, paths and configuration data are never stored.
class AppErrorReporter {
  const AppErrorReporter(this._eventLog);

  final LocalEventLog _eventLog;

  Future<void> preferencesLoadFailed() =>
      _record(DiagnosticEventCode.preferencesLoadFailed);
  Future<void> preferencesSaveFailed() =>
      _record(DiagnosticEventCode.preferencesSaveFailed);
  Future<void> platformInitializationFailed() =>
      _record(DiagnosticEventCode.platformInitializationFailed);
  Future<void> platformStreamFailed() =>
      _record(DiagnosticEventCode.platformStreamFailed);
  Future<void> platformReportedConnectionError() =>
      _record(DiagnosticEventCode.platformReportedConnectionError);
  Future<void> connectionRequestFailed() =>
      _record(DiagnosticEventCode.connectionRequestFailed);
  Future<void> disconnectionRequestFailed() =>
      _record(DiagnosticEventCode.disconnectionRequestFailed);

  Future<void> _record(DiagnosticEventCode code) async {
    try {
      await _eventLog.record(code);
    } catch (_) {
      // Diagnostics must never crash or block the main application flow.
    }
  }
}
