import 'package:run_builder/src/config/package_config.dart';
import 'package:run_builder/src/config/run_builder_config.dart';
import 'package:run_builder/src/config/runner_data.dart';
import 'package:run_builder/src/config/runner_ref.dart';
import 'package:run_builder/src/config/runner_resolver.dart';
import 'package:run_builder/src/config/runner_type.dart';
import 'package:run_builder/src/config/template_processor.dart';
import 'package:test/test.dart';

void main() {
  const resolver = RunnerResolver();
  const processor = ConfigTemplateProcessor(workspaceRoot: '/ws');

  final config = RunBuilderConfig(
    runners: [
      const RunnerData(id: 'build', runner: RunnerType.build),
      const RunnerData(
        id: 'extra_lint',
        isDefault: false,
        runner: RunnerType.lint,
      ),
      const RunnerData(id: 'test', runner: RunnerType.test),
    ],
  );

  test('uses default: true runners in order when package runners omitted', () {
    final resolved = resolver.resolveForPackage(
      config: config,
      evaluatedVars: const {},
      packageDir: '/ws/pkg_a',
      processor: processor,
    );

    expect(resolved.runners.map((r) => r.id).toList(), ['build', 'test']);
  });

  test('resolves named (including default: false) and inline runners', () {
    final pkg = PackageConfig(
      path: 'pkg_a',
      runners: [
        const RunnerRef.named('extra_lint'),
        const RunnerRef.inline(
          RunnerData(
            id: 'custom_shell',
            runner: RunnerType.shell,
            values: {'command': r'echo ${package}'},
          ),
        ),
      ],
    );

    final resolved = resolver.resolveForPackage(
      config: config,
      evaluatedVars: const {},
      packageConfig: pkg,
      packageDir: '/ws/pkg_a',
      processor: processor,
    );

    expect(resolved.runners.map((r) => r.id).toList(), [
      'extra_lint',
      'custom_shell',
    ]);
    expect(resolved.runners[1].values['command'], 'echo /ws/pkg_a');
  });

  test('throws ConfigException when referencing unknown runner id', () {
    const pkg = PackageConfig(
      path: 'pkg_a',
      runners: [RunnerRef.named('does_not_exist')],
    );

    expect(
      () => resolver.resolveForPackage(
        config: config,
        evaluatedVars: const {},
        packageConfig: pkg,
        packageDir: '/ws/pkg_a',
        processor: processor,
      ),
      throwsA(isA<ConfigException>()),
    );
  });

  test('resolves on-error refs and strips nested on-error', () {
    final cfg = RunBuilderConfig(
      runners: [
        const RunnerData(
          id: 'fix',
          isDefault: false,
          onError: [RunnerRef.named('build')],
          runner: RunnerType.shell,
          values: {'command': r'echo fix ${package}'},
        ),
        const RunnerData(
          id: 'build',
          onError: [
            RunnerRef.named('fix'),
            RunnerRef.inline(
              RunnerData(
                id: 'inline_fix',
                onError: [RunnerRef.named('build')],
                runner: RunnerType.shell,
                values: {'command': 'echo inline'},
              ),
            ),
          ],
          runner: RunnerType.build,
        ),
      ],
    );

    final resolved = resolver.resolveForPackage(
      config: cfg,
      evaluatedVars: const {},
      packageDir: '/ws/pkg_a',
      processor: processor,
    );

    final build = resolved.runners.single;
    expect(build.onError, hasLength(2));
    final first = (build.onError![0] as InlineRunnerRef).runner;
    final second = (build.onError![1] as InlineRunnerRef).runner;
    expect(first.id, 'fix');
    expect(first.values['command'], 'echo fix /ws/pkg_a');
    expect(first.onError, isNull);
    expect(second.id, 'inline_fix');
    expect(second.onError, isNull);
  });

  test('throws ConfigException on unknown on-error runner id', () {
    final cfg = RunBuilderConfig(
      runners: [
        const RunnerData(
          id: 'build',
          onError: [RunnerRef.named('missing')],
          runner: RunnerType.build,
        ),
      ],
    );

    expect(
      () => resolver.resolveForPackage(
        config: cfg,
        evaluatedVars: const {},
        packageDir: '/ws/pkg_a',
        processor: processor,
      ),
      throwsA(isA<ConfigException>()),
    );
  });

  test('normalizes retry bool, int, negative, and template values', () {
    final cfg = RunBuilderConfig(
      runners: [
        const RunnerData(id: 'r_true', retry: true, runner: RunnerType.lint),
        const RunnerData(id: 'r_false', retry: false, runner: RunnerType.lint),
        const RunnerData(id: 'r_pos', retry: 3, runner: RunnerType.lint),
        const RunnerData(id: 'r_zero', retry: 0, runner: RunnerType.lint),
        const RunnerData(id: 'r_neg', retry: -5, runner: RunnerType.lint),
        const RunnerData(
          id: 'r_tpl_int',
          retry: r'${vars.count}',
          runner: RunnerType.lint,
        ),
        const RunnerData(
          id: 'r_tpl_bool',
          retry: r'${vars.flag}',
          runner: RunnerType.lint,
        ),
      ],
    );

    final resolved = resolver.resolveForPackage(
      config: cfg,
      evaluatedVars: const {'count': 4, 'flag': true},
      packageDir: '/ws/pkg_a',
      processor: processor,
    );

    expect(resolved.runners.map((r) => r.retry).toList(), [
      1,
      0,
      3,
      0,
      0,
      4,
      1,
    ]);
  });
}
