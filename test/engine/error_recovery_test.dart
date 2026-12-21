import 'package:run_builder/src/config/runner_data.dart';
import 'package:run_builder/src/config/runner_ref.dart';
import 'package:run_builder/src/config/runner_type.dart';
import 'package:run_builder/src/engine/package_run_manager.dart';
import 'package:run_builder/src/engine/run_history.dart';
import 'package:run_builder/src/runners/runner.dart';
import 'package:run_builder/src/workspace/workspace_scanner.dart';
import 'package:test/test.dart';

import '../runners/fake_process.dart';

void main() {
  const pkg = WorkspacePackage(
    name: 'pkg',
    path: '/ws/pkg',
    relativePath: 'pkg',
    usesBuildRunner: true,
  );

  test(
    'on-error runs list, reruns failed runner, and restarts package on success',
    () async {
      final harness = FakeProcessHarness();
      final invoked = <String>[];
      // Run 1:
      // 1. step1 passes
      harness.enqueue((inv) {
        invoked.add('step1:${inv.arguments.join(' ')}');
        return FakeProcess(exitCode: 0);
      });
      // 2. step2 fails
      harness.enqueue((inv) {
        invoked.add('step2:${inv.arguments.join(' ')}');
        return FakeProcess(exitCode: 1, stderrLines: ['boom']);
      });
      // 3. on-error fix1 passes
      harness.enqueue((inv) {
        invoked.add('fix1:${inv.arguments.join(' ')}');
        return FakeProcess(exitCode: 0);
      });
      // 4. rerun step2 passes
      harness.enqueue((inv) {
        invoked.add('step2_rerun:${inv.arguments.join(' ')}');
        return FakeProcess(exitCode: 0);
      });
      // Run 2 (recovery restart):
      // 5. step1 passes
      harness.enqueue((inv) {
        invoked.add('restart_step1:${inv.arguments.join(' ')}');
        return FakeProcess(exitCode: 0);
      });
      // 6. step2 passes
      harness.enqueue((inv) {
        invoked.add('restart_step2:${inv.arguments.join(' ')}');
        return FakeProcess(exitCode: 0);
      });
      // 7. step3 passes
      harness.enqueue((inv) {
        invoked.add('restart_step3:${inv.arguments.join(' ')}');
        return FakeProcess(exitCode: 0);
      });

      final runners = [
        Runner.create(
          const RunnerData(
            id: 'step1',
            runner: RunnerType.shell,
            values: {'command': 'cmd1'},
          ),
          packageDir: pkg.path,
        ),
        Runner.create(
          const RunnerData(
            id: 'step2',
            onError: [
              RunnerRef.inline(
                RunnerData(
                  id: 'fix1',
                  // Nested on-error should be ignored.
                  onError: [
                    RunnerRef.inline(
                      RunnerData(
                        id: 'nested_ignored',
                        runner: RunnerType.shell,
                        values: {'command': 'nested'},
                      ),
                    ),
                  ],
                  runner: RunnerType.shell,
                  values: {'command': 'fix'},
                ),
              ),
            ],
            // retry should be ignored when on-error is set.
            retry: 3,
            runner: RunnerType.shell,
            values: {'command': 'cmd2'},
          ),
          packageDir: pkg.path,
        ),
        Runner.create(
          const RunnerData(
            id: 'step3',
            runner: RunnerType.shell,
            values: {'command': 'cmd3'},
          ),
          packageDir: pkg.path,
        ),
      ];

      final manager = PackageRunManager(
        packages: const [pkg],
        runnersByPackagePath: {pkg.path: runners},
        startProcess: harness.start,
        workspaceRoot: '/ws',
      );

      final seenInRecovery = <bool>[];
      final sub = manager.onStateChanged.listen((_) {
        final s = manager.snapshots.single;
        if (s.status == PackageStatus.running && s.currentRunnerId != null) {
          seenInRecovery.add(s.inRecovery);
        }
      });

      await manager.startAll();
      await sub.cancel();
      final snap = manager.snapshots.single;
      expect(snap.inRecovery, isFalse);
      expect(seenInRecovery, contains(true));
      expect(snap.status, PackageStatus.success);
      expect(snap.runs, hasLength(2));
      expect(snap.runs.first.trigger, RunTrigger.recovery);
      expect(snap.runs.first.status, PackageStatus.success);
      expect(invoked, [
        'step1:-c cmd1',
        'step2:-c cmd2',
        'fix1:-c fix',
        'step2_rerun:-c cmd2',
        'restart_step1:-c cmd1',
        'restart_step2:-c cmd2',
        'restart_step3:-c cmd3',
      ]);

      manager.dispose();
    },
  );

  test(
    'on-error ignores nested on-error when an on-error runner fails',
    () async {
      final harness = FakeProcessHarness();
      // step1 fails
      harness.enqueue((_) => FakeProcess(exitCode: 1));
      // fix1 fails (its own on-error must NOT run)
      harness.enqueue(
        (_) => FakeProcess(exitCode: 1, stderrLines: ['fix err']),
      );

      final runners = [
        Runner.create(
          const RunnerData(
            id: 'step1',
            onError: [
              RunnerRef.inline(
                RunnerData(
                  id: 'fix1',
                  onError: [
                    RunnerRef.inline(
                      RunnerData(
                        id: 'nested_should_not_run',
                        runner: RunnerType.shell,
                        values: {'command': 'never'},
                      ),
                    ),
                  ],
                  runner: RunnerType.shell,
                  values: {'command': 'fix'},
                ),
              ),
            ],
            runner: RunnerType.shell,
            values: {'command': 'cmd1'},
          ),
          packageDir: pkg.path,
        ),
      ];

      final manager = PackageRunManager(
        packages: const [pkg],
        runnersByPackagePath: {pkg.path: runners},
        startProcess: harness.start,
        workspaceRoot: '/ws',
      );

      await manager.startAll();
      final snap = manager.snapshots.single;
      expect(snap.status, PackageStatus.error);
      expect(snap.runs, hasLength(1));
      expect(snap.runs.first.failedStep, 'fix1');
      expect(harness.invocations, hasLength(2));

      manager.dispose();
    },
  );

  test(
    'retry retries until success and continues without recovery mode',
    () async {
      final harness = FakeProcessHarness();
      // Run 1:
      // step1 passes
      harness.enqueue((_) => FakeProcess(exitCode: 0));
      // step2 fails, retry 1 fails, retry 2 passes
      harness.enqueue((_) => FakeProcess(exitCode: 1));
      harness.enqueue((_) => FakeProcess(exitCode: 1));
      harness.enqueue((_) => FakeProcess(exitCode: 0));
      // step3 passes in the same run (no recovery restart)
      harness.enqueue((_) => FakeProcess(exitCode: 0));

      final runners = [
        Runner.create(
          const RunnerData(
            id: 'step1',
            runner: RunnerType.shell,
            values: {'command': 'cmd1'},
          ),
          packageDir: pkg.path,
        ),
        Runner.create(
          const RunnerData(
            id: 'step2',
            retry: 2,
            runner: RunnerType.shell,
            values: {'command': 'cmd2'},
          ),
          packageDir: pkg.path,
        ),
        Runner.create(
          const RunnerData(
            id: 'step3',
            runner: RunnerType.shell,
            values: {'command': 'cmd3'},
          ),
          packageDir: pkg.path,
        ),
      ];

      final manager = PackageRunManager(
        packages: const [pkg],
        runnersByPackagePath: {pkg.path: runners},
        startProcess: harness.start,
        workspaceRoot: '/ws',
      );

      final seenInRecovery = <bool>[];
      final sub = manager.onStateChanged.listen((_) {
        final s = manager.snapshots.single;
        if (s.status == PackageStatus.running && s.currentRunnerId != null) {
          seenInRecovery.add(s.inRecovery);
        }
      });

      await manager.startAll();
      await sub.cancel();
      final snap = manager.snapshots.single;
      expect(snap.inRecovery, isFalse);
      expect(seenInRecovery, everyElement(isFalse));
      expect(snap.status, PackageStatus.success);
      expect(snap.runs, hasLength(1));
      expect(snap.runs.first.trigger, RunTrigger.startup);
      expect(harness.invocations, hasLength(5));

      manager.dispose();
    },
  );

  test('retry exhaustion results in error status without restart', () async {
    final harness = FakeProcessHarness();
    // initial attempt + 1 retry (retry: true)
    harness.enqueue((_) => FakeProcess(exitCode: 1));
    harness.enqueue((_) => FakeProcess(exitCode: 1));

    final runners = [
      Runner.create(
        const RunnerData(
          id: 'step1',
          retry: true,
          runner: RunnerType.shell,
          values: {'command': 'cmd1'},
        ),
        packageDir: pkg.path,
      ),
    ];

    final manager = PackageRunManager(
      packages: const [pkg],
      runnersByPackagePath: {pkg.path: runners},
      startProcess: harness.start,
      workspaceRoot: '/ws',
    );

    await manager.startAll();
    final snap = manager.snapshots.single;
    expect(snap.status, PackageStatus.error);
    expect(snap.runs, hasLength(1));
    expect(harness.invocations, hasLength(2));

    manager.dispose();
  });

  test(
    'error during recovery restart does not recover and marks status as fatal',
    () async {
      final harness = FakeProcessHarness();
      // Run 1:
      // step1 fails -> on-error fix1 passes -> rerun step1 passes -> triggers recovery restart
      harness.enqueue((_) => FakeProcess(exitCode: 1));
      harness.enqueue((_) => FakeProcess(exitCode: 0));
      harness.enqueue((_) => FakeProcess(exitCode: 0));
      // Run 2 (recovery restart):
      // step1 fails again -> must NOT run on-error, must be fatal!
      harness.enqueue(
        (_) => FakeProcess(exitCode: 1, stderrLines: ['still broken']),
      );

      final runners = [
        Runner.create(
          const RunnerData(
            id: 'step1',
            onError: [
              RunnerRef.inline(
                RunnerData(
                  id: 'fix1',
                  runner: RunnerType.shell,
                  values: {'command': 'fix'},
                ),
              ),
            ],
            runner: RunnerType.shell,
            values: {'command': 'cmd1'},
          ),
          packageDir: pkg.path,
        ),
        Runner.create(
          const RunnerData(
            id: 'step2',
            runner: RunnerType.shell,
            values: {'command': 'cmd2'},
          ),
          packageDir: pkg.path,
        ),
      ];

      final manager = PackageRunManager(
        packages: const [pkg],
        runnersByPackagePath: {pkg.path: runners},
        startProcess: harness.start,
        workspaceRoot: '/ws',
      );

      await manager.startAll();
      final snap = manager.snapshots.single;
      expect(snap.status, PackageStatus.fatal);
      expect(snap.runs, hasLength(2));
      expect(snap.runs.first.trigger, RunTrigger.recovery);
      expect(snap.runs.first.status, PackageStatus.fatal);
      expect(snap.runs.first.failedStep, 'step1');
      expect(snap.runs.first.steps[0].status, StepStatus.fatal);
      expect(snap.runs.first.steps[1].status, StepStatus.skipped);
      expect(harness.invocations, hasLength(4));

      manager.dispose();
    },
  );
}
