import '../runner/build_runner_state.dart';

class const WebSocketRpcClient({
    required void Function(bool connected) onConnectionChanged,
    required void Function(
      List<PackageRunnerSnapshot> packages,
      DateTime? lastStatusChange,
      bool softQuitting,
      String workspaceRoot,
    ) onStateUpdate,
  }) {
  void connect() {}
  void dispose() {}
  void sendClean() {}
  void sendRefresh() {}
}
