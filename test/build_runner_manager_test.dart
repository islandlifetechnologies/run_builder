import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:run_builder/src/runner/build_runner_manager.dart';
import 'package:run_builder/src/runner/build_runner_state.dart';
import 'package:run_builder/src/workspace/workspace_scanner.dart';
import 'package:test/test.dart';

class _FakeProcess() implements Process {
  var killed = false;
  final _exitCodeCompleter = Completer<int>();
  final _stderrController = StreamController<List<int>>();
  final _stdoutController = StreamController<List<int>>();

  @override
  Future<int> get exitCode => _exitCodeCompleter.future;

  @override
  int get pid => 12345;

  @override
  Stream<List<int>> get stderr => _stderrController.stream;

  @override
  IOSink get stdin => throw UnimplementedError();

  @override
  Stream<List<int>> get stdout => _stdoutController.stream;

  void addStderr(String text) {
    _stderrController.add(utf8.encode(text));
  }

  void addStdout(String text) {
    _stdoutController.add(utf8.encode(text));
  }

  Future<void> finish(int code) async {
    await _stdoutController.close();
    await _stderrController.close();
    if (!_exitCodeCompleter.isCompleted) {
      _exitCodeCompleter.complete(code);
    }
  }

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    killed = true;
    unawaited(finish(143));
    return true;
  }
}

void main() {
  const pkgA = WorkspacePackage(
    name: 'pkg_a',
    path: '/ws/packages/pkg_a',
    relativePath: 'packages/pkg_a',
    usesBuildRunner: true,
  );
  const pkgB = WorkspacePackage(
    name: 'pkg_b',
    path: '/ws/packages/pkg_b',
    relativePath: 'packages/pkg_b',
    usesBuildRunner: true,
  );

  group('BuildRunnerManager', () {
    test(
      'runs dart run build_runner build, captures output, and uses exit code',
      () async {
        final commands = <(String, String, String?)>[];
        final processes = <String, _FakeProcess>{};

        final manager = BuildRunnerManager(
          packages: const [pkgA, pkgB],
          startProcess: (exe, args, {workingDirectory}) async {
            commands.add((exe, args.join(' '), workingDirectory));
            final proc = _FakeProcess();
            processes[workingDirectory!] = proc;
            return proc;
          },
        );
        addTearDown(manager.dispose);

        await manager.startAll();

        expect(commands, [
          ('dart', 'run build_runner build', pkgA.path),
          ('dart', 'run build_runner build', pkgB.path),
        ]);
        expect(
          manager.snapshots.every((s) => s.status == RunnerStatus.running),
          isTrue,
        );

        final procA = processes[pkgA.path]!;
        final procB = processes[pkgB.path]!;

        // Even with "Failed" in stdout, exit code 0 must mark complete.
        procA.addStdout('Building...\nNote: Failed check ignored\n');
        procA.addStderr('stderr warning\n');
        await procA.finish(0);

        // Even with "Succeeded after" in stdout, exit code 1 must mark error.
        procB.addStdout('Succeeded after 0.5s\n');
        procB.addStderr('[SEVERE] Fatal error\n');
        await procB.finish(1);

        await pumpEventQueue();

        final snapA = manager.snapshots.firstWhere((s) => s.name == 'pkg_a');
        final snapB = manager.snapshots.firstWhere((s) => s.name == 'pkg_b');

        expect(snapA.status, RunnerStatus.complete);
        expect(snapA.lastOutput, contains('Building...'));
        expect(snapA.lastOutput, contains('stderr warning'));

        expect(snapB.status, RunnerStatus.error);
        expect(snapB.lastOutput, contains('Succeeded after 0.5s'));
        expect(snapB.lastOutput, contains('[SEVERE] Fatal error'));
      },
    );

    test('softQuit waits for running build processes to exit', () async {
      final proc = _FakeProcess();
      final manager = BuildRunnerManager(
        packages: const [pkgA],
        startProcess: (exe, args, {workingDirectory}) async => proc,
      );
      addTearDown(manager.dispose);

      await manager.startAll();

      var quitCompleted = false;
      final quitFuture = manager.softQuit().then((_) => quitCompleted = true);
      await pumpEventQueue();
      expect(manager.isSoftQuitting, isTrue);
      expect(quitCompleted, isFalse);
      expect(proc.killed, isFalse);

      await proc.finish(0);
      await quitFuture;
      expect(quitCompleted, isTrue);
      expect(manager.snapshots.single.status, RunnerStatus.complete);
    });

    test(
      'watches folders and re-runs build_runner build on source changes',
      () async {
        final watchController = StreamController<FileSystemEvent>.broadcast();
        addTearDown(watchController.close);

        final launched = <_FakeProcess>[];
        final manager = BuildRunnerManager(
          packages: const [pkgA],
          startProcess: (exe, args, {workingDirectory}) async {
            final proc = _FakeProcess();
            launched.add(proc);
            return proc;
          },
          watchDirectory: (_) => watchController.stream,
        );
        addTearDown(manager.dispose);

        await manager.startAll();
        expect(launched, hasLength(1));

        await launched[0].finish(0);
        await pumpEventQueue();
        expect(manager.snapshots.single.status, RunnerStatus.complete);

        // Ignored paths (.dart_tool, .g.dart, .git) must not trigger a rebuild.
        watchController.add(
          FileSystemModifyEvent(
            '/ws/packages/pkg_a/.dart_tool/build.log',
            false,
            false,
          ),
        );
        watchController.add(
          FileSystemModifyEvent(
            '/ws/packages/pkg_a/lib/model.g.dart',
            false,
            false,
          ),
        );
        watchController.add(
          FileSystemModifyEvent('/ws/packages/pkg_a/.git/index', false, false),
        );
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(launched, hasLength(1));

        // Real source change triggers a rebuild.
        watchController.add(
          FileSystemModifyEvent(
            '/ws/packages/pkg_a/lib/model.dart',
            false,
            false,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(launched, hasLength(2));
        expect(manager.snapshots.single.status, RunnerStatus.running);

        // A change while already building queues one follow-up rebuild.
        watchController.add(
          FileSystemModifyEvent(
            '/ws/packages/pkg_a/lib/other.dart',
            false,
            false,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(launched, hasLength(2));

        await launched[1].finish(0);
        await pumpEventQueue();
        expect(launched, hasLength(3));

        await launched[2].finish(0);
        await pumpEventQueue();
        expect(manager.snapshots.single.status, RunnerStatus.complete);
      },
    );
  });
}
