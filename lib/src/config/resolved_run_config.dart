import '../engine/sweep_planner.dart';
import '../runners/runner.dart';
import '../workspace/workspace_scanner.dart';
import 'config_loader.dart';
import 'runner_resolver.dart';
import 'template_processor.dart';

/// Result of loading `.run_builder.yaml`, resolving workspace packages,
/// creating runners, and checking for static conflicts.
class const ResolvedRunConfig({
  required final LoadedConfig loaded,
  required final Map<String, List<Runner>> runnersByPackagePath,
  required final List<String> validationErrors,
  required final WorkspaceInfo workspace,
}) {}

/// Loads and resolves the configuration at [configPath] (or
/// `./.run_builder.yaml` when omitted).
///
/// Throws [ConfigException] or [WorkspaceException] if loading or workspace
/// resolution fails. Static runner conflicts and per-package resolution errors
/// are returned in [ResolvedRunConfig.validationErrors].
ResolvedRunConfig loadResolvedConfig({String? configPath}) {
  final loaded = const ConfigLoader().load(configPath: configPath);
  final workspace = const WorkspaceScanner().resolve(
    loaded.configDir,
    configuredPackages: loaded.config.packages,
    workspaceConfig: loaded.config.workspace,
  );

  final processor = ConfigTemplateProcessor(workspaceRoot: loaded.configDir);
  const resolver = RunnerResolver();
  const planner = SweepPlanner();
  final runnersByPackagePath = <String, List<Runner>>{};
  final validationErrors = <String>[];

  for (final pkg in workspace.packages) {
    try {
      final resolved = resolver.resolveForPackage(
        config: loaded.config,
        evaluatedVars: loaded.evaluatedVars,
        packageConfig: pkg.config,
        packageDir: pkg.path,
        processor: processor,
      );
      final runners = [
        for (final data in resolved.runners)
          Runner.create(data, packageDir: pkg.path),
      ];
      runnersByPackagePath[pkg.key] = runners;
      validationErrors.addAll(
        planner.findStaticConflicts(runners, packageName: pkg.name),
      );
    } on ConfigException catch (e) {
      validationErrors.add(e.message);
    }
  }

  return ResolvedRunConfig(
    loaded: loaded,
    runnersByPackagePath: runnersByPackagePath,
    validationErrors: validationErrors,
    workspace: workspace,
  );
}
