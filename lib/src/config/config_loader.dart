import 'package:file/file.dart';
import 'package:io_ext/io_ext.dart';
import 'package:json_schema/json_schema.dart';
import 'package:path/path.dart' as p;
import 'package:yaon/yaon.dart';

import 'config_template.dart';
import 'embedded_schema.dart';
import 'run_builder_config.dart';
import 'runner_resolver.dart';
import 'template_processor.dart';

/// Result of loading `.run_builder.yaml`.
class const LoadedConfig({
  required final RunBuilderConfig config,
  required final String configDir,
  required final bool createdExample,
  required final Map<String, dynamic> evaluatedVars,
  final String? warning,
}) {}

/// Loads, validates, and optionally creates `.run_builder.yaml`.
class const ConfigLoader() {
  static final JsonSchema _schema = JsonSchema.create(runBuilderSchemaJson);

  /// Loads the config from [configPath] (relative to [workingDirectory]) or
  /// `<workingDirectory>/.run_builder.yaml`.
  LoadedConfig load({String? configPath, String? workingDirectory}) {
    final cwd = p.normalize(
      p.absolute(workingDirectory ?? fs.currentDirectory.path),
    );
    final resolvedPath = configPath == null
        ? p.join(cwd, '.run_builder.yaml')
        : p.normalize(
            p.isAbsolute(configPath) ? configPath : p.join(cwd, configPath),
          );
    final configDir = p.dirname(resolvedPath);
    final file = fs.file(resolvedPath);

    var createdExample = false;
    String? warning;
    final String rawText;

    if (!file.existsSync()) {
      if (configPath != null && !fs.directory(configDir).existsSync()) {
        throw ConfigException('Config directory does not exist: "$configDir".');
      }
      try {
        file.writeAsStringSync(defaultRunBuilderConfigYaml);
        createdExample = true;
      } on FileSystemException catch (e) {
        warning =
            'Could not write "$resolvedPath" ($e); using built-in defaults.';
      }
      rawText = defaultRunBuilderConfigYaml;
    } else {
      rawText = file.readAsStringSync();
    }

    final Object? parsed;
    try {
      parsed = yaon.parse(rawText);
    } catch (e) {
      throw ConfigException('Failed to parse "$resolvedPath": $e');
    }

    if (parsed is! Map) {
      throw ConfigException(
        'Invalid config in "$resolvedPath": root must be a YAML map.',
      );
    }
    final rawMap = _normalizeMap(parsed);

    if (!createdExample && warning == null) {
      final result = _schema.validate(rawMap);
      if (!result.isValid) {
        final lines = [
          for (final err in result.errors)
            '${err.instancePath}: ${err.message}',
        ];
        throw ConfigException(
          'Schema validation failed for "$resolvedPath":\n${lines.join('\n')}',
        );
      }
    }

    final processor = ConfigTemplateProcessor(workspaceRoot: configDir);
    final rawVars = rawMap['vars'] is Map
        ? _normalizeMap(rawMap['vars']! as Map)
        : const <String, dynamic>{};
    final evaluatedVars = processor.evaluateVars(rawVars);

    final topLevelMap = Map<String, dynamic>.from(rawMap);
    topLevelMap['vars'] = evaluatedVars;
    _processTopLevelScalars(
      topLevelMap,
      packageDir: configDir,
      processor: processor,
      vars: evaluatedVars,
    );

    final RunBuilderConfig config;
    try {
      config = RunBuilderConfig.fromJson(topLevelMap, path: resolvedPath);
    } catch (e) {
      throw ConfigException('Failed to decode "$resolvedPath": $e');
    }

    final topErrors = const RunnerResolver().validateTopLevelRunners(
      config.runners,
    );
    if (topErrors.isNotEmpty) {
      throw ConfigException(topErrors.join('\n'));
    }

    return LoadedConfig(
      config: config,
      configDir: configDir,
      createdExample: createdExample,
      evaluatedVars: evaluatedVars,
      warning: warning,
    );
  }

  Map<String, dynamic> _normalizeMap(Map<dynamic, dynamic> input) {
    return {
      for (final entry in input.entries)
        entry.key.toString(): _normalizeValue(entry.value),
    };
  }

  Object? _normalizeValue(Object? value) {
    if (value is Map) return _normalizeMap(value);
    if (value is List) return [for (final item in value) _normalizeValue(item)];
    return value;
  }

  void _processTopLevelScalars(
    Map<String, dynamic> map, {
    required String packageDir,
    required ConfigTemplateProcessor processor,
    required Map<String, dynamic> vars,
  }) {
    const scalarTargets = <String, TemplateTargetType>{
      'autorun': TemplateTargetType.boolRequired,
      'history': TemplateTargetType.intRequired,
      'max-width': TemplateTargetType.intRequired,
      'port': TemplateTargetType.intRequired,
      'theme': TemplateTargetType.string,
    };

    for (final entry in scalarTargets.entries) {
      if (!map.containsKey(entry.key) || map[entry.key] == null) continue;
      map[entry.key] = processor.processValue(
        map[entry.key],
        fieldPath: entry.key,
        packageDir: packageDir,
        targetType: entry.value,
        vars: vars,
      );
    }
  }
}
