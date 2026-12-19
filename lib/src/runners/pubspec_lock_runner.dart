import 'package:io_ext/io_ext.dart';
import 'package:path/path.dart' as p;
import 'package:yaon/yaon.dart';

import '../config/runner_data.dart';
import '../config/runner_options.dart';
import '../config/runner_type.dart';
import 'process_support.dart';
import 'publishable_runner.dart';
import 'runner.dart';

/// Verifies that `pubspec.lock` is `.gitignored`, the package has
/// `publish_to: none`, or no dependency in `pubspec.lock` resolves via `path`.
class PubspecLockRunner({
  super.conflictsWith,
  super.enabled,
  super.exclude,
  super.hotkey,
  required super.id,
  super.include,
  required final PubspecLockOptions options,
  super.values,
  required super.workingDirectory,
}) extends PublishableRunner {
  this : super(RunnerType.pubspecLock);

  factory PubspecLockRunner.builder({
    required RunnerData data,
    required String workingDirectory,
  }) => PubspecLockRunner(
    conflictsWith: data.conflictsWith,
    enabled: Runner.parseBool(data.enabled, defaultsTo: true),
    exclude: data.exclude,
    hotkey: data.hotkey,
    id: data.id,
    include: data.include,
    options: PubspecLockOptions.fromJson(data.values),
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
    try {
      final ignoreCode = await _process.runProcess(
        arguments: const ['check-ignore', '-q', 'pubspec.lock'],
        executable: 'git',
        out: out,
        startProcess: ctx.startProcess,
        workingDirectory: workingDirectory,
      );
      if (ignoreCode == 0) {
        out.addInfo('Passed (pubspec.lock is .gitignored).');
        return const RunnerResult(
          exitCode: 0,
          success: true,
          summary: 'gitignored',
        );
      }
    } catch (_) {
      // Git unavailable or failed; fall through to inspect pubspec.lock directly.
    }

    final lockFile = fs.file(p.join(workingDirectory, 'pubspec.lock'));
    if (!lockFile.existsSync()) {
      out.addInfo('Passed (no pubspec.lock).');
      return const RunnerResult(
        exitCode: 0,
        success: true,
        summary: 'no pubspec.lock',
      );
    }

    final Object? parsed;
    try {
      parsed = yaon.parse(lockFile.readAsStringSync());
    } catch (e) {
      out.addLine('Failed to parse pubspec.lock: $e', isError: true);
      return const RunnerResult(
        exitCode: 1,
        success: false,
        summary: 'invalid pubspec.lock',
      );
    }

    if (parsed is! Map) {
      out.addLine('Invalid pubspec.lock: expected a YAML map.', isError: true);
      return const RunnerResult(
        exitCode: 1,
        success: false,
        summary: 'invalid pubspec.lock',
      );
    }

    final packages = parsed['packages'];
    final pathDeps = <String>[];
    if (packages is Map) {
      for (final entry in packages.entries) {
        final value = entry.value;
        if (value is Map && value['source'] == 'path') {
          pathDeps.add(entry.key.toString());
        }
      }
    }

    if (pathDeps.isNotEmpty) {
      out.addLine(
        'pubspec.lock contains path dependencies: ${pathDeps.join(', ')}',
        isError: true,
      );
      return RunnerResult(
        exitCode: 1,
        success: false,
        summary: 'path deps: ${pathDeps.join(', ')}',
      );
    }

    out.addInfo('Passed (no path dependencies in pubspec.lock).');
    return const RunnerResult(
      exitCode: 0,
      success: true,
      summary: 'no path deps',
    );
  }
}
