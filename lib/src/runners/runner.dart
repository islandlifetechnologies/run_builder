import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

import '../config/hotkey_data.dart';
import '../config/runner_data.dart';
import '../config/runner_ref.dart';
import '../config/runner_type.dart';
import 'analysis_options_runner.dart';
import 'build_runner.dart' as runners;
import 'changelog_runner.dart';
import 'clean_build_runner.dart';
import 'fix_runner.dart';
import 'format_runner.dart';
import 'license_runner.dart';
import 'lint_runner.dart';
import 'process_support.dart';
import 'publish_runner.dart';
import 'pubspec_dependency_any_fix_runner.dart';
import 'pubspec_dependency_any_runner.dart';
import 'pubspec_dependency_sort_runner.dart';
import 'pubspec_lock_runner.dart';
import 'shell_runner.dart';
import 'test_runner.dart';

/// Execution context passed to [Runner.run].
class const RunnerContext({
  final bool dependsOnFlutter = false,
  required final String packageName,
  required final String packagePath,
  final ProcessStarter startProcess = defaultProcessStarter,
  final bool usesBuildRunner = false,
  required final String workspaceRoot,
}) {}

/// Outcome of a single [Runner.run] invocation.
class const RunnerResult({
  required final int exitCode,
  final bool skipped = false,
  required final bool success,
  final String summary = '',
}) {}

/// Base class for all built-in runners (mirroring `reserve`'s `Interceptor`).
abstract class Runner(
  final RunnerType type, {
  List<RunnerType>? conflictsWith,
  final bool enabled = true,
  final List<String> exclude = const [],
  bool? exitOnly,
  final HotkeyData? hotkey,
  required final String id,
  final List<String>? include,
  final Map<String, dynamic> values = const {},
  required final String workingDirectory,
}) {
  this
    : conflictsWith = conflictsWith ?? type.defaultConflictsWith,
      _exitOnly = exitOnly ?? type.defaultExitOnly,
      _includeGlobs = [
        for (final pattern in include ?? const <String>[])
          Glob(_normalizeGlob(pattern)),
      ],
      _excludeGlobs = [
        for (final pattern in exclude) Glob(_normalizeGlob(pattern)),
      ];

  final List<RunnerType> conflictsWith;

  final List<Glob> _excludeGlobs;
  final List<Glob> _includeGlobs;
  bool _exitOnly;
  List<Runner>? _onError;
  var _retry = 0;

  /// Instantiates a [Runner] from [data], resolving `working-directory`
  /// against [packageDir] when relative or omitted.
  static Runner create(RunnerData data, {required String packageDir}) {
    final normalizedPkg = p.normalize(p.absolute(packageDir));
    final rawDir = data.workingDirectory;
    final resolvedDir = rawDir == null || rawDir.isEmpty
        ? normalizedPkg
        : p.normalize(
            p.isAbsolute(rawDir) ? rawDir : p.join(normalizedPkg, rawDir),
          );

    final runner = switch (data.runner) {
      RunnerType.analysisOptions => AnalysisOptionsRunner.builder(
        data: data,
        workingDirectory: resolvedDir,
      ),
      RunnerType.build => runners.BuildRunner.builder(
        data: data,
        workingDirectory: resolvedDir,
      ),
      RunnerType.changelog => ChangelogRunner.builder(
        data: data,
        workingDirectory: resolvedDir,
      ),
      RunnerType.cleanBuild => CleanBuildRunner.builder(
        data: data,
        workingDirectory: resolvedDir,
      ),
      RunnerType.fix => FixRunner.builder(
        data: data,
        workingDirectory: resolvedDir,
      ),
      RunnerType.license => LicenseRunner.builder(
        data: data,
        workingDirectory: resolvedDir,
      ),
      RunnerType.publish => PublishRunner.builder(
        data: data,
        workingDirectory: resolvedDir,
      ),
      RunnerType.pubspecDependencyAny => PubspecDependencyAnyRunner.builder(
        data: data,
        workingDirectory: resolvedDir,
      ),
      RunnerType.pubspecDependencyAnyFix =>
        PubspecDependencyAnyFixRunner.builder(
          data: data,
          workingDirectory: resolvedDir,
        ),
      RunnerType.pubspecDependencySort => PubspecDependencySortRunner.builder(
        data: data,
        workingDirectory: resolvedDir,
      ),
      RunnerType.pubspecLock => PubspecLockRunner.builder(
        data: data,
        workingDirectory: resolvedDir,
      ),
      RunnerType.shell => ShellRunner.builder(
        data: data,
        workingDirectory: resolvedDir,
      ),
      RunnerType.format => FormatRunner.builder(
        data: data,
        workingDirectory: resolvedDir,
      ),
      RunnerType.lint => LintRunner.builder(
        data: data,
        workingDirectory: resolvedDir,
      ),
      RunnerType.test => TestRunner.builder(
        data: data,
        workingDirectory: resolvedDir,
      ),
    };

    final List<Runner>? onErrorRunners;
    if (data.onError == null) {
      onErrorRunners = null;
    } else {
      onErrorRunners = [
        for (final ref in data.onError!)
          switch (ref) {
            InlineRunnerRef(runner: final inlineData) => Runner.create(
              inlineData,
              packageDir: packageDir,
            ),
            NamedRunnerRef(:final id) => throw ArgumentError(
              'Unresolved on-error runner reference "$id" on runner "${data.id}".',
            ),
          },
      ];
    }

    return runner
      .._exitOnly = data.exitOnly ?? runner.type.defaultExitOnly
      .._onError = onErrorRunners
      .._retry = parseRetry(data.retry);
  }

  /// Parses a dynamic [input] into `int` or `double`.
  static T? maybeParseNum<T extends num>(dynamic input) {
    num? result;
    if (input is String) {
      result = num.tryParse(input);
    } else if (input is num) {
      result = input;
    }
    if (result == null) return null;
    if (T == int) return result.toInt() as T;
    if (T == double) return result.toDouble() as T;
    return result as T;
  }

  /// Parses a dynamic [input] into a `bool`.
  static bool parseBool(dynamic input, {bool defaultsTo = false}) {
    if (input is bool) return input;
    if (input is String) return input.toLowerCase() == 'true';
    return defaultsTo;
  }

  /// Normalizes a raw `retry` config value (`bool`, `int`, or `String`) to a
  /// non-negative retry count (`true` -> `1`, `false` / `<= 0` -> `0`).
  static int parseRetry(Object? input) {
    if (input == null) return 0;
    if (input is bool) return input ? 1 : 0;
    if (input is int) return input > 0 ? input : 0;
    if (input is num) {
      final n = input.toInt();
      return n > 0 ? n : 0;
    }
    if (input is String) {
      final trimmed = input.trim();
      final asInt = int.tryParse(trimmed);
      if (asInt != null) return asInt > 0 ? asInt : 0;
      return parseBool(trimmed) ? 1 : 0;
    }
    return 0;
  }

  static String _normalizeGlob(String pattern) => pattern.replaceAll('\\', '/');

  /// Default hotkey description when the config does not provide one.
  String get defaultHotkeyDescription => type.defaultHotkeyDescription;

  /// Effective description shown in the UI hotkey bar and web UI.
  String get effectiveHotkeyDescription =>
      hotkey?.description ?? defaultHotkeyDescription;

  /// Whether this runner only executes when `run_builder` is started with
  /// `--exit`.
  bool get exitOnly => _exitOnly;

  /// Optional list of runners to execute when this runner fails.
  List<Runner>? get onError => _onError;

  /// Number of retry attempts when this runner fails (ignored if [onError]
  /// is set).
  int get retry => _retry;

  /// Cancels an active execution (e.g., kills the child process).
  void cancel();

  /// Returns `true` if [changedPath] (absolute or relative to
  /// [workingDirectory]) falls inside [workingDirectory], matches [include]
  /// (if set), and does not match [exclude].
  bool matchesChange(String changedPath) {
    final absPath = p.normalize(
      p.isAbsolute(changedPath)
          ? changedPath
          : p.join(workingDirectory, changedPath),
    );
    if (absPath != workingDirectory && !p.isWithin(workingDirectory, absPath)) {
      return false;
    }
    final rel = p
        .relative(absPath, from: workingDirectory)
        .replaceAll('\\', '/');
    if (rel == '.' || rel.isEmpty) return false;

    for (final glob in _excludeGlobs) {
      if (glob.matches(rel)) return false;
    }
    if (include == null) return true;
    for (final glob in _includeGlobs) {
      if (glob.matches(rel)) return true;
    }
    return false;
  }

  /// Executes this runner and streams output to [out].
  Future<RunnerResult> run(RunnerContext ctx, {required RunnerOutput out});
}
