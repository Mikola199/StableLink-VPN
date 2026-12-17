import 'dart:async';
import 'dart:convert';
import 'dart:io';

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
  @override
  Future<EngineCommandResult> run(
    String executable,
    List<String> arguments, {
    required Duration timeout,
  }) async {
    Process process;
    try {
      process = await Process.start(
        executable,
        arguments,
        runInShell: false,
      );
    } on ProcessException {
      return const EngineCommandResult(exitCode: -1);
    } on ArgumentError {
      return const EngineCommandResult(exitCode: -1);
    }

    final Future<String> stdoutFuture =
        process.stdout.transform(const Utf8Decoder(allowMalformed: true)).join();
    final Future<String> stderrFuture =
        process.stderr.transform(const Utf8Decoder(allowMalformed: true)).join();

    try {
      final int exitCode = await process.exitCode.timeout(timeout);
      final String stdout = await stdoutFuture;
      final String stderr = await stderrFuture;
      return EngineCommandResult(
        exitCode: exitCode,
        stdout: stdout,
        stderr: stderr,
      );
    } on TimeoutException {
      process.kill();
      try {
        await process.exitCode.timeout(const Duration(seconds: 2));
      } on TimeoutException {
        // The child did not stop promptly. The caller receives a safe timeout.
      }
      return const EngineCommandResult(exitCode: -2, timedOut: true);
    } on ProcessException {
      return const EngineCommandResult(exitCode: -1);
    }
  }
}

enum EngineDiagnosticsStatus {
  ready,
  binaryNotFound,
  versionCheckFailed,
  configNotFound,
  configTooLarge,
  configRejected,
  commandTimedOut,
}

class EngineDiagnosticsResult {
  const EngineDiagnosticsResult({
    required this.status,
    required this.message,
    this.version,
  });

  final EngineDiagnosticsStatus status;
  final String message;
  final String? version;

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
    this.commandTimeout = const Duration(seconds: 8),
    this.maxConfigBytes = 2 * 1024 * 1024,
  }) : _runner = runner ?? IoEngineCommandRunner();

  final EngineCommandRunner _runner;
  final Duration commandTimeout;
  final int maxConfigBytes;

  Future<EngineDiagnosticsResult> inspect({
    required String executablePath,
    String? configPath,
  }) async {
    final String requestedExecutable = executablePath.trim();
    if (requestedExecutable.isEmpty ||
        !await File(requestedExecutable).exists()) {
      return const EngineDiagnosticsResult(
        status: EngineDiagnosticsStatus.binaryNotFound,
        message: 'Исполняемый файл sing-box не найден.',
      );
    }

    final String executable = File(requestedExecutable).absolute.path;
    String? normalizedConfigPath;
    if (configPath != null) {
      final String candidate = configPath.trim();
      if (candidate.isEmpty) {
        return const EngineDiagnosticsResult(
          status: EngineDiagnosticsStatus.configNotFound,
          message: 'Файл конфигурации не выбран.',
        );
      }
      final File configFile = File(candidate);
      if (!await configFile.exists()) {
        return const EngineDiagnosticsResult(
          status: EngineDiagnosticsStatus.configNotFound,
          message: 'Файл конфигурации не найден.',
        );
      }
      final int configLength;
      try {
        configLength = await configFile.length();
      } on FileSystemException {
        return const EngineDiagnosticsResult(
          status: EngineDiagnosticsStatus.configNotFound,
          message: 'Не удалось прочитать файл конфигурации.',
        );
      }
      if (configLength <= 0 || configLength > maxConfigBytes) {
        return const EngineDiagnosticsResult(
          status: EngineDiagnosticsStatus.configTooLarge,
          message: 'Размер конфигурации недопустим (максимум 2 МБ).',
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
      return const EngineDiagnosticsResult(
        status: EngineDiagnosticsStatus.commandTimedOut,
        message: 'Проверка sing-box превысила допустимое время.',
      );
    }
    if (versionResult.exitCode != 0) {
      return const EngineDiagnosticsResult(
        status: EngineDiagnosticsStatus.versionCheckFailed,
        message: 'Не удалось проверить исполняемый файл sing-box.',
      );
    }

    final String? version = _extractVersion(
      '${versionResult.stdout}\n${versionResult.stderr}',
    );
    if (version == null) {
      return const EngineDiagnosticsResult(
        status: EngineDiagnosticsStatus.versionCheckFailed,
        message: 'Файл не распознан как sing-box.',
      );
    }
    if (normalizedConfigPath == null) {
      return EngineDiagnosticsResult(
        status: EngineDiagnosticsStatus.ready,
        message: 'Исполняемый файл sing-box доступен.',
        version: version,
      );
    }

    final EngineCommandResult configResult = await _runner.run(
      executable,
      ['check', '-c', normalizedConfigPath],
      timeout: commandTimeout,
    );
    if (configResult.timedOut) {
      return const EngineDiagnosticsResult(
        status: EngineDiagnosticsStatus.commandTimedOut,
        message: 'Проверка конфигурации превысила допустимое время.',
      );
    }
    if (configResult.exitCode != 0) {
      // Raw stderr is intentionally not surfaced: parser output may contain
      // sensitive values or local filesystem paths.
      return EngineDiagnosticsResult(
        status: EngineDiagnosticsStatus.configRejected,
        message: 'sing-box отклонил конфигурацию. Проверьте её формат.',
        version: version,
      );
    }

    return EngineDiagnosticsResult(
      status: EngineDiagnosticsStatus.ready,
      message: 'sing-box и конфигурация прошли предварительную проверку.',
      version: version,
    );
  }

  String? _extractVersion(String output) {
    final RegExpMatch? match = RegExp(
      r'sing-box\s+version\s+([A-Za-z0-9.+_-]+)',
      caseSensitive: false,
    ).firstMatch(output);
    return match?.group(1);
  }
}
