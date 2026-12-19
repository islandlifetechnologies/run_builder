import '../config/runner_data.dart';
import '../config/runner_options.dart';
import '../config/runner_type.dart';
import 'process_support.dart';
import 'runner.dart';

/// Executes `dart analyze` with a configurable fail severity level.
class LintRunner({
  super.conflictsWith,
  super.enabled,
  super.exclude,
  super.hotkey,
  required super.id,
  super.include,
  required final LintOptions options,
  super.values,
  required super.workingDirectory,
}) extends Runner {
  this : super(RunnerType.lint);

  factory LintRunner.builder({
    required RunnerData data,
    required String workingDirectory,
  }) => LintRunner(
    conflictsWith: data.conflictsWith,
    enabled: Runner.parseBool(data.enabled, defaultsTo: true),
    exclude: data.exclude,
    hotkey: data.hotkey,
    id: data.id,
    include: data.include,
    options: LintOptions.fromJson(data.values),
    values: data.values,
    workingDirectory: workingDirectory,
  );

  final _process = ProcessRunnerHelper();

  @override
  void cancel() => _process.cancel();

  @override
  Future<RunnerResult> run(
    RunnerContext ctx, {
    required RunnerOutput out,
  }) async {
    final levelFlag = switch (options.failLevel) {
      LintFailLevel.info => '--fatal-infos',
      LintFailLevel.warning => '--fatal-warnings',
      LintFailLevel.error => '--no-fatal-warnings',
      LintFailLevel.none => '--no-fatal-warnings',
    };

    final code = await _process.runProcess(
      arguments: ['analyze', levelFlag, ...options.args, ...?options.paths],
      executable: 'dart',
      out: out,
      startProcess: ctx.startProcess,
      workingDirectory: workingDirectory,
    );

    final success = options.failLevel == LintFailLevel.none || code == 0;
    return RunnerResult(
      exitCode: code,
      success: success,
      summary: success ? 'no blocking issues' : 'failed (exit $code)',
    );
  }
}
