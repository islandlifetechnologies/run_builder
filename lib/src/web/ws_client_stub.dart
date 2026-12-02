import '../runner/build_runner_state.dart';

class WebSocketRpcClient {
  WebSocketRpcClient({
    required void Function(
      List<PackageRunnerSnapshot> packages,
      DateTime? lastStatusChange,
      bool softQuitting,
      String workspaceRoot,
    ) onStateUpdate,
    required void Function(bool connected) onConnectionChanged,
  });

  void connect() {}
  void sendRefresh() {}
  void sendClean() {}
  void dispose() {}
}
