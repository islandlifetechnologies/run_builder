import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:io_ext/io_ext.dart';

import '../workspace/workspace_scanner.dart';
import 'build_runner_state.dart';

/// Signature for starting a child process (defaults to [Process.start]).
typedef ProcessStarter = Future<Process> Function(
  String executable,
  List<String> arguments, {
  String? workingDirectory,
});

/// Signature for watching a package directory recursively.
typedef DirectoryWatcher = Stream<FileSystemEvent> Function(String path);

class _ManagedPackageRunner(final WorkspacePackage package) {
  final List<String> currentCycleLines = [];
  Timer? debounceTimer;
  var generation = 0;
  var killedForQuit = false;
  var lastOutput = '';
  DateTime? lastStatusChange;
  var pendingRebuild = false;
  Process? process;
  DateTime? runStartedAt;
  RunnerStatus status = RunnerStatus.running;
  // ignore: cancel_subscriptions
  StreamSubscription<FileSystemEvent>? watchSub;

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
  final Duration _debounceDuration = const Duration(milliseconds: 250),
  required List<WorkspacePackage> packages,
  ProcessStarter? startProcess,
  DirectoryWatcher? watchDirectory,
}) {
  this
    : _clock = clock ?? const Clock(),
      _runners = packages.map(_ManagedPackageRunner.new).toList(),
      _startProcess = startProcess ?? _defaultStartProcess,
      _watchDirectory = watchDirectory ?? _defaultWatchDirectory;

  final Clock _clock;
  final List<_ManagedPackageRunner> _runners;
  final ProcessStarter _startProcess;
  final _stateController = StreamController<void>.broadcast();
  final DirectoryWatcher _watchDirectory;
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

  static Stream<FileSystemEvent> _defaultWatchDirectory(String path) {
    return fs.directory(path).watch(recursive: true);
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
      _clearPendingRebuilds();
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
    _stopAllWatchers();
    _stateController.close();
  }

  Future<void> forceQuit() async {
    _disposed = true;
    _tickTimer?.cancel();
    _stopAllWatchers();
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
      _clearPendingRebuilds();
      await _killAllProcesses();
      await Future.wait(_runners.map(_startBuilder));
    });
  }

  Future<void> softQuit() {
    if (_softQuitCompleter != null) return _softQuitCompleter!.future;
    _softQuitting = true;
    _softQuitCompleter = Completer<void>();
    _stopAllWatchers();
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
    for (final runner in _runners) {
      _startWatcher(runner);
    }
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

  void _clearPendingRebuilds() {
    for (final runner in _runners) {
      runner.debounceTimer?.cancel();
      runner.debounceTimer = null;
      runner.pendingRebuild = false;
    }
  }

  Future<void> _enqueueOperation(Future<void> Function() op) {
    final prev = _operationLock ?? Future<void>.value();
    final next = prev.then((_) => op());
    _operationLock = next.catchError((_) {});
    return next;
  }

  bool _isIgnoredPath(String path) {
    final normalized = path.replaceAll('\\', '/');
    if (normalized.contains('/.dart_tool/') ||
        normalized.endsWith('/.dart_tool') ||
        normalized.contains('/.git/') ||
        normalized.endsWith('/.git') ||
        normalized.contains('/build/')) {
      return true;
    }
    const generatedSuffixes = [
      '.g.dart',
      '.freezed.dart',
      '.gr.dart',
      '.mocks.dart',
      '.config.dart',
      '.chopper.dart',
      '.pb.dart',
      '.pbenum.dart',
      '.pbjson.dart',
      '.pbserver.dart',
    ];
    for (final suffix in generatedSuffixes) {
      if (normalized.endsWith(suffix)) {
        return true;
      }
    }
    return false;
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

  void _onFileChanged(_ManagedPackageRunner runner, FileSystemEvent event) {
    if (_disposed || _softQuitting || _isIgnoredPath(event.path)) {
      return;
    }
    runner.debounceTimer?.cancel();
    runner.debounceTimer = Timer(_debounceDuration, () {
      runner.debounceTimer = null;
      if (_disposed || _softQuitting) return;
      if (runner.process != null) {
        runner.pendingRebuild = true;
      } else {
        unawaited(_startBuilder(runner));
      }
    });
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
        if (runner.pendingRebuild && !_softQuitting) {
          runner.pendingRebuild = false;
          unawaited(_startBuilder(runner));
          return;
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

  void _startWatcher(_ManagedPackageRunner runner) {
    if (_disposed || _softQuitting || runner.watchSub != null) return;
    runner.watchSub = _watchDirectory(runner.package.path)
        .listen((event) => _onFileChanged(runner, event), onError: (_, _) {});
  }

  void _stopAllWatchers() {
    for (final runner in _runners) {
      runner.debounceTimer?.cancel();
      runner.debounceTimer = null;
      runner.pendingRebuild = false;
      unawaited(runner.watchSub?.cancel());
      runner.watchSub = null;
    }
  }
}
