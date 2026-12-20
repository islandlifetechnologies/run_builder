import 'package:io_ext/io_ext.dart';
import 'package:path/path.dart' as p;
import 'package:yaml_edit/yaml_edit.dart';

import '../config/runner_data.dart';
import '../config/runner_options.dart';
import '../config/runner_type.dart';
import 'process_support.dart';
import 'runner.dart';

/// Sorts `dependencies`, `dev_dependencies`, and `dependency_overrides`
/// alphabetically in `pubspec.yaml`, rewriting only sections that changed.
class PubspecDependencySortRunner({
  super.conflictsWith,
  super.enabled,
  super.exclude,
  super.hotkey,
  required super.id,
  super.include,
  required final PubspecDependencySortOptions options,
  super.values,
  required super.workingDirectory,
}) extends Runner {
  this : super(RunnerType.pubspecDependencySort);

  factory PubspecDependencySortRunner.builder({
    required RunnerData data,
    required String workingDirectory,
  }) => PubspecDependencySortRunner(
    conflictsWith: data.conflictsWith,
    enabled: Runner.parseBool(data.enabled, defaultsTo: true),
    exclude: data.exclude,
    hotkey: data.hotkey,
    id: data.id,
    include: data.include,
    options: PubspecDependencySortOptions.fromJson(data.values),
    values: data.values,
    workingDirectory: workingDirectory,
  );

  static const _sections = [
    'dependencies',
    'dev_dependencies',
    'dependency_overrides',
  ];

  static bool _isSorted(List<String> keys) {
    for (var i = 1; i < keys.length; i++) {
      if (keys[i - 1].compareTo(keys[i]) > 0) {
        return false;
      }
    }
    return true;
  }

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

    final originalContent = pubspecFile.readAsStringSync();
    final YamlEditor editor;
    final Object? root;
    try {
      editor = YamlEditor(originalContent);
      root = editor.parseAt(const []).value;
    } catch (e) {
      out.addLine('Failed to parse pubspec.yaml: $e', isError: true);
      return const RunnerResult(
        exitCode: 1,
        success: false,
        summary: 'invalid pubspec.yaml',
      );
    }

    if (root is! Map) {
      out.addLine('Invalid pubspec.yaml: expected a YAML map.', isError: true);
      return const RunnerResult(
        exitCode: 1,
        success: false,
        summary: 'invalid pubspec.yaml',
      );
    }

    final changedSections = <String>[];
    for (final section in _sections) {
      final sectionValue = root[section];
      if (sectionValue is! Map || sectionValue.length <= 1) {
        continue;
      }

      final keys = [for (final key in sectionValue.keys) key.toString()];
      if (_isSorted(keys)) {
        continue;
      }

      final sortedKeys = [...keys]..sort();
      final sortedMap = <String, dynamic>{
        for (final key in sortedKeys) key: sectionValue[key],
      };
      editor.update([section], sortedMap);
      changedSections.add(section);
    }

    if (changedSections.isEmpty) {
      out.addInfo('pubspec.yaml dependencies already sorted.');
      return const RunnerResult(
        exitCode: 0,
        success: true,
        summary: 'already sorted',
      );
    }

    pubspecFile.writeAsStringSync(editor.toString());
    final summary = 'sorted ${changedSections.join(', ')}';
    out.addInfo('Updated pubspec.yaml ($summary).');
    return RunnerResult(exitCode: 0, success: true, summary: summary);
  }
}
