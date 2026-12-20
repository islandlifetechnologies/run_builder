import 'dart:async';
import 'dart:io';

import '../engine/package_run_manager.dart';
import '../engine/run_history.dart';

class _StepPrintState() {
  var finished = false;
  var printedLines = 0;
  var started = false;
}

/// Runs all packages once without starting watchers, streaming step starts and
/// output to [out] / [err] in real time, and returns the process exit code.
Future<int> runOnceAndReport(
  PackageRunManager manager, {
  StringSink? err,
  StringSink? out,
}) async {
  final stdoutSink = out ?? stdout;
  final stderrSink = err ?? stderr;
  final stepStates = <String, _StepPrintState>{};

  void flushSnapshots() {
    for (final snapshot in manager.snapshots) {
      for (final run in snapshot.runs.reversed) {
        for (var i = 0; i < run.steps.length; i++) {
          final step = run.steps[i];
          if (step.status == StepStatus.pending) continue;

          final stateKey = '${snapshot.path}:${run.id}:$i';
          final state = stepStates.putIfAbsent(stateKey, _StepPrintState.new);

          if (!state.started) {
            if (step.status == StepStatus.skipped && step.lines.isEmpty) {
              final suffix = step.summary.isNotEmpty
                  ? ' (${step.summary})'
                  : '';
              stdoutSink.writeln(
                '[${snapshot.name}] ${step.runnerId}: skipped$suffix',
              );
              state.started = true;
              state.finished = true;
              continue;
            }
            stdoutSink.writeln(
              '[${snapshot.name}] Starting ${step.runnerId}...',
            );
            state.started = true;
          }

          while (state.printedLines < step.lines.length) {
            final line = step.lines[state.printedLines];
            final sink = line.stream == LogStream.stderr
                ? stderrSink
                : stdoutSink;
            sink.writeln(line.text);
            state.printedLines++;
          }

          if (!state.finished && step.status != StepStatus.running) {
            final suffix = step.summary.isNotEmpty ? ' (${step.summary})' : '';
            if (step.status == StepStatus.error ||
                step.status == StepStatus.fatal) {
              stderrSink.writeln(
                '[${snapshot.name}] ${step.runnerId}: '
                '${step.status.name}$suffix',
              );
            } else {
              stdoutSink.writeln(
                '[${snapshot.name}] ${step.runnerId}: '
                '${step.status.name}$suffix',
              );
            }
            state.finished = true;
          }
        }
      }
    }
  }

  StreamSubscription<void>? sub;
  try {
    sub = manager.onStateChanged.listen((_) => flushSnapshots());
    await manager.startAll(watch: false);
    flushSnapshots();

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
      }
    }
    return 1;
  } finally {
    await sub?.cancel();
    manager.dispose();
  }
}
