import 'dart:io';

import 'package:run_builder/src/config/hotkey_data.dart';
import 'package:run_builder/src/config/package_config.dart';
import 'package:run_builder/src/config/run_builder_config.dart';
import 'package:run_builder/src/config/runner_data.dart';
import 'package:run_builder/src/config/runner_ref.dart';
import 'package:run_builder/src/config/runner_type.dart';
import 'package:test/test.dart';

void main() {
  test('every @JsonSerializable model in lib/ enables explicitToJson and createJsonSchema', () {
    final libDir = Directory('lib');
    final dartFiles = libDir
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart') && !f.path.endsWith('.g.dart'));

    final annotationPattern = RegExp(r'@JsonSerializable\(([^)]*)\)');
    var checked = 0;

    for (final file in dartFiles) {
      final content = file.readAsStringSync();
      for (final match in annotationPattern.allMatches(content)) {
        checked++;
        final args = match.group(1) ?? '';
        expect(
          args,
          contains('explicitToJson: true'),
          reason: '${file.path} missing explicitToJson: true',
        );
        expect(
          args,
          contains('createJsonSchema: true'),
          reason: '${file.path} missing createJsonSchema: true',
        );
      }
    }

    expect(checked, greaterThanOrEqualTo(10));
  });

  test('nested config models round-trip through toJson/fromJson', () {
    const config = RunBuilderConfig(
      autorun: false,
      history: 3,
      maxWidth: 100,
      packages: [
        PackageConfig(path: '.'),
        PackageConfig(
          exclude: ['**/*.g.dart'],
          path: 'packages/a',
          runners: [
            RunnerRef.named('build'),
            RunnerRef.inline(
              RunnerData(
                conflictsWith: [RunnerType.cleanBuild],
                hotkey: HotkeyData(description: 'Run', key: 'x'),
                id: 'sh',
                runner: RunnerType.shell,
                values: {'command': 'echo hi'},
              ),
            ),
          ],
          watch: ['lib/**'],
        ),
      ],
      port: 8080,
      runners: [
        RunnerData(
          hotkey: HotkeyData(key: 'b'),
          id: 'build',
          runner: RunnerType.build,
        ),
      ],
      theme: ThemePreference.dark,
      vars: {'foo': 'bar'},
    );

    final json = config.toJson();
    final decoded = RunBuilderConfig.fromJson(json);

    expect(decoded.autorun, isFalse);
    expect(decoded.history, 3);
    expect(decoded.maxWidth, 100);
    expect(decoded.port, 8080);
    expect(decoded.theme, ThemePreference.dark);
    expect(decoded.packages, hasLength(2));
    expect(decoded.runners.single.hotkey?.key, 'b');
  });
}
