import 'package:run_builder/src/console/console_theme.dart';
import 'package:run_builder/src/console/console_ui.dart';
import 'package:run_builder/src/runner/build_runner_state.dart';
import 'package:test/test.dart';

void main() {
  group('ConsoleController.resolveColumns', () {
    test('caps terminal width at maxWidth when positive', () {
      expect(
        ConsoleController.resolveColumns(maxWidth: 120, terminalColumns: 200),
        120,
      );
      expect(
        ConsoleController.resolveColumns(maxWidth: 120, terminalColumns: 80),
        80,
      );
      expect(
        ConsoleController.resolveColumns(maxWidth: 100, terminalColumns: 100),
        100,
      );
    });

    test('uses full terminal width when maxWidth is -1', () {
      expect(
        ConsoleController.resolveColumns(maxWidth: -1, terminalColumns: 200),
        200,
      );
      expect(
        ConsoleController.resolveColumns(maxWidth: -1, terminalColumns: 80),
        80,
      );
    });
  });

  group('ConsoleController.formatDotGap', () {
    test('fills gaps of 3 or more with padded dots matching exact width', () {
      expect(ConsoleController.formatDotGap(3), ' . ');
      expect(ConsoleController.formatDotGap(6), ' .... ');
      expect(ConsoleController.formatDotGap(10).length, 10);
    });

    test('falls back to spaces for narrow gaps', () {
      expect(ConsoleController.formatDotGap(0), '');
      expect(ConsoleController.formatDotGap(1), ' ');
      expect(ConsoleController.formatDotGap(2), '  ');
    });
  });

  group('ConsoleController.formatRunnerScreen', () {
    test('uses full width for header and footer while limiting package rows to maxWidth', () {
      final controller = ConsoleController(
        maxWidth: 60,
        theme: ConsoleTheme.dark,
      );
      final output = controller.formatRunnerScreen(
        lastStatusChange: null,
        packages: const [
          PackageRunnerSnapshot(
            elapsedMs: null,
            lastOutput: '',
            lastStatusChange: null,
            name: 'my_pkg',
            path: '/tmp/ws/packages/my_pkg',
            relativePath: 'packages/my_pkg',
            status: RunnerStatus.complete,
          ),
        ],
        serverUrl: 'http://localhost:12345',
        softQuitting: false,
        terminalColumnsOverride: 100,
        totalRowsOverride: 10,
        workspaceRoot: '/tmp/ws',
      );

      final plainLines = output
          .replaceAll(RegExp(r'\x1b\[[0-9;?]*[A-Za-z]'), '')
          .split('\n');

      // Header bar and border should span full terminal width (100).
      expect(plainLines[0].length, 100);
      expect(plainLines[2], '─' * 100);

      // Package row should be limited to maxWidth (60).
      expect(plainLines[3].length, 60);
      expect(plainLines[3], startsWith(' my_pkg '));
      expect(plainLines[3], endsWith(' complete '));

      // Footer border and bar should span full terminal width (100).
      expect(plainLines[plainLines.length - 2], '─' * 100);
      expect(plainLines.last.length, 100);
    });
  });
}
