import 'package:args/args.dart';

const appVersion = '1.0.0';

enum ThemePreference {
  auto,
  light,
  dark,
}

class const CliOptions({
    required final List<String> packages,
    required final String path,
    required final int port,
    required final bool showHelp,
    required final bool showVersion,
    required final ThemePreference theme,
  }) {}

class CliArgsParser() {
  static String get usage => buildParser().usage;

  static ArgParser buildParser() {
    return ArgParser()
      ..addFlag(
        'help',
        abbr: 'h',
        help: 'Show this help message and exit.',
        negatable: false,
      )
      ..addFlag(
        'version',
        abbr: 'v',
        help: 'Show the version and exit.',
        negatable: false,
      )
      ..addOption(
        'path',
        abbr: 'p',
        defaultsTo: '.',
        help: 'Path to the Dart workspace root containing pubspec.yaml.',
      )
      ..addOption(
        'theme',
        abbr: 't',
        allowed: const ['auto', 'light', 'dark'],
        defaultsTo: 'auto',
        help: 'Console color theme (auto, light, or dark).',
      )
      ..addMultiOption(
        'package',
        abbr: 'P',
        help: 'Package name(s) to run. Skips the interactive selection prompt.',
      )
      ..addOption(
        'port',
        defaultsTo: '8080',
        help: 'Preferred port for the Jaspr web server (falls back to an open port if busy).',
      );
  }

  static CliOptions parse(List<String> arguments) {
    final parser = buildParser();
    final results = parser.parse(arguments);

    final themeStr = results['theme'] as String;
    final theme = switch (themeStr) {
      'light' => ThemePreference.light,
      'dark' => ThemePreference.dark,
      _ => ThemePreference.auto,
    };

    final portStr = results['port'] as String;
    final port = int.tryParse(portStr);
    if (port == null || port < 0 || port > 65535) {
      throw FormatException('Invalid port number: $portStr');
    }

    return CliOptions(
      packages: List<String>.unmodifiable(results['package'] as List<String>),
      path: results['path'] as String,
      port: port,
      showHelp: results['help'] as bool,
      showVersion: results['version'] as bool,
      theme: theme,
    );
  }
}
