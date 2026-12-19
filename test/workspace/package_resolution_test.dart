import 'package:file/memory.dart';
import 'package:io_ext/io_ext.dart';
import 'package:run_builder/src/config/package_config.dart';
import 'package:run_builder/src/workspace/workspace_scanner.dart';
import 'package:test/test.dart';

void main() {
  const scanner = WorkspaceScanner();

  test('resolves current folder when it contains code and no workspace', () {
    final memFs = MemoryFileSystem();
    memFs.directory('/app/lib').createSync(recursive: true);
    memFs.file('/app/lib/main.dart').writeAsStringSync('void main() {}');
    memFs.file('/app/pubspec.yaml').writeAsStringSync('''
name: solo_app
dependencies:
  flutter:
    sdk: flutter
''');

    withFileSystem(memFs, () {
      final info = scanner.resolve('/app');
      expect(info.packages, hasLength(1));
      expect(info.packages.single.name, 'solo_app');
      expect(info.packages.single.relativePath, '.');
      expect(info.packages.single.dependsOnFlutter, isTrue);
    });
  });

  test('resolves workspace packages when root has no code', () {
    final memFs = MemoryFileSystem();
    memFs.directory('/ws/packages/a/lib').createSync(recursive: true);
    memFs.file('/ws/packages/a/lib/a.dart').writeAsStringSync('');
    memFs.file('/ws/packages/a/pubspec.yaml').writeAsStringSync('''
name: pkg_a
dev_dependencies:
  build_runner: ^2.0.0
''');
    memFs.file('/ws/pubspec.yaml').writeAsStringSync('''
name: root_ws
workspace:
  - packages/*
''');

    withFileSystem(memFs, () {
      final info = scanner.resolve('/ws');
      expect(info.packages.map((p) => p.name).toList(), ['pkg_a']);
      expect(info.packages.single.usesBuildRunner, isTrue);
    });
  });

  test(
    'resolves root + workspace packages when root has both code and workspace',
    () {
      final memFs = MemoryFileSystem();
      memFs.directory('/ws/lib').createSync(recursive: true);
      memFs.file('/ws/lib/root.dart').writeAsStringSync('');
      memFs.file('/ws/pubspec.yaml').writeAsStringSync('''
name: root_pkg
workspace:
  - packages/sub
''');
      memFs.directory('/ws/packages/sub/lib').createSync(recursive: true);
      memFs.file('/ws/packages/sub/lib/sub.dart').writeAsStringSync('');
      memFs
          .file('/ws/packages/sub/pubspec.yaml')
          .writeAsStringSync('name: sub');

      withFileSystem(memFs, () {
        final info = scanner.resolve('/ws');
        expect(info.packages.map((p) => p.name).toList(), ['root_pkg', 'sub']);
        expect(info.packages.first.relativePath, '.');
      });
    },
  );

  test('uses configured packages list when provided', () {
    final memFs = MemoryFileSystem();
    memFs.directory('/ws/custom').createSync(recursive: true);
    memFs.file('/ws/custom/pubspec.yaml').writeAsStringSync('name: custom_pkg');

    withFileSystem(memFs, () {
      final info = scanner.resolve(
        '/ws',
        configuredPackages: const [PackageConfig(path: 'custom')],
      );
      expect(info.packages.map((p) => p.name).toList(), ['custom_pkg']);
      expect(info.packages.single.config?.path, 'custom');
    });
  });

  test('throws WorkspaceException when neither code nor workspace', () {
    final memFs = MemoryFileSystem();
    memFs.directory('/empty').createSync(recursive: true);
    memFs.file('/empty/pubspec.yaml').writeAsStringSync('name: empty');

    withFileSystem(memFs, () {
      expect(
        () => scanner.resolve('/empty'),
        throwsA(isA<WorkspaceException>()),
      );
    });
  });
}
