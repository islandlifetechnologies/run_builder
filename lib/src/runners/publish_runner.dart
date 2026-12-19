import '../config/runner_data.dart';
import '../config/runner_options.dart';
import '../config/runner_type.dart';
import 'process_support.dart';
import 'publishable_runner.dart';
import 'runner.dart';

/// Executes `dart pub publish --dry-run` (unless `publish_to: none`).
class PublishRunner({
  super.conflictsWith,
  super.enabled,
  super.exclude,
  super.hotkey,
  required super.id,
  super.include,
  required final PublishOptions options,
  super.values,
  required super.workingDirectory,
}) extends PublishableRunner {
  this : super(RunnerType.publish);

  factory PublishRunner.builder({
    required RunnerData data,
    required String workingDirectory,
  }) => PublishRunner(
    conflictsWith: data.conflictsWith,
    enabled: Runner.parseBool(data.enabled, defaultsTo: true),
    exclude: data.exclude,
    hotkey: data.hotkey,
    id: data.id,
    include: data.include,
    options: PublishOptions.fromJson(data.values),
    values: data.values,
    workingDirectory: workingDirectory,
  );

  final _process = ProcessRunnerHelper();

  @override
  void cancel() => _process.cancel();

  @override
  Future<RunnerResult> runPublishable(
    RunnerContext ctx, {
    required RunnerOutput out,
    required Map<dynamic, dynamic> pubspec,
  }) async {
    final code = await _process.runProcess(
      arguments: ['pub', 'publish', '--dry-run', ...options.args],
      executable: 'dart',
      out: out,
      startProcess: ctx.startProcess,
      workingDirectory: workingDirectory,
    );
    return RunnerResult(
      exitCode: code,
      success: code == 0,
      summary: code == 0 ? 'dry-run passed' : 'failed (exit $code)',
    );
  }
}
