# Changelog

## 2.0.0

- Complete rewrite and rebuild of the tool to be a generalized runner rather than only a build_runner.
- Added config-driven runner pipelines via `.run_builder.yaml` (auto-created with defaults if missing) and `--config` / `-c`.
- Added built-in runners: `BuildRunner` (`build`), `CleanBuildRunner` (`clean-build`), `FixRunner` (`fix`), `ShellRunner` (`shell`), `FormatRunner` (`format`), `LintRunner` (`lint`), `TestRunner` (`test`), `AnalysisOptionsRunner` (`analysis-options`), `ChangelogRunner` (`changelog`), `LicenseRunner` (`license`), `PublishRunner` (`publish`), `PubspecLockRunner` (`pubspec-lock`), and `FullPublishRunner` (`full-publish`).
- Added `yaon` YAML parsing, `JsonSerializable` models with `explicit_to_json` and JSON Schema generation, and startup schema validation via `json_schema`.
- Added `template_expressions` (`${...}`) evaluation per package with `JsonClass` post-processing.
- Added per-runner `working-directory`, `include`/`exclude` globs, `conflicts-with`, and `hotkey` bindings (string or `{key, description}`).
- Added `autorun` config option and `--autorun` / `--no-autorun` CLI flag; removed `--path`, `--theme`, `--package`, `--port`, `--max-width`, and the interactive package selector.
- Relaxed workspace requirement: standalone packages with Dart code, workspace roots, or both are now supported automatically.
- Updated console and web UIs for multi-package vertical views, per-run history retention (`history`), collapsible steps, and auto-expanding error logs.

## 1.0.0

- Initial release.
