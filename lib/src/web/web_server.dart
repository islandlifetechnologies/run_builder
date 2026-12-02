import 'dart:async';
import 'dart:io';

import 'package:jaspr/dom.dart' as j;
import 'package:jaspr/server.dart' as js;
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_web_socket/shelf_web_socket.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../rpc/json_rpc.dart';
import '../runner/build_runner_manager.dart';
import 'app.dart';
import 'embedded_assets.dart';
import 'styles.dart';

class RunBuilderWebServer({
  required final bool isDark,
  required final BuildRunnerManager manager,
  required final String workspaceRoot,
}) {
  final Set<WebSocketChannel> _clients = {};
  HttpServer? _server;
  StreamSubscription<void>? _stateSub;

  String get url {
    final server = _server;
    if (server == null) return 'not started';
    return 'http://localhost:${server.port}';
  }

  Future<void> close() async {
    await _stateSub?.cancel();
    for (final client in List<WebSocketChannel>.from(_clients)) {
      await client.sink.close();
    }
    _clients.clear();
    await _server?.close(force: true);
    _server = null;
  }

  Future<void> start({int preferredPort = 0}) async {
    js.Jaspr.initializeApp();

    final wsHandler = webSocketHandler((WebSocketChannel socket, String? _) {
      _clients.add(socket);
      socket.sink.add(_buildStateNotification());

      socket.stream.listen(
        (dynamic data) async {
          if (data is! String) return;
          final msg = JsonRpcMessage.tryParse(data);
          if (msg == null || msg.method == null) return;
          await _handleRpcMessage(socket, msg);
        },
        onDone: () => _clients.remove(socket),
        onError: (_) => _clients.remove(socket),
      );
    });

    final handler = const Pipeline().addHandler((Request request) async {
      final path = request.url.path;
      if (path == 'ws') {
        return wsHandler(request);
      }
      if (path == 'main.client.dart.js' || path == 'main.dart.js') {
        return Response.ok(
          mainDartJs,
          headers: {'content-type': 'application/javascript; charset=utf-8'},
        );
      }
      if (path == 'styles.css') {
        return Response.ok(
          appStylesCss,
          headers: {'content-type': 'text/css; charset=utf-8'},
        );
      }
      if (path.isEmpty || path == '/') {
        final rendered = await js.renderComponent(
          js.Document(
            body: RunBuilderApp(
              initialLastChange: manager.lastStatusChange,
              initialPackages: manager.snapshots,
              isDark: isDark,
              workspaceRoot: workspaceRoot,
            ),
            head: [
              j.link(href: '/styles.css', rel: 'stylesheet'),
              j.script(defer: true, src: '/main.client.dart.js'),
            ],
            title: 'run_builder',
          ),
        );
        return Response(
          rendered.statusCode,
          body: rendered.body,
          headers: rendered.headers,
        );
      }
      return Response.notFound('Not found');
    });

    try {
      _server = await shelf_io.serve(
        handler,
        InternetAddress.loopbackIPv4,
        preferredPort,
      );
    } on SocketException {
      _server = await shelf_io.serve(handler, InternetAddress.loopbackIPv4, 0);
    }

    _stateSub = manager.onStateChanged.listen((_) {
      _broadcastState();
    });
  }

  void _broadcastState() {
    if (_clients.isEmpty) return;
    final payload = _buildStateNotification();
    for (final client in List<WebSocketChannel>.from(_clients)) {
      try {
        client.sink.add(payload);
      } catch (_) {
        _clients.remove(client);
      }
    }
  }

  String _buildStateNotification() {
    return JsonRpcMessage.notification('state.update', _statePayload());
  }

  Future<void> _handleRpcMessage(
    WebSocketChannel socket,
    JsonRpcMessage msg,
  ) async {
    final id = msg.id;
    switch (msg.method) {
      case 'state.get':
        if (id != null) {
          socket.sink.add(JsonRpcMessage.response(id, _statePayload()));
        }
      case 'runner.refresh':
        if (id != null) {
          socket.sink.add(JsonRpcMessage.response(id, {'ok': true}));
        }
        unawaited(manager.refreshAll());
      case 'runner.clean':
        if (id != null) {
          socket.sink.add(JsonRpcMessage.response(id, {'ok': true}));
        }
        unawaited(manager.cleanAndRestartAll());
      default:
        if (id != null) {
          socket.sink.add(
            JsonRpcMessage.errorResponse(
              code: -32601,
              id: id,
              message: 'Method not found: ${msg.method}',
            ),
          );
        }
    }
  }

  Map<String, dynamic> _statePayload() {
    return {
      'workspaceRoot': workspaceRoot,
      'lastStatusChange': manager.lastStatusChange?.toIso8601String(),
      'softQuitting': manager.isSoftQuitting,
      'packages': manager.snapshots.map((s) => s.toJson()).toList(),
    };
  }
}
