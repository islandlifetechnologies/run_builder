import '../config/runner_data.dart';
import '../config/runner_options.dart';
import '../config/runner_type.dart';
import 'process_support.dart';
import 'runner.dart';

/// Executes `dart fix --apply` for a package.
class FixRunner({
  super.conflictsWith,
  super.enabled,
  super.exclude,
  super.hotkey,
  required super.id,
  super.include,
  required final FixOptions options,
  super.values,
  required super.workingDirectory,
}) extends Runner {
  this : super(RunnerType.fix);

  factory FixRunner.builder({
    required RunnerData data,
    required String workingDirectory,
  }) => FixRunner(
    conflictsWith: data.conflictsWith,
    enabled: Runner.parseBool(data.enabled, defaultsTo: true),
    exclude: data.exclude,
    hotkey: data.hotkey,
    id: data.id,
    include: data.include,
    options: FixOptions.fromJson(data.values),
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
    final code = await _process.runProcess(
      arguments: ['fix', '--apply', ...options.args],
      executable: 'dart',
      out: out,
      startProcess: ctx.startProcess,
      workingDirectory: workingDirectory,
    );
    return RunnerResult(
      exitCode: code,
      success: code == 0,
      summary: code == 0 ? 'fixed' : 'failed (exit $code)',
    );
  }
}
