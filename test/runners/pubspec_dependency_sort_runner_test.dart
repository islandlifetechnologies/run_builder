import 'package:file/memory.dart';
import 'package:io_ext/io_ext.dart';
import 'package:run_builder/src/config/runner_data.dart';
import 'package:run_builder/src/config/runner_type.dart';
import 'package:run_builder/src/runners/runner.dart';
import 'package:test/test.dart';

import 'fake_process.dart';

RunnerContext _ctx() => RunnerContext(
  packageName: 'pkg',
  packagePath: '/ws/pkg',
  startProcess: FakeProcessHarness().start,
  workspaceRoot: '/ws',
);

void main() {
  test('fails when pubspec.yaml is missing or invalid', () async {
    final memFs = MemoryFileSystem();
    memFs.directory('/ws/pkg').createSync(recursive: true);

    await withFileSystem(memFs, () async {
      final runner = Runner.create(
        const RunnerData(id: 'sort', runner: RunnerType.pubspecDependencySort),
        packageDir: '/ws/pkg',
      );

      final missingRes = await runner.run(
        _ctx(),
        out: CollectingRunnerOutput(),
      );
      expect(missingRes.success, isFalse);

      memFs.file('/ws/pkg/pubspec.yaml').writeAsStringSync('- not_a_map\n');
      final notMapRes = await runner.run(_ctx(), out: CollectingRunnerOutput());
      expect(notMapRes.success, isFalse);
    });
  });

  test('leaves already-sorted pubspec.yaml untouched', () async {
    final memFs = MemoryFileSystem();
    memFs.directory('/ws/pkg').createSync(recursive: true);
    const original = '''
name: pkg
version: 1.0.0

dependencies:
  alpha: ^1.0.0
  beta: ^2.0.0

dev_dependencies:
  lints: ^5.0.0
  test: ^1.25.0

dependency_overrides:
  alpha: ^1.1.0
  zeta: ^3.0.0
''';
    memFs.file('/ws/pkg/pubspec.yaml').writeAsStringSync(original);

    await withFileSystem(memFs, () async {
      final runner = Runner.create(
        const RunnerData(id: 'sort', runner: RunnerType.pubspecDependencySort),
        packageDir: '/ws/pkg',
      );

      final out = CollectingRunnerOutput();
      final res = await runner.run(_ctx(), out: out);
      expect(res.success, isTrue);
      expect(res.summary, 'already sorted');
      expect(memFs.file('/ws/pkg/pubspec.yaml').readAsStringSync(), original);
    });
  });

  test(
    'sorts only unsorted sections and preserves untouched sections',
    () async {
      final memFs = MemoryFileSystem();
      memFs.directory('/ws/pkg').createSync(recursive: true);
      const original = '''
name: pkg
version: 1.0.0

# Keep this comment
dependencies:
  zeta: ^1.0.0
  alpha: ^2.0.0
  local_pkg:
    path: ../local_pkg

dev_dependencies:
  # Already sorted, keep comment
  lints: ^5.0.0
  test: ^1.25.0

dependency_overrides:
  omega: ^1.0.0
  beta:
    git:
      url: https://example.com/beta.git
''';
      memFs.file('/ws/pkg/pubspec.yaml').writeAsStringSync(original);

      await withFileSystem(memFs, () async {
        final runner = Runner.create(
          const RunnerData(
            id: 'sort',
            runner: RunnerType.pubspecDependencySort,
          ),
          packageDir: '/ws/pkg',
        );

        final out = CollectingRunnerOutput();
        final res = await runner.run(_ctx(), out: out);
        expect(res.success, isTrue);
        expect(res.summary, 'sorted dependencies, dependency_overrides');

        final updated = memFs.file('/ws/pkg/pubspec.yaml').readAsStringSync();
        expect(updated, '''
name: pkg
version: 1.0.0

# Keep this comment
dependencies:
  alpha: ^2.0.0
  local_pkg:
    path: ../local_pkg
  zeta: ^1.0.0

dev_dependencies:
  # Already sorted, keep comment
  lints: ^5.0.0
  test: ^1.25.0

dependency_overrides:
  beta:
    git:
      url: https://example.com/beta.git
  omega: ^1.0.0
''');
      });
    },
  );
}
