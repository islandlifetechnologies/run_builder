import 'package:io_ext/io_ext.dart';
import 'package:path/path.dart' as p;

import '../config/runner_data.dart';
import '../config/runner_options.dart';
import '../config/runner_type.dart';
import 'process_support.dart';
import 'runner.dart';

/// Executes `flutter test` or `dart test` depending on package dependencies.
class TestRunner({
  super.conflictsWith,
  super.enabled,
  super.exclude,
  super.hotkey,
  required super.id,
  super.include,
  required final TestOptions options,
  super.values,
  required super.workingDirectory,
}) extends Runner {
  this : super(RunnerType.test);

  factory TestRunner.builder({
    required RunnerData data,
    required String workingDirectory,
  }) => TestRunner(
    conflictsWith: data.conflictsWith,
    enabled: Runner.parseBool(data.enabled, defaultsTo: true),
    exclude: data.exclude,
    hotkey: data.hotkey,
    id: data.id,
    include: data.include,
    options: TestOptions.fromJson(data.values),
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
    final isFlutter = _resolveIsFlutter(ctx);
    final candidatePaths =
        options.paths ?? <String>['test', if (isFlutter) 'integration_test'];
    final excluded = options.excludePaths.toSet();

    final existingPaths = <String>[];
    for (final rel in candidatePaths) {
      if (excluded.contains(rel)) continue;
      final candidate = p.isAbsolute(rel) ? rel : p.join(workingDirectory, rel);
      if (fs.directory(candidate).existsSync() ||
          fs.file(candidate).existsSync()) {
        existingPaths.add(rel);
      }
    }

    if (existingPaths.isEmpty) {
      out.addInfo('Skipped (no tests found).');
      return const RunnerResult(
        exitCode: 0,
        skipped: true,
        success: true,
        summary: 'skipped (no tests found)',
      );
    }

    final executable = isFlutter ? 'flutter' : 'dart';
    final code = await _process.runProcess(
      arguments: ['test', ...options.args, ...existingPaths],
      executable: executable,
      out: out,
      startProcess: ctx.startProcess,
      workingDirectory: workingDirectory,
    );
    return RunnerResult(
      exitCode: code,
      success: code == 0,
      summary: code == 0 ? 'passed' : 'failed (exit $code)',
    );
  }

  bool _resolveIsFlutter(RunnerContext ctx) {
    final raw = options.flutter;
    if (raw is bool) return raw;
    if (raw is String && raw != 'auto') {
      return Runner.parseBool(raw, defaultsTo: ctx.dependsOnFlutter);
    }
    return ctx.dependsOnFlutter;
  }
}
