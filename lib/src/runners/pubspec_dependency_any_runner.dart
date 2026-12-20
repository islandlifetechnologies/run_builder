import 'package:io_ext/io_ext.dart';
import 'package:path/path.dart' as p;
import 'package:yaon/yaon.dart';

import '../config/runner_data.dart';
import '../config/runner_options.dart';
import '../config/runner_type.dart';
import 'process_support.dart';
import 'runner.dart';

/// Represents a dependency entry in `pubspec.yaml` whose version evaluates to
/// `any`.
class const AnyDependencyEntry({
  final String? hostedUrl,
  required final bool isHostedMap,
  required final String name,
  required final String section,
}) {}

/// Scans `dependencies`, `dev_dependencies`, and `dependency_overrides` in
/// `pubspec.yaml` and returns all entries whose version evaluates to `any`.
///
/// Ignores `path`, `git`, and `sdk` dependencies, while checking `hosted` maps
/// and simple string/empty forms.
List<AnyDependencyEntry> findAnyDependencies(Map<dynamic, dynamic> pubspec) {
  const sections = ['dependencies', 'dev_dependencies', 'dependency_overrides'];
  final matches = <AnyDependencyEntry>[];

  for (final section in sections) {
    final sectionValue = pubspec[section];
    if (sectionValue is! Map) continue;

    for (final entry in sectionValue.entries) {
      final name = entry.key.toString();
      final value = entry.value;

      if (value == null) {
        matches.add(
          AnyDependencyEntry(isHostedMap: false, name: name, section: section),
        );
        continue;
      }

      if (value is String) {
        if (value.trim().toLowerCase() == 'any') {
          matches.add(
            AnyDependencyEntry(
              isHostedMap: false,
              name: name,
              section: section,
            ),
          );
        }
        continue;
      }

      if (value is Map) {
        if (value.containsKey('path') ||
            value.containsKey('git') ||
            value.containsKey('sdk')) {
          continue;
        }

        final version = value['version'];
        final isAny =
            version == null || version.toString().trim().toLowerCase() == 'any';
        if (!isAny) continue;

        matches.add(
          AnyDependencyEntry(
            hostedUrl: _extractHostedUrl(value['hosted']),
            isHostedMap: value.containsKey('hosted'),
            name: name,
            section: section,
          ),
        );
      }
    }
  }

  return matches;
}

String? _extractHostedUrl(Object? hosted) {
  if (hosted is String) {
    final trimmed = hosted.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
  if (hosted is Map) {
    final url = hosted['url']?.toString().trim();
    return (url == null || url.isEmpty) ? null : url;
  }
  return null;
}

/// Fails if any dependency in `pubspec.yaml` evaluates its version to `any`.
class PubspecDependencyAnyRunner({
  super.conflictsWith,
  super.enabled,
  super.exclude,
  super.hotkey,
  required super.id,
  super.include,
  required final PubspecDependencyAnyOptions options,
  super.values,
  required super.workingDirectory,
}) extends Runner {
  this : super(RunnerType.pubspecDependencyAny);

  factory PubspecDependencyAnyRunner.builder({
    required RunnerData data,
    required String workingDirectory,
  }) => PubspecDependencyAnyRunner(
    conflictsWith: data.conflictsWith,
    enabled: Runner.parseBool(data.enabled, defaultsTo: true),
    exclude: data.exclude,
    hotkey: data.hotkey,
    id: data.id,
    include: data.include,
    options: PubspecDependencyAnyOptions.fromJson(data.values),
    values: data.values,
    workingDirectory: workingDirectory,
  );

  @override
  void cancel() {}

  @override
  Future<RunnerResult> run(
    RunnerContext ctx, {
    required RunnerOutput out,
  }) async {
    final pubspecFile = fs.file(p.join(workingDirectory, 'pubspec.yaml'));
    if (!pubspecFile.existsSync()) {
      out.addLine('Missing pubspec.yaml in $workingDirectory', isError: true);
      return const RunnerResult(
        exitCode: 1,
        success: false,
        summary: 'missing pubspec.yaml',
      );
    }

    final Object? parsed;
    try {
      parsed = yaon.parse(pubspecFile.readAsStringSync());
    } catch (e) {
      out.addLine('Failed to parse pubspec.yaml: $e', isError: true);
      return const RunnerResult(
        exitCode: 1,
        success: false,
        summary: 'invalid pubspec.yaml',
      );
    }

    if (parsed is! Map) {
      out.addLine('Invalid pubspec.yaml: expected a YAML map.', isError: true);
      return const RunnerResult(
        exitCode: 1,
        success: false,
        summary: 'invalid pubspec.yaml',
      );
    }

    final matches = findAnyDependencies(parsed);
    if (matches.isEmpty) {
      out.addInfo('No "any" dependencies found in pubspec.yaml.');
      return const RunnerResult(
        exitCode: 0,
        success: true,
        summary: 'no any deps',
      );
    }

    for (final match in matches) {
      out.addLine(
        'Dependency "${match.name}" in ${match.section} has version "any".',
        isError: true,
      );
    }

    return RunnerResult(
      exitCode: 1,
      success: false,
      summary: 'any deps: ${matches.map((m) => m.name).join(', ')}',
    );
  }
}
