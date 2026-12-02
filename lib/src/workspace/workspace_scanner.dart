import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

class WorkspaceException implements Exception {
  WorkspaceException(this.message);

  final String message;

  @override
  String toString() => message;
}

class WorkspacePackage {
  WorkspacePackage({
    required this.name,
    required this.path,
    required this.relativePath,
    required this.usesBuildRunner,
  });

  final String name;
  final String path;
  final String relativePath;
  final bool usesBuildRunner;
}

class WorkspaceInfo {
  WorkspaceInfo({
    required this.rootPath,
    required this.packages,
  });

  final String rootPath;
  final List<WorkspacePackage> packages;
}

class WorkspaceScanner {
  static WorkspaceInfo scan(String inputPath) {
    final rootPath = p.normalize(p.absolute(inputPath));
    final rootDir = Directory(rootPath);
    if (!rootDir.existsSync()) {
      throw WorkspaceException('Path does not exist: $rootPath');
    }

    final pubspecFile = File(p.join(rootPath, 'pubspec.yaml'));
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

    return WorkspaceInfo(rootPath: rootPath, packages: packages);
  }

  static List<String> _expandWorkspaceEntry(String rootPath, String entry) {
    final normalizedEntry = p.normalize(entry);
    if (!normalizedEntry.contains('*')) {
      final candidate = p.normalize(p.join(rootPath, normalizedEntry));
      return Directory(candidate).existsSync() ? [candidate] : const [];
    }

    // Support trailing /* or /** glob patterns in workspace entries.
    final parts = p.split(normalizedEntry);
    final starIndex = parts.indexWhere((part) => part.contains('*'));
    final baseParts = parts.sublist(0, starIndex);
    final baseDir = Directory(p.joinAll([rootPath, ...baseParts]));
    if (!baseDir.existsSync()) return const [];

    final recursive = parts.sublist(starIndex).contains('**');
    final results = <String>[];
    for (final entity in baseDir.listSync(recursive: recursive)) {
      if (entity is Directory) {
        final pubspec = File(p.join(entity.path, 'pubspec.yaml'));
        if (pubspec.existsSync()) {
          results.add(p.normalize(entity.path));
        }
      }
    }
    results.sort();
    return results;
  }

  static WorkspacePackage? _loadPackage(String rootPath, String pkgDirPath) {
    final pubspecFile = File(p.join(pkgDirPath, 'pubspec.yaml'));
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
