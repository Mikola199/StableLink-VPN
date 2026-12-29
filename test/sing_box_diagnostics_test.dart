import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stablelink_vpn/core/engine/sing_box_diagnostics.dart';
import 'package:stablelink_vpn/core/engine/sing_box_executable_locator.dart';

void main() {
  group('SingBoxDiagnostics', () {
    late Directory tempDirectory;
    late File executable;
    late File config;
    late _FakeCommandRunner runner;
    late _FakeProcessInspector processInspector;
    late SingBoxDiagnostics diagnostics;

    setUp(() async {
      tempDirectory = await Directory.systemTemp.createTemp('stablelink_test_');
      executable = File(
        '${tempDirectory.path}${Platform.pathSeparator}sing-box',
      );
      config = File(
        '${tempDirectory.path}${Platform.pathSeparator}config.json',
      );
      await executable.writeAsString(_testExecutableContents);
      await config.writeAsString('{"log":{"level":"warn"}}');
      runner = _FakeCommandRunner();
      processInspector = _FakeProcessInspector();
      diagnostics = SingBoxDiagnostics(
        runner: runner,
        processInspector: processInspector,
        expectedExecutableSha256: _testExecutableSha256,
      );
    });

    tearDown(() async {
      await tempDirectory.delete(recursive: true);
    });

    test('automatically locates the bundled Windows executable', () async {
      final Directory engineDirectory = Directory(
        '${tempDirectory.path}${Platform.pathSeparator}'
        'third_party${Platform.pathSeparator}'
        'sing-box${Platform.pathSeparator}'
        'windows-x64',
      );
      await engineDirectory.create(recursive: true);
      final File bundledExecutable = File(
        '${engineDirectory.path}${Platform.pathSeparator}sing-box.exe',
      );
      await bundledExecutable.writeAsString(_testExecutableContents);

      final SingBoxDiagnostics autoDiagnostics = SingBoxDiagnostics(
        runner: runner,
        processInspector: processInspector,
        expectedExecutableSha256: _testExecutableSha256,
        executableLocator: SingBoxExecutableLocator(
          searchDirectories: <String>[tempDirectory.path],
          executableName: 'sing-box.exe',
          platformDirectory: 'windows-x64',
        ),
      );

      final EngineDiagnosticsResult result = await autoDiagnostics.inspect();

      expect(result.isReady, isTrue);
      expect(runner.calls, hasLength(1));
      expect(runner.calls.single.executable, bundledExecutable.absolute.path);
      expect(result.executablePath, bundledExecutable.absolute.path);
      expect(runner.calls.single.arguments, ['version']);
    });

    test('returns not found when auto-discovery has no search roots', () async {
      final SingBoxDiagnostics autoDiagnostics = SingBoxDiagnostics(
        runner: runner,
        processInspector: processInspector,
        expectedExecutableSha256: _testExecutableSha256,
        executableLocator: const SingBoxExecutableLocator(
          searchDirectories: <String>[],
          executableName: 'sing-box.exe',
          platformDirectory: 'windows-x64',
        ),
      );

      final EngineDiagnosticsResult result = await autoDiagnostics.inspect();

      expect(result.status, EngineDiagnosticsStatus.binaryNotFound);
      expect(runner.calls, isEmpty);
    });

    test('recognizes the exact sing-box image name in tasklist CSV', () {
      expect(
        WindowsTasklistProcessInspector.parseTasklistOutput(
          '"sing-box.exe","1420","Console","1","24,000 K"',
        ),
        EngineProcessStatus.running,
      );
      expect(
        WindowsTasklistProcessInspector.parseTasklistOutput(
          '"sing-box-helper.exe","1420","Console","1","24,000 K"',
        ),
        EngineProcessStatus.notRunning,
      );
    });

    test(
      'reports a running process separately from binary readiness',
      () async {
        processInspector.status = EngineProcessStatus.running;

        final EngineDiagnosticsResult result = await diagnostics.inspect(
          executablePath: executable.path,
        );

        expect(result.isReady, isTrue);
        expect(result.isProcessRunning, isTrue);
        expect(result.processStatus, EngineProcessStatus.running);
      },
    );

    test(
      'does not equate a verified executable with a running process',
      () async {
        processInspector.status = EngineProcessStatus.notRunning;

        final EngineDiagnosticsResult result = await diagnostics.inspect(
          executablePath: executable.path,
        );

        expect(result.isReady, isTrue);
        expect(result.isProcessRunning, isFalse);
        expect(result.processStatus, EngineProcessStatus.notRunning);
      },
    );

    test(
      'keeps version diagnostics available if process inspection fails',
      () async {
        processInspector.shouldThrow = true;

        final EngineDiagnosticsResult result = await diagnostics.inspect(
          executablePath: executable.path,
        );

        expect(result.isReady, isTrue);
        expect(result.processStatus, EngineProcessStatus.unavailable);
      },
    );

    test('rejects a tampered executable before starting a process', () async {
      await executable.writeAsString('tampered executable content');

      final EngineDiagnosticsResult result = await diagnostics.inspect(
        executablePath: executable.path,
      );

      expect(result.status, EngineDiagnosticsStatus.binaryIntegrityCheckFailed);
      expect(result.isReady, isFalse);
      expect(runner.calls, isEmpty);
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
        configPath:
            '${tempDirectory.path}${Platform.pathSeparator}missing.json',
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
      expect(runner.calls[1].arguments, ['check', '-c', config.absolute.path]);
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
  group('WindowsTasklistProcessInspector', () {
    test(
      'detects sing-box from stdout and uses exact tasklist arguments',
      () async {
        final _InspectorFakeRunner runner = _InspectorFakeRunner()
          ..result = const EngineCommandResult(
            exitCode: 0,
            stdout: '"sing-box.exe","1420","Console","1","24,000 K"',
          );

        final WindowsTasklistProcessInspector inspector =
            WindowsTasklistProcessInspector(
              runner: runner,
              isWindows: true,
              systemRoot: r'C:\Windows',
            );

        expect(await inspector.inspect(), EngineProcessStatus.running);
        expect(runner.calls, hasLength(1));
        expect(
          runner.calls.single.executable,
          File(r'C:\Windows\System32\tasklist.exe').absolute.path,
        );
        expect(runner.calls.single.arguments, [
          '/FI',
          'IMAGENAME eq sing-box.exe',
          '/FO',
          'CSV',
          '/NH',
        ]);
        expect(runner.calls.single.timeout, const Duration(seconds: 3));
      },
    );

    test('does not detect a process from stderr', () async {
      final _InspectorFakeRunner runner = _InspectorFakeRunner()
        ..result = const EngineCommandResult(
          exitCode: 0,
          stdout:
              'INFO: No tasks are running which match the specified criteria.',
          stderr: '"sing-box.exe","1420","Console","1","24,000 K"',
        );

      final WindowsTasklistProcessInspector inspector =
          WindowsTasklistProcessInspector(
            runner: runner,
            isWindows: true,
            systemRoot: r'C:\Windows',
          );

      expect(await inspector.inspect(), EngineProcessStatus.notRunning);
    });

    test('returns unavailable when the command times out', () async {
      final _InspectorFakeRunner runner = _InspectorFakeRunner()
        ..result = const EngineCommandResult(exitCode: -2, timedOut: true);

      final WindowsTasklistProcessInspector inspector =
          WindowsTasklistProcessInspector(
            runner: runner,
            isWindows: true,
            systemRoot: r'C:\Windows',
          );

      expect(await inspector.inspect(), EngineProcessStatus.unavailable);
    });

    test('returns unavailable for a nonzero exit code', () async {
      final _InspectorFakeRunner runner = _InspectorFakeRunner()
        ..result = const EngineCommandResult(exitCode: 1);

      final WindowsTasklistProcessInspector inspector =
          WindowsTasklistProcessInspector(
            runner: runner,
            isWindows: true,
            systemRoot: r'C:\Windows',
          );

      expect(await inspector.inspect(), EngineProcessStatus.unavailable);
    });

    test('returns unavailable when the runner throws', () async {
      final _InspectorFakeRunner runner = _InspectorFakeRunner()
        ..shouldThrow = true;

      final WindowsTasklistProcessInspector inspector =
          WindowsTasklistProcessInspector(
            runner: runner,
            isWindows: true,
            systemRoot: r'C:\Windows',
          );

      expect(await inspector.inspect(), EngineProcessStatus.unavailable);
    });

    test('returns unavailable when SystemRoot is missing', () async {
      final _InspectorFakeRunner runner = _InspectorFakeRunner();

      final WindowsTasklistProcessInspector inspector =
          WindowsTasklistProcessInspector(
            runner: runner,
            isWindows: true,
            systemRoot: '',
          );

      expect(await inspector.inspect(), EngineProcessStatus.unavailable);
      expect(runner.calls, isEmpty);
    });

    test('does not invoke the runner outside Windows', () async {
      final _InspectorFakeRunner runner = _InspectorFakeRunner();

      final WindowsTasklistProcessInspector inspector =
          WindowsTasklistProcessInspector(runner: runner, isWindows: false);

      expect(await inspector.inspect(), EngineProcessStatus.unavailable);
      expect(runner.calls, isEmpty);
    });
  });
}

const String _testExecutableContents = 'test executable placeholder';

String get _testExecutableSha256 =>
    sha256.convert(utf8.encode(_testExecutableContents)).toString();

class _FakeProcessInspector implements EngineProcessInspector {
  EngineProcessStatus status = EngineProcessStatus.notRunning;
  bool shouldThrow = false;

  @override
  Future<EngineProcessStatus> inspect() async {
    if (shouldThrow) throw StateError('simulated process inspection failure');
    return status;
  }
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

class _InspectorFakeRunner implements EngineCommandRunner {
  final List<_InspectorRecordedCall> calls = [];
  EngineCommandResult result = const EngineCommandResult(exitCode: 0);
  bool shouldThrow = false;

  @override
  Future<EngineCommandResult> run(
    String executable,
    List<String> arguments, {
    required Duration timeout,
  }) async {
    calls.add(
      _InspectorRecordedCall(executable, List<String>.from(arguments), timeout),
    );

    if (shouldThrow) {
      throw const FormatException('simulated runner failure');
    }

    return result;
  }
}

class _InspectorRecordedCall {
  const _InspectorRecordedCall(this.executable, this.arguments, this.timeout);

  final String executable;
  final List<String> arguments;
  final Duration timeout;
}
