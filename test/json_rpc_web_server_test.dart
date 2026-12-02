import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:run_builder/src/rpc/json_rpc.dart';
import 'package:run_builder/src/runner/build_runner_manager.dart';
import 'package:run_builder/src/web/web_server.dart';
import 'package:run_builder/src/workspace/workspace_scanner.dart';
import 'package:test/test.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

void main() {
  test('serves Jaspr HTML, embedded JS, and JSON-RPC over WebSocket', () async {
    final manager = BuildRunnerManager(
      packages: [
        WorkspacePackage(
          name: 'demo_pkg',
          path: Directory.current.path,
          relativePath: 'packages/demo_pkg',
          usesBuildRunner: true,
        ),
      ],
    );
    final server = RunBuilderWebServer(
      isDark: true,
      manager: manager,
      workspaceRoot: Directory.current.path,
    );

    await server.start(preferredPort: 0);
    final baseUri = Uri.parse(server.url);
    final client = HttpClient();

    try {
      // Verify index HTML
      final req = await client.getUrl(baseUri);
      final resp = await req.close();
      expect(resp.statusCode, 200);
      final html = await resp.transform(utf8.decoder).join();
      expect(html, contains('run_builder'));
      expect(html, contains('demo_pkg'));
      expect(html, contains('/main.client.dart.js'));

      // Verify embedded JS
      final jsReq = await client.getUrl(
        baseUri.replace(path: '/main.client.dart.js'),
      );
      final jsResp = await jsReq.close();
      expect(jsResp.statusCode, 200);
      final jsBody = await jsResp.transform(utf8.decoder).join();
      expect(jsBody, isNotEmpty);

      // Verify WebSocket JSON-RPC
      final wsUri = Uri(
        host: baseUri.host,
        path: '/ws',
        port: baseUri.port,
        scheme: 'ws',
      );
      final ws = WebSocketChannel.connect(wsUri);
      final messages = <JsonRpcMessage>[];
      final gotInitial = Completer<void>();
      final gotRpcResponse = Completer<void>();

      final sub = ws.stream.listen((dynamic data) {
        if (data is! String) return;
        final msg = JsonRpcMessage.tryParse(data);
        if (msg == null) return;
        messages.add(msg);
        if (msg.method == 'state.update' && !gotInitial.isCompleted) {
          gotInitial.complete();
        }
        if (msg.isResponse && msg.id == 42 && !gotRpcResponse.isCompleted) {
          gotRpcResponse.complete();
        }
      });

      await gotInitial.future.timeout(const Duration(seconds: 5));
      ws.sink.add(JsonRpcMessage.request(id: 42, method: 'state.get'));
      await gotRpcResponse.future.timeout(const Duration(seconds: 5));

      final rpcResp = messages.firstWhere((m) => m.id == 42);
      expect(rpcResp.result, isA<Map<String, dynamic>>());
      final resultMap = rpcResp.result! as Map<String, dynamic>;
      expect((resultMap['packages'] as List).length, 1);

      await sub.cancel();
      await ws.sink.close();
    } finally {
      client.close();
      await server.close();
      manager.dispose();
    }
  });
}
