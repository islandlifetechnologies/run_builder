import 'dart:async';

import 'package:clock/clock.dart';

import '../runners/process_support.dart';
import '../runners/runner.dart';
import '../workspace/workspace_scanner.dart';
import 'file_watcher.dart';
import 'package_session.dart';
import 'run_history.dart';

/// Describes a runner bound to a hotkey for UI display and WebSocket state.
class const HotkeyBinding({
  required final String description,
  required final String runnerId,
}) {
  Map<String, dynamic> toJson() => {
    'description': description,
    'runnerId': runnerId,
  };
}

/// Orchestrates [PackageSession]s across all configured packages.
class PackageRunManager({
  var bool _autorun = true,
  Clock? clock,
  final Duration debounceDuration = const Duration(milliseconds: 250),
  final bool exitMode = false,
  var int _historyLimit = 5,
  required List<WorkspacePackage> packages,
  required Map<String, List<Runner>> runnersByPackagePath,
  ProcessStarter? startProcess,
  final DirectoryWatcher? watchDirectory,
  required var String _workspaceRoot,
}) {
  this
    : _clock = clock ?? const Clock(),
      _startProcess = startProcess ?? defaultProcessStarter {
    _sessions = _buildSessions(packages, runnersByPackagePath);
  }

  final Clock _clock;
  final ProcessStarter _startProcess;
  final _stateController = StreamController<void>.broadcast();

  var _disposed = false;
  DateTime? _lastGlobalStatusChange;
  Future<void>? _operationLock;
  var _paused = false;
  late List<PackageSession> _sessions;
  Completer<void>? _softQuitCompleter;
  var _softQuitting = false;
  Timer? _tickTimer;
  bool get autorun => _autorun;
  int get historyLimit => _historyLimit;

  /// Distinct hotkey bindings aggregated across all packages, preserving
  /// discovery order.
  Map<String, List<HotkeyBinding>> get hotkeyBindings {
    final map = <String, List<HotkeyBinding>>{};
    final seenPerKey = <String, Set<String>>{};
    for (final session in _sessions) {
      for (final runner in session.runners) {
        if (!runner.enabled || (!exitMode && runner.exitOnly)) continue;
        final key = runner.hotkey?.key;
        if (key == null) continue;
        final desc = runner.effectiveHotkeyDescription;
        final dedupKey = '${runner.id}\u0000$desc';
        final seen = seenPerKey[key] ??= <String>{};
        if (seen.add(dedupKey)) {
          (map[key] ??= []).add(
            HotkeyBinding(description: desc, runnerId: runner.id),
          );
        }
      }
    }
    return map;
  }

  bool get isAnyRunning => _sessions.any((s) => s.isRunning);
  bool get isPaused => _paused;
  bool get isSoftQuitting => _softQuitting;
  DateTime? get lastStatusChange => _lastGlobalStatusChange;
  Stream<void> get onStateChanged => _stateController.stream;

  List<PackageSnapshot> get snapshots {
    final now = _clock.now();
    return _sessions.map((s) => s.toSnapshot(now)).toList(growable: false);
  }

  String get workspaceRoot => _workspaceRoot;

  /// Human-readable label for [key] shown in the hotkey bar.
  String describeHotkey(String key) {
    final bindings = hotkeyBindings[key];
    if (bindings == null || bindings.isEmpty) return key;
    final descs = <String>[];
    for (final b in bindings) {
      if (!descs.contains(b.description)) {
        descs.add(b.description);
      }
    }
    return descs.join(', ');
  }

  void dispose() {
    _disposed = true;
    _tickTimer?.cancel();
    for (final session in _sessions) {
      session.dispose();
    }
    _stateController.close();
  }

  Future<void> forceQuit() async {
    _disposed = true;
    _tickTimer?.cancel();
    for (final session in _sessions) {
      session.forceQuit();
    }
    if (_softQuitCompleter != null && !_softQuitCompleter!.isCompleted) {
      _softQuitCompleter!.complete();
    }
  }

  /// Returns `true` if any runner in any package binds [key] (which overrides
  /// built-in `q`, `Q`, or `r`).
  bool isBuiltinOverridden(String key) => hotkeyBindings.containsKey(key);

  /// Returns whether [runnerId] is currently disabled for [packagePath].
  bool isStepDisabled(String packagePath, String runnerId) {
    final session = _sessionForPath(packagePath);
    return session?.isRunnerDisabled(runnerId) ?? false;
  }

  /// Returns the unique key for the session at [index].
  String keyForSnapshot(int index) => _sessions[index].package.key;

  void pause() {
    if (_disposed || _softQuitting || _paused) return;
    _paused = true;
    for (final session in _sessions) {
      session.setPaused(true);
    }
    _notify();
  }

  Future<void> refreshAll() {
    return _enqueueOperation(() async {
      if (_disposed || _softQuitting) return;
      for (final session in _sessions) {
        session.clearPending();
        session.killActive();
      }
      await Future.wait([
        for (final session in _sessions)
          session.runNormal(ignorePause: true, trigger: RunTrigger.refresh),
      ]);
    });
  }

  Future<void> reload({
    required bool autorun,
    required int historyLimit,
    required List<WorkspacePackage> packages,
    required Map<String, List<Runner>> runnersByPackagePath,
    required String workspaceRoot,
  }) {
    return _enqueueOperation(() async {
      if (_disposed || _softQuitting) return;
      for (final session in _sessions) {
        session.forceQuit();
        session.dispose();
      }
      _autorun = autorun;
      _historyLimit = historyLimit;
      _workspaceRoot = workspaceRoot;
      _paused = false;
      _sessions = _buildSessions(packages, runnersByPackagePath);
      for (final session in _sessions) {
        session.startWatcher();
      }
      _notify();
      await Future.wait([
        for (final session in _sessions)
          session.runNormal(ignorePause: true, trigger: RunTrigger.refresh),
      ]);
    });
  }

  Future<void> rerunPackage(String packageName) {
    return _rerunSessionWhere((s) => s.package.name == packageName);
  }

  Future<void> rerunPackageByPath(String packageKey) {
    final target = _sessionForKey(packageKey);
    if (target == null) return Future<void>.value();
    return _rerunSessionWhere((s) => identical(s, target));
  }

  Future<void> softQuit() {
    if (_softQuitCompleter != null) return _softQuitCompleter!.future;
    _softQuitting = true;
    _softQuitCompleter = Completer<void>();
    for (final session in _sessions) {
      session.markSoftQuitting();
    }
    _notify();
    _checkSoftQuitComplete();
    return _softQuitCompleter!.future;
  }

  Future<void> startAll({bool watch = true}) async {
    if (watch) {
      _startTickTimer();
      for (final session in _sessions) {
        session.startWatcher();
      }
    }
    if (autorun) {
      await Future.wait([
        for (final session in _sessions)
          session.runNormal(trigger: RunTrigger.startup).then((_) {
            if (exitMode &&
                (session.status == PackageStatus.error ||
                    session.status == PackageStatus.fatal)) {
              for (final other in _sessions) {
                if (!identical(other, session)) {
                  other.forceQuit();
                }
              }
            }
          }),
      ]);
    } else {
      _notify();
    }
  }

  /// Returns `(enabled, total)` counts of config-enabled normal steps for
  /// [packagePath].
  ({int enabled, int total}) stepCountsForPackage(String packagePath) {
    final session = _sessionForPath(packagePath);
    if (session == null) return (enabled: 0, total: 0);
    final total = session.normalRunners.length;
    final enabled = session.activeNormalRunners.length;
    return (enabled: enabled, total: total);
  }

  /// Returns the config-enabled normal step IDs for [packagePath].
  List<String> stepsForPackage(String packagePath) {
    final session = _sessionForPath(packagePath);
    if (session == null) return const [];
    return [for (final r in session.normalRunners) r.id];
  }

  /// Toggles whether [runnerId] is enabled for [packagePath] and notifies
  /// listeners.
  void toggleStepEnabled(String packagePath, String runnerId) {
    final session = _sessionForPath(packagePath);
    if (session == null) return;
    session.toggleRunnerEnabled(runnerId);
    _notify();
  }

  Future<void> triggerHotkey(String key) {
    return _enqueueOperation(() async {
      if (_disposed || _softQuitting) return;
      await Future.wait([
        for (final session in _sessions)
          if (session.runnersForHotkey(key).isNotEmpty) session.runHotkey(key),
      ]);
    });
  }

  Future<void> unpause() {
    if (_disposed || _softQuitting) return Future<void>.value();
    _paused = false;
    for (final session in _sessions) {
      session.setPaused(false);
    }
    _notify();
    return refreshAll();
  }

  List<PackageSession> _buildSessions(
    List<WorkspacePackage> packages,
    Map<String, List<Runner>> runnersByPackagePath,
  ) => [
    for (final pkg in packages)
      PackageSession(
        clock: _clock,
        debounceDuration: debounceDuration,
        exitMode: exitMode,
        historyLimit: _historyLimit,
        onStateChanged: _onSessionChanged,
        package: pkg,
        runners:
            runnersByPackagePath[pkg.key] ??
            runnersByPackagePath[pkg.path] ??
            const [],
        startProcess: _startProcess,
        watchDirectory: watchDirectory,
        workspaceRoot: _workspaceRoot,
      ),
  ];

  void _checkSoftQuitComplete() {
    final completer = _softQuitCompleter;
    if (completer == null || completer.isCompleted) return;
    final anyRunning = _sessions.any((s) => s.isRunning);
    if (!anyRunning) {
      completer.complete();
    }
  }

  Future<void> _enqueueOperation(Future<void> Function() op) {
    final prev = _operationLock ?? Future<void>.value();
    final next = prev.then((_) => op());
    _operationLock = next.catchError((_) {});
    return next;
  }

  void _notify() {
    if (_disposed || _stateController.isClosed) return;
    _stateController.add(null);
  }

  void _onSessionChanged(PackageSession session) {
    _lastGlobalStatusChange = _clock.now();
    _notify();
    if (_softQuitting) {
      _checkSoftQuitComplete();
    }
  }

  Future<void> _rerunSessionWhere(bool Function(PackageSession) predicate) {
    return _enqueueOperation(() async {
      if (_disposed || _softQuitting) return;
      for (final session in _sessions) {
        if (predicate(session)) {
          session.clearPending();
          session.killActive();
          await session.runNormal(
            ignorePause: true,
            trigger: RunTrigger.refresh,
          );
          break;
        }
      }
    });
  }

  PackageSession? _sessionForKey(String packageKey) {
    for (final session in _sessions) {
      if (session.package.key == packageKey) return session;
    }
    for (final session in _sessions) {
      if (session.package.path == packageKey) return session;
    }
    return null;
  }

  PackageSession? _sessionForPath(String packageKey) =>
      _sessionForKey(packageKey);

  void _startTickTimer() {
    _tickTimer?.cancel();
    _tickTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (_disposed) return;
      if (_sessions.any((s) => s.isRunning)) {
        _notify();
      }
    });
  }
}
