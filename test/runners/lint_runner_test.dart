import 'package:run_builder/src/config/runner_data.dart';
import 'package:run_builder/src/config/runner_type.dart';
import 'package:run_builder/src/runners/runner.dart';
import 'package:test/test.dart';

import 'fake_process.dart';

void main() {
  test('LintRunner maps fail-level to dart analyze flags', () async {
    final cases = <String?, List<String>>{
      null: ['analyze', '--fatal-infos'],
      'info': ['analyze', '--fatal-infos'],
      'warning': ['analyze', '--fatal-warnings'],
      'error': ['analyze', '--no-fatal-warnings'],
      'none': ['analyze', '--no-fatal-warnings'],
    };

    for (final entry in cases.entries) {
      final harness = FakeProcessHarness();
      harness.enqueue((_) => FakeProcess(exitCode: 1));

      final runner = Runner.create(
        RunnerData(
          id: 'lint',
          runner: RunnerType.lint,
          values: {if (entry.key != null) 'fail-level': entry.key},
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

      expect(harness.invocations.single.arguments, entry.value);
      expect(res.success, entry.key == 'none');
    }
  });
}
