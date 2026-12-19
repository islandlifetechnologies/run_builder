import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:build/build.dart';
import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

/// Builder factory for compiling `web/main.dart` into
/// `lib/src/web/assets/main.dart.js` and `lib/src/web/assets/main_dart_js.dart`.
Builder webJsBuilder(BuilderOptions options) => const WebJsBuilder();

/// Compiles `web/main.dart` with `dart compile js` and emits both the raw JS
/// bundle and a Dart constant.
///
/// Stages `lib/` and `web/` assets from [BuildStep] into a temporary workspace
/// so `dart compile js` sees `.g.dart` files generated earlier in the same
/// `build_runner` invocation before `build_to: source` outputs are flushed.
class const WebJsBuilder() implements Builder {
  static const _inputPath = 'web/main.dart';
  static const _outputDartPath = 'lib/src/web/assets/main_dart_js.dart';
  static const _outputJsPath = 'lib/src/web/assets/main.dart.js';

  static Future<void> _stageAssets({
    required BuildStep buildStep,
    required Glob glob,
    required Directory tempDir,
  }) async {
    await for (final asset in buildStep.findAssets(glob)) {
      if (asset.path.startsWith('lib/src/web/assets/')) {
        continue;
      }
      final bytes = await buildStep.readAsBytes(asset);
      final target = File(p.join(tempDir.path, asset.path));
      await target.parent.create(recursive: true);
      await target.writeAsBytes(bytes);
    }
  }

  static Future<void> _stagePackageConfig(
    BuildStep buildStep,
    Directory tempDir,
  ) async {
    final pubspecFile = File('pubspec.yaml');
    if (pubspecFile.existsSync()) {
      await pubspecFile.copy(p.join(tempDir.path, 'pubspec.yaml'));
    }

    final pkgConfigFile = File('.dart_tool/package_config.json');
    final pkgConfig =
        jsonDecode(await pkgConfigFile.readAsString()) as Map<String, dynamic>;
    final baseUri = Directory.current.uri.resolve('.dart_tool/');
    final packages = pkgConfig['packages'] as List<dynamic>;
    final currentPkg = buildStep.inputId.package;

    for (final entry in packages) {
      final pkg = entry as Map<String, dynamic>;
      if (pkg['name'] == currentPkg) {
        pkg['rootUri'] = '../';
      } else {
        final rawUri = pkg['rootUri'] as String;
        final parsed = Uri.parse(rawUri);
        if (!parsed.hasScheme) {
          pkg['rootUri'] = baseUri.resolveUri(parsed).toString();
        }
      }
    }

    final outConfig = File(
      p.join(tempDir.path, '.dart_tool', 'package_config.json'),
    );
    await outConfig.parent.create(recursive: true);
    await outConfig.writeAsString(jsonEncode(pkgConfig));
  }

  static String _toDartRawStringLiteral(String value) {
    final escaped = value.replaceAll("'''", "''' \"'''\" r'''");
    if (escaped.endsWith("'")) {
      return "r'''${escaped.substring(0, escaped.length - 1)}''' \"'\"";
    }
    return "r'''$escaped'''";
  }

  @override
  Map<String, List<String>> get buildExtensions => const {
    _inputPath: [_outputJsPath, _outputDartPath],
  };

  @override
  Future<void> build(BuildStep buildStep) async {
    final tempDir = await Directory.systemTemp.createTemp('run_builder_js_');
    try {
      await _stageAssets(
        buildStep: buildStep,
        glob: Glob('lib/**/*.dart'),
        tempDir: tempDir,
      );
      await _stageAssets(
        buildStep: buildStep,
        glob: Glob('web/**'),
        tempDir: tempDir,
      );
      await _stagePackageConfig(buildStep, tempDir);

      final outJs = p.join(tempDir.path, 'main.dart.js');
      final result = await Process.run('dart', [
        'compile',
        'js',
        '-O2',
        '-o',
        outJs,
        _inputPath,
      ], workingDirectory: tempDir.path);
      if (result.exitCode != 0) {
        throw StateError(
          'dart compile js failed (exit ${result.exitCode}):\n'
          '${result.stdout}\n${result.stderr}',
        );
      }

      final jsText = await File(outJs).readAsString();
      final jsOutputId = AssetId(buildStep.inputId.package, _outputJsPath);
      await buildStep.writeAsString(jsOutputId, jsText);

      final dartOutputId = AssetId(buildStep.inputId.package, _outputDartPath);
      await buildStep.writeAsString(
        dartOutputId,
        '// GENERATED CODE - DO NOT MODIFY BY HAND\n'
        '// dart format off\n\n'
        'const mainDartJs = ${_toDartRawStringLiteral(jsText)};\n',
      );
    } finally {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    }
  }
}
