import 'dart:async';
import 'dart:collection';

import 'package:clock/clock.dart';

import '../runners/process_support.dart';
import '../runners/runner.dart';
import '../workspace/workspace_scanner.dart';
import 'file_watcher.dart';
import 'run_history.dart';
import 'sweep_planner.dart';

class const _SessionRunnerOutput({
  required final Clock clock,
  required final void Function(LogLine line) onLine,
}) implements RunnerOutput {
  @override
  void addInfo(String text) =>
      onLine(LogLine(stream: LogStream.info, text: text, time: clock.now()));

  @override
  void addLine(String text, {bool isError = false}) => onLine(
    LogLine(
      stream: isError ? LogStream.stderr : LogStream.stdout,
      text: text,
      time: clock.now(),
    ),
  );
}

/// Manages the state machine, sweep execution, and run history for a single
/// package.
class PackageSession({
  required final Clock _clock,
  Duration debounceDuration = const Duration(milliseconds: 250),
  final bool exitMode = false,
  required final int historyLimit,
  required final void Function(PackageSession session) onStateChanged,
  required final WorkspacePackage package,
  required final List<Runner> runners,
  required final ProcessStarter startProcess,
  DirectoryWatcher? watchDirectory,
  required final String workspaceRoot,
}) {
  this {
    final filter = PackagePathFilter(
      exclude: package.config?.exclude ?? const [],
      packageDir: package.path,
      watch: package.config?.watch,
    );
    watcher = PackageFileWatcher(
      clock: _clock,
      debounceDuration: debounceDuration,
      filter: filter,
      onFilesChanged: _onFilesChanged,
      packageDir: package.path,
      watchDirectory: watchDirectory,
    );
  }

  late final PackageFileWatcher watcher;

  final Set<String> _dirtyRunnerIds = {};
  final Set<String> _disabledRunnerIds = {};
  final _history = Queue<PackageRun>();
  final Set<String> _pendingChangedFiles = {};

  Runner? _activeRunner;
  String? _currentRunnerId;
  var _disposed = false;
  var _generation = 0;
  var _inRecovery = false;
  var _killedForQuit = false;
  var _nextRunId = 1;
  var _paused = false;
  String? _pendingHotkey;
  var _pendingRerun = false;
  DateTime? _runStartedAt;
  var _softQuitting = false;
  var _status = PackageStatus.idle;

  /// Normal runners that are also enabled by the user (not disabled in UI).
  List<Runner> get activeNormalRunners => [
    for (final r in normalRunners)
      if (!_disabledRunnerIds.contains(r.id)) r,
  ];

  /// Unmodifiable view of runner IDs disabled by the user for this package.
  Set<String> get disabledRunnerIds => Set.unmodifiable(_disabledRunnerIds);

  bool get isRunning => _status == PackageStatus.running;

  /// Normal (non-hotkey) runners that are enabled in the config.
  List<Runner> get normalRunners => [
    for (final r in runners)
      if (r.enabled && r.hotkey == null && (exitMode || !r.exitOnly)) r,
  ];

  PackageStatus get status => _status;

  void clearPending() {
    watcher.clearPending();
    _pendingRerun = false;
    _pendingHotkey = null;
  }

  void dispose() {
    _disposed = true;
    watcher.dispose();
  }

  void forceQuit() {
    _disposed = true;
    _generation++;
    _inRecovery = false;
    _killedForQuit = true;
    watcher.dispose();
    _activeRunner?.cancel();
    _activeRunner = null;
  }

  bool isRunnerDisabled(String runnerId) =>
      _disabledRunnerIds.contains(runnerId);

  /// Cancels any active sweep and waits is not needed since processes are
  /// killed synchronously via [Runner.cancel].
  void killActive() {
    _generation++;
    _inRecovery = false;
    _activeRunner?.cancel();
    _activeRunner = null;
    watcher.setRunning(false);
  }

  void markSoftQuitting() {
    _softQuitting = true;
    watcher.dispose();
  }

  /// Starts a hotkey sweep for [key]; if successful, triggers a follow-up
  /// normal sweep.
  Future<void> runHotkey(String key) async {
    if (_disposed || _softQuitting) return;
    final matching = runnersForHotkey(key);
    if (matching.isEmpty) return;

    if (isRunning) {
      _pendingHotkey = key;
      return;
    }

    final ok = await _executeSweep(
      changedFiles: const {},
      isHotkey: true,
      sweepRunners: matching,
      trigger: RunTrigger.hotkey,
    );

    if (ok && !_disposed && !_softQuitting && !_paused) {
      final changed = Set<String>.from(_pendingChangedFiles);
      _pendingChangedFiles.clear();
      await _executeSweep(
        changedFiles: changed,
        isHotkey: false,
        sweepRunners: activeNormalRunners,
        trigger: RunTrigger.refresh,
      );
    }
  }

  /// Starts a normal sweep (all non-hotkey runners).
  Future<void> runNormal({
    bool ignorePause = false,
    required RunTrigger trigger,
    bool usePendingChanges = false,
  }) async {
    if (_disposed || _softQuitting) return;
    if (_paused && !ignorePause) return;
    if (isRunning) {
      _pendingRerun = true;
      return;
    }

    final changed = usePendingChanges
        ? Set<String>.from(_pendingChangedFiles)
        : const <String>{};
    if (usePendingChanges) {
      _pendingChangedFiles.clear();
    }

    await _executeSweep(
      changedFiles: changed,
      isHotkey: false,
      sweepRunners: activeNormalRunners,
      trigger: trigger,
    );
  }

  List<Runner> runnersForHotkey(String key) => [
    for (final r in runners)
      if (r.enabled && r.hotkey?.key == key && (exitMode || !r.exitOnly)) r,
  ];

  void setPaused(bool paused) {
    _paused = paused;
  }

  void startWatcher() {
    if (!_disposed && !_softQuitting) {
      watcher.start();
    }
  }

  PackageSnapshot toSnapshot(DateTime now) {
    final elapsedMs = _status == PackageStatus.running && _runStartedAt != null
        ? now.difference(_runStartedAt!).inMilliseconds
        : null;
    final runs = _history.toList(growable: false);
    return PackageSnapshot(
      currentRunId: runs.isNotEmpty ? runs.first.id : null,
      currentRunnerId: _currentRunnerId,
      elapsedMs: elapsedMs,
      inRecovery: _inRecovery,
      name: package.name,
      path: package.path,
      relativePath: package.relativePath,
      runs: runs,
      status: _status,
    );
  }

  void toggleRunnerEnabled(String runnerId) {
    if (!normalRunners.any((r) => r.id == runnerId)) return;
    if (!_disabledRunnerIds.remove(runnerId)) {
      _disabledRunnerIds.add(runnerId);
    }
  }

  Future<bool> _executeSweep({
    required Set<String> changedFiles,
    required bool isHotkey,
    bool isRecoveryRestart = false,
    required List<Runner> sweepRunners,
    required RunTrigger trigger,
  }) async {
    if (sweepRunners.isEmpty) return true;

    final gen = ++_generation;
    final runId = _nextRunId++;
    final startedAt = _clock.now();
    _runStartedAt = startedAt;
    _status = PackageStatus.running;
    _currentRunnerId = null;
    _inRecovery = isRecoveryRestart;
    watcher.setRunning(true);

    final plan = const SweepPlanner().plan(
      changedFiles: changedFiles,
      dirtyRunnerIds: isHotkey ? const {} : _dirtyRunnerIds,
      isHotkey: isHotkey,
      runners: sweepRunners,
    );

    final steps = <RunnerRun>[
      for (final r in sweepRunners)
        RunnerRun(
          runnerId: r.id,
          runnerType: r.type,
          status: plan.skippedNoMatch.contains(r.id)
              ? StepStatus.skipped
              : StepStatus.pending,
          summary: plan.skippedNoMatch.contains(r.id)
              ? 'skipped (no matching changes)'
              : '',
        ),
    ];

    var currentRun = PackageRun(
      id: runId,
      startedAt: startedAt,
      status: PackageStatus.running,
      steps: steps,
      trigger: trigger,
    );
    _recordRun(currentRun);
    onStateChanged(this);

    if (plan.conflict != null) {
      final conflict = plan.conflict!;
      final msg = conflict.message;
      final now = _clock.now();
      final conflictStepStatus = isRecoveryRestart
          ? StepStatus.fatal
          : StepStatus.error;
      final conflictPkgStatus = isRecoveryRestart
          ? PackageStatus.fatal
          : PackageStatus.error;
      final updatedSteps = [
        for (final step in currentRun.steps)
          if (step.runnerId == conflict.first.id ||
              step.runnerId == conflict.second.id)
            step.copyWith(
              exitCode: 1,
              finishedAt: now,
              lines: [LogLine(stream: LogStream.stderr, text: msg, time: now)],
              startedAt: now,
              status: conflictStepStatus,
              summary: 'conflict',
            )
          else if (step.status == StepStatus.pending)
            step.copyWith(status: StepStatus.skipped, summary: 'skipped')
          else
            step,
      ];
      currentRun = currentRun.copyWith(
        failedStep: conflict.second.id,
        finishedAt: now,
        status: conflictPkgStatus,
        steps: updatedSteps,
      );
      _updateLatestRun(currentRun);
      _status = conflictPkgStatus;
      _runStartedAt = null;
      _currentRunnerId = null;
      watcher.setRunning(false);
      onStateChanged(this);
      return false;
    }

    final ctx = RunnerContext(
      dependsOnFlutter: package.dependsOnFlutter,
      packageName: package.name,
      packagePath: package.path,
      startProcess: startProcess,
      usesBuildRunner: package.usesBuildRunner,
      workspaceRoot: workspaceRoot,
    );

    var failed = false;
    var needsRestart = false;
    String? failedStepId;

    for (final runner in plan.eligible) {
      if (_disposed || _generation != gen || _killedForQuit) {
        watcher.setRunning(false);
        return false;
      }

      final stepIndex = currentRun.steps.indexWhere(
        (s) => s.runnerId == runner.id && s.status == StepStatus.pending,
      );
      if (stepIndex == -1) continue;

      _currentRunnerId = runner.id;
      _activeRunner = runner;
      final stepLines = <LogLine>[];
      currentRun = _replaceStep(
        index: stepIndex,
        run: currentRun,
        step: currentRun.steps[stepIndex].copyWith(
          lines: stepLines,
          startedAt: _clock.now(),
          status: StepStatus.running,
        ),
      );
      _updateLatestRun(currentRun);
      onStateChanged(this);

      final out = _SessionRunnerOutput(
        clock: _clock,
        onLine: (line) {
          if (_disposed || _generation != gen) return;
          stepLines.add(line);
          onStateChanged(this);
        },
      );

      final result = await runner.run(ctx, out: out);
      if (identical(_activeRunner, runner)) {
        _activeRunner = null;
      }
      if (_disposed || _generation != gen || _killedForQuit) {
        watcher.setRunning(false);
        return false;
      }

      final failureStepStatus = isRecoveryRestart
          ? StepStatus.fatal
          : StepStatus.error;
      final stepStatus = result.skipped
          ? StepStatus.skipped
          : (result.success ? StepStatus.success : failureStepStatus);
      currentRun = _replaceStep(
        index: stepIndex,
        run: currentRun,
        step: currentRun.steps[stepIndex].copyWith(
          exitCode: result.exitCode,
          finishedAt: _clock.now(),
          lines: List<LogLine>.unmodifiable(stepLines),
          status: stepStatus,
          summary: result.summary,
        ),
      );
      _updateLatestRun(currentRun);
      onStateChanged(this);

      if (result.success) {
        _dirtyRunnerIds.remove(runner.id);
        continue;
      }

      if (exitMode || isRecoveryRestart) {
        failed = true;
        failedStepId = runner.id;
        _dirtyRunnerIds.add(runner.id);
        currentRun = _skipPendingSteps(currentRun, fromIndex: stepIndex + 1);
        break;
      }

      // Error recovery: on-error takes precedence over retry.
      if (runner.onError != null) {
        _inRecovery = true;
        var insertIndex = stepIndex + 1;
        var onErrorOk = true;
        for (final errRunner in runner.onError!) {
          if (!errRunner.enabled || (!exitMode && errRunner.exitOnly)) continue;
          if (_disposed || _generation != gen || _killedForQuit) {
            watcher.setRunning(false);
            return false;
          }

          final errLines = <LogLine>[];
          final errStep = RunnerRun(
            lines: errLines,
            runnerId: errRunner.id,
            runnerType: errRunner.type,
            startedAt: _clock.now(),
            status: StepStatus.running,
          );
          currentRun = _insertStep(
            index: insertIndex,
            run: currentRun,
            step: errStep,
          );
          _currentRunnerId = errRunner.id;
          _activeRunner = errRunner;
          _updateLatestRun(currentRun);
          onStateChanged(this);

          final errOut = _SessionRunnerOutput(
            clock: _clock,
            onLine: (line) {
              if (_disposed || _generation != gen) return;
              errLines.add(line);
              onStateChanged(this);
            },
          );

          final errResult = await errRunner.run(ctx, out: errOut);
          if (identical(_activeRunner, errRunner)) {
            _activeRunner = null;
          }
          if (_disposed || _generation != gen || _killedForQuit) {
            watcher.setRunning(false);
            return false;
          }

          final errStatus = errResult.skipped
              ? StepStatus.skipped
              : (errResult.success ? StepStatus.success : StepStatus.error);
          currentRun = _replaceStep(
            index: insertIndex,
            run: currentRun,
            step: currentRun.steps[insertIndex].copyWith(
              exitCode: errResult.exitCode,
              finishedAt: _clock.now(),
              lines: List<LogLine>.unmodifiable(errLines),
              status: errStatus,
              summary: errResult.summary,
            ),
          );
          _updateLatestRun(currentRun);
          onStateChanged(this);

          insertIndex++;
          if (!errResult.success) {
            onErrorOk = false;
            failed = true;
            failedStepId = errRunner.id;
            _dirtyRunnerIds.add(runner.id);
            currentRun = _skipPendingSteps(currentRun, fromIndex: insertIndex);
            break;
          }
        }

        if (!onErrorOk) break;

        if (_disposed || _generation != gen || _killedForQuit) {
          watcher.setRunning(false);
          return false;
        }

        // Full on-error list succeeded; rerun the runner that failed.
        final rerunLines = <LogLine>[];
        final rerunStep = RunnerRun(
          lines: rerunLines,
          runnerId: runner.id,
          runnerType: runner.type,
          startedAt: _clock.now(),
          status: StepStatus.running,
        );
        currentRun = _insertStep(
          index: insertIndex,
          run: currentRun,
          step: rerunStep,
        );
        _currentRunnerId = runner.id;
        _activeRunner = runner;
        _updateLatestRun(currentRun);
        onStateChanged(this);

        final rerunOut = _SessionRunnerOutput(
          clock: _clock,
          onLine: (line) {
            if (_disposed || _generation != gen) return;
            rerunLines.add(line);
            onStateChanged(this);
          },
        );

        final rerunResult = await runner.run(ctx, out: rerunOut);
        if (identical(_activeRunner, runner)) {
          _activeRunner = null;
        }
        if (_disposed || _generation != gen || _killedForQuit) {
          watcher.setRunning(false);
          return false;
        }

        final rerunStatus = rerunResult.skipped
            ? StepStatus.skipped
            : (rerunResult.success ? StepStatus.success : StepStatus.error);
        currentRun = _replaceStep(
          index: insertIndex,
          run: currentRun,
          step: currentRun.steps[insertIndex].copyWith(
            exitCode: rerunResult.exitCode,
            finishedAt: _clock.now(),
            lines: List<LogLine>.unmodifiable(rerunLines),
            status: rerunStatus,
            summary: rerunResult.summary,
          ),
        );
        _updateLatestRun(currentRun);
        onStateChanged(this);
        insertIndex++;

        if (rerunResult.success) {
          _dirtyRunnerIds.remove(runner.id);
          needsRestart = true;
          currentRun = _skipPendingSteps(
            currentRun,
            fromIndex: insertIndex,
            markDirty: false,
            summary: 'skipped (restarting package)',
          );
          break;
        } else {
          failed = true;
          failedStepId = runner.id;
          _dirtyRunnerIds.add(runner.id);
          currentRun = _skipPendingSteps(currentRun, fromIndex: insertIndex);
          break;
        }
      } else if (runner.retry > 0) {
        _inRecovery = true;
        var retrySucceeded = false;
        for (var attempt = 1; attempt <= runner.retry; attempt++) {
          if (_disposed || _generation != gen || _killedForQuit) {
            watcher.setRunning(false);
            return false;
          }

          stepLines.add(
            LogLine(
              stream: LogStream.info,
              text: 'Retrying ($attempt/${runner.retry})...',
              time: _clock.now(),
            ),
          );
          _activeRunner = runner;
          currentRun = _replaceStep(
            index: stepIndex,
            run: currentRun,
            step: currentRun.steps[stepIndex].copyWith(
              lines: List<LogLine>.unmodifiable(stepLines),
              status: StepStatus.running,
            ),
          );
          _updateLatestRun(currentRun);
          onStateChanged(this);

          final retryResult = await runner.run(ctx, out: out);
          if (identical(_activeRunner, runner)) {
            _activeRunner = null;
          }
          if (_disposed || _generation != gen || _killedForQuit) {
            watcher.setRunning(false);
            return false;
          }

          final retryStatus = retryResult.skipped
              ? StepStatus.skipped
              : (retryResult.success ? StepStatus.success : StepStatus.error);
          currentRun = _replaceStep(
            index: stepIndex,
            run: currentRun,
            step: currentRun.steps[stepIndex].copyWith(
              exitCode: retryResult.exitCode,
              finishedAt: _clock.now(),
              lines: List<LogLine>.unmodifiable(stepLines),
              status: retryStatus,
              summary: retryResult.summary,
            ),
          );
          _updateLatestRun(currentRun);
          onStateChanged(this);

          if (retryResult.success) {
            retrySucceeded = true;
            break;
          }
        }

        if (retrySucceeded) {
          _dirtyRunnerIds.remove(runner.id);
          needsRestart = true;
          currentRun = _skipPendingSteps(
            currentRun,
            fromIndex: stepIndex + 1,
            markDirty: false,
            summary: 'skipped (restarting package)',
          );
          break;
        } else {
          failed = true;
          failedStepId = runner.id;
          _dirtyRunnerIds.add(runner.id);
          currentRun = _skipPendingSteps(currentRun, fromIndex: stepIndex + 1);
          break;
        }
      } else {
        failed = true;
        failedStepId = runner.id;
        _dirtyRunnerIds.add(runner.id);
        currentRun = _skipPendingSteps(currentRun, fromIndex: stepIndex + 1);
        break;
      }
    }

    final finalStatus = failed
        ? (isRecoveryRestart ? PackageStatus.fatal : PackageStatus.error)
        : PackageStatus.success;
    currentRun = currentRun.copyWith(
      failedStep: failedStepId,
      finishedAt: _clock.now(),
      status: finalStatus,
    );
    _updateLatestRun(currentRun);
    _status = finalStatus;
    _runStartedAt = null;
    _currentRunnerId = null;
    if (!needsRestart) {
      _inRecovery = false;
    }
    watcher.setRunning(false);
    onStateChanged(this);

    if (needsRestart &&
        !_disposed &&
        _generation == gen &&
        !_killedForQuit &&
        !_softQuitting &&
        !_paused) {
      return _executeSweep(
        changedFiles: const {},
        isHotkey: false,
        isRecoveryRestart: true,
        sweepRunners: activeNormalRunners,
        trigger: RunTrigger.recovery,
      );
    }

    if (!_disposed && !_softQuitting) {
      final nextHotkey = _pendingHotkey;
      if (nextHotkey != null) {
        _pendingHotkey = null;
        unawaited(runHotkey(nextHotkey));
      } else if (_pendingRerun && !_paused) {
        _pendingRerun = false;
        unawaited(
          runNormal(trigger: RunTrigger.fileChange, usePendingChanges: true),
        );
      }
    }

    return !failed;
  }

  PackageRun _insertStep({
    required int index,
    required PackageRun run,
    required RunnerRun step,
  }) {
    final updated = List<RunnerRun>.from(run.steps)..insert(index, step);
    return run.copyWith(steps: updated);
  }

  void _onFilesChanged(Set<String> paths) {
    if (_disposed || _softQuitting || _paused) return;
    _pendingChangedFiles.addAll(paths);
    unawaited(
      runNormal(trigger: RunTrigger.fileChange, usePendingChanges: true),
    );
  }

  void _recordRun(PackageRun run) {
    _history.addFirst(run);
    while (_history.length > historyLimit) {
      _history.removeLast();
    }
  }

  PackageRun _replaceStep({
    required int index,
    required PackageRun run,
    required RunnerRun step,
  }) {
    final updated = List<RunnerRun>.from(run.steps);
    updated[index] = step;
    return run.copyWith(steps: updated);
  }

  PackageRun _skipPendingSteps(
    PackageRun run, {
    required int fromIndex,
    bool markDirty = true,
    String summary = 'skipped',
  }) {
    var current = run;
    for (var k = fromIndex; k < current.steps.length; k++) {
      final nextStep = current.steps[k];
      if (nextStep.status == StepStatus.pending) {
        if (markDirty) {
          _dirtyRunnerIds.add(nextStep.runnerId);
        }
        current = _replaceStep(
          index: k,
          run: current,
          step: nextStep.copyWith(status: StepStatus.skipped, summary: summary),
        );
      }
    }
    return current;
  }

  void _updateLatestRun(PackageRun run) {
    if (_history.isNotEmpty && _history.first.id == run.id) {
      _history.removeFirst();
    }
    _history.addFirst(run);
  }
}
