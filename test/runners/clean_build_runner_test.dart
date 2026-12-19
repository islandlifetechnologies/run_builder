import 'package:run_builder/src/config/runner_data.dart';
import 'package:run_builder/src/config/runner_type.dart';
import 'package:run_builder/src/runners/runner.dart';
import 'package:test/test.dart';

import 'fake_process.dart';

void main() {
  test('CleanBuildRunner runs clean then build', () async {
    final harness = FakeProcessHarness();
    harness.enqueue((_) => FakeProcess(exitCode: 0));
    harness.enqueue((_) => FakeProcess(exitCode: 0));

    final runner = Runner.create(
      const RunnerData(id: 'clean', runner: RunnerType.cleanBuild),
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
    expect(harness.invocations, hasLength(2));
    expect(harness.invocations[0].arguments, ['run', 'build_runner', 'clean']);
    expect(harness.invocations[1].arguments, ['run', 'build_runner', 'build']);
  });

  test('CleanBuildRunner stops if clean fails', () async {
    final harness = FakeProcessHarness();
    harness.enqueue((_) => FakeProcess(exitCode: 2));

    final runner = Runner.create(
      const RunnerData(id: 'clean', runner: RunnerType.cleanBuild),
      packageDir: '/ws/pkg',
    );

    final res = await runner.run(
      RunnerContext(
        packageName: 'pkg',
        packagePath: '/ws/pkg',
        startProcess: harness.start,
        usesBuildRunner: true,
        workspaceRoot: '/ws',
      ),
      out: CollectingRunnerOutput(),
    );

    expect(res.success, isFalse);
    expect(res.exitCode, 2);
    expect(harness.invocations, hasLength(1));
  });
}
