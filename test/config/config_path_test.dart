import 'package:file/memory.dart';
import 'package:io_ext/io_ext.dart';
import 'package:run_builder/src/config/config_loader.dart';
import 'package:run_builder/src/config/template_processor.dart';
import 'package:test/test.dart';

void main() {
  late MemoryFileSystem memFs;

  setUp(() {
    memFs = MemoryFileSystem();
    memFs.directory('/workspace/sub').createSync(recursive: true);
    memFs.currentDirectory = '/workspace';
  });

  test('uses --config path instead of default', () {
    withFileSystem(memFs, () {
      memFs.file('/workspace/sub/custom.yaml').writeAsStringSync('''
history: 3
runners:
  - lint:
      runner: lint
''');

      final loaded = const ConfigLoader().load(configPath: 'sub/custom.yaml');
      expect(loaded.config.path, '/workspace/sub/custom.yaml');
      expect(loaded.configDir, '/workspace/sub');
      expect(loaded.config.history, 3);
    });
  });

  test('creates example config at missing --config path', () {
    withFileSystem(memFs, () {
      final loaded = const ConfigLoader().load(configPath: 'sub/new.yaml');
      expect(loaded.createdExample, isTrue);
      expect(memFs.file('/workspace/sub/new.yaml').existsSync(), isTrue);
      expect(memFs.file('/workspace/.run_builder.yaml').existsSync(), isFalse);
    });
  });

  test('throws ConfigException when --config parent directory is missing', () {
    withFileSystem(memFs, () {
      expect(
        () => const ConfigLoader().load(configPath: 'missing/dir/config.yaml'),
        throwsA(isA<ConfigException>()),
      );
    });
  });
}
