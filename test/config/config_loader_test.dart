import 'package:file/memory.dart';
import 'package:io_ext/io_ext.dart';
import 'package:run_builder/src/config/config_loader.dart';
import 'package:run_builder/src/config/run_builder_config.dart';
import 'package:run_builder/src/config/runner_ref.dart';
import 'package:run_builder/src/config/runner_type.dart';
import 'package:run_builder/src/config/template_processor.dart';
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
        RunnerType.license,
        RunnerType.changelog,
        RunnerType.pubspecLock,
        RunnerType.cleanBuild,
        RunnerType.fix,
      ]);
      expect(
        loaded.config.runners[2].onError
            ?.whereType<NamedRunnerRef>()
            .map((r) => r.id)
            .toList(),
        ['fix'],
      );
      expect(loaded.config.runners[7].hotkey?.key, 'c');
      expect(loaded.config.runners[8].hotkey?.key, 'f');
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
}
