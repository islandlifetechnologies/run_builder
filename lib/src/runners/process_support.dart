import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Signature for starting a child process (defaults to [Process.start]).
typedef ProcessStarter = Future<Process> Function(
  String executable,
  List<String> arguments, {
  Map<String, String>? environment,
  bool includeParentEnvironment,
  bool runInShell,
  String? workingDirectory,
});

/// Line-oriented sink for runner stdout, stderr, and status messages.
abstract interface class const RunnerOutput() {
  void addInfo(String text);
  void addLine(String text, {bool isError = false});
}

/// Default [ProcessStarter] delegating to [Process.start].
Future<Process> defaultProcessStarter(
  String executable,
  List<String> arguments, {
  Map<String, String>? environment,
  bool includeParentEnvironment = true,
  bool runInShell = false,
  String? workingDirectory,
}) {
  return Process.start(
    executable,
    arguments,
    environment: environment,
    includeParentEnvironment: includeParentEnvironment,
    runInShell: runInShell,
    workingDirectory: workingDirectory,
  );
}

/// Streams stdout/stderr of a single child process and supports cancellation.
class ProcessRunnerHelper() {
  var _cancelled = false;
  Process? _process;

  bool get isCancelled => _cancelled;

  /// Kills the active process (if any) with SIGTERM.
  void cancel() {
    _cancelled = true;
    _process?.kill();
    _process = null;
  }

  /// Resets the cancellation state before a new run.
  void reset() {
    _cancelled = false;
    _process = null;
  }

  /// Starts [executable] with [arguments], streams output to [out], and
  /// returns its exit code.
  Future<int> runProcess({
    required List<String> arguments,
    Map<String, String>? environment,
    required String executable,
    bool includeParentEnvironment = true,
    required RunnerOutput out,
    bool runInShell = false,
    required ProcessStarter startProcess,
    required String workingDirectory,
  }) async {
    _cancelled = false;
    final process = await startProcess(
      executable,
      arguments,
      environment: environment,
      includeParentEnvironment: includeParentEnvironment,
      runInShell: runInShell,
      workingDirectory: workingDirectory,
    );
    if (_cancelled) {
      process.kill();
      return -1;
    }
    _process = process;

    final stdoutDone = process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) => out.addLine(line))
        .asFuture<void>();
    final stderrDone = process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) => out.addLine(line, isError: true))
        .asFuture<void>();

    final results = await Future.wait<Object?>([
      process.exitCode,
      stdoutDone,
      stderrDone,
    ]);
    if (identical(_process, process)) {
      _process = null;
    }
    return results.first! as int;
  }
}
