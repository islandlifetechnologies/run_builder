import 'package:json_annotation/json_annotation.dart';

import 'runner_ref.dart';

part 'package_config.g.dart';

/// Per-package configuration in `.run_builder.yaml`.
@JsonSerializable(createJsonSchema: true, explicitToJson: true)
class const PackageConfig({
  final List<String> exclude = const [],
  required final String path,
  @RunnerRefConverter() final List<RunnerRef>? runners,
  final List<String>? watch,
}) {
  factory PackageConfig.fromJson(Map<String, dynamic> json) =>
      _$PackageConfigFromJson(json);

  static const jsonSchema = _$PackageConfigJsonSchema;

  Map<String, dynamic> toJson() => _$PackageConfigToJson(this);
}

/// Converts a `String` path or a `Map` into a [PackageConfig].
class const PackageConfigConverter()
    implements JsonConverter<PackageConfig, Object?> {
  @override
  PackageConfig fromJson(Object? json) {
    if (json is String) return PackageConfig(path: json);
    if (json is Map<String, dynamic>) return PackageConfig.fromJson(json);
    if (json is Map) {
      return PackageConfig.fromJson(Map<String, dynamic>.from(json));
    }
    throw FormatException(
      'Invalid package entry "$json". Expected a path string or a package map.',
    );
  }

  @override
  Object? toJson(PackageConfig object) {
    if (object.watch == null &&
        object.exclude.isEmpty &&
        object.runners == null) {
      return object.path;
    }
    return object.toJson();
  }
}

/// Converts a `bool` or a `Map` (without requiring `path`) into a
/// [PackageConfig] for the top-level `workspace` option.
class const WorkspaceConfigConverter()
    implements JsonConverter<PackageConfig?, Object?> {
  @override
  PackageConfig? fromJson(Object? json) {
    if (json == null) return null;
    if (json is bool) {
      return json ? const PackageConfig(path: '.') : null;
    }
    if (json is Map<String, dynamic>) {
      return PackageConfig.fromJson({...json, 'path': '.'});
    }
    if (json is Map) {
      return PackageConfig.fromJson({
        ...Map<String, dynamic>.from(json),
        'path': '.',
      });
    }
    throw FormatException(
      'Invalid workspace entry "$json". Expected a boolean or a package map.',
    );
  }

  @override
  Object? toJson(PackageConfig? object) {
    if (object == null) return null;
    if (object.watch == null &&
        object.exclude.isEmpty &&
        object.runners == null) {
      return true;
    }
    return Map<String, dynamic>.from(object.toJson())..remove('path');
  }
}
