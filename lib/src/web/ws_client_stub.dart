import '../engine/run_history.dart';

class const WebSocketRpcClient({
  required void Function(bool connected) onConnectionChanged,
  required void Function({
    required bool autorun,
    required int historyLimit,
    required Map<String, List<Map<String, dynamic>>> hotkeys,
    required DateTime? lastStatusChange,
    required List<PackageSnapshot> packages,
    required bool softQuitting,
    required String workspaceRoot,
  })
  onStateUpdate,
}) {
  void connect() {}
  void dispose() {}
  void sendHotkey(String key) {}
  void sendRefresh() {}
  void sendRerun(String packageName) {}
}
