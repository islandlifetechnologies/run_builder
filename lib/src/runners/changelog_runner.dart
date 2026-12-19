import 'dart:convert';

import 'package:io_ext/io_ext.dart';
import 'package:path/path.dart' as p;

import '../config/runner_data.dart';
import '../config/runner_options.dart';
import '../config/runner_type.dart';
import 'process_support.dart';
import 'publishable_runner.dart';
import 'runner.dart';

/// Verifies that the `pubspec.yaml` version appears in a header in
/// `CHANGELOG.md` (unless `publish_to: none`).
class ChangelogRunner({
  super.conflictsWith,
  super.enabled,
  super.exclude,
  super.hotkey,
  required super.id,
  super.include,
  required final ChangelogOptions options,
  super.values,
  required super.workingDirectory,
}) extends PublishableRunner {
  this : super(RunnerType.changelog);

  factory ChangelogRunner.builder({
    required RunnerData data,
    required String workingDirectory,
  }) => ChangelogRunner(
    conflictsWith: data.conflictsWith,
    enabled: Runner.parseBool(data.enabled, defaultsTo: true),
    exclude: data.exclude,
    hotkey: data.hotkey,
    id: data.id,
    include: data.include,
    options: ChangelogOptions.fromJson(data.values),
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
    final version = pubspec['version']?.toString().trim();
    if (version == null || version.isEmpty) {
      out.addLine('Missing "version" in pubspec.yaml.', isError: true);
      return const RunnerResult(
        exitCode: 1,
        success: false,
        summary: 'missing pubspec version',
      );
    }

    final changelogFile = fs.file(p.join(workingDirectory, 'CHANGELOG.md'));
    if (!changelogFile.existsSync()) {
      out.addLine('Missing CHANGELOG.md in $workingDirectory', isError: true);
      return const RunnerResult(
        exitCode: 1,
        success: false,
        summary: 'missing CHANGELOG.md',
      );
    }

    final headerPattern = RegExp(
      '^\\s*#{1,6}(?=\\s).*\\sv?${RegExp.escape(version)}(?:\\s|\$)',
    );
    final lines = const LineSplitter().convert(
      changelogFile.readAsStringSync(),
    );
    for (final line in lines) {
      if (headerPattern.hasMatch(line)) {
        out.addInfo('Found version $version in CHANGELOG.md.');
        return RunnerResult(
          exitCode: 0,
          success: true,
          summary: 'found $version',
        );
      }
    }

    out.addLine(
      'Version "$version" not found in any CHANGELOG.md header.',
      isError: true,
    );
    return RunnerResult(
      exitCode: 1,
      success: false,
      summary: 'missing $version in CHANGELOG.md',
    );
  }
}
