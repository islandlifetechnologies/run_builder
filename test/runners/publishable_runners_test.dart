import 'package:file/memory.dart';
import 'package:io_ext/io_ext.dart';
import 'package:run_builder/src/config/runner_data.dart';
import 'package:run_builder/src/config/runner_type.dart';
import 'package:run_builder/src/runners/process_support.dart';
import 'package:run_builder/src/runners/runner.dart';
import 'package:test/test.dart';

import 'fake_process.dart';

RunnerContext _ctx({ProcessStarter? startProcess}) => RunnerContext(
  packageName: 'pkg',
  packagePath: '/ws/pkg',
  startProcess: startProcess ?? FakeProcessHarness().start,
  workspaceRoot: '/ws',
);

void main() {
  test(
    'AnalysisOptionsRunner passes when file exists and fails when missing',
    () async {
      final memFs = MemoryFileSystem();
      memFs.directory('/ws/pkg').createSync(recursive: true);

      await withFileSystem(memFs, () async {
        final runner = Runner.create(
          const RunnerData(id: 'ao', runner: RunnerType.analysisOptions),
          packageDir: '/ws/pkg',
        );

        final failRes = await runner.run(_ctx(), out: CollectingRunnerOutput());
        expect(failRes.success, isFalse);

        memFs
            .file('/ws/pkg/analysis_options.yaml')
            .writeAsStringSync('include: package:lints/recommended.yaml\n');

        final passRes = await runner.run(_ctx(), out: CollectingRunnerOutput());
        expect(passRes.success, isTrue);
      });
    },
  );

  test(
    'ChangelogRunner matches header formats and skips when publish_to: none',
    () async {
      final memFs = MemoryFileSystem();
      memFs.directory('/ws/pkg').createSync(recursive: true);

      await withFileSystem(memFs, () async {
        final runner = Runner.create(
          const RunnerData(id: 'cl', runner: RunnerType.changelog),
          packageDir: '/ws/pkg',
        );

        // publish_to: none -> immediate pass without CHANGELOG.md.
        memFs.file('/ws/pkg/pubspec.yaml').writeAsStringSync('''
name: pkg
version: 1.0.0
publish_to: none
''');
        final skipped = await runner.run(_ctx(), out: CollectingRunnerOutput());
        expect(skipped.success, isTrue);
        expect(skipped.skipped, isTrue);

        // Publishable package with various valid headers.
        memFs.file('/ws/pkg/pubspec.yaml').writeAsStringSync('''
name: pkg
version: 1.0.0
''');
        for (final header in [
          '# 1.0.0',
          '## 1.0.0',
          '# v1.0.0',
          '## 1.0.0 Oct 3rd',
        ]) {
          memFs
              .file('/ws/pkg/CHANGELOG.md')
              .writeAsStringSync('$header\n- init\n');
          final res = await runner.run(_ctx(), out: CollectingRunnerOutput());
          expect(res.success, isTrue, reason: 'Failed for header: $header');
        }

        // Missing version in header -> fail.
        memFs
            .file('/ws/pkg/CHANGELOG.md')
            .writeAsStringSync('# 0.9.0\n- old\n');
        final failRes = await runner.run(_ctx(), out: CollectingRunnerOutput());
        expect(failRes.success, isFalse);
      });
    },
  );

  test(
    'LicenseRunner verifies LICENSE or skips when publish_to: none',
    () async {
      final memFs = MemoryFileSystem();
      memFs.directory('/ws/pkg').createSync(recursive: true);

      await withFileSystem(memFs, () async {
        final runner = Runner.create(
          const RunnerData(id: 'lic', runner: RunnerType.license),
          packageDir: '/ws/pkg',
        );

        memFs.file('/ws/pkg/pubspec.yaml').writeAsStringSync('''
name: pkg
publish_to: none
''');
        final skipped = await runner.run(_ctx(), out: CollectingRunnerOutput());
        expect(skipped.success, isTrue);
        expect(skipped.skipped, isTrue);

        memFs.file('/ws/pkg/pubspec.yaml').writeAsStringSync('name: pkg\n');
        final failRes = await runner.run(_ctx(), out: CollectingRunnerOutput());
        expect(failRes.success, isFalse);

        memFs.file('/ws/pkg/LICENSE').writeAsStringSync('MIT');
        final passRes = await runner.run(_ctx(), out: CollectingRunnerOutput());
        expect(passRes.success, isTrue);
      });
    },
  );

  test('PublishRunner runs dart pub publish --dry-run or skips when publish_to: none', () async {
    final memFs = MemoryFileSystem();
    memFs.directory('/ws/pkg').createSync(recursive: true);

    await withFileSystem(memFs, () async {
      final runner = Runner.create(
        const RunnerData(id: 'pub', runner: RunnerType.publish),
        packageDir: '/ws/pkg',
      );

      memFs.file('/ws/pkg/pubspec.yaml').writeAsStringSync('''
name: pkg
publish_to: none
''');
      final harness = FakeProcessHarness();
      final skipped = await runner.run(
        _ctx(startProcess: harness.start),
        out: CollectingRunnerOutput(),
      );
      expect(skipped.success, isTrue);
      expect(harness.invocations, isEmpty);

      memFs.file('/ws/pkg/pubspec.yaml').writeAsStringSync('name: pkg\n');
      harness.enqueue((_) => FakeProcess(exitCode: 0));
      final passRes = await runner.run(
        _ctx(startProcess: harness.start),
        out: CollectingRunnerOutput(),
      );
      expect(passRes.success, isTrue);
      expect(harness.invocations.single.executable, 'dart');
      expect(harness.invocations.single.arguments, [
        'pub',
        'publish',
        '--dry-run',
      ]);

      harness.enqueue((_) => FakeProcess(exitCode: 65));
      final failRes = await runner.run(
        _ctx(startProcess: harness.start),
        out: CollectingRunnerOutput(),
      );
      expect(failRes.success, isFalse);
    });
  });

  test('PubspecLockRunner passes on gitignore, publish_to: none, or no path deps, and fails on path deps', () async {
    final memFs = MemoryFileSystem();
    memFs.directory('/ws/pkg').createSync(recursive: true);

    await withFileSystem(memFs, () async {
      final runner = Runner.create(
        const RunnerData(id: 'lock', runner: RunnerType.pubspecLock),
        packageDir: '/ws/pkg',
      );

      // 1. publish_to: none -> pass.
      memFs.file('/ws/pkg/pubspec.yaml').writeAsStringSync('''
name: pkg
publish_to: none
''');
      final skipRes = await runner.run(_ctx(), out: CollectingRunnerOutput());
      expect(skipRes.success, isTrue);

      // 2. gitignored -> pass without reading pubspec.lock.
      memFs.file('/ws/pkg/pubspec.yaml').writeAsStringSync('name: pkg\n');
      memFs.file('/ws/pkg/pubspec.lock').writeAsStringSync('''
packages:
  local_pkg:
    dependency: "direct main"
    source: path
''');
      final gitIgnoredHarness = FakeProcessHarness()
        ..enqueue((_) => FakeProcess(exitCode: 0));
      final ignoredRes = await runner.run(
        _ctx(startProcess: gitIgnoredHarness.start),
        out: CollectingRunnerOutput(),
      );
      expect(ignoredRes.success, isTrue);
      expect(gitIgnoredHarness.invocations.single.arguments, [
        'check-ignore',
        '-q',
        'pubspec.lock',
      ]);

      // 3. Not gitignored + path dependency -> fail.
      final notIgnoredHarness = FakeProcessHarness()
        ..enqueue((_) => FakeProcess(exitCode: 1));
      final failRes = await runner.run(
        _ctx(startProcess: notIgnoredHarness.start),
        out: CollectingRunnerOutput(),
      );
      expect(failRes.success, isFalse);
      expect(failRes.summary, contains('local_pkg'));

      // 4. Not gitignored + hosted dependencies only -> pass.
      memFs.file('/ws/pkg/pubspec.lock').writeAsStringSync('''
packages:
  hosted_pkg:
    dependency: "direct main"
    source: hosted
''');
      notIgnoredHarness.enqueue((_) => FakeProcess(exitCode: 1));
      final passRes = await runner.run(
        _ctx(startProcess: notIgnoredHarness.start),
        out: CollectingRunnerOutput(),
      );
      expect(passRes.success, isTrue);
    });
  });
}
