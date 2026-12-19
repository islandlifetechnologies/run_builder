import 'package:run_builder/src/config/runner_data.dart';
import 'package:run_builder/src/config/runner_type.dart';
import 'package:run_builder/src/engine/sweep_planner.dart';
import 'package:run_builder/src/runners/runner.dart';
import 'package:test/test.dart';

void main() {
  const planner = SweepPlanner();

  test('include/exclude are relative to working-directory when set, else package root', () {
    final buildRunner = Runner.create(
      const RunnerData(
        exclude: ['**/*.md'],
        id: 'build',
        runner: RunnerType.build,
      ),
      packageDir: '/ws/pkg',
    );
    final toolShell = Runner.create(
      const RunnerData(
        id: 'tool',
        include: ['**/*.dart'],
        runner: RunnerType.shell,
        values: {'command': 'echo tool'},
        workingDirectory: 'tool',
      ),
      packageDir: '/ws/pkg',
    );

    // Only README.md changed -> buildRunner excluded, toolShell outside working dir.
    final planMd = planner.plan(
      changedFiles: {'/ws/pkg/README.md'},
      dirtyRunnerIds: const {},
      isHotkey: false,
      runners: [buildRunner, toolShell],
    );
    expect(planMd.eligible, isEmpty);
    expect(planMd.skippedNoMatch, {'build', 'tool'});

    // lib/a.dart changed -> buildRunner eligible, toolShell outside working dir.
    final planLib = planner.plan(
      changedFiles: {'/ws/pkg/lib/a.dart'},
      dirtyRunnerIds: const {},
      isHotkey: false,
      runners: [buildRunner, toolShell],
    );
    expect(planLib.eligible.map((r) => r.id).toList(), ['build']);
    expect(planLib.skippedNoMatch, {'tool'});

    // tool/gen.dart changed -> both eligible.
    final planTool = planner.plan(
      changedFiles: {'/ws/pkg/tool/gen.dart'},
      dirtyRunnerIds: const {},
      isHotkey: false,
      runners: [buildRunner, toolShell],
    );
    expect(planTool.eligible.map((r) => r.id).toList(), ['build', 'tool']);
  });

  test('dirty runners stay eligible regardless of change set, and hotkey skips filtering', () {
    final buildRunner = Runner.create(
      const RunnerData(
        exclude: ['**/*.md'],
        id: 'build',
        runner: RunnerType.build,
      ),
      packageDir: '/ws/pkg',
    );

    final dirtyPlan = planner.plan(
      changedFiles: {'/ws/pkg/README.md'},
      dirtyRunnerIds: {'build'},
      isHotkey: false,
      runners: [buildRunner],
    );
    expect(dirtyPlan.eligible.map((r) => r.id).toList(), ['build']);

    final hotkeyPlan = planner.plan(
      changedFiles: {'/ws/pkg/README.md'},
      dirtyRunnerIds: const {},
      isHotkey: true,
      runners: [buildRunner],
    );
    expect(hotkeyPlan.eligible.map((r) => r.id).toList(), ['build']);
  });
}
