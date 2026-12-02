import 'package:run_builder/src/runner/build_runner_manager.dart';
import 'package:run_builder/src/runner/build_runner_state.dart';
import 'package:test/test.dart';

void main() {
  group('BuildRunnerOutputParser', () {
    test('detects running lines', () {
      expect(
        BuildRunnerOutputParser.parseLine('[INFO] Starting Build'),
        RunnerStatus.running,
      );
      expect(
        BuildRunnerOutputParser.parseLine('[INFO] Updating asset graph...'),
        RunnerStatus.running,
      );
      expect(
        BuildRunnerOutputParser.parseLine('Building...'),
        RunnerStatus.running,
      );
    });

    test('detects complete lines', () {
      expect(
        BuildRunnerOutputParser.parseLine(
          '[INFO] Succeeded after 1.2s with 4 outputs (8 actions)',
        ),
        RunnerStatus.complete,
      );
      expect(
        BuildRunnerOutputParser.parseLine(
          'Built with build_runner in 500ms; wrote 2 outputs.',
        ),
        RunnerStatus.complete,
      );
    });

    test('detects error lines', () {
      expect(
        BuildRunnerOutputParser.parseLine('[SEVERE] Failed after 0.4s'),
        RunnerStatus.error,
      );
      expect(
        BuildRunnerOutputParser.parseLine('[SEVERE] Something went wrong'),
        RunnerStatus.error,
      );
      expect(
        BuildRunnerOutputParser.parseLine('Build failed.'),
        RunnerStatus.error,
      );
    });
  });
}
