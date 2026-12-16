import 'dart:async';
import 'dart:io';

import 'package:interactive_console/interactive_console.dart';
import 'package:run_builder/src/cli/cli_args.dart';
import 'package:run_builder/src/console/run_builder_app.dart';
import 'package:run_builder/src/workspace/workspace_scanner.dart';

Future<void> main(List<String> arguments) async {
  final CliOptions options;
  final parser = CliArgsParser();
  try {
    options = parser.parse(arguments);
  } on FormatException catch (e) {
    stderr.writeln('Error: ${e.message}');
    stderr.writeln();
    stderr.writeln(parser.usage);
    exitCode = 64;
    return;
  }

  if (options.showHelp) {
    stdout.writeln('run_builder - Run build_runner across workspace packages');
    stdout.writeln();
    stdout.writeln('Usage: run_builder [options]');
    stdout.writeln();
    stdout.writeln(parser.usage);
    exitCode = 0;
    return;
  }

  if (options.showVersion) {
    stdout.writeln('run_builder $appVersion');
    exitCode = 0;
    return;
  }

  final WorkspaceInfo workspace;
  try {
    workspace = WorkspaceScanner().scan(options.path);
  } on WorkspaceException catch (e) {
    stderr.writeln('Error: ${e.message}');
    exitCode = 1;
    return;
  }

  final theme = resolveConsoleTheme(options.theme);

  List<WorkspacePackage>? initialPackages;
  if (options.packages.isNotEmpty) {
    final requested = options.packages.toSet();
    final selectedPackages = workspace.packages
        .where((pkg) => requested.contains(pkg.name))
        .toList();
    final foundNames = selectedPackages.map((p) => p.name).toSet();
    final missing = requested.difference(foundNames);
    if (missing.isNotEmpty) {
      stderr.writeln(
        'Error: Package(s) not found in workspace: ${missing.join(', ')}',
      );
      exitCode = 1;
      return;
    }
    initialPackages = selectedPackages;
  }

  await runConsoleApp(
    RunBuilderApp(
      initialPackages: initialPackages,
      maxWidth: options.maxWidth,
      port: options.port,
      theme: theme,
      workspace: workspace,
    ),
    theme: theme,
  );
}
