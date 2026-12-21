# run_builder

A config-driven CLI and web dashboard for running Dart/Flutter build, format, lint, test, clean, and custom shell pipelines across one or more packages with live file watching and hotkeys.

**Table of Contents**
<!-- markup:toc /-->
<!-- markup:output -->
- [Installation](#installation)
- [Quick Start](#quick-start)
- [CLI Options](#cli-options)
- [Configuration Reference .run_builder.yaml](#configuration-reference-run_builderyaml)
  - [Top-Level Keys](#top-level-keys)
  - [Package Resolution](#package-resolution)
  - [Runner Common Options](#runner-common-options)
  - [Templates template_expressions](#templates-template_expressions)
- [Built-in Runners](#built-in-runners)
  - [build](#build)
  - [clean-build](#clean-build)
  - [fix](#fix)
  - [shell](#shell)
  - [format](#format)
  - [lint](#lint)
  - [test](#test)
  - [analysis-options](#analysis-options)
  - [changelog](#changelog)
  - [license](#license)
  - [publish](#publish)
  - [pubspec-dependency-any](#pubspec-dependency-any)
  - [pubspec-dependency-any-fix](#pubspec-dependency-any-fix)
  - [pubspec-dependency-sort](#pubspec-dependency-sort)
  - [pubspec-lock](#pubspec-lock)
- [Hotkeys](#hotkeys)
- [File Watching](#file-watching)
- [Development](#development)
<!-- /markup:output -->

---

## Installation

```bash
dart pub global activate run_builder
```

Or run from source:

```bash
dart run bin/run_builder.dart
```

## Quick Start

Run `run_builder` inside a Dart/Flutter package or workspace:

```bash
run_builder
```

If `.run_builder.yaml` does not exist in the current directory, `run_builder` creates a default one with:

- Auto-detected packages (current package, workspace packages, or both)
- Default runners in order: `build`, `format`, `lint`, `test`, `license`, `changelog`, `pubspec_lock` (`pubspec-lock`), `clean` (`clean-build`, bound to hotkey `c`), and `fix` (`fix`, bound to hotkey `f`)

## CLI Options

| Flag                         | Description                                                           |
| ---------------------------- | --------------------------------------------------------------------- |
| `-h`, `--help`               | Show usage information and exit.                                      |
| `-v`, `--version`            | Show the version and exit.                                            |
| `-c`, `--config <path>`      | Path to an alternate config file (defaults to `./.run_builder.yaml`). |
| `--autorun` / `--no-autorun` | Override the config `autorun` setting.                                |
| `-e`, `--exit`               | Run all runners once and exit after completion.                       |

All other settings (`theme`, `port`, `max-width`, `history`, `packages`, `runners`) live in `.run_builder.yaml`.

## Configuration Reference (`.run_builder.yaml`)

### Top-Level Keys

| Key         | Type                    | Default | Description                                                                                                                    |
| ----------- | ----------------------- | ------- | ------------------------------------------------------------------------------------------------------------------------------ |
| `history`   | `int`                   | `5`     | Maximum number of runs retained per package.                                                                                   |
| `theme`     | `auto \| light \| dark` | `auto`  | Console and web UI theme.                                                                                                      |
| `port`      | `int`                   | `0`     | Web server port (`0` picks an available port).                                                                                 |
| `max-width` | `int`                   | `-1`    | Console dashboard max width (`-1` for unconstrained).                                                                          |
| `autorun`   | `bool`                  | `true`  | Run all packages at launch (`true`), or start idle until a file changes, hotkey is pressed, or Refresh is triggered (`false`). |
| `vars`      | `map`                   | `{}`    | Named variables reusable via `${vars.<name>}`.                                                                                 |
| `packages`  | `list`                  | _auto_  | Packages to manage (strings or maps). Omit to auto-detect from `pubspec.yaml`.                                                 |
| `runners`   | `list`                  | `[]`    | Ordered list of single-key runner definitions.                                                                                 |

### Package Resolution

When `packages` is omitted:

1. If the directory has Dart code (`lib`, `bin`, `test`, `tool`, or `integration_test` with `.dart` files) and no `workspace:` in `pubspec.yaml`, only `.` is used.
2. If `pubspec.yaml` defines `workspace:` and has no root code, all workspace packages are used.
3. If it has both root code and `workspace:`, `.` plus all workspace packages are used.

Each entry in `packages` can be a path string or a map:

```yaml
packages:
  - .
  - path: packages/core
    watch: ["lib/**", "test/**"]
    exclude: ["**/*.g.dart"]
    runners:
      - build
      - custom_lint:
          runner: lint
          values:
            fail-level: warning
```

- `runners`: Ordered list of runner id strings (referencing top-level `runners`, including `default: false` ones) or inline single-key runner maps. When omitted, all top-level runners with `default: true` execute in order.

### Runner Common Options

Each entry in `runners` is a single-key map `{ <id>: { ... } }`:

| Key                 | Type            | Default     | Description                                                                                                                                                |
| ------------------- | --------------- | ----------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `runner`            | `string`        | _required_  | Code identifier (`analysis-options`, `build`, `changelog`, `clean-build`, `fix`, `format`, `license`, `lint`, `publish`, `pubspec-dependency-any`, `pubspec-dependency-any-fix`, `pubspec-dependency-sort`, `pubspec-lock`, `shell`, `test`). |
| `default`           | `bool`          | `true`      | Whether this runner is enabled by default for packages without a custom `runners` list.                                                                    |
| `enabled`           | `bool`          | `true`      | Whether this runner is enabled (supports templates, e.g. `"${platform != 'windows'}"`).                                                                    |
| `exit-only`         | `bool`          | _per-type_  | Whether this runner only runs in `-e` / `--exit` mode (`true` by default for `changelog`, `license`, and `pubspec-lock`; `false` for all other runners).   |
| `working-directory` | `string`        | package dir | Working directory for execution and `include`/`exclude` globs (relative paths resolve against the package directory).                                      |
| `include`           | `list<string>`  | _all_       | Globs (relative to `working-directory`) that trigger this runner on file change.                                                                           |
| `exclude`           | `list<string>`  | `[]`        | Globs (relative to `working-directory`) excluded from triggering this runner.                                                                              |
| `conflicts-with`    | `list<string>`  | _per-type_  | Runner code identifiers (`runner:` keys) that cannot run in the same sweep. Replaces the type's default when set.                                          |
| `hotkey`            | `string \| map` | `null`      | Single-character key (`c`) or `{key: c, description: 'Clean & Build'}`.                                                                                    |
| `values`            | `map`           | `{}`        | Runner-specific options.                                                                                                                                   |

### Templates (`template_expressions`)

Strings in `working-directory`, `include`, `exclude`, `watch`, `hotkey`, `values`, and top-level scalar options support standard `template_expressions` (`${...}`):

- `${package}`: Absolute path to the current package directory.
- `${workspace}`: Absolute path to the config file's directory.
- `${platform}`: Current OS key (`linux`, `macos`, `windows`, or `unknown`).
- `${vars.<name>}`: Value from top-level `vars`.
- `${env.<VAR>}`: Environment variable.

For example, to disable a runner on Windows only:

```yaml
- unix_only:
    runner: shell
    enabled: "${platform != 'windows'}"
    values:
      command: echo "Running on ${platform}"
```

## Built-in Runners

### `build`

**Class**: [BuildRunner](lib/src/runners/build_runner.dart)

Runs `dart run build_runner build`.

- **Availability:** Skips with success if the package does not depend on `build_runner`.
- **Default hotkey description:** `Build`
- **Default `conflicts-with`:** `[clean-build]`
- **Options (`values`):**
  - `args` (`list<string>`, default `[]`): Extra arguments passed to `build_runner build`.

```yaml
- build:
    runner: build
    values:
      args: ["--verbose"]
```

### `clean-build`

**Class**: [CleanBuildRunner](lib/src/runners/clean_build_runner.dart)

Runs `dart run build_runner clean` followed by `dart run build_runner build`.

- **Availability:** Skips with success if the package does not depend on `build_runner`. Stops if `clean` fails.
- **Default hotkey description:** `Clean & Build`
- **Default `conflicts-with`:** `[build]`
- **Options (`values`):**
  - `args` (`list<string>`, default `[]`): Extra arguments passed to `build_runner build`.

```yaml
- clean:
    runner: clean-build
    hotkey: c
```

### `fix`

**Class**: [FixRunner](lib/src/runners/fix_runner.dart)

Runs `dart fix --apply`.

- **Availability:** Always available.
- **Default hotkey description:** `Fix` (default config binds hotkey `f`).
- **Options (`values`):**
  - `args` (`list<string>`, default `[]`): Extra arguments passed to `dart fix --apply`.

```yaml
- fix:
    runner: fix
    hotkey: f
```

### `shell`

**Class**: [ShellRunner](lib/src/runners/shell_runner.dart)

Runs an arbitrary CLI command.

- **Availability:** Always available.
- **Default hotkey description:** `Run: <command>`
- **Options (`values`):**
  - `command` (`string`, _required_): Command to run (executed via `/bin/sh -c` or `cmd /c` unless `args` is set).
  - `args` (`list<string>`, optional): When set, executes `command` directly with these arguments (no shell).
  - `env` (`map<string, string>`, default `{}`): Additional environment variables.
  - `include-parent-environment` (`bool`, default `true`): Whether to inherit the parent process environment (matches `Process.start`).
  - `run-in-shell` (`bool`, default `false`): Whether to pass `runInShell: true` to `Process.start`.

```yaml
- codegen:
    runner: shell
    working-directory: "${package}/tool"
    values:
      command: dart run tool/gen.dart
```

### `format`

**Class**: [FormatRunner](lib/src/runners/format_runner.dart)

Runs `dart format` on existing paths. When `error-if-changed` is `true`, passes `--set-exit-if-changed` and fails with exit code 1 if any file needs formatting.

- **Availability:** Skips with success if none of the configured paths exist.
- **Default hotkey description:** `Format`
- **Options (`values`):**
  - `error-if-changed` (`bool`, default `false`): Pass `--set-exit-if-changed` so formatting changes fail with exit code 1.
  - `paths` (`list<string>`, default `['bin', 'lib', 'test', 'integration_test', 'tool']`): Paths to check.
  - `exclude-paths` (`list<string>`, default `[]`): Paths removed from `paths`.
  - `args` (`list<string>`, default `[]`): Extra arguments passed to `dart format`.

### `lint`

**Class**: [LintRunner](lib/src/runners/lint_runner.dart)

Runs `dart analyze`.

- **Availability:** Always available.
- **Default hotkey description:** `Lint`
- **Options (`values`):**
  - `fail-level` (`info | warning | error | none`, default `info`): Minimum severity that fails the step (`--fatal-infos`, `--fatal-warnings`, `--no-fatal-warnings`, or ignore all).
  - `paths` (`list<string>`, optional): Specific paths to analyze.
  - `args` (`list<string>`, default `[]`): Extra arguments passed to `dart analyze`.

### `test`

**Class**: [TestRunner](lib/src/runners/test_runner.dart)

Runs `flutter test` if the package depends on `flutter`, otherwise `dart test`.

- **Availability:** Skips with success if no matching test directories exist.
- **Default hotkey description:** `Test`
- **Options (`values`):**
  - `paths` (`list<string>`, default `['test']` for Dart or `['test', 'integration_test']` for Flutter).
  - `exclude-paths` (`list<string>`, default `[]`): Paths removed from `paths`.
  - `flutter` (`bool | 'auto'`, default `'auto'`): Override Flutter vs Dart detection.
  - `args` (`list<string>`, default `[]`): Extra arguments passed to `test`.

### `analysis-options`

**Class**: [AnalysisOptionsRunner](lib/src/runners/analysis_options_runner.dart)

Verifies that `analysis_options.yaml` exists in the working directory.

- **Availability:** Always available.
- **Default hotkey description:** `Analysis Options`

### `changelog`

**Class**: [ChangelogRunner](lib/src/runners/changelog_runner.dart)

Verifies that the `pubspec.yaml` version appears in a Markdown header in `CHANGELOG.md` (e.g. `# 1.0.0`, `## 1.0.0`, `# v1.0.0`, `## 1.0.0 Oct 3rd`).

- **Availability:** Skips with success if `publish_to: none` in `pubspec.yaml`.
- **Default hotkey description:** `Changelog`
- **Default `exit-only`:** `true`

### `license`

**Class**: [LicenseRunner](lib/src/runners/license_runner.dart)

Verifies that a `LICENSE` file exists.

- **Availability:** Skips with success if `publish_to: none` in `pubspec.yaml`.
- **Default hotkey description:** `License`
- **Default `exit-only`:** `true`

### `publish`

**Class**: [PublishRunner](lib/src/runners/publish_runner.dart)

Runs `dart pub publish --dry-run`.

- **Availability:** Skips with success if `publish_to: none` in `pubspec.yaml`.
- **Default hotkey description:** `Publish`
- **Options (`values`):**
  - `args` (`list<string>`, default `[]`): Extra arguments passed to `dart pub publish --dry-run`.

### `pubspec-dependency-any`

**Class**: [PubspecDependencyAnyRunner](lib/src/runners/pubspec_dependency_any_runner.dart)

Fails if any dependency in `dependencies`, `dev_dependencies`, or `dependency_overrides` in `pubspec.yaml` evaluates its version to `any` (ignoring `path`, `git`, and `sdk` dependencies, while checking `hosted` maps and string/empty forms).

- **Availability:** Always available (fails if `pubspec.yaml` is missing or invalid).
- **Default hotkey description:** `Any Dependency`

### `pubspec-dependency-any-fix`

**Class**: [PubspecDependencyAnyFixRunner](lib/src/runners/pubspec_dependency_any_fix_runner.dart)

Replaces `any` dependency constraints in `pubspec.yaml` with concrete `^` versions resolved from `pubspec.lock` (package or workspace root) or pub.dev (or a custom `hosted` URL).

- **Availability:** Always available (fails if `pubspec.yaml` is missing, invalid, or a version cannot be resolved).
- **Default hotkey description:** `Fix Any Dependency`
- **Options (`values`):**
  - `pub-token-name` (`string`, optional): Environment variable name holding the pub auth token for private hosted repositories (falls back to `cli_update.pub_token_name` in `pubspec.yaml`).

### `pubspec-dependency-sort`

**Class**: [PubspecDependencySortRunner](lib/src/runners/pubspec_dependency_sort_runner.dart)

Sorts `dependencies`, `dev_dependencies`, and `dependency_overrides` alphabetically in `pubspec.yaml`, rewriting only sections that changed.

- **Availability:** Always available (fails if `pubspec.yaml` is missing or invalid).
- **Default hotkey description:** `Pubspec Dependency Sort`

### `pubspec-lock`

**Class**: [PubspecLockRunner](lib/src/runners/pubspec_lock_runner.dart)

Verifies that `pubspec.lock` is `.gitignored` (when `gitignore` is `true`) and that no dependency in `pubspec.lock` (package or workspace root) uses `source: path` (when `scan-source` is `true`).

- **Availability:** Skips with success if `publish_to: none` in `pubspec.yaml`.
- **Default hotkey description:** `Pubspec Lock`
- **Default `exit-only`:** `true`
- **Options (`values`):**
  - `gitignore` (`bool`, default `true`): Verify that `pubspec.lock` is `.gitignored` (via `git check-ignore -q pubspec.lock`).
  - `scan-source` (`bool`, default `true`): Scan `pubspec.lock` (package or workspace root) and fail if any dependency uses `source: path`.

## Hotkeys

- Runners with a `hotkey` are excluded from normal sweeps and run only when their key is pressed.
- Multiple runners across one or more packages can share the same key.
- If all hotkey runners for a package succeed, its normal runners automatically re-run.
- Built-in keys are `r` (Refresh), `q` (Soft Quit), and `Q` (Force Quit). A runner hotkey may override `q`, `Q`, or `r` (`Ctrl+C` always force-quits).

## File Watching

- Each package watches its directory independently; changes only re-run that package.
- Default `watch`: `**` (excluding `packages/**` if a `packages/` folder exists).
- `exclude` always takes priority over `watch`.
- Built-in ignores always apply: any file or directory starting with `.` (including `.git`, `.github`, `.dart_tool`), `build/`, and generated Dart suffixes (`.g.dart`, `.freezed.dart`, etc.).

## Development

```bash
# Run tests
dart test

# Regenerate json_serializable models, JSON schema, web client JS, and embedded assets
dart run build_runner build
```