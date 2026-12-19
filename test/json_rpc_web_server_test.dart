import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:run_builder/src/config/hotkey_data.dart';
import 'package:run_builder/src/config/runner_data.dart';
import 'package:run_builder/src/config/runner_type.dart';
import 'package:run_builder/src/engine/package_run_manager.dart';
import 'package:run_builder/src/rpc/json_rpc.dart';
import 'package:run_builder/src/runners/runner.dart';
import 'package:run_builder/src/web/web_server.dart';
import 'package:run_builder/src/workspace/workspace_scanner.dart';
import 'package:test/test.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'runners/fake_process.dart';

void main() {
  test('serves Jaspr HTML, embedded JS, and JSON-RPC over WebSocket', () async {
    final harness = FakeProcessHarness();
    const pkg = WorkspacePackage(
      name: 'demo_pkg',
      path: '/ws/demo_pkg',
      relativePath: 'packages/demo_pkg',
      usesBuildRunner: true,
    );
    final manager = PackageRunManager(
      autorun: false,
      historyLimit: 5,
      packages: const [pkg],
      runnersByPackagePath: {
        pkg.path: [
          Runner.create(
            const RunnerData(
              hotkey: HotkeyData(key: 'c'),
              id: 'clean',
              runner: RunnerType.cleanBuild,
            ),
            packageDir: pkg.path,
          ),
        ],
      },
      startProcess: harness.start,
      workspaceRoot: '/ws',
    );
    final server = RunBuilderWebServer(
      isDark: true,
      manager: manager,
      workspaceRoot: '/ws',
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
      final resultMap = rpcResp.result! as Map<String, dynamic>;
      expect((resultMap['packages'] as List).length, 1);
      expect(resultMap['history'], 5);
      expect(resultMap['autorun'], isFalse);
      expect((resultMap['hotkeys'] as Map).containsKey('c'), isTrue);

      await sub.cancel();
      await ws.sink.close();
    } finally {
      client.close();
      await server.close();
      manager.dispose();
    }
  });
}
