import 'dart:io';

import 'package:json_schema/json_schema.dart';
import 'package:run_builder/src/config/config_template.dart';
import 'package:run_builder/src/config/embedded_schema.dart';
import 'package:run_builder/src/config/schema_builder.dart';
import 'package:test/test.dart';
import 'package:yaon/yaon.dart';

Object? _normalize(Object? v) {
  if (v is Map) {
    return {for (final e in v.entries) e.key.toString(): _normalize(e.value)};
  }
  if (v is List) return [for (final x in v) _normalize(x)];
  return v;
}

void main() {
  final schema = JsonSchema.create(runBuilderSchemaJson);

  test(
    'committed run_builder.schema.json matches freshly generated schema',
    () {
      final committed = File('lib/src/config/run_builder.schema.json')
          .readAsStringSync();
      expect(committed, encodeRunBuilderSchema());
    },
  );

  test('accepts the default example config', () {
    final parsed = _normalize(yaon.parse(defaultRunBuilderConfigYaml));
    final result = schema.validate(parsed);
    expect(result.isValid, isTrue, reason: result.errors.join('\n'));
  });

  test('accepts workspace boolean and workspace object options', () {
    final boolCfg = _normalize(yaon.parse('workspace: true'));
    expect(
      schema.validate(boolCfg).isValid,
      isTrue,
      reason: schema.validate(boolCfg).errors.join('\n'),
    );

    final mapCfg = _normalize(
      yaon.parse('''
workspace:
  watch: ['tool/**']
  exclude: ['**/*.tmp']
  runners:
    - lint
'''),
    );
    expect(
      schema.validate(mapCfg).isValid,
      isTrue,
      reason: schema.validate(mapCfg).errors.join('\n'),
    );
  });

  test('accepts string/map packages, runners, hotkeys, and templates', () {
    final parsed = _normalize(
      yaon.parse(r'''
history: "${vars.hist}"
autorun: "${vars.auto}"
vars:
  hist: 5
  auto: true
packages:
  - .
  - path: packages/foo
    watch: ['lib/**']
    exclude: ['**/*.g.dart']
    runners:
      - build
      - custom:
          runner: shell
          working-directory: '${package}/tool'
          include: ['tool/**']
          exclude: ['**/*.tmp']
          conflicts-with: [build]
          hotkey:
            key: x
            description: Run tool
          values:
            command: echo ok
runners:
  - build:
      runner: build
      default: true
      hotkey: b
  - lint:
      runner: lint
      values:
        fail-level: warning
'''),
    );
    final result = schema.validate(parsed);
    expect(result.isValid, isTrue, reason: result.errors.join('\n'));
  });

  test('accepts workspace boolean and workspace object options', () {
    final boolCfg = _normalize(yaon.parse('workspace: true'));
    expect(
      schema.validate(boolCfg).isValid,
      isTrue,
      reason: schema.validate(boolCfg).errors.join('\n'),
    );

    final mapCfg = _normalize(
      yaon.parse('''
workspace:
  watch: ['tool/**']
  exclude: ['**/*.tmp']
  runners:
    - lint
'''),
    );
    expect(
      schema.validate(mapCfg).isValid,
      isTrue,
      reason: schema.validate(mapCfg).errors.join('\n'),
    );
  });

  test(
    'rejects unknown top-level key, bad fail-level, and hotkey without key',
    () {
      final badRoot = _normalize(yaon.parse('unknown_key: 1'));
      expect(schema.validate(badRoot).isValid, isFalse);

      final badLint = _normalize(
        yaon.parse('''
runners:
  - lint:
      runner: lint
      values:
        fail-level: fatal
'''),
      );
      final lintRes = schema.validate(badLint);
      expect(lintRes.isValid, isFalse);

      final badHotkey = _normalize(
        yaon.parse('''
runners:
  - build:
      runner: build
      hotkey:
        description: Missing key
'''),
      );
      expect(schema.validate(badHotkey).isValid, isFalse);
    },
  );

  test('accepts on-error and retry options on runners', () {
    final parsed = _normalize(
      yaon.parse(r'''
vars:
  retries: 2
runners:
  - clean:
      runner: clean-build
      default: false
      on-error:
        - pub_get:
            runner: shell
            values:
              command: dart pub get
  - build:
      runner: build
      retry: true
      on-error:
        - clean
        - fix_it:
            runner: shell
            values:
              command: echo fix
  - test:
      runner: test
      retry: "${vars.retries}"
  - lint:
      runner: lint
      retry: -1
'''),
    );
    final result = schema.validate(parsed);
    expect(result.isValid, isTrue, reason: result.errors.join('\n'));
  });

  test('accepts workspace boolean and workspace object options', () {
    final boolCfg = _normalize(yaon.parse('workspace: true'));
    expect(
      schema.validate(boolCfg).isValid,
      isTrue,
      reason: schema.validate(boolCfg).errors.join('\n'),
    );

    final mapCfg = _normalize(
      yaon.parse('''
workspace:
  watch: ['tool/**']
  exclude: ['**/*.tmp']
  runners:
    - lint
'''),
    );
    expect(
      schema.validate(mapCfg).isValid,
      isTrue,
      reason: schema.validate(mapCfg).errors.join('\n'),
    );
  });
}
