import 'package:file/memory.dart';
import 'package:io_ext/io_ext.dart';
import 'package:run_builder/src/config/runner_data.dart';
import 'package:run_builder/src/config/runner_type.dart';
import 'package:run_builder/src/runners/runner.dart';
import 'package:test/test.dart';

import 'fake_process.dart';

void main() {
  test('FormatRunner only passes existing default paths', () async {
    final memFs = MemoryFileSystem();
    memFs.directory('/ws/pkg/lib').createSync(recursive: true);
    memFs.directory('/ws/pkg/test').createSync(recursive: true);

    await withFileSystem(memFs, () async {
      final harness = FakeProcessHarness();
      harness.enqueue((_) => FakeProcess(exitCode: 0));

      final runner = Runner.create(
        const RunnerData(id: 'fmt', runner: RunnerType.format),
        packageDir: '/ws/pkg',
      );

      final res = await runner.run(
        RunnerContext(
          packageName: 'pkg',
          packagePath: '/ws/pkg',
          startProcess: harness.start,
          workspaceRoot: '/ws',
        ),
        out: CollectingRunnerOutput(),
      );

      expect(res.success, isTrue);
      expect(harness.invocations.single.executable, 'dart');
      expect(harness.invocations.single.arguments, ['format', 'lib', 'test']);
    });
  });

  test(
    'FormatRunner passes --set-exit-if-changed when error-if-changed is true',
    () async {
      final memFs = MemoryFileSystem();
      memFs.directory('/ws/pkg/lib').createSync(recursive: true);

      await withFileSystem(memFs, () async {
        final harness = FakeProcessHarness();
        harness.enqueue((_) => FakeProcess(exitCode: 0));

        final runner = Runner.create(
          const RunnerData(
            id: 'fmt',
            runner: RunnerType.format,
            values: {'error-if-changed': true},
          ),
          packageDir: '/ws/pkg',
        );

        final res = await runner.run(
          RunnerContext(
            packageName: 'pkg',
            packagePath: '/ws/pkg',
            startProcess: harness.start,
            workspaceRoot: '/ws',
          ),
          out: CollectingRunnerOutput(),
        );

        expect(res.success, isTrue);
        expect(harness.invocations.single.executable, 'dart');
        expect(harness.invocations.single.arguments, [
          'format',
          '--set-exit-if-changed',
          'lib',
        ]);
      });
    },
  );

  test('FormatRunner skips when no paths exist and fails on exit 1', () async {
    final memFs = MemoryFileSystem();
    memFs.directory('/ws/pkg').createSync(recursive: true);

    await withFileSystem(memFs, () async {
      final harness = FakeProcessHarness();
      final runner = Runner.create(
        const RunnerData(id: 'fmt', runner: RunnerType.format),
        packageDir: '/ws/pkg',
      );

      final skipRes = await runner.run(
        RunnerContext(
          packageName: 'pkg',
          packagePath: '/ws/pkg',
          startProcess: harness.start,
          workspaceRoot: '/ws',
        ),
        out: CollectingRunnerOutput(),
      );
      expect(skipRes.success, isTrue);
      expect(skipRes.skipped, isTrue);
      expect(harness.invocations, isEmpty);

      memFs.directory('/ws/pkg/lib').createSync();
      harness.enqueue((_) => FakeProcess(exitCode: 1));
      final failRes = await runner.run(
        RunnerContext(
          packageName: 'pkg',
          packagePath: '/ws/pkg',
          startProcess: harness.start,
          workspaceRoot: '/ws',
        ),
        out: CollectingRunnerOutput(),
      );
      expect(failRes.success, isFalse);
      expect(failRes.exitCode, 1);
    });
  });
}
