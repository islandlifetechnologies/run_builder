import 'package:json_annotation/json_annotation.dart';

import '../config/runner_type.dart';

part 'run_history.g.dart';

/// Overall execution status of a package.
enum PackageStatus {
  idle('idle'),
  running('running'),
  success('success'),
  error('error'),
  fatal('fatal');

  const PackageStatus(this.label);

  final String label;
}

/// Execution status of a single runner step inside a [PackageRun].
enum StepStatus {
  pending('pending'),
  running('running'),
  success('success'),
  error('error'),
  fatal('fatal'),
  skipped('skipped');

  const StepStatus(this.label);

  final String label;
}

/// What triggered a [PackageRun].
enum RunTrigger {
  startup('startup'),
  @JsonValue('file-change')
  fileChange('file-change'),
  hotkey('hotkey'),
  refresh('refresh'),
  recovery('recovery');

  const RunTrigger(this.label);

  final String label;
}

/// Output stream classification for a [LogLine].
enum LogStream { stdout, stderr, info }

/// A single timestamped log line emitted by a runner.
@JsonSerializable(createJsonSchema: true, explicitToJson: true)
class const LogLine({
  required final LogStream stream,
  required final String text,
  required final DateTime time,
}) {
  factory LogLine.fromJson(Map<String, dynamic> json) =>
      _$LogLineFromJson(json);

  static const jsonSchema = _$LogLineJsonSchema;

  Map<String, dynamic> toJson() => _$LogLineToJson(this);
}

/// Execution state and logs of a single runner step within a [PackageRun].
@JsonSerializable(createJsonSchema: true, explicitToJson: true)
class const RunnerRun({
  final int? exitCode,
  final DateTime? finishedAt,
  final List<LogLine> lines = const [],
  required final String runnerId,
  required final RunnerType runnerType,
  final DateTime? startedAt,
  required final StepStatus status,
  final String summary = '',
}) {
  factory RunnerRun.fromJson(Map<String, dynamic> json) =>
      _$RunnerRunFromJson(json);

  static const jsonSchema = _$RunnerRunJsonSchema;

  RunnerRun copyWith({
    int? exitCode,
    DateTime? finishedAt,
    List<LogLine>? lines,
    DateTime? startedAt,
    StepStatus? status,
    String? summary,
  }) => RunnerRun(
    exitCode: exitCode ?? this.exitCode,
    finishedAt: finishedAt ?? this.finishedAt,
    lines: lines ?? this.lines,
    runnerId: runnerId,
    runnerType: runnerType,
    startedAt: startedAt ?? this.startedAt,
    status: status ?? this.status,
    summary: summary ?? this.summary,
  );

  Map<String, dynamic> toJson() => _$RunnerRunToJson(this);
}

/// A single sweep (run) of runners for a package.
@JsonSerializable(createJsonSchema: true, explicitToJson: true)
class const PackageRun({
  final String? failedStep,
  final DateTime? finishedAt,
  required final int id,
  required final DateTime startedAt,
  required final PackageStatus status,
  required final List<RunnerRun> steps,
  required final RunTrigger trigger,
}) {
  factory PackageRun.fromJson(Map<String, dynamic> json) =>
      _$PackageRunFromJson(json);

  static const jsonSchema = _$PackageRunJsonSchema;

  PackageRun copyWith({
    String? failedStep,
    DateTime? finishedAt,
    PackageStatus? status,
    List<RunnerRun>? steps,
  }) => PackageRun(
    failedStep: failedStep ?? this.failedStep,
    finishedAt: finishedAt ?? this.finishedAt,
    id: id,
    startedAt: startedAt,
    status: status ?? this.status,
    steps: steps ?? this.steps,
    trigger: trigger,
  );

  Map<String, dynamic> toJson() => _$PackageRunToJson(this);
}

/// UI / WebSocket snapshot of a package's current status and retained runs.
@JsonSerializable(createJsonSchema: true, explicitToJson: true)
class const PackageSnapshot({
  final int? currentRunId,
  final String? currentRunnerId,
  final int? elapsedMs,
  final bool inRecovery = false,
  required final String name,
  required final String path,
  required final String relativePath,
  required final List<PackageRun> runs,
  required final PackageStatus status,
}) {
  factory PackageSnapshot.fromJson(Map<String, dynamic> json) =>
      _$PackageSnapshotFromJson(json);

  static const jsonSchema = _$PackageSnapshotJsonSchema;

  Map<String, dynamic> toJson() => _$PackageSnapshotToJson(this);
}
