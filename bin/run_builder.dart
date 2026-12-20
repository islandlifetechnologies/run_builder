import 'dart:async';
import 'dart:io';

import 'package:cli_update/cli_update.dart';
import 'package:interactive_console/interactive_console.dart';
import 'package:run_builder/src/cli/cli_args.dart';
import 'package:run_builder/src/cli/exit_runner.dart';
import 'package:run_builder/src/cli/pubspec.dart';
import 'package:run_builder/src/config/resolved_run_config.dart';
import 'package:run_builder/src/config/template_processor.dart';
import 'package:run_builder/src/console/run_builder_app.dart';
import 'package:run_builder/src/engine/package_run_manager.dart';
import 'package:run_builder/src/workspace/workspace_scanner.dart';

Future<void> main(List<String> arguments) async {
  final CliOptions options;
  const parser = CliArgsParser();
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
    stdout.writeln('run_builder - Config-driven runner dashboard');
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

  final ResolvedRunConfig resolved;
  try {
    resolved = loadResolvedConfig(configPath: options.configPath);
  } on ConfigException catch (e) {
    stderr.writeln('Error: ${e.message}');
    exitCode = 1;
    return;
  } on WorkspaceException catch (e) {
    stderr.writeln('Error: ${e.message}');
    exitCode = 1;
    return;
  }

  final loaded = resolved.loaded;
  if (loaded.createdExample) {
    stdout.writeln('Created ${loaded.config.path} with defaults.');
  }
  if (loaded.warning != null) {
    stderr.writeln('Warning: ${loaded.warning}');
  }

  final workspace = resolved.workspace;
  final runnersByPackagePath = resolved.runnersByPackagePath;
  final validationErrors = resolved.validationErrors;

  if (validationErrors.isNotEmpty) {
    for (final err in validationErrors) {
      stderr.writeln('Error: $err');
    }
    exitCode = 1;
    return;
  }

  final updateChecker = UpdateChecker.fromPubspec(pubspec);
  UpdateCheckResult? updateResult;
  final updateFuture = Future<UpdateCheckResult?>(() async {
    try {
      final result = await updateChecker.check();
      updateResult = result;
      return result;
    } catch (_) {
      return null;
    }
  });
  unawaited(updateFuture);

  if (options.exit) {
    final manager = PackageRunManager(
      autorun: true,
      exitMode: true,
      historyLimit: loaded.config.history,
      packages: workspace.packages,
      runnersByPackagePath: runnersByPackagePath,
      workspaceRoot: workspace.rootPath,
    );
    exitCode = await runOnceAndReport(manager);
    if (updateResult?.updateAvailable ?? false) {
      stdout.writeln();
      stdout.writeln(updateChecker.formatUpdateMessage(updateResult!));
    }
    return;
  }

  const builtinKeys = {
    'p': 'Pause',
    'q': 'Soft Quit',
    'Q': 'Force Quit',
    'r': 'Refresh',
    'R': 'Reload Config',
    'u': 'Unpause',
  };
  for (final entry in builtinKeys.entries) {
    for (final runners in runnersByPackagePath.values) {
      final overriding = runners.where((r) => r.hotkey?.key == entry.key);
      if (overriding.isNotEmpty) {
        stdout.writeln(
          "Notice: hotkey '${entry.key}' overridden by runner "
          "'${overriding.first.id}'; built-in ${entry.value} disabled.",
        );
        break;
      }
    }
  }

  final effectiveAutorun = options.autorun ?? loaded.config.autorun;
  final theme = resolveConsoleTheme(loaded.config.theme);

  await runConsoleApp(
    RunBuilderApp(
      autorun: effectiveAutorun,
      configPath: loaded.config.path,
      historyLimit: loaded.config.history,
      maxWidth: loaded.config.maxWidth,
      packages: workspace.packages,
      port: loaded.config.port,
      runnersByPackagePath: runnersByPackagePath,
      theme: theme,
      updateCheck: updateFuture,
      workspaceRoot: workspace.rootPath,
    ),
    theme: theme,
  );

  if (updateResult?.updateAvailable ?? false) {
    stdout.writeln();
    stdout.writeln(updateChecker.formatUpdateMessage(updateResult!));
  }
}
