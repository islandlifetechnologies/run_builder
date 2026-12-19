import 'dart:async';
import 'dart:io';

import 'package:build/build.dart';
import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

/// Builder factory for compiling `web/main.dart` into
/// `lib/src/web/assets/main.dart.js`.
Builder webJsBuilder(BuilderOptions options) => const WebJsBuilder();

/// Compiles `web/main.dart` with `dart compile js` so `embed` always picks up
/// the latest client bundle.
class const WebJsBuilder() implements Builder {
  static const _inputPath = 'web/main.dart';
  static const _outputPath = 'lib/src/web/assets/main.dart.js';

  @override
  Map<String, List<String>> get buildExtensions => const {
    _inputPath: [_outputPath],
  };

  @override
  Future<void> build(BuildStep buildStep) async {
    // Track web UI and shared model files so edits re-trigger compilation.
    await for (final asset in buildStep.findAssets(
      Glob('lib/src/web/*.dart'),
    )) {
      if (!asset.path.endsWith('.g.dart')) {
        await buildStep.canRead(asset);
      }
    }
    await buildStep.canRead(
      AssetId(buildStep.inputId.package, 'lib/src/engine/run_history.dart'),
    );

    final tempDir = await Directory.systemTemp.createTemp('run_builder_js_');
    try {
      final outJs = p.join(tempDir.path, 'main.dart.js');
      final result = await Process.run('dart', [
        'compile',
        'js',
        '-O2',
        '-o',
        outJs,
        _inputPath,
      ]);
      if (result.exitCode != 0) {
        throw StateError(
          'dart compile js failed (exit ${result.exitCode}):\n'
          '${result.stdout}\n${result.stderr}',
        );
      }

      final bytes = await File(outJs).readAsBytes();
      final outputId = AssetId(buildStep.inputId.package, _outputPath);
      await buildStep.writeAsBytes(outputId, bytes);
    } finally {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    }
  }
}
