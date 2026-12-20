/// Default `.run_builder.yaml` written when no config file exists yet.
const defaultRunBuilderConfigYaml = '''
# run_builder configuration. See README for all options.
history: 5
theme: auto
autorun: true

# packages:           # omit to auto-detect (current folder and/or workspace packages)
#   - .

runners:
  - build:
      runner: build
      default: true
  - format:
      runner: format
      default: true
  - lint:
      runner: lint
      default: true
      on-error:
        - fix
        - pubspec_dependency_sort
  - test:
      runner: test
      default: true
  - any_dependency:
      runner: pubspec-dependency-any
      default: true
      on-error:
        - any_dependency_fix
  - license:
      runner: license
      default: true
      exit-only: true
  - changelog:
      runner: changelog
      default: true
      exit-only: true
  - pubspec_lock:
      runner: pubspec-lock
      default: true
      exit-only: true
  - publish:
      runner: publish
      default: true
      exit-only: true
      values:
        args:
          - --ignore-warnings
  - clean:
      runner: clean-build
      default: true
      hotkey: c
  - fix:
      runner: fix
      default: true
      hotkey: f
  - pubspec_dependency_sort:
      runner: pubspec-dependency-sort
      default: true
      hotkey: f
  - any_dependency_fix:
      runner: pubspec-dependency-any-fix
      default: true
      hotkey: f
''';
