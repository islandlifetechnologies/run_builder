import 'package:run_builder/src/config/hotkey_data.dart';
import 'package:run_builder/src/config/runner_data.dart';
import 'package:run_builder/src/config/runner_type.dart';
import 'package:run_builder/src/engine/package_run_manager.dart';
import 'package:run_builder/src/engine/run_history.dart';
import 'package:run_builder/src/runners/runner.dart';
import 'package:run_builder/src/workspace/workspace_scanner.dart';
import 'package:test/test.dart';

import '../runners/fake_process.dart';

void main() {
  test('hotkey runners are excluded from normal runs and re-run normal on success only', () async {
    final harness = FakeProcessHarness();
    // Startup: normal lint passes.
    harness.enqueue((_) => FakeProcess(exitCode: 0));
    // Hotkey 'c' -> clean-build (clean + build), then follow-up normal lint.
    harness.enqueue((_) => FakeProcess(exitCode: 0));
    harness.enqueue((_) => FakeProcess(exitCode: 0));
    harness.enqueue((_) => FakeProcess(exitCode: 0));
    // Second hotkey 'c' -> clean fails -> no follow-up normal run.
    harness.enqueue((_) => FakeProcess(exitCode: 1));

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
            const RunnerData(id: 'lint', runner: RunnerType.lint),
            packageDir: pkg.path,
          ),
          Runner.create(
            const RunnerData(
              hotkey: HotkeyData(key: 'c'),
              id: 'clean',
              runner: RunnerType.cleanBuild,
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
    expect(harness.invocations[0].arguments, ['analyze', '--fatal-infos']);

    await manager.triggerHotkey('c');
    expect(harness.invocations, hasLength(4));
    expect(harness.invocations[1].arguments, ['run', 'build_runner', 'clean']);
    expect(harness.invocations[2].arguments, ['run', 'build_runner', 'build']);
    expect(harness.invocations[3].arguments, ['analyze', '--fatal-infos']);

    await manager.triggerHotkey('c');
    // Only 1 more invocation (clean failed, no build, no follow-up lint).
    expect(harness.invocations, hasLength(5));
    expect(manager.snapshots.single.status, PackageStatus.error);

    manager.dispose();
  });

  test('shared hotkeys across packages run defaults and custom runners, and override q/r', () async {
    final harness = FakeProcessHarness();
    const pkgA = WorkspacePackage(
      name: 'a',
      path: '/ws/a',
      relativePath: 'a',
      usesBuildRunner: true,
    );
    const pkgB = WorkspacePackage(
      name: 'b',
      path: '/ws/b',
      relativePath: 'b',
      usesBuildRunner: false,
    );

    final manager = PackageRunManager(
      autorun: false,
      packages: const [pkgA, pkgB],
      runnersByPackagePath: {
        pkgA.path: [
          Runner.create(
            const RunnerData(
              hotkey: HotkeyData(key: 'q'),
              id: 'fmt',
              runner: RunnerType.format,
            ),
            packageDir: pkgA.path,
          ),
        ],
        pkgB.path: [
          Runner.create(
            const RunnerData(
              hotkey: HotkeyData(description: 'Custom B', key: 'q'),
              id: 'custom_sh',
              runner: RunnerType.shell,
              values: {'command': 'echo b'},
            ),
            packageDir: pkgB.path,
          ),
        ],
      },
      startProcess: harness.start,
      workspaceRoot: '/ws',
    );

    expect(manager.isBuiltinOverridden('q'), isTrue);
    expect(manager.isBuiltinOverridden('r'), isFalse);
    expect(manager.describeHotkey('q'), 'Format, Custom B');

    await manager.triggerHotkey('q');
    // pkgA had no existing format dirs so skipped without process; pkgB ran shell.
    expect(harness.invocations, hasLength(1));
    expect(harness.invocations.single.workingDirectory, '/ws/b');

    manager.dispose();
  });
}
