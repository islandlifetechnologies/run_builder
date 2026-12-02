enum RunnerStatus {
  running('running'),
  complete('complete'),
  error('error');

  const RunnerStatus(this.label);

  final String label;

  static RunnerStatus fromJson(String value) {
    return switch (value) {
      'running' => RunnerStatus.running,
      'complete' => RunnerStatus.complete,
      'error' => RunnerStatus.error,
      _ => RunnerStatus.running,
    };
  }
}

class PackageRunnerSnapshot {
  const PackageRunnerSnapshot({
    required this.name,
    required this.path,
    required this.relativePath,
    required this.status,
    required this.lastStatusChange,
    required this.elapsedMs,
    required this.lastOutput,
  });

  final String name;
  final String path;
  final String relativePath;
  final RunnerStatus status;
  final DateTime? lastStatusChange;
  final int? elapsedMs;
  final String lastOutput;

  Map<String, dynamic> toJson() => {
        'name': name,
        'path': path,
        'relativePath': relativePath,
        'status': status.label,
        'lastStatusChange': lastStatusChange?.toIso8601String(),
        'elapsedMs': elapsedMs,
        'lastOutput': lastOutput,
      };

  factory PackageRunnerSnapshot.fromJson(Map<String, dynamic> json) {
    final lastChangeStr = json['lastStatusChange'] as String?;
    return PackageRunnerSnapshot(
      name: json['name'] as String,
      path: json['path'] as String,
      relativePath: json['relativePath'] as String,
      status: RunnerStatus.fromJson(json['status'] as String),
      lastStatusChange:
          lastChangeStr != null ? DateTime.tryParse(lastChangeStr) : null,
      elapsedMs: json['elapsedMs'] as int?,
      lastOutput: (json['lastOutput'] as String?) ?? '',
    );
  }
}
