import 'dart:async';

import 'package:web_socket_channel/web_socket_channel.dart';

import '../rpc/json_rpc.dart';
import '../runner/build_runner_state.dart';

class WebSocketRpcClient({
  required final void Function(bool connected) onConnectionChanged,
  required final void Function(
    List<PackageRunnerSnapshot> packages,
    DateTime? lastStatusChange,
    bool softQuitting,
    String workspaceRoot,
  )
  onStateUpdate,
}) {
  WebSocketChannel? _channel;
  var _disposed = false;
  var _nextId = 1;
  Timer? _reconnectTimer;
  StreamSubscription<dynamic>? _sub;

  void connect() {
    if (_disposed) return;
    final base = Uri.base;
    final wsScheme = base.scheme == 'https' ? 'wss' : 'ws';
    final wsUri = Uri(
      host: base.host,
      path: '/ws',
      port: base.port,
      scheme: wsScheme,
    );

    try {
      final channel = WebSocketChannel.connect(wsUri);
      _channel = channel;
      onConnectionChanged(true);

      _sub = channel.stream.listen(
        (dynamic data) {
          if (data is! String) return;
          final msg = JsonRpcMessage.tryParse(data);
          if (msg == null) return;

          if (msg.method == 'state.update' && msg.params != null) {
            _applyStatePayload(msg.params!);
          } else if (msg.isResponse && msg.result is Map<String, dynamic>) {
            final result = msg.result! as Map<String, dynamic>;
            if (result.containsKey('packages')) {
              _applyStatePayload(result);
            }
          }
        },
        onDone: _scheduleReconnect,
        onError: (_) => _scheduleReconnect(),
      );

      channel.sink.add(
        JsonRpcMessage.request(id: _nextId++, method: 'state.get'),
      );
    } catch (_) {
      _scheduleReconnect();
    }
  }

  void dispose() {
    _disposed = true;
    _reconnectTimer?.cancel();
    _sub?.cancel();
    _channel?.sink.close();
  }

  void sendClean() {
    _channel?.sink.add(
      JsonRpcMessage.request(id: _nextId++, method: 'runner.clean'),
    );
  }

  void sendRefresh() {
    _channel?.sink.add(
      JsonRpcMessage.request(id: _nextId++, method: 'runner.refresh'),
    );
  }

  void _applyStatePayload(Map<String, dynamic> payload) {
    final rawPackages = payload['packages'] as List<dynamic>? ?? const [];
    final packages = rawPackages
        .whereType<Map<String, dynamic>>()
        .map(PackageRunnerSnapshot.fromJson)
        .toList();
    final lastChangeStr = payload['lastStatusChange'] as String?;
    final lastChange = lastChangeStr != null
        ? DateTime.tryParse(lastChangeStr)
        : null;
    final softQuitting = payload['softQuitting'] as bool? ?? false;
    final workspaceRoot = payload['workspaceRoot'] as String? ?? '';
    onStateUpdate(packages, lastChange, softQuitting, workspaceRoot);
  }

  void _scheduleReconnect() {
    if (_disposed) return;
    _sub?.cancel();
    _sub = null;
    _channel = null;
    onConnectionChanged(false);
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 2), connect);
  }
}
