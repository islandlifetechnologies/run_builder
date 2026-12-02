import 'package:file/file.dart';
import 'package:io_ext/io_ext.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

class const WorkspaceException(final String message) implements Exception {
  @override
  String toString() => message;
}

class const WorkspacePackage({
    required final String name,
    required final String path,
    required final String relativePath,
    required final bool usesBuildRunner,
  }) {}

class const WorkspaceInfo({
    required final List<WorkspacePackage> packages,
    required final String rootPath,
  }) {}

class WorkspaceScanner() {
  static WorkspaceInfo scan(String inputPath) {
    final rootPath = p.normalize(p.absolute(inputPath));
    final rootDir = fs.directory(rootPath);
    if (!rootDir.existsSync()) {
      throw WorkspaceException('Path does not exist: $rootPath');
    }

    final pubspecFile = fs.file(p.join(rootPath, 'pubspec.yaml'));
    if (!pubspecFile.existsSync()) {
      throw WorkspaceException(
        'No pubspec.yaml found in "$rootPath".',
      );
    }

    final dynamic rootYaml;
    try {
      rootYaml = loadYaml(pubspecFile.readAsStringSync());
    } on YamlException catch (e) {
      throw WorkspaceException('Failed to parse pubspec.yaml: ${e.message}');
    }

    if (rootYaml is! YamlMap) {
      throw WorkspaceException('Invalid pubspec.yaml in "$rootPath".');
    }

    final workspaceNode = rootYaml['workspace'];
    if (workspaceNode is! YamlList || workspaceNode.isEmpty) {
      throw WorkspaceException(
        'pubspec.yaml in "$rootPath" is not a workspace resolution (missing non-empty "workspace" key).',
      );
    }

    final seenPaths = <String>{};
    final packages = <WorkspacePackage>[];

    for (final entry in workspaceNode) {
      if (entry is! String) continue;
      final resolvedDirs = _expandWorkspaceEntry(rootPath, entry);
      for (final pkgDirPath in resolvedDirs) {
        if (!seenPaths.add(pkgDirPath)) continue;
        final pkg = _loadPackage(rootPath, pkgDirPath);
        if (pkg != null) {
          packages.add(pkg);
        }
      }
    }

    if (packages.isEmpty) {
      throw WorkspaceException(
        'No valid packages found in workspace "$rootPath".',
      );
    }

    return WorkspaceInfo(packages: packages, rootPath: rootPath);
  }

  static List<String> _expandWorkspaceEntry(String rootPath, String entry) {
    final normalizedEntry = p.normalize(entry);
    if (!normalizedEntry.contains('*')) {
      final candidate = p.normalize(p.join(rootPath, normalizedEntry));
      return fs.directory(candidate).existsSync() ? [candidate] : const [];
    }

    // Support trailing /* or /** glob patterns in workspace entries.
    final parts = p.split(normalizedEntry);
    final starIndex = parts.indexWhere((part) => part.contains('*'));
    final baseParts = parts.sublist(0, starIndex);
    final baseDir = fs.directory(p.joinAll([rootPath, ...baseParts]));
    if (!baseDir.existsSync()) return const [];

    final recursive = parts.sublist(starIndex).contains('**');
    final results = <String>[];
    for (final entity in baseDir.listSync(recursive: recursive)) {
      if (entity is Directory) {
        final pubspec = fs.file(p.join(entity.path, 'pubspec.yaml'));
        if (pubspec.existsSync()) {
          results.add(p.normalize(entity.path));
        }
      }
    }
    results.sort();
    return results;
  }

  static WorkspacePackage? _loadPackage(String rootPath, String pkgDirPath) {
    final pubspecFile = fs.file(p.join(pkgDirPath, 'pubspec.yaml'));
    if (!pubspecFile.existsSync()) return null;

    final dynamic yaml;
    try {
      yaml = loadYaml(pubspecFile.readAsStringSync());
    } on YamlException {
      return null;
    }
    if (yaml is! YamlMap) return null;

    final name = yaml['name'];
    if (name is! String || name.isEmpty) return null;

    final deps = yaml['dependencies'];
    final devDeps = yaml['dev_dependencies'];
    final hasBuildRunner =
        (deps is YamlMap && deps.containsKey('build_runner')) ||
        (devDeps is YamlMap && devDeps.containsKey('build_runner'));

    return WorkspacePackage(
      name: name,
      path: pkgDirPath,
      relativePath: p.relative(pkgDirPath, from: rootPath),
      usesBuildRunner: hasBuildRunner,
    );
  }
}
