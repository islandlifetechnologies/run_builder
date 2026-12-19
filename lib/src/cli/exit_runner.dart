import 'dart:io';

import '../engine/package_run_manager.dart';
import '../engine/run_history.dart';

/// Runs all packages once without starting watchers and writes the summary
/// or error details to [out] / [err], returning the process exit code.
Future<int> runOnceAndReport(
  PackageRunManager manager, {
  StringSink? err,
  StringSink? out,
}) async {
  final stdoutSink = out ?? stdout;
  final stderrSink = err ?? stderr;
  try {
    await manager.startAll(watch: false);
    final snapshots = manager.snapshots;
    final failedSnapshots = snapshots
        .where(
          (s) =>
              s.status == PackageStatus.error ||
              s.status == PackageStatus.fatal,
        )
        .toList();

    if (failedSnapshots.isEmpty) {
      stdoutSink.writeln('All runners were successful.');
      return 0;
    }

    for (final snapshot in failedSnapshots) {
      final latestRun = snapshot.runs.isNotEmpty ? snapshot.runs.first : null;
      final failedSteps =
          latestRun?.steps
              .where(
                (step) =>
                    step.status == StepStatus.error ||
                    step.status == StepStatus.fatal,
              )
              .toList() ??
          const <RunnerRun>[];

      if (failedSteps.isEmpty) {
        stderrSink.writeln(
          'Error: ${snapshot.name} (${snapshot.relativePath}) failed '
          '(${snapshot.status.label}).',
        );
        continue;
      }

      for (final step in failedSteps) {
        final summarySuffix = step.summary.isNotEmpty
            ? ': ${step.summary}'
            : '';
        stderrSink.writeln(
          'Error: ${snapshot.name} (${snapshot.relativePath}) failed at '
          'step "${step.runnerId}"$summarySuffix.',
        );
        for (final line in step.lines) {
          stderrSink.writeln(line.text);
        }
      }
    }
    return 1;
  } finally {
    manager.dispose();
  }
}
