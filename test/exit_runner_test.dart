import 'package:run_builder/src/cli/exit_runner.dart';
import 'package:run_builder/src/config/runner_data.dart';
import 'package:run_builder/src/config/runner_ref.dart';
import 'package:run_builder/src/config/runner_type.dart';
import 'package:run_builder/src/engine/package_run_manager.dart';
import 'package:run_builder/src/runners/runner.dart';
import 'package:run_builder/src/workspace/workspace_scanner.dart';
import 'package:test/test.dart';

import 'runners/fake_process.dart';

void main() {
  test('runOnceAndReport returns 0 and prints success when all pass', () async {
    final harness = FakeProcessHarness();
    harness.enqueue((_) => FakeProcess(exitCode: 0, stdoutLines: ['built ok']));
    harness.enqueue(
      (_) => FakeProcess(exitCode: 0, stdoutLines: ['no issues']),
    );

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
    ];

    final manager = PackageRunManager(
      exitMode: true,
      packages: const [pkg],
      runnersByPackagePath: {pkg.path: runners},
      startProcess: harness.start,
      workspaceRoot: '/ws',
    );

    final out = StringBuffer();
    final err = StringBuffer();
    final code = await runOnceAndReport(manager, err: err, out: out);

    expect(code, 0);
    expect(out.toString(), contains('[pkg] Starting build...'));
    expect(out.toString(), contains('built ok'));
    expect(out.toString(), contains('[pkg] Starting lint...'));
    expect(out.toString(), contains('no issues'));
    expect(out.toString(), contains('All runners were successful.'));
    expect(err.toString(), isEmpty);
  });

  test('runOnceAndReport returns 1 and prints step starts, output, and error when a step fails', () async {
    final harness = FakeProcessHarness();
    harness.enqueue(
      (_) => FakeProcess(exitCode: 0, stdoutLines: ['build output']),
    );
    harness.enqueue(
      (_) => FakeProcess(exitCode: 1, stderrLines: ['lint error line']),
    );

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
    ];

    final manager = PackageRunManager(
      exitMode: true,
      packages: const [pkg],
      runnersByPackagePath: {pkg.path: runners},
      startProcess: harness.start,
      workspaceRoot: '/ws',
    );

    final out = StringBuffer();
    final err = StringBuffer();
    final code = await runOnceAndReport(manager, err: err, out: out);

    expect(code, 1);
    expect(out.toString(), contains('[pkg] Starting build...'));
    expect(out.toString(), contains('build output'));
    expect(out.toString(), contains('[pkg] Starting lint...'));
    expect(err.toString(), contains('pkg (pkg) failed at step "lint"'));
    expect(err.toString(), contains('lint error line'));
  });

  test('runOnceAndReport returns 0 when on-error recovery succeeds', () async {
    final harness = FakeProcessHarness();
    // Initial lint fails, fix passes, rerun lint passes, recovery restart passes.
    harness.enqueue(
      (_) => FakeProcess(exitCode: 1, stderrLines: ['unused import']),
    );
    harness.enqueue((_) => FakeProcess(exitCode: 0));
    harness.enqueue((_) => FakeProcess(exitCode: 0));
    harness.enqueue((_) => FakeProcess(exitCode: 0));

    const pkg = WorkspacePackage(
      name: 'pkg',
      path: '/ws/pkg',
      relativePath: 'pkg',
      usesBuildRunner: false,
    );
    final lintRunner = Runner.create(
      const RunnerData(
        id: 'lint',
        onError: [
          RunnerRef.inline(RunnerData(id: 'fix', runner: RunnerType.fix)),
        ],
        runner: RunnerType.lint,
      ),
      packageDir: pkg.path,
    );

    final manager = PackageRunManager(
      packages: const [pkg],
      runnersByPackagePath: {
        pkg.path: [lintRunner],
      },
      startProcess: harness.start,
      workspaceRoot: '/ws',
    );

    final out = StringBuffer();
    final err = StringBuffer();
    final code = await runOnceAndReport(manager, err: err, out: out);

    expect(code, 0);
    expect(out.toString(), contains('All runners were successful.'));
    expect(err.toString(), contains('unused import'));
  });

  test('exitMode fails fast without running on-error or retry', () async {
    final harness = FakeProcessHarness();
    // Only the initial lint failure should run; fix and retry must not run.
    harness.enqueue(
      (_) => FakeProcess(exitCode: 1, stderrLines: ['unused import']),
    );

    const pkg = WorkspacePackage(
      name: 'pkg',
      path: '/ws/pkg',
      relativePath: 'pkg',
      usesBuildRunner: false,
    );
    final lintWithOnError = Runner.create(
      const RunnerData(
        id: 'lint',
        onError: [
          RunnerRef.inline(RunnerData(id: 'fix', runner: RunnerType.fix)),
        ],
        runner: RunnerType.lint,
      ),
      packageDir: pkg.path,
    );
    final formatWithRetry = Runner.create(
      const RunnerData(id: 'format', retry: 2, runner: RunnerType.format),
      packageDir: pkg.path,
    );

    final manager = PackageRunManager(
      exitMode: true,
      packages: const [pkg],
      runnersByPackagePath: {
        pkg.path: [lintWithOnError, formatWithRetry],
      },
      startProcess: harness.start,
      workspaceRoot: '/ws',
    );

    final out = StringBuffer();
    final err = StringBuffer();
    final code = await runOnceAndReport(manager, err: err, out: out);

    expect(code, 1);
    expect(harness.invocations, hasLength(1));
    expect(harness.invocations.single.arguments, ['analyze', '--fatal-infos']);
    expect(err.toString(), contains('pkg (pkg) failed at step "lint"'));
  });

  test(
    'exitMode cancels other running packages when one package fails',
    () async {
      final slowProc = FakeProcess(
        hang: true,
      ); // Never completes unless killed.
      final harness = FakeProcessHarness()
        ..enqueue((_) => FakeProcess(exitCode: 1, stderrLines: ['boom']))
        ..enqueue((_) => slowProc);

      const pkgA = WorkspacePackage(
        name: 'pkg_a',
        path: '/ws/pkg_a',
        relativePath: 'pkg_a',
        usesBuildRunner: false,
      );
      const pkgB = WorkspacePackage(
        name: 'pkg_b',
        path: '/ws/pkg_b',
        relativePath: 'pkg_b',
        usesBuildRunner: false,
      );

      final manager = PackageRunManager(
        exitMode: true,
        packages: const [pkgA, pkgB],
        runnersByPackagePath: {
          pkgA.path: [
            Runner.create(
              const RunnerData(id: 'lint', runner: RunnerType.lint),
              packageDir: pkgA.path,
            ),
          ],
          pkgB.path: [
            Runner.create(
              const RunnerData(id: 'lint', runner: RunnerType.lint),
              packageDir: pkgB.path,
            ),
          ],
        },
        startProcess: harness.start,
        workspaceRoot: '/ws',
      );

      final out = StringBuffer();
      final err = StringBuffer();
      final code = await runOnceAndReport(manager, err: err, out: out);

      expect(code, 1);
      expect(slowProc.killed, isTrue);
      expect(err.toString(), contains('pkg_a (pkg_a) failed at step "lint"'));
    },
  );

  test('exit-only runners default for changelog, license, pubspec_lock and only run in exitMode', () async {
    final changelog = Runner.create(
      const RunnerData(id: 'changelog', runner: RunnerType.changelog),
      packageDir: '/ws/pkg',
    );
    final license = Runner.create(
      const RunnerData(id: 'license', runner: RunnerType.license),
      packageDir: '/ws/pkg',
    );
    final pubspecLock = Runner.create(
      const RunnerData(id: 'pubspec_lock', runner: RunnerType.pubspecLock),
      packageDir: '/ws/pkg',
    );
    final lint = Runner.create(
      const RunnerData(id: 'lint', runner: RunnerType.lint),
      packageDir: '/ws/pkg',
    );
    final lintExitOnly = Runner.create(
      const RunnerData(
        exitOnly: true,
        id: 'lint_exit',
        runner: RunnerType.lint,
      ),
      packageDir: '/ws/pkg',
    );
    final licenseInteractive = Runner.create(
      const RunnerData(
        exitOnly: false,
        id: 'license_always',
        runner: RunnerType.license,
      ),
      packageDir: '/ws/pkg',
    );

    expect(changelog.exitOnly, isTrue);
    expect(license.exitOnly, isTrue);
    expect(pubspecLock.exitOnly, isTrue);
    expect(lint.exitOnly, isFalse);
    expect(lintExitOnly.exitOnly, isTrue);
    expect(licenseInteractive.exitOnly, isFalse);

    final harness = FakeProcessHarness();
    harness.enqueue((_) => FakeProcess(exitCode: 0));
    const pkg = WorkspacePackage(
      name: 'pkg',
      path: '/ws/pkg',
      relativePath: 'pkg',
      usesBuildRunner: false,
    );

    final interactiveManager = PackageRunManager(
      exitMode: false,
      packages: const [pkg],
      runnersByPackagePath: {
        pkg.path: [lint, lintExitOnly],
      },
      startProcess: harness.start,
      workspaceRoot: '/ws',
    );
    await interactiveManager.startAll(watch: false);
    final interactiveSteps =
        interactiveManager.snapshots.single.runs.first.steps;
    expect(interactiveSteps.map((s) => s.runnerId).toList(), ['lint']);
    interactiveManager.dispose();

    final exitHarness = FakeProcessHarness();
    exitHarness.enqueue((_) => FakeProcess(exitCode: 0));
    exitHarness.enqueue((_) => FakeProcess(exitCode: 0));
    final exitManager = PackageRunManager(
      exitMode: true,
      packages: const [pkg],
      runnersByPackagePath: {
        pkg.path: [lint, lintExitOnly],
      },
      startProcess: exitHarness.start,
      workspaceRoot: '/ws',
    );
    await exitManager.startAll(watch: false);
    final exitSteps = exitManager.snapshots.single.runs.first.steps;
    expect(exitSteps.map((s) => s.runnerId).toList(), ['lint', 'lint_exit']);
    exitManager.dispose();
  });
}
