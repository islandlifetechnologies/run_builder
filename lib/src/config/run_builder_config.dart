import 'package:json_annotation/json_annotation.dart';

import 'package_config.dart';
import 'runner_data.dart';

part 'run_builder_config.g.dart';

/// Console and web UI theme preference.
enum ThemePreference { auto, light, dark }

/// Root configuration loaded from `.run_builder.yaml`.
@JsonSerializable(createJsonSchema: true, explicitToJson: true)
class const RunBuilderConfig({
  final bool autorun = true,
  final int history = 5,
  @JsonKey(name: 'max-width') final int maxWidth = -1,
  @PackageConfigConverter() final List<PackageConfig>? packages,
  @JsonKey(includeFromJson: false, includeToJson: false)
  final String path = '.run_builder.yaml',
  final int port = 0,
  @RunnerDataListConverter() final List<RunnerData> runners = const [],
  final ThemePreference theme = ThemePreference.auto,
  final Map<String, dynamic> vars = const {},
  @WorkspaceConfigConverter() final PackageConfig? workspace,
}) {
  factory RunBuilderConfig.fromJson(
    Map<String, dynamic> json, {
    String path = '.run_builder.yaml',
  }) {
    final parsed = _$RunBuilderConfigFromJson(json);
    return RunBuilderConfig(
      autorun: parsed.autorun,
      history: parsed.history,
      maxWidth: parsed.maxWidth,
      packages: parsed.packages,
      path: path,
      port: parsed.port,
      runners: parsed.runners,
      theme: parsed.theme,
      vars: parsed.vars,
      workspace: parsed.workspace,
    );
  }

  static const jsonSchema = _$RunBuilderConfigJsonSchema;

  Map<String, dynamic> toJson() => _$RunBuilderConfigToJson(this);
}
