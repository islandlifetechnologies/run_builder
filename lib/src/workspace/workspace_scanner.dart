import 'package:file/file.dart';
import 'package:io_ext/io_ext.dart';
import 'package:path/path.dart' as p;
import 'package:yaon/yaon.dart';

import '../config/package_config.dart';

/// Exception thrown when workspace or package discovery fails.
class const WorkspaceException(final String message) implements Exception {
  @override
  String toString() => message;
}

/// Metadata for a single Dart/Flutter package discovered in the workspace or
/// configured in `.run_builder.yaml`.
class const WorkspacePackage({
  final PackageConfig? config,
  final bool dependsOnFlutter = false,
  final bool isWorkspace = false,
  required final String name,
  required final String path,
  required final String relativePath,
  required final bool usesBuildRunner,
}) {
  /// Unique identifier for this entry (`'workspace'` for the workspace root
  /// entry, otherwise [path]).
  String get key => isWorkspace ? 'workspace' : path;
}

/// Result of resolving packages for a `run_builder` session.
class const WorkspaceInfo({
  required final List<WorkspacePackage> packages,
  required final String rootPath,
}) {}

/// Detects whether a directory contains Dart source code.
class const PackageDetector() {
  static const _codeDirs = ['lib', 'bin', 'test', 'tool', 'integration_test'];

  /// Returns `true` if [dirPath] contains at least one `.dart` file inside
  /// `lib`, `bin`, `test`, `tool`, or `integration_test`.
  bool hasCode(String dirPath) {
    for (final name in _codeDirs) {
      final sub = fs.directory(p.join(dirPath, name));
      if (!sub.existsSync()) continue;
      for (final entity in sub.listSync(followLinks: false, recursive: true)) {
        if (entity is File && entity.path.endsWith('.dart')) {
          return true;
        }
      }
    }
    return false;
  }
}

/// Discovers packages from `.run_builder.yaml` or `pubspec.yaml` using `yaon`.
class const WorkspaceScanner() {
  /// Resolves packages under [inputPath].
  ///
  /// When [configuredPackages] is provided (`packages:` in `.run_builder.yaml`),
  /// those exact paths are loaded. Otherwise, applies the R8 rules:
  /// - current folder if it contains code,
  /// - workspace packages if `pubspec.yaml` defines `workspace:`,
  /// - both if both apply.
  WorkspaceInfo resolve(
    String inputPath, {
    List<PackageConfig>? configuredPackages,
    PackageConfig? workspaceConfig,
  }) {
    final rootPath = p.normalize(p.absolute(inputPath));
    final rootDir = fs.directory(rootPath);
    if (!rootDir.existsSync()) {
      throw WorkspaceException('Path does not exist: $rootPath');
    }

    if (configuredPackages != null) {
      final seen = <String>{};
      final packages = <WorkspacePackage>[];
      for (final pkgCfg in configuredPackages) {
        final pkgDirPath = p.normalize(
          p.isAbsolute(pkgCfg.path)
              ? pkgCfg.path
              : p.join(rootPath, pkgCfg.path),
        );
        if (!seen.add(pkgDirPath)) continue;
        final pkg = _loadPackage(rootPath, pkgDirPath, config: pkgCfg);
        if (pkg == null) {
          throw WorkspaceException(
            'Configured package at "${pkgCfg.path}" ($pkgDirPath) is missing '
            'a valid pubspec.yaml.',
          );
        }
        packages.add(pkg);
      }
      if (workspaceConfig != null) {
        packages.insert(0, _createWorkspacePackage(rootPath, workspaceConfig));
      }
      if (packages.isEmpty) {
        throw WorkspaceException(
          'No valid packages configured in "$rootPath".',
        );
      }
      return WorkspaceInfo(packages: packages, rootPath: rootPath);
    }

    final pubspecFile = fs.file(p.join(rootPath, 'pubspec.yaml'));
    if (!pubspecFile.existsSync()) {
      if (workspaceConfig != null) {
        return WorkspaceInfo(
          packages: [_createWorkspacePackage(rootPath, workspaceConfig)],
          rootPath: rootPath,
        );
      }
      throw WorkspaceException('No pubspec.yaml found in "$rootPath".');
    }

    final Object? rootYaml;
    try {
      rootYaml = yaon.parse(pubspecFile.readAsStringSync());
    } catch (e) {
      throw WorkspaceException('Failed to parse pubspec.yaml: $e');
    }

    if (rootYaml is! Map) {
      throw WorkspaceException('Invalid pubspec.yaml in "$rootPath".');
    }

    final hasCode = const PackageDetector().hasCode(rootPath);
    final workspaceNode = rootYaml['workspace'];
    final hasWorkspace = workspaceNode is List && workspaceNode.isNotEmpty;

    if (!hasCode && !hasWorkspace && workspaceConfig == null) {
      throw WorkspaceException(
        'pubspec.yaml in "$rootPath" is neither a package with Dart code nor '
        'a workspace (missing non-empty "workspace" key).',
      );
    }

    final seenPaths = <String>{};
    final packages = <WorkspacePackage>[];

    if (hasCode) {
      final rootPkg = _loadPackage(rootPath, rootPath);
      if (rootPkg != null && seenPaths.add(rootPath)) {
        packages.add(rootPkg);
      }
    }

    if (hasWorkspace) {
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
    }

    if (workspaceConfig != null) {
      packages.insert(0, _createWorkspacePackage(rootPath, workspaceConfig));
    }

    if (packages.isEmpty) {
      throw WorkspaceException('No valid packages found in "$rootPath".');
    }

    return WorkspaceInfo(packages: packages, rootPath: rootPath);
  }

  /// Convenience alias for [resolve] without explicit config overrides.
  WorkspaceInfo scan(String inputPath) => resolve(inputPath);

  WorkspacePackage _createWorkspacePackage(
    String rootPath,
    PackageConfig workspaceConfig,
  ) {
    var hasBuildRunner = false;
    var dependsOnFlutter = false;
    final pubspecFile = fs.file(p.join(rootPath, 'pubspec.yaml'));
    if (pubspecFile.existsSync()) {
      try {
        final parsed = yaon.parse(pubspecFile.readAsStringSync());
        if (parsed is Map) {
          final deps = parsed['dependencies'];
          final devDeps = parsed['dev_dependencies'];
          hasBuildRunner =
              (deps is Map && deps.containsKey('build_runner')) ||
              (devDeps is Map && devDeps.containsKey('build_runner'));
          dependsOnFlutter =
              (deps is Map && deps.containsKey('flutter')) ||
              (devDeps is Map && devDeps.containsKey('flutter'));
        }
      } catch (_) {}
    }
    return WorkspacePackage(
      config: workspaceConfig,
      dependsOnFlutter: dependsOnFlutter,
      isWorkspace: true,
      name: 'workspace',
      path: rootPath,
      relativePath: '.',
      usesBuildRunner: hasBuildRunner,
    );
  }

  List<String> _expandWorkspaceEntry(String rootPath, String entry) {
    final normalizedEntry = p.normalize(entry);
    if (!normalizedEntry.contains('*')) {
      final candidate = p.normalize(p.join(rootPath, normalizedEntry));
      return fs.directory(candidate).existsSync() ? [candidate] : const [];
    }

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

  WorkspacePackage? _loadPackage(
    String rootPath,
    String pkgDirPath, {
    PackageConfig? config,
  }) {
    final pubspecFile = fs.file(p.join(pkgDirPath, 'pubspec.yaml'));
    if (!pubspecFile.existsSync()) return null;

    final Object? parsed;
    try {
      parsed = yaon.parse(pubspecFile.readAsStringSync());
    } catch (_) {
      return null;
    }
    if (parsed is! Map) return null;

    final name = parsed['name'];
    if (name is! String || name.isEmpty) return null;

    final deps = parsed['dependencies'];
    final devDeps = parsed['dev_dependencies'];
    final hasBuildRunner =
        (deps is Map && deps.containsKey('build_runner')) ||
        (devDeps is Map && devDeps.containsKey('build_runner'));
    final dependsOnFlutter =
        (deps is Map && deps.containsKey('flutter')) ||
        (devDeps is Map && devDeps.containsKey('flutter'));

    final rel = p.relative(pkgDirPath, from: rootPath);
    return WorkspacePackage(
      config: config,
      dependsOnFlutter: dependsOnFlutter,
      name: name,
      path: pkgDirPath,
      relativePath: rel == '.' ? '.' : rel,
      usesBuildRunner: hasBuildRunner,
    );
  }
}
