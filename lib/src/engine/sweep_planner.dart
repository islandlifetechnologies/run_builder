import '../runners/runner.dart';

/// Describes a pair of runners that conflict in the same sweep.
class const ConflictError({
  required final Runner first,
  required final Runner second,
}) {
  String get message =>
      'Runners "${first.id}" (${first.type.key}) and "${second.id}" '
      '(${second.type.key}) conflict and cannot run in the same sweep.';
}

/// Planned execution for a single sweep of a package's runners.
class const SweepPlan({
  final ConflictError? conflict,
  required final List<Runner> eligible,
  required final Set<String> skippedNoMatch,
}) {}

/// Plans which runners execute in a sweep and detects conflicts.
class const SweepPlanner() {
  /// Returns static conflict error messages for [runners] that are provably
  /// in the same sweep (both non-hotkey with no file filters, or sharing a
  /// hotkey).
  List<String> findStaticConflicts(
    List<Runner> runners, {
    required String packageName,
  }) {
    final errors = <String>[];
    final normal = [
      for (final r in runners)
        if (r.enabled && r.hotkey == null) r,
    ];
    for (var i = 0; i < normal.length; i++) {
      for (var j = i + 1; j < normal.length; j++) {
        final a = normal[i];
        final b = normal[j];
        if (!_conflicts(a, b)) continue;
        final canBeDisjoint =
            a.include != null ||
            b.include != null ||
            a.exclude.isNotEmpty ||
            b.exclude.isNotEmpty;
        if (!canBeDisjoint) {
          errors.add(
            'Package "$packageName": runners "${a.id}" (${a.type.key}) and '
            '"${b.id}" (${b.type.key}) conflict in the default sweep.',
          );
        }
      }
    }

    final byHotkey = <String, List<Runner>>{};
    for (final r in runners) {
      if (!r.enabled) continue;
      final key = r.hotkey?.key;
      if (key != null) {
        (byHotkey[key] ??= []).add(r);
      }
    }
    for (final entry in byHotkey.entries) {
      final group = entry.value;
      for (var i = 0; i < group.length; i++) {
        for (var j = i + 1; j < group.length; j++) {
          final a = group[i];
          final b = group[j];
          if (_conflicts(a, b)) {
            errors.add(
              'Package "$packageName" (hotkey "${entry.key}"): runners '
              '"${a.id}" (${a.type.key}) and "${b.id}" (${b.type.key}) '
              'conflict.',
            );
          }
        }
      }
    }
    return errors;
  }

  /// Plans a single sweep given [changedFiles] and [dirtyRunnerIds].
  SweepPlan plan({
    required Set<String> changedFiles,
    required Set<String> dirtyRunnerIds,
    required bool isHotkey,
    required List<Runner> runners,
  }) {
    final eligible = <Runner>[];
    final skippedNoMatch = <String>{};

    for (final runner in runners) {
      if (isHotkey ||
          changedFiles.isEmpty ||
          dirtyRunnerIds.contains(runner.id) ||
          changedFiles.any(runner.matchesChange)) {
        eligible.add(runner);
      } else {
        skippedNoMatch.add(runner.id);
      }
    }

    ConflictError? conflict;
    for (var i = 0; i < eligible.length && conflict == null; i++) {
      for (var j = i + 1; j < eligible.length; j++) {
        if (_conflicts(eligible[i], eligible[j])) {
          conflict = ConflictError(first: eligible[i], second: eligible[j]);
          break;
        }
      }
    }

    return SweepPlan(
      conflict: conflict,
      eligible: eligible,
      skippedNoMatch: skippedNoMatch,
    );
  }

  bool _conflicts(Runner a, Runner b) =>
      a.conflictsWith.contains(b.type) || b.conflictsWith.contains(a.type);
}
