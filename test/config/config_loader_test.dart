import 'package:file/memory.dart';
import 'package:io_ext/io_ext.dart';
import 'package:run_builder/src/config/config_loader.dart';
import 'package:run_builder/src/config/run_builder_config.dart';
import 'package:run_builder/src/config/runner_ref.dart';
import 'package:run_builder/src/config/runner_resolver.dart';
import 'package:run_builder/src/config/runner_type.dart';
import 'package:run_builder/src/config/template_processor.dart';
import 'package:run_builder/src/runners/runner.dart';
import 'package:test/test.dart';

void main() {
  late MemoryFileSystem memFs;

  setUp(() {
    memFs = MemoryFileSystem();
    memFs.directory('/workspace').createSync(recursive: true);
    memFs.currentDirectory = '/workspace';
  });

  test('creates example .run_builder.yaml when missing', () {
    withFileSystem(memFs, () {
      final loaded = const ConfigLoader().load();

      expect(loaded.createdExample, isTrue);
      expect(loaded.warning, isNull);
      expect(memFs.file('/workspace/.run_builder.yaml').existsSync(), isTrue);
      expect(loaded.config.history, 5);
      expect(loaded.config.autorun, isTrue);
      expect(loaded.config.theme, ThemePreference.auto);
      expect(loaded.config.runners.map((r) => r.runner).toList(), [
        RunnerType.build,
        RunnerType.format,
        RunnerType.lint,
        RunnerType.test,
        RunnerType.pubspecDependencyAny,
        RunnerType.license,
        RunnerType.changelog,
        RunnerType.pubspecLock,
        RunnerType.publish,
        RunnerType.cleanBuild,
        RunnerType.fix,
        RunnerType.pubspecDependencySort,
        RunnerType.pubspecDependencyAnyFix,
      ]);
      expect(
        loaded.config.runners[2].onError
            ?.whereType<NamedRunnerRef>()
            .map((r) => r.id)
            .toList(),
        ['fix', 'pubspec_dependency_sort'],
      );
      expect(
        loaded.config.runners[4].onError
            ?.whereType<NamedRunnerRef>()
            .map((r) => r.id)
            .toList(),
        ['any_dependency_fix'],
      );
      expect(loaded.config.runners[9].hotkey?.key, 'c');
      expect(loaded.config.runners[10].hotkey?.key, 'f');
      expect(loaded.config.runners[11].hotkey?.key, 'f');
      expect(loaded.config.runners[12].hotkey?.key, 'f');
    });
  });

  test('parses custom history, theme, port, max-width, autorun', () {
    withFileSystem(memFs, () {
      memFs.file('/workspace/.run_builder.yaml').writeAsStringSync('''
history: 10
theme: dark
port: 8080
max-width: -1
autorun: false
runners:
  - lint:
      runner: lint
''');

      final loaded = const ConfigLoader().load();
      expect(loaded.createdExample, isFalse);
      expect(loaded.config.history, 10);
      expect(loaded.config.theme, ThemePreference.dark);
      expect(loaded.config.port, 8080);
      expect(loaded.config.maxWidth, -1);
      expect(loaded.config.autorun, isFalse);
    });
  });

  test('throws ConfigException on invalid YAML', () {
    withFileSystem(memFs, () {
      memFs
          .file('/workspace/.run_builder.yaml')
          .writeAsStringSync(': [unclosed');

      expect(
        () => const ConfigLoader().load(),
        throwsA(isA<ConfigException>()),
      );
    });
  });

  test('default config resolves, validates, and instantiates all runners', () {
    withFileSystem(memFs, () {
      final loaded = const ConfigLoader().load();
      final processor = ConfigTemplateProcessor(workspaceRoot: '/workspace');
      final evaluatedVars = processor.evaluateVars(loaded.config.vars);

      final resolved = const RunnerResolver().resolveForPackage(
        config: loaded.config,
        evaluatedVars: evaluatedVars,
        packageDir: '/workspace',
        processor: processor,
      );

      expect(resolved.runners, hasLength(loaded.config.runners.length));

      final instantiated = [
        for (final data in resolved.runners)
          Runner.create(data, packageDir: '/workspace'),
      ];
      expect(
        instantiated.map((r) => r.type).toList(),
        loaded.config.runners.map((r) => r.runner).toList(),
      );
    });
  });
}
