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

class const PackageRunnerSnapshot({
    required final int? elapsedMs,
    required final String lastOutput,
    required final DateTime? lastStatusChange,
    required final String name,
    required final String path,
    required final String relativePath,
    required final RunnerStatus status,
  }) {

  factory PackageRunnerSnapshot.fromJson(Map<String, dynamic> json) {
    final lastChangeStr = json['lastStatusChange'] as String?;
    return PackageRunnerSnapshot(
      elapsedMs: json['elapsedMs'] as int?,
      lastOutput: (json['lastOutput'] as String?) ?? '',
      lastStatusChange:
          lastChangeStr != null ? DateTime.tryParse(lastChangeStr) : null,
      name: json['name'] as String,
      path: json['path'] as String,
      relativePath: json['relativePath'] as String,
      status: RunnerStatus.fromJson(json['status'] as String),
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'path': path,
        'relativePath': relativePath,
        'status': status.label,
        'lastStatusChange': lastStatusChange?.toIso8601String(),
        'elapsedMs': elapsedMs,
        'lastOutput': lastOutput,
      };
}
