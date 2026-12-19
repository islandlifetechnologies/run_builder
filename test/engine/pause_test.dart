import 'dart:async';
import 'dart:io';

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
  const pkg = WorkspacePackage(
    name: 'pkg',
    path: '/ws/pkg',
    relativePath: 'pkg',
    usesBuildRunner: false,
  );

  test('soft pause waits for active runner, blocks file-change runs, allows hotkeys and refresh, and unpause refreshes', () async {
    final firstRunCompleter = Completer<void>();
    var callCount = 0;
    final watchController = StreamController<FileSystemEvent>.broadcast();

    final manager = PackageRunManager(
      debounceDuration: Duration.zero,
      packages: const [pkg],
      runnersByPackagePath: {
        pkg.path: [
          Runner.create(
            const RunnerData(
              id: 'sh',
              runner: RunnerType.shell,
              values: {'command': 'normal'},
            ),
            packageDir: pkg.path,
          ),
          Runner.create(
            const RunnerData(
              hotkey: HotkeyData(description: 'Hotkey', key: 'h'),
              id: 'hk',
              runner: RunnerType.shell,
              values: {'command': 'hotkey'},
            ),
            packageDir: pkg.path,
          ),
        ],
      },
      startProcess:
          (
            executable,
            arguments, {
            environment,
            includeParentEnvironment = true,
            runInShell = false,
            workingDirectory,
          }) async {
            callCount++;
            if (callCount == 1) {
              await firstRunCompleter.future;
            }
            return FakeProcess(exitCode: 0);
          },
      watchDirectory: (_) => watchController.stream,
      workspaceRoot: '/ws',
    );

    final startFuture = manager.startAll();
    await Future<void>.delayed(Duration.zero);

    // Soft pause while first run is in-flight: must not kill it.
    manager.pause();
    expect(manager.isPaused, isTrue);
    expect(manager.snapshots.single.status, PackageStatus.running);

    firstRunCompleter.complete();
    await startFuture;
    expect(manager.snapshots.single.status, PackageStatus.success);
    expect(callCount, 1);

    // File change while paused must not run normal runners.
    watchController.add(
      FileSystemModifyEvent('/ws/pkg/lib/a.dart', false, false),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(callCount, 1);

    // Hotkey runner must run while paused, without triggering normal runners.
    await manager.triggerHotkey('h');
    expect(callCount, 2);
    expect(manager.snapshots.single.runs.first.trigger, RunTrigger.hotkey);

    // Refresh while paused must run normal runners while staying paused.
    await manager.refreshAll();
    expect(callCount, 3);
    expect(manager.isPaused, isTrue);
    expect(manager.snapshots.single.runs.first.trigger, RunTrigger.refresh);

    // Unpause unsets pause flag and performs a full refresh.
    await manager.unpause();
    expect(manager.isPaused, isFalse);
    expect(callCount, 4);
    expect(manager.snapshots.single.runs.first.trigger, RunTrigger.refresh);

    await watchController.close();
    manager.dispose();
  });
}
