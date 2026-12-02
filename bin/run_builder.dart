import 'dart:async';
import 'dart:io';

import 'package:run_builder/src/cli/cli_args.dart';
import 'package:run_builder/src/console/console_theme.dart';
import 'package:run_builder/src/console/console_ui.dart';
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

  final theme = ConsoleTheme.resolve(options.theme);
  final console = ConsoleController(maxWidth: options.maxWidth, theme: theme);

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
    console.enter();
    final chosen = await console.promptPackageSelection(
      workspace.packages,
      workspace.rootPath,
    );
    if (chosen == null || chosen.isEmpty) {
      console.dispose();
      return;
    }
    selectedPackages = chosen;
  }

  console.enter();

  final manager = BuildRunnerManager(packages: selectedPackages);
  final webServer = RunBuilderWebServer(
    isDark: theme.name == 'dark',
    manager: manager,
    workspaceRoot: workspace.rootPath,
  );

  await webServer.start(preferredPort: options.port);

  void render() {
    console.renderRunnerScreen(
      lastStatusChange: manager.lastStatusChange,
      packages: manager.snapshots,
      serverUrl: webServer.url,
      softQuitting: manager.isSoftQuitting,
      workspaceRoot: workspace.rootPath,
    );
  }

  final stateSub = manager.onStateChanged.listen((_) => render());
  final doneCompleter = Completer<void>();

  Future<void> triggerSoftQuit() async {
    render();
    await manager.softQuit();
    if (!doneCompleter.isCompleted) {
      doneCompleter.complete();
    }
  }

  Future<void> triggerForceQuit() async {
    await manager.forceQuit();
    if (!doneCompleter.isCompleted) {
      doneCompleter.complete();
    }
  }

  final keySub = console.keys.listen((key) {
    switch (key) {
      case ConsoleKey.charR:
        unawaited(manager.refreshAll());
      case ConsoleKey.charC:
        unawaited(manager.cleanAndRestartAll());
      case ConsoleKey.charQ:
        unawaited(triggerSoftQuit());
      case ConsoleKey.charShiftQ:
      case ConsoleKey.ctrlC:
        unawaited(triggerForceQuit());
      default:
        break;
    }
  });

  final sigIntSub = ProcessSignal.sigint.watch().listen((_) {
    unawaited(triggerForceQuit());
  });
  final sigTermSub = ProcessSignal.sigterm.watch().listen((_) {
    unawaited(triggerForceQuit());
  });

  render();
  unawaited(manager.startAll());

  try {
    await doneCompleter.future;
  } finally {
    await sigIntSub.cancel();
    await sigTermSub.cancel();
    await keySub.cancel();
    await stateSub.cancel();
    await webServer.close();
    manager.dispose();
    console.dispose();
  }
}
