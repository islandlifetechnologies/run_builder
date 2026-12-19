import 'package:run_builder/src/config/hotkey_data.dart';
import 'package:run_builder/src/config/runner_data.dart';
import 'package:run_builder/src/config/runner_resolver.dart';
import 'package:run_builder/src/config/runner_type.dart';
import 'package:test/test.dart';

void main() {
  test('parses single-key runner entry with string and map hotkeys', () {
    final build = RunnerData.fromEntryJson({
      'my_build': {
        'runner': 'build',
        'default': false,
        'working-directory': '{{package}}/sub',
        'include': ['lib/**'],
        'exclude': ['**/*.g.dart'],
        'conflicts-with': ['lint'],
        'hotkey': 'b',
        'values': {
          'args': ['--verbose'],
        },
      },
    });

    expect(build.id, 'my_build');
    expect(build.runner, RunnerType.build);
    expect(build.isDefault, isFalse);
    expect(build.workingDirectory, '{{package}}/sub');
    expect(build.include, ['lib/**']);
    expect(build.exclude, ['**/*.g.dart']);
    expect(build.conflictsWith, [RunnerType.lint]);
    expect(build.hotkey?.key, 'b');
    expect(build.hotkey?.description, isNull);

    final clean = RunnerData.fromEntryJson({
      'my_clean': {
        'runner': 'clean-build',
        'hotkey': {'key': 'c', 'description': 'Wipe & rebuild'},
      },
    });
    expect(clean.hotkey?.key, 'c');
    expect(clean.hotkey?.description, 'Wipe & rebuild');
  });

  test('defaultHotkeyDescription and defaultConflictsWith per type', () {
    expect(RunnerType.build.defaultHotkeyDescription, 'Build');
    expect(RunnerType.cleanBuild.defaultHotkeyDescription, 'Clean & Build');
    expect(RunnerType.fix.defaultHotkeyDescription, 'Fix');
    expect(RunnerType.format.defaultHotkeyDescription, 'Format');
    expect(RunnerType.lint.defaultHotkeyDescription, 'Lint');
    expect(RunnerType.shell.defaultHotkeyDescription, 'Run command');
    expect(RunnerType.test.defaultHotkeyDescription, 'Test');

    expect(RunnerType.build.defaultConflictsWith, [RunnerType.cleanBuild]);
    expect(RunnerType.cleanBuild.defaultConflictsWith, [RunnerType.build]);
    expect(RunnerType.lint.defaultConflictsWith, isEmpty);
  });

  test('rejects unknown runner key and duplicate runner ids', () {
    expect(
      () => RunnerData.fromEntryJson({
        'bad': {'runner': 'unknown_runner'},
      }),
      throwsA(anything),
    );

    final a = RunnerData(id: 'dup', runner: RunnerType.lint);
    final b = RunnerData(id: 'dup', runner: RunnerType.format);
    final errors = const RunnerResolver().validateTopLevelRunners([a, b]);
    expect(errors, hasLength(1));
    expect(errors.first, contains('Duplicate runner id "dup"'));
  });

  test('HotkeyDataConverter round-trips string and map forms', () {
    const conv = HotkeyDataConverter();
    expect(conv.toJson(const HotkeyData(key: 'c')), 'c');
    expect(conv.toJson(const HotkeyData(description: 'Clean', key: 'c')), {
      'description': 'Clean',
      'key': 'c',
    });
  });
}
