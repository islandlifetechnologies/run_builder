import 'package:json_annotation/json_annotation.dart';

part 'runner_options.g.dart';

/// Fail-severity threshold for [LintOptions].
enum LintFailLevel {
  info('info'),
  warning('warning'),
  error('error'),
  none('none');

  const LintFailLevel(this.key);

  final String key;

  /// Parses a [LintFailLevel] from its string key, or throws [FormatException].
  static LintFailLevel fromString(String value) {
    for (final level in LintFailLevel.values) {
      if (level.key == value) return level;
    }
    throw FormatException(
      'Invalid fail-level "$value". Expected one of: '
      '${LintFailLevel.values.map((e) => e.key).join(', ')}.',
    );
  }
}

/// Typed `values` options for `AnalysisOptionsRunner`.
@JsonSerializable(createJsonSchema: true, explicitToJson: true)
class const AnalysisOptionsOptions() {
  factory AnalysisOptionsOptions.fromJson(Map<String, dynamic> json) =>
      _$AnalysisOptionsOptionsFromJson(json);

  static const jsonSchema = _$AnalysisOptionsOptionsJsonSchema;

  Map<String, dynamic> toJson() => _$AnalysisOptionsOptionsToJson(this);
}

/// Typed `values` options for `BuildRunner`.
@JsonSerializable(createJsonSchema: true, explicitToJson: true)
class const BuildOptions({final List<String> args = const []}) {
  factory BuildOptions.fromJson(Map<String, dynamic> json) =>
      _$BuildOptionsFromJson(json);

  static const jsonSchema = _$BuildOptionsJsonSchema;

  Map<String, dynamic> toJson() => _$BuildOptionsToJson(this);
}

/// Typed `values` options for `CleanBuildRunner`.
@JsonSerializable(createJsonSchema: true, explicitToJson: true)
class const CleanBuildOptions({final List<String> args = const []}) {
  factory CleanBuildOptions.fromJson(Map<String, dynamic> json) =>
      _$CleanBuildOptionsFromJson(json);

  static const jsonSchema = _$CleanBuildOptionsJsonSchema;

  Map<String, dynamic> toJson() => _$CleanBuildOptionsToJson(this);
}

/// Typed `values` options for `FixRunner`.
@JsonSerializable(createJsonSchema: true, explicitToJson: true)
class const FixOptions({final List<String> args = const []}) {
  factory FixOptions.fromJson(Map<String, dynamic> json) =>
      _$FixOptionsFromJson(json);

  static const jsonSchema = _$FixOptionsJsonSchema;

  Map<String, dynamic> toJson() => _$FixOptionsToJson(this);
}

/// Typed `values` options for `ShellRunner`.
@JsonSerializable(createJsonSchema: true, explicitToJson: true)
class const ShellOptions({
  final List<String>? args,
  required final String command,
  final Map<String, String> env = const {},
  @JsonKey(name: 'include-parent-environment')
  final bool includeParentEnvironment = true,
  @JsonKey(name: 'run-in-shell') final bool runInShell = false,
}) {
  factory ShellOptions.fromJson(Map<String, dynamic> json) =>
      _$ShellOptionsFromJson(json);

  static const jsonSchema = _$ShellOptionsJsonSchema;

  Map<String, dynamic> toJson() => _$ShellOptionsToJson(this);
}

/// Typed `values` options for `FormatRunner`.
@JsonSerializable(createJsonSchema: true, explicitToJson: true)
class const FormatOptions({
  final List<String> args = const [],
  @JsonKey(name: 'error-if-changed') final bool errorIfChanged = false,
  @JsonKey(name: 'exclude-paths') final List<String> excludePaths = const [],
  final List<String> paths = const [
    'bin',
    'lib',
    'test',
    'integration_test',
    'tool',
  ],
}) {
  factory FormatOptions.fromJson(Map<String, dynamic> json) =>
      _$FormatOptionsFromJson(json);

  static const jsonSchema = _$FormatOptionsJsonSchema;

  Map<String, dynamic> toJson() => _$FormatOptionsToJson(this);
}

/// Typed `values` options for `LintRunner`.
@JsonSerializable(createJsonSchema: true, explicitToJson: true)
class const LintOptions({
  final List<String> args = const [],
  @JsonKey(name: 'fail-level')
  final LintFailLevel failLevel = LintFailLevel.info,
  final List<String>? paths,
}) {
  factory LintOptions.fromJson(Map<String, dynamic> json) =>
      _$LintOptionsFromJson(json);

  static const jsonSchema = _$LintOptionsJsonSchema;

  Map<String, dynamic> toJson() => _$LintOptionsToJson(this);
}

/// Typed `values` options for `TestRunner`.
@JsonSerializable(createJsonSchema: true, explicitToJson: true)
class const TestOptions({
  final List<String> args = const [],
  @JsonKey(name: 'exclude-paths') final List<String> excludePaths = const [],
  final Object? flutter = 'auto',
  final List<String>? paths,
}) {
  factory TestOptions.fromJson(Map<String, dynamic> json) =>
      _$TestOptionsFromJson(json);

  static const jsonSchema = _$TestOptionsJsonSchema;

  Map<String, dynamic> toJson() => _$TestOptionsToJson(this);
}

/// Typed `values` options for `ChangelogRunner`.
@JsonSerializable(createJsonSchema: true, explicitToJson: true)
class const ChangelogOptions() {
  factory ChangelogOptions.fromJson(Map<String, dynamic> json) =>
      _$ChangelogOptionsFromJson(json);

  static const jsonSchema = _$ChangelogOptionsJsonSchema;

  Map<String, dynamic> toJson() => _$ChangelogOptionsToJson(this);
}

/// Typed `values` options for `LicenseRunner`.
@JsonSerializable(createJsonSchema: true, explicitToJson: true)
class const LicenseOptions() {
  factory LicenseOptions.fromJson(Map<String, dynamic> json) =>
      _$LicenseOptionsFromJson(json);

  static const jsonSchema = _$LicenseOptionsJsonSchema;

  Map<String, dynamic> toJson() => _$LicenseOptionsToJson(this);
}

/// Typed `values` options for `PublishRunner`.
@JsonSerializable(createJsonSchema: true, explicitToJson: true)
class const PublishOptions({final List<String> args = const []}) {
  factory PublishOptions.fromJson(Map<String, dynamic> json) =>
      _$PublishOptionsFromJson(json);

  static const jsonSchema = _$PublishOptionsJsonSchema;

  Map<String, dynamic> toJson() => _$PublishOptionsToJson(this);
}

/// Typed `values` options for `PubspecDependencyAnyRunner`.
@JsonSerializable(createJsonSchema: true, explicitToJson: true)
class const PubspecDependencyAnyOptions() {
  factory PubspecDependencyAnyOptions.fromJson(Map<String, dynamic> json) =>
      _$PubspecDependencyAnyOptionsFromJson(json);

  static const jsonSchema = _$PubspecDependencyAnyOptionsJsonSchema;

  Map<String, dynamic> toJson() => _$PubspecDependencyAnyOptionsToJson(this);
}

/// Typed `values` options for `PubspecDependencyAnyFixRunner`.
@JsonSerializable(createJsonSchema: true, explicitToJson: true)
class const PubspecDependencyAnyFixOptions({
  @JsonKey(name: 'pub-token-name') final String? pubTokenName,
}) {
  factory PubspecDependencyAnyFixOptions.fromJson(Map<String, dynamic> json) =>
      _$PubspecDependencyAnyFixOptionsFromJson(json);

  static const jsonSchema = _$PubspecDependencyAnyFixOptionsJsonSchema;

  Map<String, dynamic> toJson() => _$PubspecDependencyAnyFixOptionsToJson(this);
}

/// Typed `values` options for `PubspecDependencySortRunner`.
@JsonSerializable(createJsonSchema: true, explicitToJson: true)
class const PubspecDependencySortOptions() {
  factory PubspecDependencySortOptions.fromJson(Map<String, dynamic> json) =>
      _$PubspecDependencySortOptionsFromJson(json);

  static const jsonSchema = _$PubspecDependencySortOptionsJsonSchema;

  Map<String, dynamic> toJson() => _$PubspecDependencySortOptionsToJson(this);
}

/// Typed `values` options for `PubspecLockRunner`.
@JsonSerializable(createJsonSchema: true, explicitToJson: true)
class const PubspecLockOptions({
  final bool gitignore = true,
  @JsonKey(name: 'scan-source') final bool scanSource = true,
}) {
  factory PubspecLockOptions.fromJson(Map<String, dynamic> json) =>
      _$PubspecLockOptionsFromJson(json);

  static const jsonSchema = _$PubspecLockOptionsJsonSchema;

  Map<String, dynamic> toJson() => _$PubspecLockOptionsToJson(this);
}
