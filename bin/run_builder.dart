import 'dart:async';
import 'dart:io';

import 'package:interactive_console/interactive_console.dart';
import 'package:run_builder/src/cli/cli_args.dart';
import 'package:run_builder/src/console/run_builder_app.dart';
import 'package:run_builder/src/runner/build_runner_manager.dart';
import 'package:run_builder/src/web/web_server.dart';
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

  List<WorkspacePackage> selectedPackages;
  if (options.packages.isNotEmpty) {
    final requested = options.packages.toSet();
    selectedPackages = workspace.packages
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
  } else {
    List<WorkspacePackage>? chosen;
    await runConsoleApp(
      Navigator(
        home: PackageSelectorScreen(
          onComplete: (selected) => chosen = selected,
          packages: workspace.packages,
          workspaceRoot: workspace.rootPath,
        ),
      ),
      theme: theme,
    );
    if (chosen == null || chosen!.isEmpty) {
      return;
    }
    selectedPackages = chosen!;
  }

  final manager = BuildRunnerManager(packages: selectedPackages);
  final webServer = RunBuilderWebServer(
    isDark: theme.name == 'dark',
    manager: manager,
    workspaceRoot: workspace.rootPath,
  );

  await webServer.start(preferredPort: options.port);
  unawaited(manager.startAll());

  try {
    await runConsoleApp(
      Navigator(
        home: RunnerDashboardScreen(
          manager: manager,
          maxWidth: options.maxWidth,
          serverUrl: webServer.url,
          workspaceRoot: workspace.rootPath,
        ),
      ),
      theme: theme,
    );
  } finally {
    await manager.forceQuit();
    await webServer.close();
    manager.dispose();
  }
}
