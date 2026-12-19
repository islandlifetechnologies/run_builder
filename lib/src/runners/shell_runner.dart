import 'dart:io';

import '../config/runner_data.dart';
import '../config/runner_options.dart';
import '../config/runner_type.dart';
import 'process_support.dart';
import 'runner.dart';

/// Executes an arbitrary CLI command.
class ShellRunner({
  super.conflictsWith,
  super.enabled,
  super.exclude,
  super.hotkey,
  required super.id,
  super.include,
  required final ShellOptions options,
  super.values,
  required super.workingDirectory,
}) extends Runner {
  this : super(RunnerType.shell);

  factory ShellRunner.builder({
    required RunnerData data,
    required String workingDirectory,
  }) => ShellRunner(
    conflictsWith: data.conflictsWith,
    enabled: Runner.parseBool(data.enabled, defaultsTo: true),
    exclude: data.exclude,
    hotkey: data.hotkey,
    id: data.id,
    include: data.include,
    options: ShellOptions.fromJson(data.values),
    values: data.values,
    workingDirectory: workingDirectory,
  );

  final _process = ProcessRunnerHelper();

  @override
  String get defaultHotkeyDescription {
    final cmd = options.command.trim();
    final truncated = cmd.length > 30 ? '${cmd.substring(0, 30)}...' : cmd;
    return 'Run: $truncated';
  }

  @override
  void cancel() => _process.cancel();

  @override
  Future<RunnerResult> run(
    RunnerContext ctx, {
    required RunnerOutput out,
  }) async {
    final String executable;
    final List<String> arguments;
    if (options.args != null || options.runInShell) {
      executable = options.command;
      arguments = options.args ?? const [];
    } else if (Platform.isWindows) {
      executable = 'cmd';
      arguments = ['/c', options.command];
    } else {
      executable = '/bin/sh';
      arguments = ['-c', options.command];
    }

    final code = await _process.runProcess(
      arguments: arguments,
      environment: options.env.isEmpty ? null : options.env,
      executable: executable,
      includeParentEnvironment: options.includeParentEnvironment,
      out: out,
      runInShell: options.runInShell,
      startProcess: ctx.startProcess,
      workingDirectory: workingDirectory,
    );
    return RunnerResult(
      exitCode: code,
      success: code == 0,
      summary: code == 0 ? 'exit 0' : 'failed (exit $code)',
    );
  }
}
