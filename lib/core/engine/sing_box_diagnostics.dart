import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'sing_box_executable_locator.dart';

/// Result of running one command without exposing raw output to the UI/logs.
class EngineCommandResult {
  const EngineCommandResult({
    required this.exitCode,
    this.stdout = '',
    this.stderr = '',
    this.timedOut = false,
  });

  final int exitCode;
  final String stdout;
  final String stderr;
  final bool timedOut;
}

/// Narrow process boundary so diagnostics can be tested without a real binary.
abstract interface class EngineCommandRunner {
  Future<EngineCommandResult> run(
    String executable,
    List<String> arguments, {
    required Duration timeout,
  });
}

/// Starts a process directly (never through a shell) and terminates it on
/// timeout. This class is only used for `version` and `check` diagnostics;
/// it deliberately does not start a network tunnel.
class IoEngineCommandRunner implements EngineCommandRunner {
  static const int _maxCapturedOutputCharacters = 64 * 1024;

  @override
  Future<EngineCommandResult> run(
    String executable,
    List<String> arguments, {
    required Duration timeout,
  }) async {
    if (timeout <= Duration.zero) {
      throw ArgumentError.value(timeout, 'timeout', 'Must be positive');
    }

    final Process process;
    try {
      process = await Process.start(executable, arguments, runInShell: false);
    } on ProcessException {
      return const EngineCommandResult(exitCode: -1);
    } on ArgumentError {
      return const EngineCommandResult(exitCode: -1);
    }

    final _EngineOutputCapture stdoutCapture = _EngineOutputCapture(
      process.stdout,
      _maxCapturedOutputCharacters,
    );
    final _EngineOutputCapture stderrCapture = _EngineOutputCapture(
      process.stderr,
      _maxCapturedOutputCharacters,
    );

    try {
      final List<Object> results = await Future.wait<Object>(<Future<Object>>[
        process.exitCode,
        stdoutCapture.result,
        stderrCapture.result,
      ], eagerError: true).timeout(timeout);

      return EngineCommandResult(
        exitCode: results[0] as int,
        stdout: results[1] as String,
        stderr: results[2] as String,
      );
    } on TimeoutException {
      await _stopAndCleanUp(process, stdoutCapture, stderrCapture);
      return const EngineCommandResult(exitCode: -2, timedOut: true);
    } on Exception {
      await _stopAndCleanUp(process, stdoutCapture, stderrCapture);
      return const EngineCommandResult(exitCode: -1);
    }
  }

  Future<void> _stopAndCleanUp(
    Process process,
    _EngineOutputCapture stdoutCapture,
    _EngineOutputCapture stderrCapture,
  ) async {
    try {
      process.kill();
    } on ProcessException {
      // The process may already have exited.
    }

    await Future.wait<void>(<Future<void>>[
      stdoutCapture.cancel(),
      stderrCapture.cancel(),
      _waitForExit(process),
    ]).timeout(const Duration(seconds: 2), onTimeout: () => <void>[]);
  }

  Future<void> _waitForExit(Process process) async {
    try {
      await process.exitCode;
    } on Exception {
      // Cleanup must not hide the original command failure.
    }
  }
}

class _EngineOutputCapture {
  _EngineOutputCapture(Stream<List<int>> stream, int limit) {
    int remaining = limit;
    final StringBuffer buffer = StringBuffer();

    _subscription = stream
        .transform(const Utf8Decoder(allowMalformed: true))
        .listen(
          (String chunk) {
            if (remaining <= 0) return;
            final int length = chunk.length < remaining
                ? chunk.length
                : remaining;
            buffer.write(chunk.substring(0, length));
            remaining -= length;
          },
          onError: (Object error, StackTrace stackTrace) {
            if (!_result.isCompleted) {
              _result.completeError(error, stackTrace);
            }
          },
          onDone: () {
            if (!_result.isCompleted) {
              _result.complete(buffer.toString());
            }
          },
          cancelOnError: true,
        );
  }

  final Completer<String> _result = Completer<String>();
  late final StreamSubscription<String> _subscription;

  Future<String> get result => _result.future;

  Future<void> cancel() async {
    try {
      await _subscription.cancel();
    } on Exception {
      // Best-effort cleanup.
    }
  }
}

enum EngineDiagnosticsStatus {
  ready,
  binaryNotFound,
  binaryIntegrityCheckFailed,
  versionCheckFailed,
  configNotFound,
  configTooLarge,
  configRejected,
  commandTimedOut,
}

/// Read-only observation of whether a sing-box process is present.
/// This is process presence only; it does not imply an active network session.
enum EngineProcessStatus { running, notRunning, unavailable }

abstract interface class EngineProcessInspector {
  Future<EngineProcessStatus> inspect();
}

/// Windows implementation that reads the process list without starting,
/// stopping, or communicating with sing-box.
class WindowsTasklistProcessInspector implements EngineProcessInspector {
  const WindowsTasklistProcessInspector({
    this.timeout = const Duration(seconds: 3),
    this._runner,
    this.isWindows,
    this.systemRoot,
  });

  final Duration timeout;
  final EngineCommandRunner? _runner;
  final bool? isWindows;
  final String? systemRoot;

  @override
  Future<EngineProcessStatus> inspect() async {
    if (!(isWindows ?? Platform.isWindows) || timeout <= Duration.zero) {
      return EngineProcessStatus.unavailable;
    }

    final String? root = (systemRoot ?? Platform.environment['SystemRoot'])
        ?.trim();
    if (root == null || root.isEmpty) {
      return EngineProcessStatus.unavailable;
    }

    final String tasklistPath = File(
      '$root${Platform.pathSeparator}System32'
      '${Platform.pathSeparator}tasklist.exe',
    ).absolute.path;

    try {
      final EngineCommandResult result =
          await (_runner ?? IoEngineCommandRunner()).run(
            tasklistPath,
            const <String>[
              '/FI',
              'IMAGENAME eq sing-box.exe',
              '/FO',
              'CSV',
              '/NH',
            ],
            timeout: timeout,
          );

      if (result.timedOut || result.exitCode != 0) {
        return EngineProcessStatus.unavailable;
      }

      return parseTasklistOutput(result.stdout);
    } on Exception {
      return EngineProcessStatus.unavailable;
    }
  }

  /// Parses the CSV row emitted by `tasklist /FO CSV /NH`.
  static EngineProcessStatus parseTasklistOutput(String output) {
    final bool found = RegExp(
      r'^\s*"sing-box\.exe"\s*,',
      caseSensitive: false,
      multiLine: true,
    ).hasMatch(output);
    return found ? EngineProcessStatus.running : EngineProcessStatus.notRunning;
  }
}

class EngineDiagnosticsResult {
  const EngineDiagnosticsResult({
    required this.status,
    required this.message,
    this.version,
    this.executablePath,
    this.processStatus = EngineProcessStatus.unavailable,
  });

  final EngineDiagnosticsStatus status;
  final String message;
  final String? version;
  final String? executablePath;
  final EngineProcessStatus processStatus;

  bool get isProcessRunning => processStatus == EngineProcessStatus.running;

  bool get isReady => status == EngineDiagnosticsStatus.ready;
}

/// Performs safe preflight checks for a local sing-box executable.
///
/// It verifies the executable version and optionally validates a config with
/// `sing-box check -c <path>`. It never invokes `sing-box run`, changes routes,
/// changes DNS, installs drivers, or requests elevation.
class SingBoxDiagnostics {
  SingBoxDiagnostics({
    EngineCommandRunner? runner,
    this._executableLocator = const SingBoxExecutableLocator(),
    EngineProcessInspector? processInspector,
    this.commandTimeout = const Duration(seconds: 8),
    this.maxConfigBytes = 2 * 1024 * 1024,
    this.expectedExecutableSha256 =
        '60B7336156E510111D69EBE58A82D3CEF4F96450EE1C4AA65927BD2C4BF4F663',
  }) : _runner = runner ?? IoEngineCommandRunner(),

       _processInspector =
           processInspector ?? const WindowsTasklistProcessInspector();

  final EngineCommandRunner _runner;
  final SingBoxExecutableLocator _executableLocator;
  final EngineProcessInspector _processInspector;
  final Duration commandTimeout;
  final int maxConfigBytes;
  final String expectedExecutableSha256;

  Future<EngineDiagnosticsResult> inspect({
    String? executablePath,
    String? configPath,
  }) async {
    // Process presence is checked independently from binary/version checks.
    // It is read-only and must never be interpreted as connection status.
    final EngineProcessStatus processStatus = await _readProcessStatus();

    // An explicit path is retained for tests and controlled overrides.
    // Otherwise, discover the bundled executable relative to the app/project.
    final String? locatedExecutable = executablePath == null
        ? await _executableLocator.locate()
        : executablePath.trim();
    if (locatedExecutable == null ||
        locatedExecutable.isEmpty ||
        !await File(locatedExecutable).exists()) {
      return EngineDiagnosticsResult(
        status: EngineDiagnosticsStatus.binaryNotFound,
        message: 'Исполняемый файл sing-box не найден.',
        processStatus: processStatus,
      );
    }

    final String executable = File(locatedExecutable).absolute.path;

    // Fail closed: never execute a binary that differs from the pinned file.
    final String expectedHash = expectedExecutableSha256.trim().toLowerCase();
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(expectedHash)) {
      return EngineDiagnosticsResult(
        status: EngineDiagnosticsStatus.binaryIntegrityCheckFailed,
        message: 'Не удалось подтвердить целостность файла sing-box.',
        executablePath: executable,
        processStatus: processStatus,
      );
    }

    final String actualHash;
    try {
      actualHash = (await sha256.bind(File(executable).openRead()).first)
          .toString();
    } on FileSystemException {
      return EngineDiagnosticsResult(
        status: EngineDiagnosticsStatus.binaryIntegrityCheckFailed,
        message: 'Не удалось прочитать файл sing-box для проверки целостности.',
        executablePath: executable,
        processStatus: processStatus,
      );
    }

    if (actualHash.toLowerCase() != expectedHash) {
      return EngineDiagnosticsResult(
        status: EngineDiagnosticsStatus.binaryIntegrityCheckFailed,
        message: 'Контрольная сумма файла sing-box не совпадает.',
        executablePath: executable,
        processStatus: processStatus,
      );
    }

    String? normalizedConfigPath;
    if (configPath != null) {
      final String candidate = configPath.trim();
      if (candidate.isEmpty) {
        return EngineDiagnosticsResult(
          status: EngineDiagnosticsStatus.configNotFound,
          message: 'Файл конфигурации не выбран.',
          processStatus: processStatus,
        );
      }
      final File configFile = File(candidate);
      if (!await configFile.exists()) {
        return EngineDiagnosticsResult(
          status: EngineDiagnosticsStatus.configNotFound,
          message: 'Файл конфигурации не найден.',
          processStatus: processStatus,
        );
      }
      final int configLength;
      try {
        configLength = await configFile.length();
      } on FileSystemException {
        return EngineDiagnosticsResult(
          status: EngineDiagnosticsStatus.configNotFound,
          message: 'Не удалось прочитать файл конфигурации.',
          processStatus: processStatus,
        );
      }
      if (configLength <= 0 || configLength > maxConfigBytes) {
        return EngineDiagnosticsResult(
          status: EngineDiagnosticsStatus.configTooLarge,
          message: 'Размер конфигурации недопустим (максимум 2 МБ).',
          processStatus: processStatus,
        );
      }
      normalizedConfigPath = configFile.absolute.path;
    }

    final EngineCommandResult versionResult = await _runner.run(
      executable,
      const ['version'],
      timeout: commandTimeout,
    );
    if (versionResult.timedOut) {
      return EngineDiagnosticsResult(
        status: EngineDiagnosticsStatus.commandTimedOut,
        message: 'Проверка sing-box превысила допустимое время.',
        executablePath: executable,
        processStatus: processStatus,
      );
    }
    if (versionResult.exitCode != 0) {
      return EngineDiagnosticsResult(
        status: EngineDiagnosticsStatus.versionCheckFailed,
        message: 'Не удалось проверить исполняемый файл sing-box.',
        executablePath: executable,
        processStatus: processStatus,
      );
    }

    final String? version = _extractVersion(
      '${versionResult.stdout}\n${versionResult.stderr}',
    );
    if (version == null) {
      return EngineDiagnosticsResult(
        status: EngineDiagnosticsStatus.versionCheckFailed,
        message: 'Файл не распознан как sing-box.',
        executablePath: executable,
        processStatus: processStatus,
      );
    }
    if (normalizedConfigPath == null) {
      return EngineDiagnosticsResult(
        status: EngineDiagnosticsStatus.ready,
        message: 'Исполняемый файл sing-box доступен.',
        version: version,
        executablePath: executable,
        processStatus: processStatus,
      );
    }

    final EngineCommandResult configResult = await _runner.run(executable, [
      'check',
      '-c',
      normalizedConfigPath,
    ], timeout: commandTimeout);
    if (configResult.timedOut) {
      return EngineDiagnosticsResult(
        status: EngineDiagnosticsStatus.commandTimedOut,
        message: 'Проверка конфигурации превысила допустимое время.',
        version: version,
        executablePath: executable,
        processStatus: processStatus,
      );
    }
    if (configResult.exitCode != 0) {
      // Raw stderr is intentionally not surfaced: parser output may contain
      // sensitive values or local filesystem paths.
      return EngineDiagnosticsResult(
        status: EngineDiagnosticsStatus.configRejected,
        message: 'sing-box отклонил конфигурацию. Проверьте её формат.',
        version: version,
        executablePath: executable,
        processStatus: processStatus,
      );
    }

    return EngineDiagnosticsResult(
      status: EngineDiagnosticsStatus.ready,
      message: 'sing-box и конфигурация прошли предварительную проверку.',
      version: version,
      executablePath: executable,
      processStatus: processStatus,
    );
  }

  Future<EngineProcessStatus> _readProcessStatus() async {
    try {
      return await _processInspector.inspect();
    } catch (_) {
      // Process-list diagnostics are optional and must not fail engine checks.
      return EngineProcessStatus.unavailable;
    }
  }

  String? _extractVersion(String output) {
    final RegExpMatch? match = RegExp(
      r'sing-box\s+version\s+([A-Za-z0-9.+_-]+)',
      caseSensitive: false,
    ).firstMatch(output);
    return match?.group(1);
  }
}
