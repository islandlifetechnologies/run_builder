import 'package:json_annotation/json_annotation.dart';

part 'hotkey_data.g.dart';

/// Hotkey binding for a runner, supporting both a bare key string and a
/// `{key, description}` map in `.run_builder.yaml`.
@JsonSerializable(createJsonSchema: true, explicitToJson: true)
class const HotkeyData({final String? description, required final String key}) {
  factory HotkeyData.fromJson(Map<String, dynamic> json) =>
      _$HotkeyDataFromJson(json);

  /// Parses a bare hotkey character string.
  factory HotkeyData.fromString(String key) => HotkeyData(key: key);

  static const jsonSchema = _$HotkeyDataJsonSchema;

  Map<String, dynamic> toJson() => _$HotkeyDataToJson(this);
}

/// Converts a nullable `String` or `Map` into a [HotkeyData].
class const HotkeyDataConverter()
    implements JsonConverter<HotkeyData?, Object?> {
  @override
  HotkeyData? fromJson(Object? json) {
    if (json == null) return null;
    if (json is String) return HotkeyData(key: json);
    if (json is Map<String, dynamic>) return HotkeyData.fromJson(json);
    if (json is Map) {
      return HotkeyData.fromJson(Map<String, dynamic>.from(json));
    }
    throw FormatException(
      'Invalid hotkey value "$json". Expected a string or {key, description} map.',
    );
  }

  @override
  Object? toJson(HotkeyData? object) {
    if (object == null) return null;
    if (object.description == null) return object.key;
    return object.toJson();
  }
}
