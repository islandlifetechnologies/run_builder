import 'package:json_annotation/json_annotation.dart';

/// Code-based identifier for each built-in runner implementation.
enum RunnerType {
  @JsonValue('analysis-options')
  analysisOptions('analysis-options'),
  build('build'),
  changelog('changelog'),
  @JsonValue('clean-build')
  cleanBuild('clean-build'),
  fix('fix'),
  format('format'),
  license('license'),
  lint('lint'),
  publish('publish'),
  @JsonValue('pubspec-dependency-any')
  pubspecDependencyAny('pubspec-dependency-any'),
  @JsonValue('pubspec-dependency-any-fix')
  pubspecDependencyAnyFix('pubspec-dependency-any-fix'),
  @JsonValue('pubspec-dependency-sort')
  pubspecDependencySort('pubspec-dependency-sort'),
  @JsonValue('pubspec-lock')
  pubspecLock('pubspec-lock'),
  shell('shell'),
  test('test');

  const RunnerType(this.key);

  /// The string key used in `.run_builder.yaml` (`runner: <key>`).
  final String key;

  /// Parses a [RunnerType] from its config [key], or returns `null` if unknown.
  static RunnerType? tryParse(String value) {
    for (final type in RunnerType.values) {
      if (type.key == value) return type;
    }
    return null;
  }

  /// Default runner types that cannot execute in the same sweep as this type.
  List<RunnerType> get defaultConflictsWith => switch (this) {
    RunnerType.build => const [RunnerType.cleanBuild],
    RunnerType.cleanBuild => const [RunnerType.build],
    _ => const [],
  };

  /// Whether this runner type defaults to `exit-only: true`.
  bool get defaultExitOnly => switch (this) {
    RunnerType.changelog ||
    RunnerType.license ||
    RunnerType.pubspecLock => true,
    _ => false,
  };

  /// Default hotkey description when a hotkey is configured without one.
  String get defaultHotkeyDescription => switch (this) {
    RunnerType.analysisOptions => 'Analysis Options',
    RunnerType.build => 'Build',
    RunnerType.changelog => 'Changelog',
    RunnerType.cleanBuild => 'Clean & Build',
    RunnerType.fix => 'Fix',
    RunnerType.format => 'Format',
    RunnerType.license => 'License',
    RunnerType.lint => 'Lint',
    RunnerType.publish => 'Publish',
    RunnerType.pubspecDependencyAny => 'Any Dependency',
    RunnerType.pubspecDependencyAnyFix => 'Fix Any Dependency',
    RunnerType.pubspecDependencySort => 'Pubspec Dependency Sort',
    RunnerType.pubspecLock => 'Pubspec Lock',
    RunnerType.shell => 'Run command',
    RunnerType.test => 'Test',
  };
}
