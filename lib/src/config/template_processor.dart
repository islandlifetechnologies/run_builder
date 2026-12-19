import 'dart:io';

import 'package:json_class/json_class.dart';
import 'package:template_expressions/template_expressions.dart';

/// Exception thrown when loading, templating, or validating `.run_builder.yaml`.
class const ConfigException(final String message) implements Exception {
  @override
  String toString() => message;
}

/// Target scalar type for post-processing template-expanded strings via
/// [JsonClass].
enum TemplateTargetType {
  boolRequired,
  boolNullable,
  intRequired,
  intNullable,
  doubleRequired,
  doubleNullable,
  string,
}

/// Evaluates `template_expressions` (`{{ ... }}`) in config values and
/// post-processes non-string target fields with [JsonClass].
class const ConfigTemplateProcessor({
  final Map<String, String>? environment,
  final String? platform,
  required final String workspaceRoot,
}) {
  static String currentPlatformKey() {
    if (Platform.isLinux) return 'linux';
    if (Platform.isMacOS) return 'macos';
    if (Platform.isWindows) return 'windows';
    return 'unknown';
  }

  Map<String, String> get _env => environment ?? Platform.environment;
  String get _platform => platform ?? currentPlatformKey();

  /// Evaluates the top-level `vars:` map once per config load.
  Map<String, dynamic> evaluateVars(Map<String, dynamic> rawVars) {
    final context = <String, dynamic>{
      'env': _env,
      'platform': _platform,
      'workspace': workspaceRoot,
    };
    final result = <String, dynamic>{};
    for (final entry in rawVars.entries) {
      result[entry.key] = _processAny(
        entry.value,
        context: {...context, 'vars': result},
        fieldPath: 'vars.${entry.key}',
      );
    }
    return result;
  }

  /// Recursively processes all strings inside a map or list using the package
  /// context (leaving non-strings untouched).
  Object? processTree(
    Object? value, {
    required String fieldPath,
    required String packageDir,
    required Map<String, dynamic> vars,
  }) {
    if (value == null) return null;
    if (value is String) {
      return processValue(
        value,
        fieldPath: fieldPath,
        packageDir: packageDir,
        vars: vars,
      );
    }
    if (value is List) {
      return [
        for (var i = 0; i < value.length; i++)
          processTree(
            value[i],
            fieldPath: '$fieldPath[$i]',
            packageDir: packageDir,
            vars: vars,
          ),
      ];
    }
    if (value is Map) {
      return {
        for (final entry in value.entries)
          entry.key.toString(): processTree(
            entry.value,
            fieldPath: '$fieldPath.${entry.key}',
            packageDir: packageDir,
            vars: vars,
          ),
      };
    }
    return value;
  }

  /// Processes a single value against the package context, converting strings
  /// for non-string [targetType]s via [JsonClass].
  Object? processValue(
    Object? value, {
    required String fieldPath,
    required String packageDir,
    TemplateTargetType targetType = TemplateTargetType.string,
    required Map<String, dynamic> vars,
  }) {
    if (value == null) return null;
    if (value is! String) return value;

    final context = <String, dynamic>{
      'env': _env,
      'package': packageDir,
      'platform': _platform,
      'vars': vars,
      'workspace': workspaceRoot,
    };

    final String expanded;
    try {
      expanded = Template(value, context: context).process();
    } catch (e) {
      throw ConfigException(
        'Failed to evaluate template at "$fieldPath" ("$value"): $e',
      );
    }

    return _convertExpandedString(
      expanded,
      fieldPath: fieldPath,
      original: value,
      targetType: targetType,
    );
  }

  Object? _convertExpandedString(
    String expanded, {
    required String fieldPath,
    required String original,
    required TemplateTargetType targetType,
  }) {
    if (targetType == TemplateTargetType.string) return expanded;

    try {
      return switch (targetType) {
        TemplateTargetType.boolRequired => JsonClass.parseBool(expanded),
        TemplateTargetType.boolNullable => JsonClass.maybeParseBool(expanded),
        TemplateTargetType.intRequired => JsonClass.parseInt(expanded),
        TemplateTargetType.intNullable => JsonClass.maybeParseInt(expanded),
        TemplateTargetType.doubleRequired => JsonClass.parseDouble(expanded),
        TemplateTargetType.doubleNullable => JsonClass.maybeParseDouble(
          expanded,
        ),
        TemplateTargetType.string => expanded,
      };
    } catch (e) {
      throw ConfigException(
        'Invalid value at "$fieldPath": template "$original" expanded to '
        '"$expanded", which could not be parsed as ${targetType.name}: $e',
      );
    }
  }

  Object? _processAny(
    Object? value, {
    required Map<String, dynamic> context,
    required String fieldPath,
  }) {
    if (value is String) {
      try {
        return Template(value, context: context).process();
      } catch (e) {
        throw ConfigException(
          'Failed to evaluate template at "$fieldPath" ("$value"): $e',
        );
      }
    }
    if (value is List) {
      return [
        for (var i = 0; i < value.length; i++)
          _processAny(value[i], context: context, fieldPath: '$fieldPath[$i]'),
      ];
    }
    if (value is Map) {
      return {
        for (final entry in value.entries)
          entry.key.toString(): _processAny(
            entry.value,
            context: context,
            fieldPath: '$fieldPath.${entry.key}',
          ),
      };
    }
    return value;
  }
}
