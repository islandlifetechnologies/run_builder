import 'package:interactive_console/interactive_console.dart';
import 'package:interactive_console/testing.dart';
import 'package:run_builder/src/cli/cli_args.dart';
import 'package:run_builder/src/console/run_builder_app.dart';
import 'package:run_builder/src/runner/build_runner_manager.dart';
import 'package:run_builder/src/workspace/workspace_scanner.dart';
import 'package:test/test.dart';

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

  group('PackageSelectorScreen', () {
    const packages = [
      WorkspacePackage(
        name: 'pkg_a',
        path: '/ws/packages/pkg_a',
        relativePath: 'packages/pkg_a',
        usesBuildRunner: true,
      ),
      WorkspacePackage(
        name: 'pkg_b',
        path: '/ws/packages/pkg_b',
        relativePath: 'packages/pkg_b',
        usesBuildRunner: false,
      ),
    ];

    testWidgets('preselects build_runner packages and toggles/confirms', (
      tester,
    ) async {
      List<WorkspacePackage>? result;
      await tester.pumpWidget(
        Navigator(
          home: PackageSelectorScreen(
            onComplete: (selected) => result = selected,
            packages: packages,
            workspaceRoot: '/ws',
          ),
        ),
      );

      expect(tester.hasText('run_builder - Select Packages'), isTrue);
      expect(tester.hasText('1/2 selected'), isTrue);
      expect(tester.hasText('pkg_a'), isTrue);
      expect(tester.hasText('pkg_b'), isTrue);

      // 'a' toggles all -> 2/2 selected.
      await tester.sendKey(LogicalKey.character, character: 'a');
      expect(tester.hasText('2/2 selected'), isTrue);

      // Enter submits selection because toggleOnEnter is false on ChoiceList.
      await tester.sendKey(LogicalKey.enter);
      expect(result?.map((p) => p.name).toList(), ['pkg_a', 'pkg_b']);
    });

    testWidgets('cancels selection on q', (tester) async {
      var completed = false;
      List<WorkspacePackage>? result = const [];

      await tester.pumpWidget(
        Navigator(
          home: PackageSelectorScreen(
            onComplete: (selected) {
              completed = true;
              result = selected;
            },
            packages: packages,
            workspaceRoot: '/ws',
          ),
        ),
      );

      await tester.sendKey(LogicalKey.character, character: 'q');
      expect(completed, isTrue);
      expect(result, isNull);
    });
  });

  group('RunnerDashboardScreen', () {
    testWidgets('renders packages, hotkeys, web UI URL, and quit handlers', (
      tester,
    ) async {
      final manager = BuildRunnerManager(
        packages: const [
          WorkspacePackage(
            name: 'pkg_a',
            path: '/ws/packages/pkg_a',
            relativePath: 'packages/pkg_a',
            usesBuildRunner: true,
          ),
          WorkspacePackage(
            name: 'pkg_b',
            path: '/ws/packages/pkg_b',
            relativePath: 'packages/pkg_b',
            usesBuildRunner: true,
          ),
        ],
      );
      addTearDown(manager.dispose);

      var softQuits = 0;
      var forceQuits = 0;

      await tester.pumpWidget(
        Navigator(
          home: RunnerDashboardScreen(
            manager: manager,
            maxWidth: 100,
            onForceQuit: () => forceQuits++,
            onSoftQuit: () => softQuits++,
            serverUrl: 'http://127.0.0.1:8080',
            workspaceRoot: '/ws',
          ),
        ),
        size: const Size(120, 24),
      );

      expect(tester.hasText('run_builder'), isTrue);
      expect(tester.hasText('pkg_a'), isTrue);
      expect(tester.hasText('pkg_b'), isTrue);
      expect(tester.hasText('running'), isTrue);
      expect(tester.hasText('Web UI: http://127.0.0.1:8080'), isTrue);
      expect(tester.hasText('Last change: --:--:--'), isTrue);
      expect(tester.hasText('Refresh'), isTrue);

      await tester.sendKey(LogicalKey.character, character: 'q');
      expect(softQuits, 1);

      await tester.sendKey(LogicalKey.character, character: 'Q', shift: true);
      expect(forceQuits, 1);
    });
  });
}
