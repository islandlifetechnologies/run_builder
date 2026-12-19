import 'package:args/args.dart';

const appVersion = '1.1.0';

/// Parsed command-line options for `run_builder`.
class const CliOptions({
  required final bool? autorun,
  required final String? configPath,
  required final bool exit,
  required final bool showHelp,
  required final bool showVersion,
}) {}

/// Parses CLI arguments for `run_builder`.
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
        'config',
        abbr: 'c',
        help: 'Path to the config file (defaults to ./.run_builder.yaml).',
      )
      ..addFlag(
        'autorun',
        defaultsTo: null,
        help:
            'Override the config autorun setting (runs at launch when true, '
            'or starts idle until a file changes when --no-autorun).',
      )
      ..addFlag(
        'exit',
        abbr: 'e',
        help: 'Run all runners once and exit after completion.',
        negatable: false,
      );
  }

  CliOptions parse(List<String> arguments) {
    final parser = buildParser();
    final results = parser.parse(arguments);

    if (results.rest.isNotEmpty) {
      throw FormatException(
        'Unexpected argument(s): ${results.rest.join(' ')}',
      );
    }

    final autorun = results.wasParsed('autorun')
        ? results['autorun'] as bool
        : null;

    return CliOptions(
      autorun: autorun,
      configPath: results['config'] as String?,
      exit: results['exit'] as bool,
      showHelp: results['help'] as bool,
      showVersion: results['version'] as bool,
    );
  }
}
