import 'package:json_annotation/json_annotation.dart';

import 'runner_data.dart';

/// Reference to a runner in a package's `runners` list: either a string id
/// referencing a top-level runner, or an inline single-key custom runner map.
sealed class const RunnerRef() {
  const factory RunnerRef.inline(RunnerData runner) = InlineRunnerRef;
  const factory RunnerRef.named(String id) = NamedRunnerRef;
}

/// A string reference to a runner defined in the top-level `runners:` list.
class const NamedRunnerRef(final String id) extends RunnerRef {
  @override
  String toString() => 'RunnerRef.named($id)';
}

/// An inline custom runner defined directly inside a package's `runners:` list.
class const InlineRunnerRef(final RunnerData runner) extends RunnerRef {
  @override
  String toString() => 'RunnerRef.inline(${runner.id})';
}

/// Converts a `String` or single-key `Map` entry into a [RunnerRef].
class const RunnerRefConverter() implements JsonConverter<RunnerRef, Object?> {
  @override
  RunnerRef fromJson(Object? json) {
    if (json is String) return RunnerRef.named(json);
    if (json is Map) return RunnerRef.inline(RunnerData.fromEntryJson(json));
    throw FormatException(
      'Invalid runner reference "$json". Expected a runner id string or a runner map.',
    );
  }

  @override
  Object? toJson(RunnerRef object) => switch (object) {
    NamedRunnerRef(:final id) => id,
    InlineRunnerRef(:final runner) => runner.toEntryJson(),
  };
}
