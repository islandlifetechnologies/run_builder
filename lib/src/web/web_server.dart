import 'dart:async';
import 'dart:io';

import 'package:jaspr/dom.dart' as j;
import 'package:jaspr/server.dart' as js;
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_web_socket/shelf_web_socket.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../engine/package_run_manager.dart';
import '../engine/run_history.dart';
import '../rpc/json_rpc.dart';
import 'app.dart';
import 'embedded_assets.dart';
import 'styles.dart';

class RunBuilderWebServer({
  required final bool isDark,
  required final PackageRunManager manager,
  required final String workspaceRoot,
}) {
  static const _maxLinesPerStep = 2000;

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
              initialAutorun: manager.autorun,
              initialHistoryLimit: manager.historyLimit,
              initialHotkeys: _hotkeyPayload(),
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
      case 'runner.hotkey':
        final key = msg.params?['key'] as String?;
        if (key == null || key.length != 1) {
          if (id != null) {
            socket.sink.add(
              JsonRpcMessage.errorResponse(
                code: -32602,
                id: id,
                message: 'Missing or invalid "key" parameter.',
              ),
            );
          }
          return;
        }
        if (id != null) {
          socket.sink.add(JsonRpcMessage.response(id, {'ok': true}));
        }
        unawaited(manager.triggerHotkey(key));
      case 'runner.rerun':
        final pkg = msg.params?['package'] as String?;
        if (pkg == null || pkg.isEmpty) {
          if (id != null) {
            socket.sink.add(
              JsonRpcMessage.errorResponse(
                code: -32602,
                id: id,
                message: 'Missing "package" parameter.',
              ),
            );
          }
          return;
        }
        if (id != null) {
          socket.sink.add(JsonRpcMessage.response(id, {'ok': true}));
        }
        unawaited(manager.rerunPackage(pkg));
      case 'runner.clean':
        if (id != null) {
          socket.sink.add(JsonRpcMessage.response(id, {'ok': true}));
        }
        unawaited(manager.triggerHotkey('c'));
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

  Map<String, List<Map<String, dynamic>>> _hotkeyPayload() {
    return {
      for (final entry in manager.hotkeyBindings.entries)
        entry.key: [for (final b in entry.value) b.toJson()],
    };
  }

  Map<String, dynamic> _statePayload() {
    final truncatedPackages = [
      for (final pkg in manager.snapshots) _truncateSnapshot(pkg).toJson(),
    ];
    return {
      'autorun': manager.autorun,
      'history': manager.historyLimit,
      'hotkeys': _hotkeyPayload(),
      'lastStatusChange': manager.lastStatusChange?.toIso8601String(),
      'packages': truncatedPackages,
      'softQuitting': manager.isSoftQuitting,
      'workspaceRoot': workspaceRoot,
    };
  }

  PackageSnapshot _truncateSnapshot(PackageSnapshot pkg) {
    final runs = [
      for (final run in pkg.runs)
        run.copyWith(
          steps: [
            for (final step in run.steps)
              step.lines.length > _maxLinesPerStep
                  ? step.copyWith(
                      lines: step.lines.sublist(
                        step.lines.length - _maxLinesPerStep,
                      ),
                    )
                  : step,
          ],
        ),
    ];
    return PackageSnapshot(
      currentRunId: pkg.currentRunId,
      currentRunnerId: pkg.currentRunnerId,
      elapsedMs: pkg.elapsedMs,
      name: pkg.name,
      path: pkg.path,
      relativePath: pkg.relativePath,
      runs: runs,
      status: pkg.status,
    );
  }
}
