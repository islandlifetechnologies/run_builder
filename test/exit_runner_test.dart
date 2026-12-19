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
    ];

    final manager = PackageRunManager(
      packages: const [pkg],
      runnersByPackagePath: {pkg.path: runners},
      startProcess: harness.start,
      workspaceRoot: '/ws',
    );

    final out = StringBuffer();
    final err = StringBuffer();
    final code = await runOnceAndReport(manager, err: err, out: out);

    expect(code, 0);
    expect(out.toString(), contains('All runners were successful.'));
    expect(err.toString(), isEmpty);
  });

  test(
    'runOnceAndReport returns 1 and prints error when a step fails',
    () async {
      final harness = FakeProcessHarness();
      harness.enqueue((_) => FakeProcess(exitCode: 0));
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
        packages: const [pkg],
        runnersByPackagePath: {pkg.path: runners},
        startProcess: harness.start,
        workspaceRoot: '/ws',
      );

      final out = StringBuffer();
      final err = StringBuffer();
      final code = await runOnceAndReport(manager, err: err, out: out);

      expect(code, 1);
      expect(out.toString(), isEmpty);
      expect(err.toString(), contains('pkg (pkg) failed at step "lint"'));
      expect(err.toString(), contains('lint error line'));
    },
  );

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
    expect(err.toString(), isEmpty);
  });
}
