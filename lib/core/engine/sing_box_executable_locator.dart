import 'dart:io';

/// Finds the sing-box executable shipped with the StableLink application.
///
/// Packaged builds place the executable beside the application executable
/// or in the application's third_party directory.
class SingBoxExecutableLocator {
  const SingBoxExecutableLocator({
    this.searchDirectories,
    this.executableName,
    this.platformDirectory,
  });

  /// Optional search roots, primarily for deterministic tests.
  final List<String>? searchDirectories;

  /// Optional executable filename, primarily for deterministic tests.
  final String? executableName;

  /// Optional platform folder, primarily for deterministic tests.
  final String? platformDirectory;

  Future<String?> locate() async {
    final String? selectedPlatformDirectory =
        platformDirectory ?? _defaultPlatformDirectory();
    if (selectedPlatformDirectory == null) return null;

    final String selectedExecutableName =
        executableName ?? (Platform.isWindows ? 'sing-box.exe' : 'sing-box');
    final Iterable<String> roots =
        searchDirectories ?? _defaultSearchDirectories();
    final Set<String> candidates = <String>{};

    for (final String root in roots) {
      final String absoluteRoot = Directory(root).absolute.path;
      candidates.add(
        _join(absoluteRoot, <String>[
          'third_party',
          'sing-box',
          selectedPlatformDirectory,
          selectedExecutableName,
        ]),
      );
      candidates.add(_join(absoluteRoot, <String>[selectedExecutableName]));
    }

    for (final String candidate in candidates) {
      final File file = File(candidate);
      if (await file.exists()) return file.absolute.path;
    }
    return null;
  }

  String? _defaultPlatformDirectory() {
    if (Platform.isWindows) return 'windows-x64';
    return null;
  }

  /// Only the application executable directory is trusted as the default root.
  /// The current working directory and arbitrary ancestors are never searched.
  List<String> _defaultSearchDirectories() {
    return <String>[File(Platform.resolvedExecutable).parent.path];
  }

  String _join(String root, List<String> segments) {
    final String separator = Platform.pathSeparator;
    String result = root;
    for (final String segment in segments) {
      if (result.endsWith(separator)) {
        result = '$result$segment';
      } else {
        result = '$result$separator$segment';
      }
    }
    return result;
  }
}
