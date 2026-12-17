import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:stablelink_vpn/core/engine/sing_box_diagnostics.dart';

void main() {
  group('SingBoxDiagnostics', () {
    late Directory tempDirectory;
    late File executable;
    late File config;
    late _FakeCommandRunner runner;
    late SingBoxDiagnostics diagnostics;

    setUp(() async {
      tempDirectory =
          await Directory.systemTemp.createTemp('stablelink_test_');
      executable = File(
        '${tempDirectory.path}${Platform.pathSeparator}sing-box',
      );
      config = File(
        '${tempDirectory.path}${Platform.pathSeparator}config.json',
      );
      await executable.writeAsString('test executable placeholder');
      await config.writeAsString('{"log":{"level":"warn"}}');
      runner = _FakeCommandRunner();
      diagnostics = SingBoxDiagnostics(runner: runner);
    });

    tearDown(() async {
      await tempDirectory.delete(recursive: true);
    });

    test('reports missing executable without starting a process', () async {
      final EngineDiagnosticsResult result = await diagnostics.inspect(
        executablePath:
            '${tempDirectory.path}${Platform.pathSeparator}missing-sing-box',
      );

      expect(result.status, EngineDiagnosticsStatus.binaryNotFound);
      expect(runner.calls, isEmpty);
    });

    test('rejects a missing config before invoking the engine', () async {
      final EngineDiagnosticsResult result = await diagnostics.inspect(
        executablePath: executable.path,
        configPath: '${tempDirectory.path}${Platform.pathSeparator}missing.json',
      );

      expect(result.status, EngineDiagnosticsStatus.configNotFound);
      expect(runner.calls, isEmpty);
    });

    test('checks version and config using argument arrays', () async {
      final EngineDiagnosticsResult result = await diagnostics.inspect(
        executablePath: executable.path,
        configPath: config.path,
      );

      expect(result.isReady, isTrue);
      expect(result.version, '1.14.9');
      expect(runner.calls, hasLength(2));
      expect(runner.calls[0].arguments, ['version']);
      expect(runner.calls[1].arguments, [
        'check',
        '-c',
        config.absolute.path,
      ]);
    });

    test('rejects a process that is not identified as sing-box', () async {
      runner.versionResult = const EngineCommandResult(
        exitCode: 0,
        stdout: 'unrelated executable 1.0\n',
      );

      final EngineDiagnosticsResult result = await diagnostics.inspect(
        executablePath: executable.path,
      );

      expect(result.status, EngineDiagnosticsStatus.versionCheckFailed);
      expect(result.isReady, isFalse);
      expect(runner.calls, hasLength(1));
    });

    test('does not expose raw config-check errors', () async {
      runner.configResult = const EngineCommandResult(
        exitCode: 1,
        stderr: 'password=should-not-be-shown',
      );

      final EngineDiagnosticsResult result = await diagnostics.inspect(
        executablePath: executable.path,
        configPath: config.path,
      );

      expect(result.status, EngineDiagnosticsStatus.configRejected);
      expect(result.message, isNot(contains('should-not-be-shown')));
    });

    test('rejects oversized config before running engine check', () async {
      await config.writeAsBytes(List<int>.filled(2 * 1024 * 1024 + 1, 0));

      final EngineDiagnosticsResult result = await diagnostics.inspect(
        executablePath: executable.path,
        configPath: config.path,
      );

      expect(result.status, EngineDiagnosticsStatus.configTooLarge);
      expect(runner.calls, isEmpty);
    });

    test('returns timeout without claiming readiness', () async {
      runner.versionResult = const EngineCommandResult(
        exitCode: -2,
        timedOut: true,
      );

      final EngineDiagnosticsResult result = await diagnostics.inspect(
        executablePath: executable.path,
      );

      expect(result.status, EngineDiagnosticsStatus.commandTimedOut);
      expect(result.isReady, isFalse);
    });
  });
}

class _FakeCommandRunner implements EngineCommandRunner {
  final List<_RecordedCall> calls = [];
  EngineCommandResult versionResult = const EngineCommandResult(
    exitCode: 0,
    stdout: 'sing-box version 1.14.9\n',
  );
  EngineCommandResult configResult = const EngineCommandResult(exitCode: 0);

  @override
  Future<EngineCommandResult> run(
    String executable,
    List<String> arguments, {
    required Duration timeout,
  }) async {
    calls.add(_RecordedCall(executable, List<String>.from(arguments)));
    if (arguments.length == 1 && arguments.first == 'version') {
      return versionResult;
    }
    if (arguments.length == 3 && arguments[0] == 'check') {
      return configResult;
    }
    return const EngineCommandResult(exitCode: 64);
  }
}

class _RecordedCall {
  const _RecordedCall(this.executable, this.arguments);

  final String executable;
  final List<String> arguments;
}
