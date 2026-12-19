import 'dart:io';

import 'package:run_builder/src/config/runner_data.dart';
import 'package:run_builder/src/config/runner_type.dart';
import 'package:run_builder/src/runners/runner.dart';
import 'package:test/test.dart';

import 'fake_process.dart';

void main() {
  test('ShellRunner executes command via shell when args omitted', () async {
    final harness = FakeProcessHarness();
    harness.enqueue((_) => FakeProcess(exitCode: 0));

    final runner = Runner.create(
      const RunnerData(
        id: 'sh',
        runner: RunnerType.shell,
        values: {
          'command': 'echo hello',
          'env': {'FOO': 'bar'},
        },
        workingDirectory: 'tool',
      ),
      packageDir: '/ws/pkg',
    );

    final res = await runner.run(
      RunnerContext(
        packageName: 'pkg',
        packagePath: '/ws/pkg',
        startProcess: harness.start,
        workspaceRoot: '/ws',
      ),
      out: CollectingRunnerOutput(),
    );

    expect(res.success, isTrue);
    final inv = harness.invocations.single;
    expect(inv.executable, Platform.isWindows ? 'cmd' : '/bin/sh');
    expect(inv.arguments, [Platform.isWindows ? '/c' : '-c', 'echo hello']);
    expect(inv.environment, {'FOO': 'bar'});
    expect(inv.includeParentEnvironment, isTrue);
    expect(inv.runInShell, isFalse);
    expect(inv.workingDirectory, '/ws/pkg/tool');
    expect(runner.defaultHotkeyDescription, 'Run: echo hello');
  });

  test(
    'ShellRunner supports run-in-shell and include-parent-environment',
    () async {
      final harness = FakeProcessHarness();
      harness.enqueue((_) => FakeProcess(exitCode: 0));

      final runner = Runner.create(
        const RunnerData(
          id: 'sh',
          runner: RunnerType.shell,
          values: {
            'command': 'echo hello',
            'include-parent-environment': false,
            'run-in-shell': true,
          },
        ),
        packageDir: '/ws/pkg',
      );

      final res = await runner.run(
        RunnerContext(
          packageName: 'pkg',
          packagePath: '/ws/pkg',
          startProcess: harness.start,
          workspaceRoot: '/ws',
        ),
        out: CollectingRunnerOutput(),
      );

      expect(res.success, isTrue);
      final inv = harness.invocations.single;
      expect(inv.executable, 'echo hello');
      expect(inv.arguments, isEmpty);
      expect(inv.includeParentEnvironment, isFalse);
      expect(inv.runInShell, isTrue);
    },
  );

  test(
    'ShellRunner supports run-in-shell and include-parent-environment',
    () async {
      final harness = FakeProcessHarness();
      harness.enqueue((_) => FakeProcess(exitCode: 0));

      final runner = Runner.create(
        const RunnerData(
          id: 'sh',
          runner: RunnerType.shell,
          values: {
            'command': 'echo hello',
            'include-parent-environment': false,
            'run-in-shell': true,
          },
        ),
        packageDir: '/ws/pkg',
      );

      final res = await runner.run(
        RunnerContext(
          packageName: 'pkg',
          packagePath: '/ws/pkg',
          startProcess: harness.start,
          workspaceRoot: '/ws',
        ),
        out: CollectingRunnerOutput(),
      );

      expect(res.success, isTrue);
      final inv = harness.invocations.single;
      expect(inv.executable, 'echo hello');
      expect(inv.arguments, isEmpty);
      expect(inv.includeParentEnvironment, isFalse);
      expect(inv.runInShell, isTrue);
    },
  );

  test('ShellRunner executes command directly when args provided', () async {
    final harness = FakeProcessHarness();
    harness.enqueue((_) => FakeProcess(exitCode: 1));

    final runner = Runner.create(
      const RunnerData(
        id: 'sh',
        runner: RunnerType.shell,
        values: {
          'command': 'dart',
          'args': ['--version'],
        },
      ),
      packageDir: '/ws/pkg',
    );

    final res = await runner.run(
      RunnerContext(
        packageName: 'pkg',
        packagePath: '/ws/pkg',
        startProcess: harness.start,
        workspaceRoot: '/ws',
      ),
      out: CollectingRunnerOutput(),
    );

    expect(res.success, isFalse);
    expect(res.exitCode, 1);
    expect(harness.invocations.single.executable, 'dart');
    expect(harness.invocations.single.arguments, ['--version']);
  });
}
