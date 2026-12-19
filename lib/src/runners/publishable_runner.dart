import 'package:io_ext/io_ext.dart';
import 'package:path/path.dart' as p;
import 'package:yaon/yaon.dart';

import 'process_support.dart';
import 'runner.dart';

/// Base class for runners that immediately pass when `pubspec.yaml` sets
/// `publish_to: none`.
abstract class PublishableRunner(
  super.type, {
  super.conflictsWith,
  super.enabled,
  super.exclude,
  super.hotkey,
  required super.id,
  super.include,
  super.values,
  required super.workingDirectory,
}) extends Runner {
  @override
  Future<RunnerResult> run(
    RunnerContext ctx, {
    required RunnerOutput out,
  }) async {
    final pubspecFile = fs.file(p.join(workingDirectory, 'pubspec.yaml'));
    if (!pubspecFile.existsSync()) {
      out.addLine('Missing pubspec.yaml in $workingDirectory', isError: true);
      return const RunnerResult(
        exitCode: 1,
        success: false,
        summary: 'missing pubspec.yaml',
      );
    }

    final Object? parsed;
    try {
      parsed = yaon.parse(pubspecFile.readAsStringSync());
    } catch (e) {
      out.addLine('Failed to parse pubspec.yaml: $e', isError: true);
      return const RunnerResult(
        exitCode: 1,
        success: false,
        summary: 'invalid pubspec.yaml',
      );
    }

    if (parsed is! Map) {
      out.addLine('Invalid pubspec.yaml: expected a YAML map.', isError: true);
      return const RunnerResult(
        exitCode: 1,
        success: false,
        summary: 'invalid pubspec.yaml',
      );
    }

    if (parsed['publish_to'] == 'none') {
      out.addInfo('Skipped (publish_to: none).');
      return const RunnerResult(
        exitCode: 0,
        skipped: true,
        success: true,
        summary: 'skipped (publish_to: none)',
      );
    }

    return runPublishable(ctx, out: out, pubspec: parsed);
  }

  /// Executes the runner for a package whose `publish_to` is not `'none'`.
  Future<RunnerResult> runPublishable(
    RunnerContext ctx, {
    required RunnerOutput out,
    required Map<dynamic, dynamic> pubspec,
  });
}
