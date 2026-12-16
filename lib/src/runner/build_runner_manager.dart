import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';

import '../workspace/workspace_scanner.dart';
import 'build_runner_state.dart';

/// Signature for starting a child process (defaults to [Process.start]).
typedef ProcessStarter = Future<Process> Function(
  String executable,
  List<String> arguments, {
  String? workingDirectory,
});

class _ManagedPackageRunner(final WorkspacePackage package) {
  final List<String> currentCycleLines = [];
  var generation = 0;
  var killedForQuit = false;
  var lastOutput = '';
  DateTime? lastStatusChange;
  Process? process;
  DateTime? runStartedAt;
  RunnerStatus status = RunnerStatus.running;

  PackageRunnerSnapshot toSnapshot(DateTime now) {
    final elapsedMs = status == RunnerStatus.running && runStartedAt != null
        ? now.difference(runStartedAt!).inMilliseconds
        : null;
    return PackageRunnerSnapshot(
      elapsedMs: elapsedMs,
      lastOutput: lastOutput,
      lastStatusChange: lastStatusChange,
      name: package.name,
      path: package.path,
      relativePath: package.relativePath,
      status: status,
    );
  }
}

class BuildRunnerManager({
  Clock? clock,
  required List<WorkspacePackage> packages,
  ProcessStarter? startProcess,
}) {
  this
    : _clock = clock ?? const Clock(),
      _runners = packages.map(_ManagedPackageRunner.new).toList(),
      _startProcess = startProcess ?? _defaultStartProcess;

  final Clock _clock;
  final List<_ManagedPackageRunner> _runners;
  final ProcessStarter _startProcess;
  final _stateController = StreamController<void>.broadcast();
  var _disposed = false;
  DateTime? _lastGlobalStatusChange;
  Future<void>? _operationLock;
  Completer<void>? _softQuitCompleter;
  var _softQuitting = false;
  Timer? _tickTimer;

  static Future<Process> _defaultStartProcess(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
  }) {
    return Process.start(
      executable,
      arguments,
      workingDirectory: workingDirectory,
    );
  }

  bool get isSoftQuitting => _softQuitting;
  DateTime? get lastStatusChange => _lastGlobalStatusChange;
  Stream<void> get onStateChanged => _stateController.stream;

  List<PackageRunnerSnapshot> get snapshots {
    final now = _clock.now();
    return _runners.map((r) => r.toSnapshot(now)).toList(growable: false);
  }

  Future<void> cleanAndRestartAll() {
    return _enqueueOperation(() async {
      if (_disposed || _softQuitting) return;
      await _killAllProcesses();
      await Future.wait(
        _runners.map((runner) async {
          final gen = ++runner.generation;
          runner.currentCycleLines.clear();
          _setStatus(runner, RunnerStatus.running);
          final result = await Process.run('dart', [
            'run',
            'build_runner',
            'clean',
          ], workingDirectory: runner.package.path);
          if (_disposed || runner.generation != gen) return;
          final combined = [
            if (result.stdout is String && (result.stdout as String).isNotEmpty)
              result.stdout as String,
            if (result.stderr is String && (result.stderr as String).isNotEmpty)
              result.stderr as String,
          ].join('\n');
          if (combined.isNotEmpty) {
            runner.lastOutput = combined;
          }
        }),
      );
      await Future.wait(_runners.map(_startBuilder));
    });
  }

  void dispose() {
    _disposed = true;
    _tickTimer?.cancel();
    _stateController.close();
  }

  Future<void> forceQuit() async {
    _disposed = true;
    _tickTimer?.cancel();
    for (final runner in _runners) {
      runner.generation++;
      runner.killedForQuit = true;
      runner.process?.kill(ProcessSignal.sigkill);
      runner.process = null;
    }
    if (_softQuitCompleter != null && !_softQuitCompleter!.isCompleted) {
      _softQuitCompleter!.complete();
    }
  }

  Future<void> refreshAll() {
    return _enqueueOperation(() async {
      if (_disposed || _softQuitting) return;
      await _killAllProcesses();
      await Future.wait(_runners.map(_startBuilder));
    });
  }

  Future<void> softQuit() {
    if (_softQuitCompleter != null) return _softQuitCompleter!.future;
    _softQuitting = true;
    _softQuitCompleter = Completer<void>();
    _notify();

    for (final runner in _runners) {
      if (runner.status != RunnerStatus.running) {
        _killForSoftQuit(runner);
      }
    }
    _checkSoftQuitComplete();
    return _softQuitCompleter!.future;
  }

  Future<void> startAll() async {
    _startTickTimer();
    await Future.wait(_runners.map(_startBuilder));
  }

  void _checkSoftQuitComplete() {
    final completer = _softQuitCompleter;
    if (completer == null || completer.isCompleted) return;
    final anyAlive = _runners.any((r) => r.process != null);
    if (!anyAlive) {
      completer.complete();
    }
  }

  Future<void> _enqueueOperation(Future<void> Function() op) {
    final prev = _operationLock ?? Future<void>.value();
    final next = prev.then((_) => op());
    _operationLock = next.catchError((_) {});
    return next;
  }

  Future<void> _killAllProcesses() async {
    await Future.wait(
      _runners.map((runner) async {
        runner.generation++;
        final proc = runner.process;
        runner.process = null;
        if (proc != null) {
          proc.kill(ProcessSignal.sigterm);
          try {
            await proc.exitCode.timeout(const Duration(seconds: 2));
          } on TimeoutException {
            proc.kill(ProcessSignal.sigkill);
          }
        }
      }),
    );
  }

  void _killForSoftQuit(_ManagedPackageRunner runner) {
    runner.killedForQuit = true;
    final proc = runner.process;
    if (proc != null) {
      proc.kill(ProcessSignal.sigterm);
    }
  }

  void _notify() {
    if (!_disposed && !_stateController.isClosed) {
      _stateController.add(null);
    }
  }

  void _setStatus(_ManagedPackageRunner runner, RunnerStatus nextStatus) {
    final now = _clock.now();
    final changed =
        runner.status != nextStatus || runner.lastStatusChange == null;
    runner.status = nextStatus;
    if (nextStatus == RunnerStatus.running) {
      runner.runStartedAt ??= now;
    } else {
      runner.runStartedAt = null;
    }
    if (changed) {
      runner.lastStatusChange = now;
      _lastGlobalStatusChange = now;
    }
    _notify();
  }

  Future<void> _startBuilder(_ManagedPackageRunner runner) async {
    if (_disposed || _softQuitting) return;
    final gen = ++runner.generation;
    runner.killedForQuit = false;
    runner.currentCycleLines.clear();
    _setStatus(runner, RunnerStatus.running);

    final process = await _startProcess('dart', const [
      'run',
      'build_runner',
      'build',
    ], workingDirectory: runner.package.path);
    runner.process = process;

    void handleLine(String line) {
      if (_disposed || runner.generation != gen) return;
      runner.currentCycleLines.add(line);
      runner.lastOutput = runner.currentCycleLines.join('\n');
      _notify();
    }

    final stdoutDone = process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(handleLine)
        .asFuture<void>();
    final stderrDone = process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(handleLine)
        .asFuture<void>();

    unawaited(
      Future.wait([process.exitCode, stdoutDone, stderrDone]).then((results) {
        if (_disposed || runner.generation != gen) return;
        final code = results.first as int;
        runner.process = null;
        runner.lastOutput = runner.currentCycleLines.join('\n');
        if (!runner.killedForQuit) {
          _setStatus(
            runner,
            code == 0 ? RunnerStatus.complete : RunnerStatus.error,
          );
        }
        _checkSoftQuitComplete();
      }),
    );
  }

  void _startTickTimer() {
    _tickTimer?.cancel();
    _tickTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (_disposed) return;
      if (_runners.any((r) => r.status == RunnerStatus.running)) {
        _notify();
      }
    });
  }
}
