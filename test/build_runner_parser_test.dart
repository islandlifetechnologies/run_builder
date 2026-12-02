import 'package:run_builder/src/runner/build_runner_manager.dart';
import 'package:run_builder/src/runner/build_runner_state.dart';
import 'package:test/test.dart';

void main() {
  final parser = BuildRunnerOutputParser();
  group('BuildRunnerOutputParser', () {
    test('detects running lines', () {
      expect(parser.parseLine('[INFO] Starting Build'), RunnerStatus.running);
      expect(
        parser.parseLine('[INFO] Updating asset graph...'),
        RunnerStatus.running,
      );
      expect(parser.parseLine('Building...'), RunnerStatus.running);
    });

    test('detects complete lines', () {
      expect(
        parser.parseLine(
          '[INFO] Succeeded after 1.2s with 4 outputs (8 actions)',
        ),
        RunnerStatus.complete,
      );
      expect(
        parser.parseLine('Built with build_runner in 500ms; wrote 2 outputs.'),
        RunnerStatus.complete,
      );
    });

    test('detects error lines', () {
      expect(
        parser.parseLine('[SEVERE] Failed after 0.4s'),
        RunnerStatus.error,
      );
      expect(
        parser.parseLine('[SEVERE] Something went wrong'),
        RunnerStatus.error,
      );
      expect(parser.parseLine('Build failed.'), RunnerStatus.error);
    });
  });
}
