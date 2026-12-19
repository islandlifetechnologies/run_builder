import 'dart:convert';

import 'hotkey_data.dart';
import 'package_config.dart';
import 'run_builder_config.dart';
import 'runner_data.dart';
import 'runner_options.dart';
import 'runner_type.dart';

const _templateStringPattern = r'^\s*\$\{.*\}\s*$';

Map<String, Object?> _templateOr(Map<String, Object?> schema) => {
  'oneOf': [
    schema,
    {'type': 'string', 'pattern': _templateStringPattern},
  ],
};

Map<String, Object?> _stripSchemaMeta(Map<String, Object> raw) {
  final copy = Map<String, Object?>.from(raw);
  copy.remove(r'$schema');
  return copy;
}

Map<String, Object?> _optionsSchema(Map<String, Object> raw) {
  final schema = _stripSchemaMeta(raw);
  schema['additionalProperties'] = false;
  return schema;
}

/// Builds the complete JSON Schema for `.run_builder.yaml` by combining the
/// `json_serializable`-generated model schemas with the dynamic `string | map`
/// and `if`/`then` runner-values rules.
Map<String, Object?> buildRunBuilderSchema() {
  final hotkeyObj = _stripSchemaMeta(HotkeyData.jsonSchema);
  hotkeyObj['additionalProperties'] = false;
  final hotkeyProps = Map<String, Object?>.from(
    hotkeyObj['properties']! as Map,
  );
  hotkeyProps['key'] = {'type': 'string', 'minLength': 1};
  hotkeyObj['properties'] = hotkeyProps;

  final hotkeySchema = {
    'oneOf': [
      {'type': 'string', 'minLength': 1},
      hotkeyObj,
    ],
  };

  final runnerBody = _stripSchemaMeta(RunnerData.jsonSchema);
  final runnerProps = Map<String, Object?>.from(
    runnerBody['properties']! as Map,
  );
  runnerProps.remove('id');
  runnerProps['default'] = _templateOr({'type': 'boolean'});
  runnerProps['enabled'] = _templateOr({'type': 'boolean'});
  runnerProps['hotkey'] = hotkeySchema;
  runnerProps['runner'] = {
    'type': 'string',
    'enum': [for (final t in RunnerType.values) t.key],
  };
  runnerProps['conflicts-with'] = {
    'type': 'array',
    'items': {
      'type': 'string',
      'enum': [for (final t in RunnerType.values) t.key],
    },
  };
  runnerProps['on-error'] = {
    'type': 'array',
    'items': {r'$ref': r'#/$defs/runnerRef'},
  };
  runnerProps['retry'] = {
    'oneOf': [
      {'type': 'boolean'},
      {'type': 'integer'},
      {'type': 'string', 'pattern': _templateStringPattern},
    ],
  };
  runnerProps['values'] = {'type': 'object'};
  runnerBody['properties'] = runnerProps;
  runnerBody['required'] = ['runner'];
  runnerBody['additionalProperties'] = false;

  final lintOptions = _optionsSchema(LintOptions.jsonSchema);
  final lintProps = Map<String, Object?>.from(
    lintOptions['properties']! as Map,
  );
  lintProps['fail-level'] = _templateOr({
    'type': 'string',
    'enum': [for (final l in LintFailLevel.values) l.key],
  });
  lintOptions['properties'] = lintProps;

  final testOptions = _optionsSchema(TestOptions.jsonSchema);
  final testProps = Map<String, Object?>.from(
    testOptions['properties']! as Map,
  );
  testProps['flutter'] = {
    'oneOf': [
      {'type': 'boolean'},
      {'type': 'string', 'const': 'auto'},
      {'type': 'string', 'pattern': _templateStringPattern},
    ],
  };
  testOptions['properties'] = testProps;

  final shellOptions = _optionsSchema(ShellOptions.jsonSchema);
  final shellProps = Map<String, Object?>.from(
    shellOptions['properties']! as Map,
  );
  shellProps['include-parent-environment'] = _templateOr({'type': 'boolean'});
  shellProps['run-in-shell'] = _templateOr({'type': 'boolean'});
  shellOptions['properties'] = shellProps;

  final optionsByType = <RunnerType, Map<String, Object?>>{
    RunnerType.analysisOptions: _optionsSchema(
      AnalysisOptionsOptions.jsonSchema,
    ),
    RunnerType.build: _optionsSchema(BuildOptions.jsonSchema),
    RunnerType.changelog: _optionsSchema(ChangelogOptions.jsonSchema),
    RunnerType.cleanBuild: _optionsSchema(CleanBuildOptions.jsonSchema),
    RunnerType.fix: _optionsSchema(FixOptions.jsonSchema),
    RunnerType.license: _optionsSchema(LicenseOptions.jsonSchema),
    RunnerType.publish: _optionsSchema(PublishOptions.jsonSchema),
    RunnerType.pubspecLock: _optionsSchema(PubspecLockOptions.jsonSchema),
    RunnerType.shell: shellOptions,
    RunnerType.format: _optionsSchema(FormatOptions.jsonSchema),
    RunnerType.lint: lintOptions,
    RunnerType.test: testOptions,
  };

  runnerBody['allOf'] = [
    for (final entry in optionsByType.entries)
      {
        'if': {
          'properties': {
            'runner': {'const': entry.key.key},
          },
          'required': ['runner'],
        },
        'then': {
          'properties': {'values': entry.value},
        },
      },
  ];

  final runnerEntry = <String, Object?>{
    'type': 'object',
    'minProperties': 1,
    'maxProperties': 1,
    'additionalProperties': runnerBody,
  };

  final runnerRef = <String, Object?>{
    'oneOf': [
      {'type': 'string', 'minLength': 1},
      runnerEntry,
    ],
  };

  final packageObj = _stripSchemaMeta(PackageConfig.jsonSchema);
  final packageProps = Map<String, Object?>.from(
    packageObj['properties']! as Map,
  );
  packageProps['runners'] = {
    'type': 'array',
    'items': {r'$ref': r'#/$defs/runnerRef'},
  };
  packageObj['properties'] = packageProps;
  packageObj['additionalProperties'] = false;

  final packageEntry = <String, Object?>{
    'oneOf': [
      {'type': 'string', 'minLength': 1},
      packageObj,
    ],
  };

  final workspaceProps = Map<String, Object?>.from(packageProps)
    ..remove('path');
  final workspaceObj = <String, Object?>{
    ...packageObj,
    'properties': workspaceProps,
    'required': const <String>[],
  };

  final root = Map<String, Object?>.from(RunBuilderConfig.jsonSchema);
  final rootProps = Map<String, Object?>.from(root['properties']! as Map);
  rootProps['autorun'] = _templateOr({'type': 'boolean'});
  rootProps['history'] = _templateOr({'type': 'integer', 'minimum': 1});
  rootProps['max-width'] = _templateOr({'type': 'integer', 'minimum': -1});
  rootProps['port'] = _templateOr({
    'type': 'integer',
    'minimum': 0,
    'maximum': 65535,
  });
  rootProps['theme'] = _templateOr({
    'type': 'string',
    'enum': [for (final t in ThemePreference.values) t.name],
  });
  rootProps['vars'] = {'type': 'object', 'additionalProperties': true};
  rootProps['workspace'] = {
    'oneOf': [
      {'type': 'boolean'},
      workspaceObj,
    ],
  };
  rootProps['packages'] = {'type': 'array', 'items': packageEntry};
  rootProps['runners'] = {
    'type': 'array',
    'items': {r'$ref': r'#/$defs/runnerEntry'},
  };
  root['properties'] = rootProps;
  root[r'$defs'] = {'runnerEntry': runnerEntry, 'runnerRef': runnerRef};
  root['additionalProperties'] = false;
  root['title'] = 'run_builder configuration (.run_builder.yaml)';
  return root;
}

/// Encodes [buildRunBuilderSchema] with stable 2-space indentation.
String encodeRunBuilderSchema() =>
    '${const JsonEncoder.withIndent('  ').convert(buildRunBuilderSchema())}\n';
