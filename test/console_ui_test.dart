import 'dart:async';

import 'package:interactive_console/interactive_console.dart';
import 'package:interactive_console_test/interactive_console_test.dart';
import 'package:run_builder/src/config/hotkey_data.dart';
import 'package:run_builder/src/config/run_builder_config.dart';
import 'package:run_builder/src/config/runner_data.dart';
import 'package:run_builder/src/config/runner_ref.dart';
import 'package:run_builder/src/config/runner_type.dart';
import 'package:run_builder/src/console/run_builder_app.dart';
import 'package:run_builder/src/engine/package_run_manager.dart';
import 'package:run_builder/src/runners/runner.dart';
import 'package:run_builder/src/workspace/workspace_scanner.dart';
import 'package:test/test.dart';

import 'runners/fake_process.dart';

void main() {
  group('resolveConsoleTheme', () {
    test('resolves light and dark themes', () {
      expect(
        resolveConsoleTheme(ThemePreference.light).name,
        ConsoleThemeData.light.name,
      );
      expect(
        resolveConsoleTheme(ThemePreference.dark).name,
        ConsoleThemeData.dark.name,
      );
    });
  });

  group('RunnerDashboardScreen', () {
    testWidgets(
      'renders multi-package view, error step output, dynamic hotkeys, and quit handlers',
      (tester) async {
        final harness = FakeProcessHarness();
        harness.enqueue((_) => FakeProcess(exitCode: 0));
        harness.enqueue(
          (_) => FakeProcess(exitCode: 1, stderrLines: ['boom line']),
        );
        harness.enqueue((_) => FakeProcess(exitCode: 0));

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
          usesBuildRunner: true,
        );

        final manager = PackageRunManager(
          packages: const [pkgA, pkgB],
          runnersByPackagePath: {
            pkgA.path: [
              Runner.create(
                const RunnerData(id: 'lint_a', runner: RunnerType.lint),
                packageDir: pkgA.path,
              ),
              Runner.create(
                const RunnerData(
                  id: 'sh_a',
                  runner: RunnerType.shell,
                  values: {'command': 'echo fail'},
                ),
                packageDir: pkgA.path,
              ),
            ],
            pkgB.path: [
              Runner.create(
                const RunnerData(id: 'lint_b', runner: RunnerType.lint),
                packageDir: pkgB.path,
              ),
              Runner.create(
                const RunnerData(
                  hotkey: HotkeyData(key: 'c'),
                  id: 'clean_b',
                  runner: RunnerType.cleanBuild,
                ),
                packageDir: pkgB.path,
              ),
            ],
          },
          startProcess: harness.start,
          workspaceRoot: '/ws',
        );

        await manager.startAll();

        var softQuitCalled = false;
        var forceQuitCalled = false;

        await tester.pumpWidget(
          Navigator(
            home: RunnerDashboardScreen(
              configPath: '/ws/.run_builder.yaml',
              manager: manager,
              onForceQuit: () => forceQuitCalled = true,
              onSoftQuit: () => softQuitCalled = true,
              serverUrl: 'http://localhost:1234',
              workspaceRoot: '/ws',
            ),
          ),
        );

        expect(tester.hasText('pkg_a'), isTrue);
        expect(tester.hasText('pkg_b'), isTrue);
        // Multi-package view collapses each package to a single line until expanded.
        expect(tester.hasText('sh_a'), isFalse);
        expect(tester.hasText('boom line'), isFalse);
        expect(tester.hasText('Clean'), isTrue);
        expect(tester.hasText('http://localhost:1234'), isTrue);

        // Expanding pkg_a reveals its steps; expanding pkg_b reveals error step output.
        await tester.sendKey(LogicalKey.arrowDown);
        await tester.sendKey(LogicalKey.space);
        await tester.pump();
        expect(tester.hasText('sh_a'), isTrue);

        await tester.sendKey(LogicalKey.end);
        await tester.sendKey(LogicalKey.space);
        await tester.pump();
        expect(tester.hasText('boom line'), isTrue);

        await tester.sendKey(LogicalKey.character, character: 'q');
        expect(softQuitCalled, isTrue);

        await tester.sendKey(LogicalKey.character, character: 'Q');
        expect(forceQuitCalled, isTrue);

        manager.dispose();
      },
    );

    testWidgets(
      'renders [recovery] to the left of step identifier when inRecovery is true',
      (tester) async {
        final completer = Completer<void>();
        var callCount = 0;

        const pkgA = WorkspacePackage(
          name: 'pkg_a',
          path: '/ws/pkg_a',
          relativePath: 'pkg_a',
          usesBuildRunner: true,
        );

        final manager = PackageRunManager(
          packages: const [pkgA],
          runnersByPackagePath: {
            pkgA.path: [
              Runner.create(
                const RunnerData(
                  id: 'build',
                  onError: [
                    RunnerRef.inline(
                      RunnerData(id: 'fix', runner: RunnerType.fix),
                    ),
                  ],
                  runner: RunnerType.build,
                ),
                packageDir: pkgA.path,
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
                  return FakeProcess(exitCode: 1);
                }
                if (callCount == 2) {
                  await completer.future;
                }
                return FakeProcess(exitCode: 0);
              },
          workspaceRoot: '/ws',
        );

        final runFuture = manager.startAll();
        await tester.pumpWidget(
          RunnerDashboardScreen(
            manager: manager,
            serverUrl: 'http://localhost:1234',
            workspaceRoot: '/ws',
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(tester.hasText('[recovery] [fix]'), isTrue);

        completer.complete();
        await runFuture;
        manager.dispose();
      },
    );

    testWidgets(
      'toggles [p] Pause and [u] Unpause hotkeys and triggers refresh on unpause',
      (tester) async {
        final harness = FakeProcessHarness();
        harness.enqueue((_) => FakeProcess(exitCode: 0));
        harness.enqueue((_) => FakeProcess(exitCode: 0));

        const pkgA = WorkspacePackage(
          name: 'pkg_a',
          path: '/ws/pkg_a',
          relativePath: 'pkg_a',
          usesBuildRunner: false,
        );

        final manager = PackageRunManager(
          packages: const [pkgA],
          runnersByPackagePath: {
            pkgA.path: [
              Runner.create(
                const RunnerData(
                  id: 'sh',
                  runner: RunnerType.shell,
                  values: {'command': 'echo ok'},
                ),
                packageDir: pkgA.path,
              ),
            ],
          },
          startProcess: harness.start,
          workspaceRoot: '/ws',
        );

        await manager.startAll();
        await tester.pumpWidget(
          RunnerDashboardScreen(
            manager: manager,
            serverUrl: 'http://localhost:1234',
            workspaceRoot: '/ws',
          ),
        );
        await tester.pump();

        expect(tester.hasText('Pause'), isTrue);
        expect(tester.hasText('Unpause'), isFalse);
        expect(harness.invocations, hasLength(1));

        await tester.sendKey(LogicalKey.character, character: 'p');
        await tester.pump();
        expect(manager.isPaused, isTrue);
        expect(tester.hasText('Unpause'), isTrue);
        expect(tester.hasText('[PAUSED]'), isTrue);

        await tester.sendKey(LogicalKey.character, character: 'u');
        await tester.pump();
        expect(manager.isPaused, isFalse);
        expect(tester.hasText('Pause'), isTrue);
        expect(harness.invocations, hasLength(2));

        manager.dispose();
      },
    );

    testWidgets(
      'navigates packages, opens steps with checkboxes, toggles steps per package, shows [x/y], and reruns on Enter',
      (tester) async {
        final harness = FakeProcessHarness();
        // Initial autorun: pkgA (lint, sh) + pkgB (lint, sh) = 4 invocations.
        for (var i = 0; i < 10; i++) {
          harness.enqueue((_) => FakeProcess(exitCode: 0));
        }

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
          packages: const [pkgA, pkgB],
          runnersByPackagePath: {
            pkgA.path: [
              Runner.create(
                const RunnerData(id: 'lint', runner: RunnerType.lint),
                packageDir: pkgA.path,
              ),
              Runner.create(
                const RunnerData(
                  id: 'sh',
                  runner: RunnerType.shell,
                  values: {'command': 'echo a'},
                ),
                packageDir: pkgA.path,
              ),
              Runner.create(
                const RunnerData(
                  enabled: false,
                  id: 'disabled_cfg',
                  runner: RunnerType.format,
                ),
                packageDir: pkgA.path,
              ),
              Runner.create(
                const RunnerData(
                  hotkey: HotkeyData(key: 'c'),
                  id: 'clean_hk',
                  runner: RunnerType.cleanBuild,
                ),
                packageDir: pkgA.path,
              ),
            ],
            pkgB.path: [
              Runner.create(
                const RunnerData(id: 'lint', runner: RunnerType.lint),
                packageDir: pkgB.path,
              ),
              Runner.create(
                const RunnerData(
                  id: 'sh',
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

        await manager.startAll();
        expect(harness.invocations, hasLength(4));

        await tester.pumpWidget(
          RunnerDashboardScreen(
            manager: manager,
            serverUrl: 'http://localhost:1234',
            workspaceRoot: '/ws',
          ),
        );
        await tester.pump();

        // Initially no checkboxes or [x/y] badge shown, and no package is highlighted.
        expect(tester.hasText('[x]'), isFalse);
        expect(tester.hasText('[1/2]'), isFalse);

        // Space before navigation begins does not open any package.
        await tester.sendKey(LogicalKey.space);
        await tester.pump();
        expect(tester.hasText('[x]'), isFalse);

        // Press ArrowDown to highlight first package (pkg_a), then Space to open it.
        await tester.sendKey(LogicalKey.arrowDown);
        await tester.sendKey(LogicalKey.space);
        await tester.pump();

        expect(tester.hasText('[x]'), isTrue);
        // Config-disabled and hotkey runners are excluded.
        expect(tester.hasText('disabled_cfg'), isFalse);
        expect(tester.hasText('clean_hk'), isFalse);

        // Navigate down to first step ('lint') and disable it with Space.
        await tester.sendKey(LogicalKey.arrowDown);
        await tester.sendKey(LogicalKey.space);
        await tester.pump();

        expect(manager.isStepDisabled(pkgA.path, 'lint'), isTrue);
        // pkg_b's 'lint' remains enabled.
        expect(manager.isStepDisabled(pkgB.path, 'lint'), isFalse);
        expect(tester.hasText('[ ]'), isTrue);
        expect(tester.hasText('pkg_a [1/2]'), isTrue);
        expect(tester.hasText('pkg_b [1/2]'), isFalse);

        // Hit Enter while on a step within pkg_a -> collapses pkg_a, resets highlight, and reruns only pkg_a.
        final beforeEnter = harness.invocations.length;
        await tester.sendKey(LogicalKey.enter);
        await tester.pump();
        await Future<void>.delayed(Duration.zero);
        await tester.pump();

        expect(tester.hasText('[ ]'), isFalse);
        expect(tester.hasText('[x]'), isFalse);
        expect(tester.hasText('pkg_a [1/2]'), isTrue);
        expect(harness.invocations.length - beforeEnter, 1);
        expect(harness.invocations.last.workingDirectory, pkgA.path);

        // Highlight is reset: Space does nothing until navigation begins again.
        await tester.sendKey(LogicalKey.space);
        await tester.pump();
        expect(tester.hasText('[x]'), isFalse);

        // Navigate to pkg_b (ArrowDown -> pkg_a, ArrowDown -> pkg_b), then hit Enter -> reruns pkg_b (2 steps).
        await tester.sendKey(LogicalKey.arrowDown); // 'pkg_a'
        await tester.sendKey(LogicalKey.arrowDown); // 'pkg_b'
        final beforePkgBEnter = harness.invocations.length;
        await tester.sendKey(LogicalKey.enter);
        await tester.pump();
        await Future<void>.delayed(Duration.zero);
        await tester.pump();

        expect(harness.invocations.length - beforePkgBEnter, 2);
        expect(
          harness.invocations
              .skip(beforePkgBEnter)
              .every((i) => i.workingDirectory == pkgB.path),
          isTrue,
        );

        // Navigate to pkg_a, open it, go to 'lint' step and re-enable it.
        await tester.sendKey(LogicalKey.arrowDown); // 'pkg_a'
        await tester.sendKey(LogicalKey.space); // open pkg_a
        await tester.sendKey(LogicalKey.arrowDown); // 'lint'
        await tester.sendKey(LogicalKey.space);
        await tester.pump();

        expect(manager.isStepDisabled(pkgA.path, 'lint'), isFalse);
        expect(tester.hasText('[1/2]'), isFalse);

        // Navigate up to pkg_a header and press Space to close it.
        await tester.sendKey(LogicalKey.arrowUp);
        await tester.sendKey(LogicalKey.space);
        await tester.pump();
        expect(tester.hasText('[x]'), isFalse);

        // Pressing ArrowUp on the top package clears selection so Space does nothing.
        await tester.sendKey(LogicalKey.arrowUp);
        await tester.sendKey(LogicalKey.space);
        await tester.pump();
        expect(tester.hasText('[x]'), isFalse);

        manager.dispose();
      },
    );

    testWidgets(
      'disables navigation, unselects item, and collapses all packages when any runner is running',
      (tester) async {
        final completer = Completer<void>();
        var callCount = 0;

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
          packages: const [pkgA, pkgB],
          runnersByPackagePath: {
            pkgA.path: [
              Runner.create(
                const RunnerData(id: 'lint_a', runner: RunnerType.lint),
                packageDir: pkgA.path,
              ),
            ],
            pkgB.path: [
              Runner.create(
                const RunnerData(id: 'lint_b', runner: RunnerType.lint),
                packageDir: pkgB.path,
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
                // Block on the second sweep (after initial 2 startup runs).
                if (callCount == 3) {
                  await completer.future;
                }
                return FakeProcess(exitCode: 0);
              },
          workspaceRoot: '/ws',
        );

        await manager.startAll();
        await tester.pumpWidget(
          RunnerDashboardScreen(
            manager: manager,
            serverUrl: 'http://localhost:1234',
            workspaceRoot: '/ws',
          ),
        );
        await tester.pump();

        // Highlight pkg_a and open it.
        await tester.sendKey(LogicalKey.arrowDown);
        await tester.sendKey(LogicalKey.space);
        await tester.pump();
        expect(tester.hasText('[x]'), isTrue);

        // Trigger a run; while running, pkg_a must collapse and navigation is disabled.
        final refreshFuture = manager.refreshAll();
        await tester.pump();
        await tester.pump();

        expect(manager.isAnyRunning, isTrue);
        expect(tester.hasText('[x]'), isFalse);

        // Navigation and Space are disabled while running.
        await tester.sendKey(LogicalKey.arrowDown);
        await tester.sendKey(LogicalKey.space);
        await tester.pump();
        expect(tester.hasText('[x]'), isFalse);

        // Complete the running process; navigation works again from unhighlighted state.
        completer.complete();
        await refreshFuture;
        await tester.pump();
        expect(manager.isAnyRunning, isFalse);

        // Space before navigating does nothing (selection was cleared).
        await tester.sendKey(LogicalKey.space);
        await tester.pump();
        expect(tester.hasText('[x]'), isFalse);

        // ArrowDown + Space opens pkg_a again.
        await tester.sendKey(LogicalKey.arrowDown);
        await tester.sendKey(LogicalKey.space);
        await tester.pump();
        expect(tester.hasText('[x]'), isTrue);

        manager.dispose();
      },
    );

    testWidgets(
      'keeps workspace and root package separate when sharing the same path',
      (tester) async {
        final harness = FakeProcessHarness();
        for (var i = 0; i < 4; i++) {
          harness.enqueue((_) => FakeProcess(exitCode: 0));
        }

        const wsPkg = WorkspacePackage(
          isWorkspace: true,
          name: 'workspace',
          path: '/ws',
          relativePath: '.',
          usesBuildRunner: false,
        );
        const rootPkg = WorkspacePackage(
          name: 'root_pkg',
          path: '/ws',
          relativePath: '.',
          usesBuildRunner: false,
        );

        final manager = PackageRunManager(
          packages: const [wsPkg, rootPkg],
          runnersByPackagePath: {
            wsPkg.key: [
              Runner.create(
                const RunnerData(id: 'ws_lint', runner: RunnerType.lint),
                packageDir: wsPkg.path,
              ),
            ],
            rootPkg.key: [
              Runner.create(
                const RunnerData(id: 'pkg_lint', runner: RunnerType.lint),
                packageDir: rootPkg.path,
              ),
            ],
          },
          startProcess: harness.start,
          workspaceRoot: '/ws',
        );

        await manager.startAll();
        await tester.pumpWidget(
          RunnerDashboardScreen(
            manager: manager,
            serverUrl: 'http://localhost:1234',
            workspaceRoot: '/ws',
          ),
        );
        await tester.pump();

        expect(tester.hasText('workspace'), isTrue);
        expect(tester.hasText('root_pkg'), isTrue);

        // Open workspace (first item), disable ws_lint, and verify root_pkg is unaffected.
        await tester.sendKey(LogicalKey.arrowDown);
        await tester.sendKey(LogicalKey.space);
        await tester.sendKey(LogicalKey.arrowDown);
        await tester.sendKey(LogicalKey.space);
        await tester.pump();

        expect(manager.isStepDisabled(wsPkg.key, 'ws_lint'), isTrue);
        expect(manager.isStepDisabled(rootPkg.key, 'pkg_lint'), isFalse);
        expect(tester.hasText('workspace [0/1]'), isTrue);
        expect(tester.hasText('root_pkg [0/1]'), isFalse);

        manager.dispose();
      },
    );

    testWidgets(
      'allows scrolling while running when overflowing without highlighting packages until idle',
      (tester) async {
        final completer = Completer<void>();
        final packages = [
          for (var i = 0; i < 30; i++)
            WorkspacePackage(
              name: 'pkg_${i.toString().padLeft(2, '0')}',
              path: '/ws/pkg_$i',
              relativePath: 'pkg_$i',
              usesBuildRunner: false,
            ),
        ];

        final manager = PackageRunManager(
          packages: packages,
          runnersByPackagePath: {
            for (final pkg in packages)
              pkg.path: [
                Runner.create(
                  const RunnerData(id: 'lint', runner: RunnerType.lint),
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
                await completer.future;
                return FakeProcess(exitCode: 0);
              },
          workspaceRoot: '/ws',
        );

        final runFuture = manager.startAll();
        await tester.pumpWidget(
          RunnerDashboardScreen(
            manager: manager,
            serverUrl: 'http://localhost:1234',
            workspaceRoot: '/ws',
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(manager.isAnyRunning, isTrue);
        expect(tester.hasText('pkg_00'), isTrue);
        expect(tester.hasText('pkg_29'), isFalse);

        // Scroll down while running; last package becomes visible, but no package can be opened.
        await tester.sendKey(LogicalKey.end);
        await tester.pump();
        expect(tester.hasText('pkg_00'), isFalse);
        expect(tester.hasText('pkg_29'), isTrue);

        await tester.sendKey(LogicalKey.space);
        await tester.pump();
        expect(tester.hasText('[x]'), isFalse);

        // Scroll back up while running.
        await tester.sendKey(LogicalKey.home);
        await tester.pump();
        expect(tester.hasText('pkg_00'), isTrue);
        expect(tester.hasText('pkg_29'), isFalse);

        // Once idle, navigation highlights and Space opens a package.
        completer.complete();
        await runFuture;
        await tester.pump();
        expect(manager.isAnyRunning, isFalse);

        await tester.sendKey(LogicalKey.space);
        await tester.pump();
        expect(tester.hasText('[x]'), isFalse);

        await tester.sendKey(LogicalKey.arrowDown);
        await tester.sendKey(LogicalKey.space);
        await tester.pump();
        expect(tester.hasText('[x]'), isTrue);

        manager.dispose();
      },
    );

    testWidgets(
      'renders [index/total] step count between current step name and status in multi-package view',
      (tester) async {
        final completer = Completer<void>();

        const pkgA = WorkspacePackage(
          name: 'pkg_a',
          path: '/ws/pkg_a',
          relativePath: 'pkg_a',
          usesBuildRunner: true,
        );
        const pkgB = WorkspacePackage(
          name: 'pkg_b',
          path: '/ws/pkg_b',
          relativePath: 'pkg_b',
          usesBuildRunner: false,
        );

        final manager = PackageRunManager(
          packages: const [pkgA, pkgB],
          runnersByPackagePath: {
            pkgA.path: [
              Runner.create(
                const RunnerData(id: 'lint', runner: RunnerType.lint),
                packageDir: pkgA.path,
              ),
              Runner.create(
                const RunnerData(id: 'build', runner: RunnerType.build),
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
          startProcess:
              (
                executable,
                arguments, {
                environment,
                includeParentEnvironment = true,
                runInShell = false,
                workingDirectory,
              }) async {
                if (workingDirectory == pkgA.path &&
                    arguments.contains('build_runner')) {
                  await completer.future;
                }
                return FakeProcess(exitCode: 0);
              },
          workspaceRoot: '/ws',
        );

        final runFuture = manager.startAll();
        await tester.pumpWidget(
          RunnerDashboardScreen(
            manager: manager,
            serverUrl: 'http://localhost:1234',
            workspaceRoot: '/ws',
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(tester.hasText('[build] [2/2]'), isTrue);

        completer.complete();
        await runFuture;
        manager.dispose();
      },
    );

    testWidgets(
      'offers R Reload Config hotkey only when configChanged is true',
      (tester) async {
        final harness = FakeProcessHarness();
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
                const RunnerData(id: 'lint', runner: RunnerType.lint),
                packageDir: pkg.path,
              ),
            ],
          },
          startProcess: harness.start,
          workspaceRoot: '/ws',
        );
        await manager.startAll(watch: false);

        var reloadCalled = false;
        await tester.pumpWidget(
          RunnerDashboardScreen(
            configChanged: false,
            manager: manager,
            onReloadConfig: () => reloadCalled = true,
            serverUrl: 'http://localhost:1234',
            workspaceRoot: '/ws',
          ),
        );

        expect(tester.hasText('Reload Config'), isFalse);

        await tester.pumpWidget(
          RunnerDashboardScreen(
            configChanged: true,
            manager: manager,
            onReloadConfig: () => reloadCalled = true,
            serverUrl: 'http://localhost:1234',
            workspaceRoot: '/ws',
          ),
        );

        expect(tester.hasText('Reload Config'), isTrue);

        await tester.sendKey(LogicalKey.character, character: 'R');
        await tester.pump();
        expect(reloadCalled, isTrue);

        manager.dispose();
      },
    );

    testWidgets(
      'displays right-aligned <Update Available> in header when updateAvailable is true',
      (tester) async {
        final harness = FakeProcessHarness();
        harness.enqueue((_) => FakeProcess(exitCode: 0));

        const pkg = WorkspacePackage(
          name: 'pkg_a',
          path: '/ws/pkg_a',
          relativePath: 'pkg_a',
          usesBuildRunner: false,
        );

        final manager = PackageRunManager(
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
        await manager.startAll(watch: false);

        await tester.pumpWidget(
          RunnerDashboardScreen(
            manager: manager,
            serverUrl: 'http://localhost:1234',
            updateAvailable: false,
            workspaceRoot: '/ws',
          ),
        );
        expect(tester.hasText('<Update Available>'), isFalse);

        await tester.pumpWidget(
          RunnerDashboardScreen(
            manager: manager,
            serverUrl: 'http://localhost:1234',
            updateAvailable: true,
            workspaceRoot: '/ws',
          ),
        );
        expect(tester.hasText('<Update Available>'), isTrue);

        manager.dispose();
      },
    );
  });
}
