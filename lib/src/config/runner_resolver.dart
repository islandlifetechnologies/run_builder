import 'package:json_class/json_class.dart';
import 'package:path/path.dart' as p;

import 'hotkey_data.dart';
import 'package_config.dart';
import 'run_builder_config.dart';
import 'runner_data.dart';
import 'runner_options.dart';
import 'runner_ref.dart';
import 'runner_type.dart';
import 'template_processor.dart';

/// Resolved and template-expanded configuration for a single package.
class const ResolvedPackageConfig({
  required final List<String> exclude,
  required final String packageDir,
  required final List<RunnerData> runners,
  required final List<String>? watch,
}) {}

/// Resolves per-package runner lists and expands `{{ ... }}` templates.
class const RunnerResolver() {
  /// Resolves [packageConfig] (or defaults when `null`) against [config] for
  /// [packageDir], evaluating all template expressions in that package's
  /// context.
  ResolvedPackageConfig resolveForPackage({
    required RunBuilderConfig config,
    required Map<String, dynamic> evaluatedVars,
    PackageConfig? packageConfig,
    required String packageDir,
    required ConfigTemplateProcessor processor,
  }) {
    final normalizedPkgDir = p.normalize(p.absolute(packageDir));
    final byId = <String, RunnerData>{};
    for (final r in config.runners) {
      byId.putIfAbsent(r.id, () => r);
    }

    final rawRunners = <RunnerData>[];
    final refs = packageConfig?.runners;
    if (refs == null) {
      for (final r in config.runners) {
        if (r.isDefault) rawRunners.add(r);
      }
    } else {
      for (final ref in refs) {
        switch (ref) {
          case NamedRunnerRef(:final id):
            final found = byId[id];
            if (found == null) {
              throw ConfigException(
                'Package "${packageConfig?.path ?? normalizedPkgDir}" '
                'references unknown runner "$id".',
              );
            }
            rawRunners.add(found);
          case InlineRunnerRef(:final runner):
            rawRunners.add(runner);
        }
      }
    }

    final packageLabel = packageConfig?.path ?? normalizedPkgDir;
    final templatedRunners = <RunnerData>[
      for (final r in rawRunners)
        _templateRunner(
          r,
          byId: byId,
          packageDir: normalizedPkgDir,
          packageLabel: packageLabel,
          processor: processor,
          vars: evaluatedVars,
        ),
    ];

    final watch = packageConfig?.watch
        ?.map(
          (g) => processor.processValue(
            g,
            fieldPath: 'package.watch',
            packageDir: normalizedPkgDir,
            vars: evaluatedVars,
          ) as String,
        )
        .toList();

    final exclude = [
      for (final g in packageConfig?.exclude ?? const <String>[])
        processor.processValue(
          g,
          fieldPath: 'package.exclude',
          packageDir: normalizedPkgDir,
          vars: evaluatedVars,
        ) as String,
    ];

    return ResolvedPackageConfig(
      exclude: exclude,
      packageDir: normalizedPkgDir,
      runners: templatedRunners,
      watch: watch,
    );
  }

  /// Validates top-level runner definitions (e.g., duplicate ids).
  List<String> validateTopLevelRunners(List<RunnerData> runners) {
    final errors = <String>[];
    final seen = <String>{};
    for (final runner in runners) {
      if (!seen.add(runner.id)) {
        errors.add('Duplicate runner id "${runner.id}" in runners list.');
      }
      if (runner.hotkey != null && runner.hotkey!.key.length != 1) {
        errors.add(
          'Runner "${runner.id}" hotkey "${runner.hotkey!.key}" must be a '
          'single character.',
        );
      }
    }
    return errors;
  }

  int _resolveRetry(
    Object? raw, {
    required String fieldPath,
    required String packageDir,
    required ConfigTemplateProcessor processor,
    required Map<String, dynamic> vars,
  }) {
    if (raw == null) return 0;
    if (raw is bool) return raw ? 1 : 0;
    if (raw is int) return raw > 0 ? raw : 0;
    if (raw is num) {
      final n = raw.toInt();
      return n > 0 ? n : 0;
    }
    if (raw is String) {
      final expanded = (processor.processValue(
        raw,
        fieldPath: fieldPath,
        packageDir: packageDir,
        vars: vars,
      ) as String).trim();
      final asInt = int.tryParse(expanded);
      if (asInt != null) return asInt > 0 ? asInt : 0;
      try {
        return JsonClass.parseBool(expanded) ? 1 : 0;
      } catch (e) {
        throw ConfigException(
          'Invalid value at "$fieldPath": "$raw" expanded to "$expanded", '
          'expected bool or int: $e',
        );
      }
    }
    throw ConfigException(
      'Invalid value at "$fieldPath": expected bool or int, '
      'got ${raw.runtimeType}.',
    );
  }

  RunnerData _templateRunner(
    RunnerData runner, {
    required Map<String, RunnerData> byId,
    required String packageDir,
    required String packageLabel,
    required ConfigTemplateProcessor processor,
    bool resolveOnError = true,
    required Map<String, dynamic> vars,
  }) {
    final prefix = 'runners.${runner.id}';
    final enabled = processor.processValue(
      runner.enabled,
      fieldPath: '$prefix.enabled',
      packageDir: packageDir,
      targetType: TemplateTargetType.boolRequired,
      vars: vars,
    ) as bool;
    final workingDir = processor.processValue(
      runner.workingDirectory,
      fieldPath: '$prefix.working-directory',
      packageDir: packageDir,
      vars: vars,
    ) as String?;

    final include = runner.include
        ?.map(
          (g) => processor.processValue(
            g,
            fieldPath: '$prefix.include',
            packageDir: packageDir,
            vars: vars,
          ) as String,
        )
        .toList();

    final exclude = [
      for (final g in runner.exclude)
        processor.processValue(
          g,
          fieldPath: '$prefix.exclude',
          packageDir: packageDir,
          vars: vars,
        ) as String,
    ];

    HotkeyData? hotkey;
    if (runner.hotkey != null) {
      final key = processor.processValue(
        runner.hotkey!.key,
        fieldPath: '$prefix.hotkey.key',
        packageDir: packageDir,
        vars: vars,
      ) as String;
      if (key.length != 1) {
        throw ConfigException(
          'Runner "${runner.id}" hotkey "$key" must be a single character.',
        );
      }
      final desc = processor.processValue(
        runner.hotkey!.description,
        fieldPath: '$prefix.hotkey.description',
        packageDir: packageDir,
        vars: vars,
      ) as String?;
      hotkey = HotkeyData(description: desc, key: key);
    }

    final values =
        processor.processTree(
          runner.values,
          fieldPath: '$prefix.values',
          packageDir: packageDir,
          vars: vars,
        ) as Map<String, dynamic>? ??
        const <String, dynamic>{};

    _validateRunnerValues(id: runner.id, type: runner.runner, values: values);

    final retry = _resolveRetry(
      runner.retry,
      fieldPath: '$prefix.retry',
      packageDir: packageDir,
      processor: processor,
      vars: vars,
    );

    final List<RunnerRef>? resolvedOnError;
    if (!resolveOnError || runner.onError == null) {
      resolvedOnError = null;
    } else {
      resolvedOnError = [
        for (final ref in runner.onError!)
          switch (ref) {
            NamedRunnerRef(:final id) => () {
              final found = byId[id];
              if (found == null) {
                throw ConfigException(
                  'Package "$packageLabel" runner "${runner.id}" on-error '
                  'references unknown runner "$id".',
                );
              }
              return RunnerRef.inline(
                _templateRunner(
                  found,
                  byId: byId,
                  packageDir: packageDir,
                  packageLabel: packageLabel,
                  processor: processor,
                  resolveOnError: false,
                  vars: vars,
                ),
              );
            }(),
            InlineRunnerRef(runner: final inlineRunner) => RunnerRef.inline(
              _templateRunner(
                inlineRunner,
                byId: byId,
                packageDir: packageDir,
                packageLabel: packageLabel,
                processor: processor,
                resolveOnError: false,
                vars: vars,
              ),
            ),
          },
      ];
    }

    return RunnerData(
      conflictsWith: runner.conflictsWith,
      enabled: enabled,
      exclude: exclude,
      exitOnly: runner.exitOnly,
      hotkey: hotkey,
      id: runner.id,
      include: include,
      isDefault: runner.isDefault,
      onError: resolvedOnError,
      retry: retry,
      runner: runner.runner,
      values: values,
      workingDirectory: workingDir,
    );
  }

  void _validateRunnerValues({
    required String id,
    required RunnerType type,
    required Map<String, dynamic> values,
  }) {
    try {
      switch (type) {
        case RunnerType.analysisOptions:
          AnalysisOptionsOptions.fromJson(values);
        case RunnerType.build:
          BuildOptions.fromJson(values);
        case RunnerType.changelog:
          ChangelogOptions.fromJson(values);
        case RunnerType.cleanBuild:
          CleanBuildOptions.fromJson(values);
        case RunnerType.fix:
          FixOptions.fromJson(values);
        case RunnerType.license:
          LicenseOptions.fromJson(values);
        case RunnerType.publish:
          PublishOptions.fromJson(values);
        case RunnerType.pubspecDependencyAny:
          PubspecDependencyAnyOptions.fromJson(values);
        case RunnerType.pubspecDependencyAnyFix:
          PubspecDependencyAnyFixOptions.fromJson(values);
        case RunnerType.pubspecDependencySort:
          PubspecDependencySortOptions.fromJson(values);
        case RunnerType.pubspecLock:
          PubspecLockOptions.fromJson(values);
        case RunnerType.shell:
          ShellOptions.fromJson(values);
        case RunnerType.format:
          FormatOptions.fromJson(values);
        case RunnerType.lint:
          LintOptions.fromJson(values);
        case RunnerType.test:
          TestOptions.fromJson(values);
      }
    } catch (e) {
      throw ConfigException(
        'Invalid values for runner "$id" (${type.key}): $e',
      );
    }
  }
}
