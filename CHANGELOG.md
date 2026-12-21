# Changelog

## 2.1.1

- Update the `format` to make it configurable whether it fails on file formatted or not.
- A retry no longer enters recovery mode, only an on-error will.

## 2.1.0

- Check for updates on startup and notifies user if an update exists.
- Added `pubspec_dependency_sort` runner to sort pubspec dependencies and set it as a default fix for the `lint` runner.
- Updated to support a new `exit-only` flag for all runners. These runners will only execute if `run_builder` is started with the `--exit` flag to enable `run_builder` to perform one off validation in things like GitHub Action and pre-commit pipelines that you don't want to run on every file change.
- Updated so when running with the `--exit` flag the output shows all the output from each step rather than just an end of run summary.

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
