import 'package:run_builder/src/config/runner_data.dart';
import 'package:run_builder/src/config/runner_type.dart';
import 'package:run_builder/src/engine/package_run_manager.dart';
import 'package:run_builder/src/engine/run_history.dart';
import 'package:run_builder/src/runners/runner.dart';
import 'package:run_builder/src/workspace/workspace_scanner.dart';
import 'package:test/test.dart';

import '../runners/fake_process.dart';

void main() {
  test(
    'executes runners in order, stops on first error, and trims history',
    () async {
      final harness = FakeProcessHarness();
      // Run 1: step 1 passes, step 2 fails -> step 3 skipped.
      harness.enqueue((_) => FakeProcess(exitCode: 0));
      harness.enqueue(
        (_) => FakeProcess(exitCode: 1, stderrLines: ['lint err']),
      );
      // Run 2: all 3 pass.
      harness.enqueue((_) => FakeProcess(exitCode: 0));
      harness.enqueue((_) => FakeProcess(exitCode: 0));
      harness.enqueue((_) => FakeProcess(exitCode: 0));
      // Run 3: all 3 pass.
      harness.enqueue((_) => FakeProcess(exitCode: 0));
      harness.enqueue((_) => FakeProcess(exitCode: 0));
      harness.enqueue((_) => FakeProcess(exitCode: 0));

      const pkg = WorkspacePackage(
        name: 'pkg',
        path: '/ws/pkg',
        relativePath: 'pkg',
        usesBuildRunner: true,
      );
      final runners = [
        Runner.create(
          const RunnerData(id: 'build', runner: RunnerType.build),
          packageDir: pkg.path,
        ),
        Runner.create(
          const RunnerData(id: 'lint', runner: RunnerType.lint),
          packageDir: pkg.path,
        ),
        Runner.create(
          const RunnerData(
            id: 'sh',
            runner: RunnerType.shell,
            values: {'command': 'echo ok'},
          ),
          packageDir: pkg.path,
        ),
      ];

      final manager = PackageRunManager(
        historyLimit: 2,
        packages: const [pkg],
        runnersByPackagePath: {pkg.path: runners},
        startProcess: harness.start,
        workspaceRoot: '/ws',
      );

      await manager.startAll();
      var snap = manager.snapshots.single;
      expect(snap.status, PackageStatus.error);
      expect(snap.runs, hasLength(1));
      expect(snap.runs.first.failedStep, 'lint');
      expect(snap.runs.first.steps[0].status, StepStatus.success);
      expect(snap.runs.first.steps[1].status, StepStatus.error);
      expect(snap.runs.first.steps[2].status, StepStatus.skipped);

      await manager.refreshAll();
      await manager.refreshAll();
      snap = manager.snapshots.single;
      expect(snap.status, PackageStatus.success);
      expect(snap.runs, hasLength(2));
      expect(snap.runs.first.id, 3);
      expect(snap.runs.last.id, 2);

      manager.dispose();
    },
  );

  test('skips runners with enabled: false', () async {
    final harness = FakeProcessHarness();
    const pkg = WorkspacePackage(
      name: 'pkg',
      path: '/ws/pkg',
      relativePath: 'pkg',
      usesBuildRunner: false,
    );

    final manager = PackageRunManager(
      packages: const [pkg],
      runnersByPackagePath: {
        pkg.path: [
          Runner.create(
            const RunnerData(
              enabled: false,
              id: 'disabled_sh',
              runner: RunnerType.shell,
              values: {'command': 'echo nope'},
            ),
            packageDir: pkg.path,
          ),
          Runner.create(
            const RunnerData(
              id: 'enabled_sh',
              runner: RunnerType.shell,
              values: {'command': 'echo ok'},
            ),
            packageDir: pkg.path,
          ),
        ],
      },
      startProcess: harness.start,
      workspaceRoot: '/ws',
    );

    await manager.startAll();
    expect(harness.invocations, hasLength(1));
    expect(
      manager.snapshots.single.runs.single.steps
          .map((s) => s.runnerId)
          .toList(),
      ['enabled_sh'],
    );

    manager.dispose();
  });

  test('reload replaces runners and runs the refreshed config', () async {
    final harness = FakeProcessHarness();
    harness.enqueue((_) => FakeProcess(exitCode: 0));
    harness.enqueue((_) => FakeProcess(exitCode: 0));

    const pkg = WorkspacePackage(
      name: 'pkg',
      path: '/ws/pkg',
      relativePath: 'pkg',
      usesBuildRunner: false,
    );

    final manager = PackageRunManager(
      packages: const [pkg],
      runnersByPackagePath: {
        pkg.path: [
          Runner.create(
            const RunnerData(
              id: 'initial_sh',
              runner: RunnerType.shell,
              values: {'command': 'echo first'},
            ),
            packageDir: pkg.path,
          ),
        ],
      },
      startProcess: harness.start,
      workspaceRoot: '/ws',
    );

    await manager.startAll(watch: false);
    expect(
      manager.snapshots.single.runs.single.steps.single.runnerId,
      'initial_sh',
    );

    await manager.reload(
      autorun: false,
      historyLimit: 5,
      packages: const [pkg],
      runnersByPackagePath: {
        pkg.path: [
          Runner.create(
            const RunnerData(
              id: 'reloaded_sh',
              runner: RunnerType.shell,
              values: {'command': 'echo second'},
            ),
            packageDir: pkg.path,
          ),
        ],
      },
      workspaceRoot: '/ws',
    );

    expect(harness.invocations, hasLength(2));
    expect(
      manager.snapshots.single.runs.single.steps.single.runnerId,
      'reloaded_sh',
    );

    manager.dispose();
  });
}
