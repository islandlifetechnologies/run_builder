import 'package:args/args.dart';

const String appVersion = '1.0.0';

enum ThemePreference {
  auto,
  light,
  dark,
}

class CliOptions {
  CliOptions({
    required this.showHelp,
    required this.showVersion,
    required this.path,
    required this.theme,
    required this.packages,
    required this.port,
  });

  final bool showHelp;
  final bool showVersion;
  final String path;
  final ThemePreference theme;
  final List<String> packages;
  final int port;
}

class CliArgsParser {
  static ArgParser buildParser() {
    return ArgParser()
      ..addFlag(
        'help',
        abbr: 'h',
        negatable: false,
        help: 'Show this help message and exit.',
      )
      ..addFlag(
        'version',
        abbr: 'v',
        negatable: false,
        help: 'Show the version and exit.',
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
      showHelp: results['help'] as bool,
      showVersion: results['version'] as bool,
      path: results['path'] as String,
      theme: theme,
      packages: List<String>.unmodifiable(results['package'] as List<String>),
      port: port,
    );
  }

  static String get usage => buildParser().usage;
}
