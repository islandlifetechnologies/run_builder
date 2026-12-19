import 'package:io_ext/io_ext.dart';
import 'package:path/path.dart' as p;

import '../config/runner_data.dart';
import '../config/runner_options.dart';
import '../config/runner_type.dart';
import 'process_support.dart';
import 'publishable_runner.dart';
import 'runner.dart';

/// Verifies that a `LICENSE` file exists (unless `publish_to: none`).
class LicenseRunner({
  super.conflictsWith,
  super.enabled,
  super.exclude,
  super.hotkey,
  required super.id,
  super.include,
  required final LicenseOptions options,
  super.values,
  required super.workingDirectory,
}) extends PublishableRunner {
  this : super(RunnerType.license);

  factory LicenseRunner.builder({
    required RunnerData data,
    required String workingDirectory,
  }) => LicenseRunner(
    conflictsWith: data.conflictsWith,
    enabled: Runner.parseBool(data.enabled, defaultsTo: true),
    exclude: data.exclude,
    hotkey: data.hotkey,
    id: data.id,
    include: data.include,
    options: LicenseOptions.fromJson(data.values),
    values: data.values,
    workingDirectory: workingDirectory,
  );

  @override
  void cancel() {}

  @override
  Future<RunnerResult> runPublishable(
    RunnerContext ctx, {
    required RunnerOutput out,
    required Map<dynamic, dynamic> pubspec,
  }) async {
    final file = fs.file(p.join(workingDirectory, 'LICENSE'));
    if (file.existsSync()) {
      out.addInfo('Found LICENSE.');
      return const RunnerResult(exitCode: 0, success: true, summary: 'found');
    }
    out.addLine('Missing LICENSE in $workingDirectory', isError: true);
    return const RunnerResult(
      exitCode: 1,
      success: false,
      summary: 'missing LICENSE',
    );
  }
}
