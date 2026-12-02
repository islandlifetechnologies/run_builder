import 'package:args/args.dart';

const appVersion = '1.0.0';

enum ThemePreference { auto, light, dark }

class const CliOptions({
  required final int maxWidth,
  required final List<String> packages,
  required final String path,
  required final int port,
  required final bool showHelp,
  required final bool showVersion,
  required final ThemePreference theme,
}) {}

class const CliArgsParser() {
  String get usage => buildParser().usage;

  ArgParser buildParser() {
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
        defaultsTo: '0',
        help: 'Port for the Jaspr web server (0 for a random available port).',
      )
      ..addOption(
        'max-width',
        abbr: 'w',
        defaultsTo: '120',
        help: 'Maximum console window width in characters (-1 for full width).',
      );
  }

  CliOptions parse(List<String> arguments) {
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

    final maxWidthStr = results['max-width'] as String;
    final maxWidth = int.tryParse(maxWidthStr);
    if (maxWidth == null || (maxWidth != -1 && maxWidth <= 0)) {
      throw FormatException('Invalid max-width: $maxWidthStr');
    }

    return CliOptions(
      maxWidth: maxWidth,
      packages: List<String>.unmodifiable(results['package'] as List<String>),
      path: results['path'] as String,
      port: port,
      showHelp: results['help'] as bool,
      showVersion: results['version'] as bool,
      theme: theme,
    );
  }
}
