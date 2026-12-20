import 'package:cli_update/cli_update.dart';
import 'package:io_ext/io_ext.dart';
import 'package:path/path.dart' as p;
import 'package:yaml_edit/yaml_edit.dart';
import 'package:yaon/yaon.dart';

import '../config/runner_data.dart';
import '../config/runner_options.dart';
import '../config/runner_type.dart';
import 'process_support.dart';
import 'pubspec_dependency_any_runner.dart';
import 'runner.dart';

/// Callback used to fetch published versions for a package.
typedef VersionFetcher = Future<List<String>> Function({
  String? baseUrl,
  required String packageName,
  String pubTokenName,
});

/// Replaces `any` dependency constraints in `pubspec.yaml` with concrete `^`
/// versions resolved from `pubspec.lock` (package or workspace) or pub.dev.
class PubspecDependencyAnyFixRunner({
  super.conflictsWith,
  super.enabled,
  super.exclude,
  super.hotkey,
  required super.id,
  super.include,
  required final PubspecDependencyAnyFixOptions options,
  super.values,
  final VersionFetcher? versionFetcher,
  required super.workingDirectory,
}) extends Runner {
  this
    : _versionFetcher = versionFetcher ?? _defaultVersionFetcher,
      super(RunnerType.pubspecDependencyAnyFix);

  factory PubspecDependencyAnyFixRunner.builder({
    required RunnerData data,
    required String workingDirectory,
  }) => PubspecDependencyAnyFixRunner(
    conflictsWith: data.conflictsWith,
    enabled: Runner.parseBool(data.enabled, defaultsTo: true),
    exclude: data.exclude,
    hotkey: data.hotkey,
    id: data.id,
    include: data.include,
    options: PubspecDependencyAnyFixOptions.fromJson(data.values),
    values: data.values,
    workingDirectory: workingDirectory,
  );

  final VersionFetcher _versionFetcher;

  static Future<List<String>> _defaultVersionFetcher({
    String? baseUrl,
    required String packageName,
    String pubTokenName = UpdateChecker.defaultPubTokenName,
  }) => UpdateChecker.fetchVersions(
    baseUrl: baseUrl,
    packageName: packageName,
    pubTokenName: pubTokenName,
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

    final matches = findAnyDependencies(root);
    if (matches.isEmpty) {
      out.addInfo('No "any" dependencies to fix in pubspec.yaml.');
      return const RunnerResult(
        exitCode: 0,
        success: true,
        summary: 'no any deps',
      );
    }

    final lockVersions = _loadLockVersions(ctx.workspaceRoot);
    final pubTokenName = _resolvePubTokenName(root);
    const versionTester = VersionTester();

    final fixed = <String>[];
    final unresolved = <String>[];

    for (final match in matches) {
      var resolvedVersion = lockVersions[match.name];
      var sourceLabel = 'pubspec.lock';

      if (resolvedVersion == null) {
        final versions = await _versionFetcher(
          baseUrl: match.hostedUrl,
          packageName: match.name,
          pubTokenName: pubTokenName,
        );
        resolvedVersion = versionTester.latestStableVersion(versions);
        sourceLabel = match.hostedUrl ?? UpdateChecker.defaultBaseUrl;
      }

      if (resolvedVersion == null || resolvedVersion.isEmpty) {
        out.addLine(
          'Could not resolve a version for "${match.name}" '
          '(${match.section}).',
          isError: true,
        );
        unresolved.add(match.name);
        continue;
      }

      final constraint = '^$resolvedVersion';
      if (match.isHostedMap) {
        editor.update([match.section, match.name, 'version'], constraint);
      } else {
        editor.update([match.section, match.name], constraint);
      }

      out.addInfo(
        'Updated "${match.name}" (${match.section}) to $constraint '
        '(from $sourceLabel).',
      );
      fixed.add('${match.name}=$constraint');
    }

    if (fixed.isNotEmpty) {
      pubspecFile.writeAsStringSync(editor.toString());
    }

    if (unresolved.isNotEmpty) {
      return RunnerResult(
        exitCode: 1,
        success: false,
        summary: 'unresolved: ${unresolved.join(', ')}',
      );
    }

    return RunnerResult(
      exitCode: 0,
      success: true,
      summary: 'fixed ${fixed.join(', ')}',
    );
  }

  Map<String, String> _loadLockVersions(String workspaceRoot) {
    final candidates = <String>[
      p.join(workingDirectory, 'pubspec.lock'),
      if (p.normalize(workspaceRoot) != p.normalize(workingDirectory))
        p.join(workspaceRoot, 'pubspec.lock'),
    ];

    for (final lockPath in candidates) {
      final lockFile = fs.file(lockPath);
      if (!lockFile.existsSync()) continue;

      final Object? parsed;
      try {
        parsed = yaon.tryParse(lockFile.readAsStringSync());
      } catch (_) {
        continue;
      }
      if (parsed is! Map) continue;

      final packages = parsed['packages'];
      if (packages is! Map) continue;

      final versions = <String, String>{};
      for (final entry in packages.entries) {
        final value = entry.value;
        if (value is Map) {
          final version = value['version']?.toString().trim();
          if (version != null && version.isNotEmpty) {
            versions[entry.key.toString()] = version;
          }
        }
      }
      if (versions.isNotEmpty) {
        return versions;
      }
    }

    return const {};
  }

  String _resolvePubTokenName(Map<dynamic, dynamic> pubspec) {
    if (options.pubTokenName != null &&
        options.pubTokenName!.trim().isNotEmpty) {
      return options.pubTokenName!.trim();
    }
    final cliUpdate = pubspec['cli_update'];
    if (cliUpdate is Map) {
      final tokenName = cliUpdate['pub_token_name']?.toString().trim();
      if (tokenName != null && tokenName.isNotEmpty) {
        return tokenName;
      }
    }
    return UpdateChecker.defaultPubTokenName;
  }
}
