import 'package:file/memory.dart';
import 'package:io_ext/io_ext.dart';
import 'package:run_builder/src/config/config_loader.dart';
import 'package:run_builder/src/config/run_builder_config.dart';
import 'package:run_builder/src/config/runner_data.dart';
import 'package:run_builder/src/config/runner_resolver.dart';
import 'package:run_builder/src/config/runner_type.dart';
import 'package:run_builder/src/config/template_processor.dart';
import 'package:test/test.dart';

void main() {
  late MemoryFileSystem memFs;

  setUp(() {
    memFs = MemoryFileSystem();
    memFs.directory('/ws').createSync(recursive: true);
    memFs.currentDirectory = '/ws';
  });

  test('expands {{package}} and {{vars.*}} per package', () {
    const processor = ConfigTemplateProcessor(workspaceRoot: '/ws');
    final vars = processor.evaluateVars({'greeting': 'hello'});

    const config = RunBuilderConfig(
      runners: [
        RunnerData(
          id: 'sh',
          runner: RunnerType.shell,
          values: {'command': r'${vars.greeting} ${package}'},
          workingDirectory: r'${package}/tool',
        ),
      ],
    );

    final pkgA = const RunnerResolver().resolveForPackage(
      config: config,
      evaluatedVars: vars,
      packageDir: '/ws/a',
      processor: processor,
    );
    final pkgB = const RunnerResolver().resolveForPackage(
      config: config,
      evaluatedVars: vars,
      packageDir: '/ws/b',
      processor: processor,
    );

    expect(pkgA.runners.single.workingDirectory, '/ws/a/tool');
    expect(pkgA.runners.single.values['command'], 'hello /ws/a');
    expect(pkgB.runners.single.workingDirectory, '/ws/b/tool');
    expect(pkgB.runners.single.values['command'], 'hello /ws/b');
  });

  test('post-processes bool and int template strings via JsonClass', () {
    withFileSystem(memFs, () {
      memFs.file('/ws/.run_builder.yaml').writeAsStringSync(r'''
vars:
  auto: "false"
  hist: "7"
autorun: "${vars.auto}"
history: "${vars.hist}"
runners:
  - lint:
      runner: lint
''');

      final loaded = const ConfigLoader().load();
      expect(loaded.config.autorun, isFalse);
      expect(loaded.config.history, 7);
    });
  });

  test('conversion failure names the field path', () {
    const processor = ConfigTemplateProcessor(workspaceRoot: '/ws');
    expect(
      () => processor.processValue(
        r'${vars.bad}',
        fieldPath: 'history',
        packageDir: '/ws',
        targetType: TemplateTargetType.intRequired,
        vars: const {'bad': 'not_an_int'},
      ),
      throwsA(
        isA<ConfigException>().having(
          (e) => e.message,
          'message',
          allOf(contains('history'), contains('not_an_int')),
        ),
      ),
    );
  });

  test('leaves plain strings untouched', () {
    const processor = ConfigTemplateProcessor(workspaceRoot: '/ws');
    final result = processor.processValue(
      'plain text',
      fieldPath: 'theme',
      packageDir: '/ws',
      targetType: TemplateTargetType.string,
      vars: const {},
    );
    expect(result, 'plain text');
  });

  test('provides platform context and evaluates enabled per platform', () {
    const config = RunBuilderConfig(
      runners: [
        RunnerData(
          enabled: r"${platform != 'windows'}",
          id: 'unix_only',
          runner: RunnerType.shell,
          values: {'command': r'echo ${platform}'},
        ),
      ],
    );

    final win = const RunnerResolver().resolveForPackage(
      config: config,
      evaluatedVars: const {},
      packageDir: '/ws/pkg',
      processor: const ConfigTemplateProcessor(
        platform: 'windows',
        workspaceRoot: '/ws',
      ),
    );
    expect(win.runners.single.enabled, isFalse);
    expect(win.runners.single.values['command'], 'echo windows');

    final mac = const RunnerResolver().resolveForPackage(
      config: config,
      evaluatedVars: const {},
      packageDir: '/ws/pkg',
      processor: const ConfigTemplateProcessor(
        platform: 'macos',
        workspaceRoot: '/ws',
      ),
    );
    expect(mac.runners.single.enabled, isTrue);
    expect(mac.runners.single.values['command'], 'echo macos');
  });
}
