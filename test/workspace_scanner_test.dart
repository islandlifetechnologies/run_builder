import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:run_builder/src/config/package_config.dart';
import 'package:run_builder/src/workspace/workspace_scanner.dart';
import 'package:test/test.dart';

void main() {
  final scanner = WorkspaceScanner();
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('run_builder_ws_test_');
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('throws when pubspec.yaml is missing', () {
    expect(
      () => scanner.scan(tempDir.path),
      throwsA(isA<WorkspaceException>()),
    );
  });

  test('throws when pubspec.yaml is not a workspace', () {
    File(p.join(tempDir.path, 'pubspec.yaml')).writeAsStringSync('''
name: plain_pkg
environment:
  sdk: ^3.13.0
''');

    expect(
      () => scanner.scan(tempDir.path),
      throwsA(isA<WorkspaceException>()),
    );
  });

  test('scans workspace packages and detects build_runner usage', () {
    File(p.join(tempDir.path, 'pubspec.yaml')).writeAsStringSync('''
name: my_workspace
publish_to: none
environment:
  sdk: ^3.13.0
workspace:
  - packages/pkg_with_br
  - packages/pkg_without_br
''');

    final pkgWithBr = Directory(p.join(tempDir.path, 'packages', 'pkg_with_br'))
      ..createSync(recursive: true);
    File(p.join(pkgWithBr.path, 'pubspec.yaml')).writeAsStringSync('''
name: pkg_with_br
resolution: workspace
environment:
  sdk: ^3.13.0
dev_dependencies:
  build_runner: ^2.17.1
''');

    final pkgWithoutBr = Directory(
      p.join(tempDir.path, 'packages', 'pkg_without_br'),
    )..createSync(recursive: true);
    File(p.join(pkgWithoutBr.path, 'pubspec.yaml')).writeAsStringSync('''
name: pkg_without_br
resolution: workspace
environment:
  sdk: ^3.13.0
''');

    final info = scanner.scan(tempDir.path);
    expect(info.packages.length, 2);

    final first = info.packages.firstWhere((pkg) => pkg.name == 'pkg_with_br');
    expect(first.usesBuildRunner, isTrue);

    final second = info.packages.firstWhere(
      (pkg) => pkg.name == 'pkg_without_br',
    );
    expect(second.usesBuildRunner, isFalse);
  });

  test('workspace option sorts first and works alongside root package', () {
    final libDir = Directory(p.join(tempDir.path, 'lib'))..createSync();
    File(p.join(libDir.path, 'main.dart')).writeAsStringSync('void main() {}');
    File(p.join(tempDir.path, 'pubspec.yaml')).writeAsStringSync('''
name: root_pkg
workspace:
  - packages/child
''');
    final childDir = Directory(p.join(tempDir.path, 'packages', 'child'))
      ..createSync(recursive: true);
    File(p.join(childDir.path, 'pubspec.yaml')).writeAsStringSync('''
name: child
''');

    final info = scanner.resolve(
      tempDir.path,
      workspaceConfig: const PackageConfig(path: '.'),
    );

    expect(info.packages.map((p) => p.name).toList(), [
      'workspace',
      'root_pkg',
      'child',
    ]);
    expect(info.packages.first.isWorkspace, isTrue);
    expect(info.packages.first.path, p.normalize(p.absolute(tempDir.path)));
    expect(info.packages.first.key, 'workspace');
    expect(info.packages[1].isWorkspace, isFalse);
    expect(info.packages[1].path, p.normalize(p.absolute(tempDir.path)));
    expect(info.packages[1].key, p.normalize(p.absolute(tempDir.path)));
  });

  test('workspace option works even without pubspec.yaml', () {
    final info = scanner.resolve(
      tempDir.path,
      workspaceConfig: const PackageConfig(path: '.'),
    );

    expect(info.packages, hasLength(1));
    expect(info.packages.first.name, 'workspace');
    expect(info.packages.first.path, p.normalize(p.absolute(tempDir.path)));
    expect(info.packages.first.isWorkspace, isTrue);
  });
}
