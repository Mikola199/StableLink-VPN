import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:stablelink_vpn/core/engine/sing_box_diagnostics.dart';

Future<File> _findDartExecutable() async {
  final String executableName = Platform.isWindows ? 'dart.exe' : 'dart';

  Directory current = File(Platform.resolvedExecutable).parent;

  for (int level = 0; level < 12; level++) {
    final File candidate = File(
      '${current.path}${Platform.pathSeparator}cache'
      '${Platform.pathSeparator}dart-sdk'
      '${Platform.pathSeparator}bin'
      '${Platform.pathSeparator}$executableName',
    );

    if (await candidate.exists()) {
      return candidate;
    }

    final Directory parent = current.parent;

    if (parent.path == current.path) {
      break;
    }

    current = parent;
  }

  throw StateError(
    'Dart SDK executable was not found from '
    '${Platform.resolvedExecutable}',
  );
}

void main() {
  group('IoEngineCommandRunner integration', () {
    late Directory tempDirectory;
    late File helperScript;
    late File dartExecutable;
    late IoEngineCommandRunner runner;

    setUp(() async {
      tempDirectory = await Directory.systemTemp.createTemp(
        'stablelink_process_test_',
      );

      dartExecutable = await _findDartExecutable();

      helperScript = File(
        '${tempDirectory.path}${Platform.pathSeparator}process_helper.dart',
      );

      await helperScript.writeAsString(r'''
import 'dart:async';
import 'dart:io';

Future<void> main(List<String> arguments) async {
  if (arguments.isEmpty) {
    exitCode = 64;
    return;
  }

  switch (arguments[0]) {
    case 'output':
      stdout.writeln('stdout-marker');
      stderr.writeln('stderr-marker');
      break;

    case 'flood':
      final String payload = List<String>.filled(4096, 'X').join();
      for (int i = 0; i < 128; i++) {
        stdout.write(payload);
        stderr.write(payload);
      }
      break;

    case 'sleep':
      if (arguments.length < 2) {
        exitCode = 64;
        return;
      }
      await Future<void>.delayed(const Duration(seconds: 2));
      await File(arguments[1]).writeAsString('child-finished');
      break;

    case 'hold-pipes':
      await Future<void>.delayed(const Duration(seconds: 4));
      break;

    case 'inherit-pipes':
      if (arguments.length < 3) {
        exitCode = 64;
        return;
      }
      await Process.start(
        arguments[1],
        <String>[Platform.script.toFilePath(), 'hold-pipes'],
        mode: ProcessStartMode.inheritStdio,
      );
      await File(arguments[2]).writeAsString('spawned');
      break;
    default:
      exitCode = 64;
  }
}
''');

      runner = IoEngineCommandRunner();
    });

    tearDown(() async {
      await tempDirectory.delete(recursive: true);
    });

    test('starts a real process and captures stdout and stderr', () async {
      final EngineCommandResult result = await runner.run(
        dartExecutable.path,
        <String>[helperScript.path, 'output'],
        timeout: const Duration(seconds: 15),
      );

      expect(result.exitCode, 0);
      expect(result.timedOut, isFalse);
      expect(result.stdout, contains('stdout-marker'));
      expect(result.stderr, contains('stderr-marker'));
    });

    test(
      'bounds stdout and stderr while continuing to drain both streams',
      () async {
        const int maxCapturedCharacters = 64 * 1024;

        final EngineCommandResult result = await runner.run(
          dartExecutable.path,
          <String>[helperScript.path, 'flood'],
          timeout: const Duration(seconds: 15),
        );

        expect(result.exitCode, 0);
        expect(result.timedOut, isFalse);
        expect(result.stdout.length, maxCapturedCharacters);
        expect(result.stderr.length, maxCapturedCharacters);
        expect(result.stdout, startsWith('X'));
        expect(result.stderr, startsWith('X'));
      },
    );

    test('returns a failure when executable does not exist', () async {
      final String missingExecutable =
          '${tempDirectory.path}${Platform.pathSeparator}missing-executable.exe';

      final EngineCommandResult result = await runner.run(
        missingExecutable,
        const <String>[],
        timeout: const Duration(seconds: 3),
      );

      expect(result.exitCode, -1);
      expect(result.timedOut, isFalse);
    });

    test('rejects non-positive timeouts', () async {
      for (final Duration timeout in <Duration>[
        Duration.zero,
        const Duration(milliseconds: -1),
      ]) {
        await expectLater(
          runner.run(dartExecutable.path, <String>[
            helperScript.path,
            'output',
          ], timeout: timeout),
          throwsArgumentError,
        );
      }
    });

    test('times out when a descendant keeps output pipes open', () async {
      final String markerPath =
          '${tempDirectory.path}${Platform.pathSeparator}spawned.txt';

      try {
        final EngineCommandResult result = await runner
            .run(dartExecutable.path, <String>[
              helperScript.path,
              'inherit-pipes',
              dartExecutable.path,
              markerPath,
            ], timeout: const Duration(seconds: 2))
            .timeout(const Duration(seconds: 12));

        expect(await File(markerPath).exists(), isTrue);
        expect(result.timedOut, isTrue);
        expect(result.exitCode, -2);
      } finally {
        // Allow the short-lived descendant to exit before deleting its script.
        await Future<void>.delayed(const Duration(seconds: 5));
      }
    });
    test(
      'reports timeout for a process that does not finish in time',
      () async {
        final String markerPath =
            '${tempDirectory.path}${Platform.pathSeparator}child-finished.txt';

        final EngineCommandResult result = await runner.run(
          dartExecutable.path,
          <String>[helperScript.path, 'sleep', markerPath],
          timeout: const Duration(milliseconds: 200),
        );

        expect(result.timedOut, isTrue);
        expect(result.exitCode, -2);

        await Future<void>.delayed(const Duration(milliseconds: 2300));

        expect(
          await File(markerPath).exists(),
          isFalse,
          reason: 'The child process should not continue after timeout.',
        );
      },
    );
  });
}
