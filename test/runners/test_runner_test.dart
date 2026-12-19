import 'package:file/memory.dart';
import 'package:io_ext/io_ext.dart';
import 'package:run_builder/src/config/runner_data.dart';
import 'package:run_builder/src/config/runner_type.dart';
import 'package:run_builder/src/runners/runner.dart';
import 'package:test/test.dart';

import 'fake_process.dart';

void main() {
  test(
    'TestRunner selects dart test vs flutter test and filters paths',
    () async {
      final memFs = MemoryFileSystem();
      memFs.directory('/ws/pkg/test').createSync(recursive: true);
      memFs.directory('/ws/pkg/integration_test').createSync(recursive: true);

      await withFileSystem(memFs, () async {
        final harness = FakeProcessHarness();
        harness.enqueue((_) => FakeProcess(exitCode: 0));
        harness.enqueue((_) => FakeProcess(exitCode: 0));

        final runner = Runner.create(
          const RunnerData(id: 'test', runner: RunnerType.test),
          packageDir: '/ws/pkg',
        );

        await runner.run(
          RunnerContext(
            dependsOnFlutter: false,
            packageName: 'pkg',
            packagePath: '/ws/pkg',
            startProcess: harness.start,
            workspaceRoot: '/ws',
          ),
          out: CollectingRunnerOutput(),
        );
        expect(harness.invocations[0].executable, 'dart');
        expect(harness.invocations[0].arguments, ['test', 'test']);

        await runner.run(
          RunnerContext(
            dependsOnFlutter: true,
            packageName: 'pkg',
            packagePath: '/ws/pkg',
            startProcess: harness.start,
            workspaceRoot: '/ws',
          ),
          out: CollectingRunnerOutput(),
        );
        expect(harness.invocations[1].executable, 'flutter');
        expect(harness.invocations[1].arguments, [
          'test',
          'test',
          'integration_test',
        ]);
      });
    },
  );

  test(
    'TestRunner respects exclude-paths and skips when no tests exist',
    () async {
      final memFs = MemoryFileSystem();
      memFs.directory('/ws/pkg/test').createSync(recursive: true);

      await withFileSystem(memFs, () async {
        final harness = FakeProcessHarness();
        final runner = Runner.create(
          const RunnerData(
            id: 'test',
            runner: RunnerType.test,
            values: {
              'exclude-paths': ['test'],
            },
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
        expect(res.skipped, isTrue);
        expect(harness.invocations, isEmpty);
      });
    },
  );
}
