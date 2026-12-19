import '../config/runner_data.dart';
import '../config/runner_options.dart';
import '../config/runner_type.dart';
import 'process_support.dart';
import 'runner.dart';

/// Executes `dart run build_runner clean` followed by `dart run build_runner build`.
class CleanBuildRunner({
  super.conflictsWith,
  super.enabled,
  super.exclude,
  super.hotkey,
  required super.id,
  super.include,
  required final CleanBuildOptions options,
  super.values,
  required super.workingDirectory,
}) extends Runner {
  this : super(RunnerType.cleanBuild);

  factory CleanBuildRunner.builder({
    required RunnerData data,
    required String workingDirectory,
  }) => CleanBuildRunner(
    conflictsWith: data.conflictsWith,
    enabled: Runner.parseBool(data.enabled, defaultsTo: true),
    exclude: data.exclude,
    hotkey: data.hotkey,
    id: data.id,
    include: data.include,
    options: CleanBuildOptions.fromJson(data.values),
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

    out.addInfo('Running build_runner clean...');
    final cleanCode = await _process.runProcess(
      arguments: const ['run', 'build_runner', 'clean'],
      executable: 'dart',
      out: out,
      startProcess: ctx.startProcess,
      workingDirectory: workingDirectory,
    );
    if (cleanCode != 0 || _process.isCancelled) {
      return RunnerResult(
        exitCode: cleanCode,
        success: false,
        summary: 'clean failed (exit $cleanCode)',
      );
    }

    out.addInfo('Running build_runner build...');
    final buildCode = await _process.runProcess(
      arguments: ['run', 'build_runner', 'build', ...options.args],
      executable: 'dart',
      out: out,
      startProcess: ctx.startProcess,
      workingDirectory: workingDirectory,
    );
    return RunnerResult(
      exitCode: buildCode,
      success: buildCode == 0,
      summary: buildCode == 0
          ? 'cleaned & built'
          : 'build failed (exit $buildCode)',
    );
  }
}
