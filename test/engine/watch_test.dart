import 'dart:async';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:file/memory.dart';
import 'package:io_ext/io_ext.dart';
import 'package:run_builder/src/config/runner_data.dart';
import 'package:run_builder/src/config/runner_type.dart';
import 'package:run_builder/src/engine/file_watcher.dart';
import 'package:run_builder/src/engine/package_run_manager.dart';
import 'package:run_builder/src/runners/runner.dart';
import 'package:run_builder/src/workspace/workspace_scanner.dart';
import 'package:test/test.dart';

import '../runners/fake_process.dart';

void main() {
  test('PackagePathFilter ignores dot-files, .github, packages/, and respects exclude > watch', () {
    final memFs = MemoryFileSystem();
    memFs.directory('/ws/pkg/packages').createSync(recursive: true);

    withFileSystem(memFs, () {
      final defaultFilter = PackagePathFilter(packageDir: '/ws/pkg');
      expect(defaultFilter.shouldTrigger('/ws/pkg/lib/a.dart'), isTrue);
      expect(defaultFilter.shouldTrigger('/ws/pkg/.gitignore'), isFalse);
      expect(
        defaultFilter.shouldTrigger('/ws/pkg/.github/workflows/ci.yml'),
        isFalse,
      );
      expect(defaultFilter.shouldTrigger('/ws/pkg/lib/.cache/x.dart'), isFalse);
      expect(defaultFilter.shouldTrigger('/ws/pkg/lib/a.g.dart'), isFalse);
      expect(
        defaultFilter.shouldTrigger('/ws/pkg/packages/sub/lib/a.dart'),
        isFalse,
      );

      final customFilter = PackagePathFilter(
        exclude: ['lib/generated/**'],
        packageDir: '/ws/pkg',
        watch: ['lib/**', '.github/**'],
      );
      expect(customFilter.shouldTrigger('/ws/pkg/lib/a.dart'), isTrue);
      expect(
        customFilter.shouldTrigger('/ws/pkg/lib/generated/x.dart'),
        isFalse,
      );
      // Built-in dot-file ignore still applies even with custom watch.
      expect(
        customFilter.shouldTrigger('/ws/pkg/.github/workflows/ci.yml'),
        isFalse,
      );
      expect(customFilter.shouldTrigger('/ws/pkg/test/a_test.dart'), isFalse);
    });
  });

  test('file change re-runs only that package and suppresses self-triggered events', () async {
    final harness = FakeProcessHarness();
    const pkgA = WorkspacePackage(
      name: 'a',
      path: '/ws/a',
      relativePath: 'a',
      usesBuildRunner: false,
    );
    const pkgB = WorkspacePackage(
      name: 'b',
      path: '/ws/b',
      relativePath: 'b',
      usesBuildRunner: false,
    );

    final controllers = <String, StreamController<FileSystemEvent>>{
      pkgA.path: StreamController<FileSystemEvent>.broadcast(),
      pkgB.path: StreamController<FileSystemEvent>.broadcast(),
    };
    var now = DateTime(2026, 12, 17, 12);
    final clock = Clock(() => now);

    final manager = PackageRunManager(
      autorun: false,
      clock: clock,
      debounceDuration: const Duration(milliseconds: 20),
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
      watchDirectory: (path) => controllers[path]!.stream,
      workspaceRoot: '/ws',
    );

    await manager.startAll();
    expect(harness.invocations, isEmpty);

    // Advance past initial grace and modify a file in pkgA.
    now = now.add(const Duration(seconds: 1));
    controllers[pkgA.path]!.add(
      FileSystemModifyEvent('/ws/a/lib/x.dart', false, false),
    );
    await Future<void>.delayed(const Duration(milliseconds: 60));

    expect(harness.invocations, hasLength(1));
    expect(harness.invocations.single.workingDirectory, '/ws/a');

    // Immediately after run, within 200ms grace period -> ignored (no loop).
    controllers[pkgA.path]!.add(
      FileSystemModifyEvent('/ws/a/lib/x.dart', false, false),
    );
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(harness.invocations, hasLength(1));

    manager.dispose();
    await Future.wait([for (final c in controllers.values) c.close()]);
  });

  test(
    'ConfigFileWatcher triggers only for matching config file path',
    () async {
      final controller = StreamController<FileSystemEvent>.broadcast();
      var changes = 0;

      final watcher = ConfigFileWatcher(
        configPath: '/ws/.run_builder.yaml',
        debounceDuration: const Duration(milliseconds: 20),
        onChanged: () => changes++,
        watchDirectory: (_) => controller.stream,
      )..start();

      // Unrelated file in the same directory is ignored.
      controller.add(FileSystemModifyEvent('/ws/pubspec.yaml', false, false));
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(changes, 0);

      // Matching config file triggers once after debounce.
      controller.add(
        FileSystemModifyEvent('/ws/.run_builder.yaml', false, false),
      );
      controller.add(
        FileSystemModifyEvent('/ws/.run_builder.yaml', false, false),
      );
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(changes, 1);

      watcher.dispose();
      await controller.close();
    },
  );
}
