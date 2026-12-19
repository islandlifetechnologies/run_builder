import 'package:run_builder/src/config/runner_data.dart';
import 'package:run_builder/src/config/runner_type.dart';
import 'package:run_builder/src/runners/runner.dart';
import 'package:test/test.dart';

import 'fake_process.dart';

void main() {
  test(
    'BuildRunner runs dart run build_runner build with extra args',
    () async {
      final harness = FakeProcessHarness();
      harness.enqueue((_) => FakeProcess(stdoutLines: ['Built 1 output']));

      final runner = Runner.create(
        const RunnerData(
          id: 'build',
          runner: RunnerType.build,
          values: {
            'args': ['--verbose'],
          },
        ),
        packageDir: '/ws/pkg',
      );

      final out = CollectingRunnerOutput();
      final res = await runner.run(
        RunnerContext(
          packageName: 'pkg',
          packagePath: '/ws/pkg',
          startProcess: harness.start,
          usesBuildRunner: true,
          workspaceRoot: '/ws',
        ),
        out: out,
      );

      expect(res.success, isTrue);
      expect(res.skipped, isFalse);
      expect(harness.invocations.single.executable, 'dart');
      expect(harness.invocations.single.arguments, [
        'run',
        'build_runner',
        'build',
        '--verbose',
      ]);
      expect(out.lines, ['Built 1 output']);
    },
  );

  test(
    'BuildRunner skips with success when package has no build_runner',
    () async {
      final harness = FakeProcessHarness();
      final runner = Runner.create(
        const RunnerData(id: 'build', runner: RunnerType.build),
        packageDir: '/ws/pkg',
      );

      final out = CollectingRunnerOutput();
      final res = await runner.run(
        RunnerContext(
          packageName: 'pkg',
          packagePath: '/ws/pkg',
          startProcess: harness.start,
          usesBuildRunner: false,
          workspaceRoot: '/ws',
        ),
        out: out,
      );

      expect(res.success, isTrue);
      expect(res.skipped, isTrue);
      expect(res.summary, 'skipped (no build_runner)');
      expect(harness.invocations, isEmpty);
    },
  );
}
