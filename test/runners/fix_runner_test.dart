import 'package:run_builder/src/config/runner_data.dart';
import 'package:run_builder/src/config/runner_type.dart';
import 'package:run_builder/src/runners/runner.dart';
import 'package:test/test.dart';

import 'fake_process.dart';

void main() {
  test('FixRunner runs dart fix --apply with optional extra args', () async {
    final harness = FakeProcessHarness();
    harness.enqueue((_) => FakeProcess(exitCode: 0));

    final runner = Runner.create(
      const RunnerData(
        id: 'fix',
        runner: RunnerType.fix,
        values: {
          'args': ['lib'],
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
    expect(harness.invocations.single.executable, 'dart');
    expect(harness.invocations.single.arguments, ['fix', '--apply', 'lib']);
  });
}
