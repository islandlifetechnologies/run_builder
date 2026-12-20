import 'package:json_annotation/json_annotation.dart';

import 'hotkey_data.dart';
import 'runner_ref.dart';
import 'runner_type.dart';

part 'runner_data.g.dart';

/// Configuration for a single runner definition in `.run_builder.yaml`.
@JsonSerializable(createJsonSchema: true, explicitToJson: true)
class const RunnerData({
  @JsonKey(name: 'conflicts-with') final List<RunnerType>? conflictsWith,
  final Object enabled = true,
  final List<String> exclude = const [],
  @JsonKey(name: 'exit-only') final bool? exitOnly,
  @HotkeyDataConverter() final HotkeyData? hotkey,
  required final String id,
  final List<String>? include,
  @JsonKey(name: 'default') final bool isDefault = true,
  @JsonKey(name: 'on-error')
  @RunnerRefConverter()
  final List<RunnerRef>? onError,
  final Object retry = false,
  required final RunnerType runner,
  final Map<String, dynamic> values = const {},
  @JsonKey(name: 'working-directory') final String? workingDirectory,
}) {
  factory RunnerData.fromJson(Map<String, dynamic> json) =>
      _$RunnerDataFromJson(json);

  /// Parses a single-key map `{ '<id>': { 'runner': ..., ... } }`.
  factory RunnerData.fromEntryJson(Object? raw) {
    if (raw is! Map) {
      throw FormatException(
        'Runner entry must be a single-key map, got ${raw.runtimeType}.',
      );
    }
    if (raw.length != 1) {
      throw FormatException(
        'Runner entry must have exactly 1 key (the runner id), '
        'got ${raw.length}: ${raw.keys.join(', ')}.',
      );
    }
    final entry = raw.entries.first;
    final id = entry.key;
    if (id is! String || id.isEmpty) {
      throw FormatException('Runner id must be a non-empty string.');
    }
    final body = entry.value;
    if (body is! Map) {
      throw FormatException(
        'Runner "$id" value must be a map, got ${body.runtimeType}.',
      );
    }
    return RunnerData.fromJson({...Map<String, dynamic>.from(body), 'id': id});
  }

  static const jsonSchema = _$RunnerDataJsonSchema;

  /// Serializes this runner back into the single-key `{ id: { ... } }` form.
  Map<String, dynamic> toEntryJson() {
    final map = toJson()..remove('id');
    return {id: map};
  }

  Map<String, dynamic> toJson() => _$RunnerDataToJson(this);
}

/// Converts a list of `{ '<id>': { ... } }` maps into `List<RunnerData>`.
class const RunnerDataListConverter()
    implements JsonConverter<List<RunnerData>, List<dynamic>> {
  @override
  List<RunnerData> fromJson(List<dynamic> json) {
    return [for (final item in json) RunnerData.fromEntryJson(item)];
  }

  @override
  List<dynamic> toJson(List<RunnerData> object) {
    return [for (final item in object) item.toEntryJson()];
  }
}
