import 'package:io_ext/io_ext.dart';
import 'package:path/path.dart' as p;

import '../config/runner_data.dart';
import '../config/runner_options.dart';
import '../config/runner_type.dart';
import 'process_support.dart';
import 'runner.dart';

/// Executes `dart format` (optionally with `--set-exit-if-changed`) on existing
/// configured paths.
class FormatRunner({
  super.conflictsWith,
  super.enabled,
  super.exclude,
  super.hotkey,
  required super.id,
  super.include,
  required final FormatOptions options,
  super.values,
  required super.workingDirectory,
}) extends Runner {
  this : super(RunnerType.format);

  factory FormatRunner.builder({
    required RunnerData data,
    required String workingDirectory,
  }) => FormatRunner(
    conflictsWith: data.conflictsWith,
    enabled: Runner.parseBool(data.enabled, defaultsTo: true),
    exclude: data.exclude,
    hotkey: data.hotkey,
    id: data.id,
    include: data.include,
    options: FormatOptions.fromJson(data.values),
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
    final excluded = options.excludePaths.toSet();
    final existingPaths = <String>[];
    for (final rel in options.paths) {
      if (excluded.contains(rel)) continue;
      final candidate = p.isAbsolute(rel) ? rel : p.join(workingDirectory, rel);
      if (fs.directory(candidate).existsSync() ||
          fs.file(candidate).existsSync()) {
        existingPaths.add(rel);
      }
    }

    if (existingPaths.isEmpty) {
      out.addInfo('Skipped (no matching paths exist to format).');
      return const RunnerResult(
        exitCode: 0,
        skipped: true,
        success: true,
        summary: 'skipped (no paths)',
      );
    }

    final code = await _process.runProcess(
      arguments: [
        'format',
        if (options.errorIfChanged) '--set-exit-if-changed',
        ...options.args,
        ...existingPaths,
      ],
      executable: 'dart',
      out: out,
      startProcess: ctx.startProcess,
      workingDirectory: workingDirectory,
    );
    return RunnerResult(
      exitCode: code,
      success: code == 0,
      summary: code == 0
          ? 'formatted'
          : (code == 1 ? 'formatting needed' : 'failed (exit $code)'),
    );
  }
}
