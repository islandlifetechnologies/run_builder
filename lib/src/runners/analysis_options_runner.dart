import 'package:io_ext/io_ext.dart';
import 'package:path/path.dart' as p;

import '../config/runner_data.dart';
import '../config/runner_options.dart';
import '../config/runner_type.dart';
import 'process_support.dart';
import 'runner.dart';

/// Verifies that `analysis_options.yaml` exists in [workingDirectory].
class AnalysisOptionsRunner({
  super.conflictsWith,
  super.enabled,
  super.exclude,
  super.hotkey,
  required super.id,
  super.include,
  required final AnalysisOptionsOptions options,
  super.values,
  required super.workingDirectory,
}) extends Runner {
  this : super(RunnerType.analysisOptions);

  factory AnalysisOptionsRunner.builder({
    required RunnerData data,
    required String workingDirectory,
  }) => AnalysisOptionsRunner(
    conflictsWith: data.conflictsWith,
    enabled: Runner.parseBool(data.enabled, defaultsTo: true),
    exclude: data.exclude,
    hotkey: data.hotkey,
    id: data.id,
    include: data.include,
    options: AnalysisOptionsOptions.fromJson(data.values),
    values: data.values,
    workingDirectory: workingDirectory,
  );

  @override
  void cancel() {}

  @override
  Future<RunnerResult> run(
    RunnerContext ctx, {
    required RunnerOutput out,
  }) async {
    final file = fs.file(p.join(workingDirectory, 'analysis_options.yaml'));
    if (file.existsSync()) {
      out.addInfo('Found analysis_options.yaml.');
      return const RunnerResult(exitCode: 0, success: true, summary: 'found');
    }
    out.addLine(
      'Missing analysis_options.yaml in $workingDirectory',
      isError: true,
    );
    return const RunnerResult(
      exitCode: 1,
      success: false,
      summary: 'missing analysis_options.yaml',
    );
  }
}
