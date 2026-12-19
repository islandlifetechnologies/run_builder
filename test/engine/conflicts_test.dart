import 'package:run_builder/src/config/hotkey_data.dart';
import 'package:run_builder/src/config/runner_data.dart';
import 'package:run_builder/src/config/runner_type.dart';
import 'package:run_builder/src/engine/package_run_manager.dart';
import 'package:run_builder/src/engine/run_history.dart';
import 'package:run_builder/src/engine/sweep_planner.dart';
import 'package:run_builder/src/runners/runner.dart';
import 'package:run_builder/src/workspace/workspace_scanner.dart';
import 'package:test/test.dart';

import '../runners/fake_process.dart';

void main() {
  const planner = SweepPlanner();

  test(
    'build and clean-build conflict by default using type key, not config id',
    () {
      final r1 = Runner.create(
        const RunnerData(id: 'my_gen', runner: RunnerType.build),
        packageDir: '/ws/pkg',
      );
      final r2 = Runner.create(
        const RunnerData(id: 'my_wipe', runner: RunnerType.cleanBuild),
        packageDir: '/ws/pkg',
      );

      final plan = planner.plan(
        changedFiles: const {},
        dirtyRunnerIds: const {},
        isHotkey: false,
        runners: [r1, r2],
      );
      expect(plan.conflict, isNotNull);
      expect(plan.conflict!.first.id, 'my_gen');
      expect(plan.conflict!.second.id, 'my_wipe');
      expect(plan.conflict!.message, contains('my_gen'));
      expect(plan.conflict!.message, contains('my_wipe'));
    },
  );

  test('conflicts-with: [] disables default conflict; disjoint include avoids conflict', () {
    final r1 = Runner.create(
      const RunnerData(
        conflictsWith: [],
        id: 'build',
        runner: RunnerType.build,
      ),
      packageDir: '/ws/pkg',
    );
    final r2 = Runner.create(
      const RunnerData(
        conflictsWith: [],
        id: 'clean',
        runner: RunnerType.cleanBuild,
      ),
      packageDir: '/ws/pkg',
    );
    final noConflict = planner.plan(
      changedFiles: const {},
      dirtyRunnerIds: const {},
      isHotkey: false,
      runners: [r1, r2],
    );
    expect(noConflict.conflict, isNull);

    final r3 = Runner.create(
      const RunnerData(
        id: 'build',
        include: ['lib/**'],
        runner: RunnerType.build,
      ),
      packageDir: '/ws/pkg',
    );
    final r4 = Runner.create(
      const RunnerData(
        id: 'clean',
        include: ['tool/**'],
        runner: RunnerType.cleanBuild,
      ),
      packageDir: '/ws/pkg',
    );
    final disjointPlan = planner.plan(
      changedFiles: {'/ws/pkg/lib/a.dart'},
      dirtyRunnerIds: const {},
      isHotkey: false,
      runners: [r3, r4],
    );
    expect(disjointPlan.conflict, isNull);
  });

  test('static conflict check ignores hotkey-separated runners like example config', () {
    final build = Runner.create(
      const RunnerData(id: 'build', runner: RunnerType.build),
      packageDir: '/ws/pkg',
    );
    final clean = Runner.create(
      const RunnerData(
        hotkey: HotkeyData(key: 'c'),
        id: 'clean',
        runner: RunnerType.cleanBuild,
      ),
      packageDir: '/ws/pkg',
    );

    expect(
      planner.findStaticConflicts([build, clean], packageName: 'pkg'),
      isEmpty,
    );

    final cleanNoHotkey = Runner.create(
      const RunnerData(id: 'clean', runner: RunnerType.cleanBuild),
      packageDir: '/ws/pkg',
    );
    expect(
      planner.findStaticConflicts([build, cleanNoHotkey], packageName: 'pkg'),
      hasLength(1),
    );
  });

  test('manager stops sweep on conflict without running processes', () async {
    final harness = FakeProcessHarness();
    const pkg = WorkspacePackage(
      name: 'pkg',
      path: '/ws/pkg',
      relativePath: 'pkg',
      usesBuildRunner: true,
    );
    final manager = PackageRunManager(
      packages: const [pkg],
      runnersByPackagePath: {
        pkg.path: [
          Runner.create(
            const RunnerData(id: 'b', runner: RunnerType.build),
            packageDir: pkg.path,
          ),
          Runner.create(
            const RunnerData(id: 'c', runner: RunnerType.cleanBuild),
            packageDir: pkg.path,
          ),
        ],
      },
      startProcess: harness.start,
      workspaceRoot: '/ws',
    );

    await manager.startAll();
    expect(harness.invocations, isEmpty);
    final snap = manager.snapshots.single;
    expect(snap.status, PackageStatus.error);
    expect(snap.runs.single.failedStep, 'c');

    manager.dispose();
  });
}
