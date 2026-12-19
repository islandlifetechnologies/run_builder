import 'dart:async';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:glob/glob.dart';
import 'package:io_ext/io_ext.dart';
import 'package:path/path.dart' as p;

/// Signature for watching a package directory recursively.
typedef DirectoryWatcher = Stream<FileSystemEvent> Function(String path);

/// Default [DirectoryWatcher] delegating to [fs].
Stream<FileSystemEvent> defaultDirectoryWatcher(String path) =>
    fs.directory(path).watch(recursive: true);

/// Default non-recursive [DirectoryWatcher] delegating to [fs].
Stream<FileSystemEvent> defaultNonRecursiveDirectoryWatcher(String path) =>
    fs.directory(path).watch(recursive: false);

/// Evaluates package-level `watch` / `exclude` globs and built-in ignores.
class PackagePathFilter({
  List<String> exclude = const [],
  required final String packageDir,
  List<String>? watch,
}) {
  this
    : _excludeGlobs = [for (final g in exclude) Glob(_normalizeGlob(g))],
      _hasExplicitWatch = watch != null,
      _watchGlobs = [
        for (final g in watch ?? const ['**']) Glob(_normalizeGlob(g)),
      ],
      _hasPackagesSubdir = fs
          .directory(p.join(packageDir, 'packages'))
          .existsSync();

  static const _generatedSuffixes = [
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

  final List<Glob> _excludeGlobs;
  final bool _hasExplicitWatch;
  final bool _hasPackagesSubdir;
  final List<Glob> _watchGlobs;

  static String _normalizeGlob(String pattern) => pattern.replaceAll('\\', '/');

  /// Returns `true` if [eventPath] should trigger a sweep for [packageDir].
  bool shouldTrigger(String eventPath) {
    final absPath = p.normalize(
      p.isAbsolute(eventPath) ? eventPath : p.join(packageDir, eventPath),
    );
    if (absPath != packageDir && !p.isWithin(packageDir, absPath)) {
      return false;
    }
    final rel = p.relative(absPath, from: packageDir).replaceAll('\\', '/');
    if (rel.isEmpty || rel == '.') return false;

    if (_isBuiltInIgnored(rel)) return false;

    for (final glob in _excludeGlobs) {
      if (glob.matches(rel)) return false;
    }

    if (!_hasExplicitWatch &&
        _hasPackagesSubdir &&
        (rel == 'packages' || rel.startsWith('packages/'))) {
      return false;
    }

    for (final glob in _watchGlobs) {
      if (glob.matches(rel)) return true;
    }
    return false;
  }

  bool _isBuiltInIgnored(String relPath) {
    final segments = relPath.split('/');
    for (final seg in segments) {
      if (seg.startsWith('.')) return true;
      if (seg == '.github') return true;
      if (seg == 'build') return true;
    }
    for (final suffix in _generatedSuffixes) {
      if (relPath.endsWith(suffix)) return true;
    }
    return false;
  }
}

/// Debounced directory watcher for a single package with a self-trigger guard.
class PackageFileWatcher({
  Clock? clock,
  final Duration debounceDuration = const Duration(milliseconds: 250),
  required final PackagePathFilter filter,
  final Duration gracePeriod = const Duration(milliseconds: 200),
  required final void Function(Set<String> changedPaths) onFilesChanged,
  required final String packageDir,
  DirectoryWatcher? watchDirectory,
}) {
  this
    : _clock = clock ?? const Clock(),
      _watchDirectory = watchDirectory ?? defaultDirectoryWatcher;

  final Clock _clock;
  final Set<String> _pendingPaths = {};
  final DirectoryWatcher _watchDirectory;

  Timer? _debounceTimer;
  var _disposed = false;
  DateTime? _ignoreUntil;
  var _isRunning = false;
  // ignore: cancel_subscriptions
  StreamSubscription<FileSystemEvent>? _sub;

  /// Clears any pending debounced trigger.
  void clearPending() {
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _pendingPaths.clear();
  }

  void dispose() {
    _disposed = true;
    clearPending();
    unawaited(_sub?.cancel());
    _sub = null;
  }

  /// Marks whether a sweep is currently running (suppresses self-triggered
  /// events during the run and for [gracePeriod] afterwards).
  void setRunning(bool running) {
    _isRunning = running;
    if (!running) {
      _ignoreUntil = _clock.now().add(gracePeriod);
    }
  }

  void start() {
    if (_disposed || _sub != null) return;
    _sub = _watchDirectory(packageDir).listen(_onEvent, onError: (_, _) {});
  }

  void _onEvent(FileSystemEvent event) {
    if (_disposed) return;
    if (_isRunning) return;
    final ignoreUntil = _ignoreUntil;
    if (ignoreUntil != null && _clock.now().isBefore(ignoreUntil)) {
      return;
    }

    if (!filter.shouldTrigger(event.path)) return;

    final absPath = p.normalize(
      p.isAbsolute(event.path) ? event.path : p.join(packageDir, event.path),
    );
    _pendingPaths.add(absPath);

    _debounceTimer?.cancel();
    _debounceTimer = Timer(debounceDuration, () {
      if (_disposed || _pendingPaths.isEmpty) return;
      final batch = Set<String>.from(_pendingPaths);
      _pendingPaths.clear();
      onFilesChanged(batch);
    });
  }
}

/// Debounced watcher for a single configuration file (e.g. `.run_builder.yaml`).
class ConfigFileWatcher({
  required String configPath,
  final Duration debounceDuration = const Duration(milliseconds: 200),
  required final void Function() onChanged,
  DirectoryWatcher? watchDirectory,
}) {
  this
    : _configPath = p.normalize(p.absolute(configPath)),
      _watchDirectory = watchDirectory ?? defaultNonRecursiveDirectoryWatcher;

  final String _configPath;
  final DirectoryWatcher _watchDirectory;

  Timer? _debounceTimer;
  var _disposed = false;
  // ignore: cancel_subscriptions
  StreamSubscription<FileSystemEvent>? _sub;

  void dispose() {
    _disposed = true;
    _debounceTimer?.cancel();
    _debounceTimer = null;
    unawaited(_sub?.cancel());
    _sub = null;
  }

  void start() {
    if (_disposed || _sub != null) return;
    final dir = p.dirname(_configPath);
    _sub = _watchDirectory(dir).listen(_onEvent, onError: (_, _) {});
  }

  void _onEvent(FileSystemEvent event) {
    if (_disposed) return;
    final dir = p.dirname(_configPath);
    final absPath = p.normalize(
      p.isAbsolute(event.path) ? event.path : p.join(dir, event.path),
    );
    if (absPath != _configPath) return;

    _debounceTimer?.cancel();
    _debounceTimer = Timer(debounceDuration, () {
      if (_disposed) return;
      onChanged();
    });
  }
}
