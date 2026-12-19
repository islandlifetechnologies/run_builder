import '../config/runner_data.dart';
import '../config/runner_options.dart';
import '../config/runner_type.dart';
import 'process_support.dart';
import 'runner.dart';

/// Executes `dart run build_runner build` for a package.
class BuildRunner({
  super.conflictsWith,
  super.enabled,
  super.exclude,
  super.hotkey,
  required super.id,
  super.include,
  required final BuildOptions options,
  super.values,
  required super.workingDirectory,
}) extends Runner {
  this : super(RunnerType.build);

  factory BuildRunner.builder({
    required RunnerData data,
    required String workingDirectory,
  }) => BuildRunner(
    conflictsWith: data.conflictsWith,
    enabled: Runner.parseBool(data.enabled, defaultsTo: true),
    exclude: data.exclude,
    hotkey: data.hotkey,
    id: data.id,
    include: data.include,
    options: BuildOptions.fromJson(data.values),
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
    if (!ctx.usesBuildRunner) {
      out.addInfo('Skipped (package does not depend on build_runner).');
      return const RunnerResult(
        exitCode: 0,
        skipped: true,
        success: true,
        summary: 'skipped (no build_runner)',
      );
    }

    final code = await _process.runProcess(
      arguments: ['run', 'build_runner', 'build', ...options.args],
      executable: 'dart',
      out: out,
      startProcess: ctx.startProcess,
      workingDirectory: workingDirectory,
    );
    return RunnerResult(
      exitCode: code,
      success: code == 0,
      summary: code == 0 ? 'built' : 'failed (exit $code)',
    );
  }
}
