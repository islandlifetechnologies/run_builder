import 'package:file/memory.dart';
import 'package:io_ext/io_ext.dart';
import 'package:run_builder/src/config/runner_data.dart';
import 'package:run_builder/src/config/runner_options.dart';
import 'package:run_builder/src/config/runner_type.dart';
import 'package:run_builder/src/runners/pubspec_dependency_any_fix_runner.dart';
import 'package:run_builder/src/runners/runner.dart';
import 'package:test/test.dart';

import 'fake_process.dart';

RunnerContext _ctx({
  String packagePath = '/ws/pkg',
  String workspaceRoot = '/ws',
}) => RunnerContext(
  packageName: 'pkg',
  packagePath: packagePath,
  startProcess: FakeProcessHarness().start,
  workspaceRoot: workspaceRoot,
);

void main() {
  group('PubspecDependencyAnyRunner', () {
    test(
      'passes when no any dependencies exist and ignores path/git/sdk',
      () async {
        final memFs = MemoryFileSystem();
        memFs.directory('/ws/pkg').createSync(recursive: true);
        memFs.file('/ws/pkg/pubspec.yaml').writeAsStringSync('''
name: pkg
version: 1.0.0

dependencies:
  alpha: ^1.0.0
  flutter:
    sdk: flutter
  local_pkg:
    path: ../local_pkg
    version: any
  git_pkg:
    git:
      url: https://example.com/repo.git
    version: any
  hosted_ok:
    hosted: https://pub.custom.dev
    version: ^2.0.0
''');

        await withFileSystem(memFs, () async {
          final runner = Runner.create(
            const RunnerData(
              id: 'any_dependency',
              runner: RunnerType.pubspecDependencyAny,
            ),
            packageDir: '/ws/pkg',
          );

          final res = await runner.run(_ctx(), out: CollectingRunnerOutput());
          expect(res.success, isTrue);
        });
      },
    );

    test(
      'fails on string, null, and hosted any dependencies across sections',
      () async {
        final memFs = MemoryFileSystem();
        memFs.directory('/ws/pkg').createSync(recursive: true);
        memFs.file('/ws/pkg/pubspec.yaml').writeAsStringSync('''
name: pkg
version: 1.0.0

dependencies:
  alpha: any
  empty_dep:

dev_dependencies:
  hosted_any:
    hosted:
      name: hosted_any
      url: https://pub.custom.dev
    version: any

dependency_overrides:
  override_any: any
''');

        await withFileSystem(memFs, () async {
          final runner = Runner.create(
            const RunnerData(
              id: 'any_dependency',
              runner: RunnerType.pubspecDependencyAny,
            ),
            packageDir: '/ws/pkg',
          );

          final out = CollectingRunnerOutput();
          final res = await runner.run(_ctx(), out: out);
          expect(res.success, isFalse);
          expect(res.summary, contains('alpha'));
          expect(res.summary, contains('empty_dep'));
          expect(res.summary, contains('hosted_any'));
          expect(res.summary, contains('override_any'));
        });
      },
    );
  });

  group('PubspecDependencyAnyFixRunner', () {
    test('resolves from single-package pubspec.lock first and falls back to cli_update', () async {
      final memFs = MemoryFileSystem();
      memFs.directory('/ws/pkg').createSync(recursive: true);
      memFs.file('/ws/pkg/pubspec.yaml').writeAsStringSync('''
name: pkg
version: 1.0.0

dependencies:
  in_lock: any
  from_pub: any
  hosted_pkg:
    hosted: https://pub.custom.dev
    version: any
''');
      memFs.file('/ws/pkg/pubspec.lock').writeAsStringSync('''
packages:
  in_lock:
    dependency: "direct main"
    source: hosted
    version: "1.4.2"
''');

      final requested = <String, String?>{};
      await withFileSystem(memFs, () async {
        final runner = PubspecDependencyAnyFixRunner(
          id: 'any_dependency_fix',
          options: const PubspecDependencyAnyFixOptions(
            pubTokenName: 'MY_TOKEN',
          ),
          versionFetcher:
              ({
                String? baseUrl,
                required String packageName,
                String pubTokenName = 'PUB_TOKEN',
              }) async {
                requested[packageName] = '$baseUrl|$pubTokenName';
                return switch (packageName) {
                  'from_pub' => const ['1.0.0', '2.0.0-dev.1', '1.9.0'],
                  'hosted_pkg' => const ['0.5.0', '0.6.0-rc.1'],
                  _ => const [],
                };
              },
          workingDirectory: '/ws/pkg',
        );

        final res = await runner.run(_ctx(), out: CollectingRunnerOutput());
        expect(res.success, isTrue);
        expect(requested, {
          'from_pub': 'null|MY_TOKEN',
          'hosted_pkg': 'https://pub.custom.dev|MY_TOKEN',
        });

        final updated = memFs.file('/ws/pkg/pubspec.yaml').readAsStringSync();
        expect(updated, contains('in_lock: ^1.4.2'));
        expect(updated, contains('from_pub: ^1.9.0'));
        expect(updated, contains('version: ^0.5.0'));
      });
    });

    test(
      'resolves from workspace-root pubspec.lock for workspace packages',
      () async {
        final memFs = MemoryFileSystem();
        memFs.directory('/ws/packages/app').createSync(recursive: true);
        memFs.file('/ws/packages/app/pubspec.yaml').writeAsStringSync('''
name: app
version: 1.0.0
resolution: workspace

dependencies:
  shared_dep: any
''');
        memFs.file('/ws/pubspec.lock').writeAsStringSync('''
packages:
  shared_dep:
    dependency: "direct main"
    source: hosted
    version: "3.2.1"
''');

        await withFileSystem(memFs, () async {
          final runner = PubspecDependencyAnyFixRunner(
            id: 'any_dependency_fix',
            options: const PubspecDependencyAnyFixOptions(),
            versionFetcher: ({
              String? baseUrl,
              required String packageName,
              String pubTokenName = 'PUB_TOKEN',
            }) async => const [],
            workingDirectory: '/ws/packages/app',
          );

          final res = await runner.run(
            _ctx(packagePath: '/ws/packages/app', workspaceRoot: '/ws'),
            out: CollectingRunnerOutput(),
          );
          expect(res.success, isTrue);

          final updated = memFs
              .file('/ws/packages/app/pubspec.yaml')
              .readAsStringSync();
          expect(updated, contains('shared_dep: ^3.2.1'));
        });
      },
    );
  });
}
