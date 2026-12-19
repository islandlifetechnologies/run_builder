import 'dart:async';
import 'dart:io';

import 'package:run_builder/src/config/runner_data.dart';
import 'package:run_builder/src/config/runner_type.dart';
import 'package:run_builder/src/engine/package_run_manager.dart';
import 'package:run_builder/src/engine/run_history.dart';
import 'package:run_builder/src/runners/runner.dart';
import 'package:run_builder/src/workspace/workspace_scanner.dart';
import 'package:test/test.dart';

import '../runners/fake_process.dart';

void main() {
  test('autorun: true runs at launch with trigger startup', () async {
    final harness = FakeProcessHarness();
    const pkg = WorkspacePackage(
      name: 'pkg',
      path: '/ws/pkg',
      relativePath: 'pkg',
      usesBuildRunner: false,
    );

    final manager = PackageRunManager(
      autorun: true,
      packages: const [pkg],
      runnersByPackagePath: {
        pkg.path: [
          Runner.create(
            const RunnerData(id: 'lint', runner: RunnerType.lint),
            packageDir: pkg.path,
          ),
        ],
      },
      startProcess: harness.start,
      workspaceRoot: '/ws',
    );

    await manager.startAll();
    expect(harness.invocations, hasLength(1));
    expect(manager.snapshots.single.status, PackageStatus.success);
    expect(manager.snapshots.single.runs.single.trigger, RunTrigger.startup);

    manager.dispose();
  });

  test(
    'autorun: false starts idle and runs on file change or refresh',
    () async {
      final harness = FakeProcessHarness();
      final watcher = StreamController<FileSystemEvent>.broadcast();
      const pkg = WorkspacePackage(
        name: 'pkg',
        path: '/ws/pkg',
        relativePath: 'pkg',
        usesBuildRunner: false,
      );

      final manager = PackageRunManager(
        autorun: false,
        debounceDuration: const Duration(milliseconds: 10),
        packages: const [pkg],
        runnersByPackagePath: {
          pkg.path: [
            Runner.create(
              const RunnerData(id: 'lint', runner: RunnerType.lint),
              packageDir: pkg.path,
            ),
          ],
        },
        startProcess: harness.start,
        watchDirectory: (_) => watcher.stream,
        workspaceRoot: '/ws',
      );

      await manager.startAll();
      expect(harness.invocations, isEmpty);
      expect(manager.snapshots.single.status, PackageStatus.idle);
      expect(manager.snapshots.single.runs, isEmpty);

      watcher.add(FileSystemModifyEvent('/ws/pkg/lib/a.dart', false, false));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(harness.invocations, hasLength(1));
      expect(
        manager.snapshots.single.runs.single.trigger,
        RunTrigger.fileChange,
      );

      await manager.refreshAll();
      expect(harness.invocations, hasLength(2));
      expect(manager.snapshots.single.runs.first.trigger, RunTrigger.refresh);

      manager.dispose();
      await watcher.close();
    },
  );
}
