import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:run_builder/src/runners/process_support.dart';

class const RecordedInvocation({
  required final List<String> arguments,
  required final Map<String, String>? environment,
  required final String executable,
  required final bool includeParentEnvironment,
  required final bool runInShell,
  required final String? workingDirectory,
}) {}

class FakeProcess({
  int exitCode = 0,
  bool hang = false,
  List<String> stderrLines = const [],
  List<String> stdoutLines = const [],
}) implements Process {
  this {
    if (!hang) {
      Future.microtask(() {
        for (final line in stdoutLines) {
          _stdout.add(utf8.encode('$line\n'));
        }
        for (final line in stderrLines) {
          _stderr.add(utf8.encode('$line\n'));
        }
        _stdout.close();
        _stderr.close();
        if (!_exitCompleter.isCompleted) {
          _exitCompleter.complete(exitCode);
        }
      });
    }
  }

  var killed = false;
  final _exitCompleter = Completer<int>();
  final _stderr = StreamController<List<int>>();
  final _stdout = StreamController<List<int>>();

  @override
  Future<int> get exitCode => _exitCompleter.future;

  @override
  int get pid => 12345;

  @override
  Stream<List<int>> get stderr => _stderr.stream;

  @override
  IOSink get stdin => throw UnimplementedError();

  @override
  Stream<List<int>> get stdout => _stdout.stream;

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    killed = true;
    if (!_stdout.isClosed) _stdout.close();
    if (!_stderr.isClosed) _stderr.close();
    if (!_exitCompleter.isCompleted) {
      _exitCompleter.complete(-1);
    }
    return true;
  }
}

class CollectingRunnerOutput() implements RunnerOutput {
  final List<String> errors = [];
  final List<String> infos = [];
  final List<String> lines = [];

  @override
  void addInfo(String text) => infos.add(text);

  @override
  void addLine(String text, {bool isError = false}) {
    if (isError) {
      errors.add(text);
    } else {
      lines.add(text);
    }
  }
}

class FakeProcessHarness() {
  final List<RecordedInvocation> invocations = [];
  final List<FakeProcess Function(RecordedInvocation)> _handlers = [];

  void enqueue(FakeProcess Function(RecordedInvocation) handler) {
    _handlers.add(handler);
  }

  Future<Process> start(
    String executable,
    List<String> arguments, {
    Map<String, String>? environment,
    bool includeParentEnvironment = true,
    bool runInShell = false,
    String? workingDirectory,
  }) async {
    final inv = RecordedInvocation(
      arguments: arguments,
      environment: environment,
      executable: executable,
      includeParentEnvironment: includeParentEnvironment,
      runInShell: runInShell,
      workingDirectory: workingDirectory,
    );
    invocations.add(inv);
    if (_handlers.isNotEmpty) {
      return _handlers.removeAt(0)(inv);
    }
    return FakeProcess();
  }
}
