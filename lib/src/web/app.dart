import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

import '../runner/build_runner_state.dart';
import 'ws_client_stub.dart'
    if (dart.library.js_interop) 'ws_client_web.dart'
    if (dart.library.html) 'ws_client_web.dart';

class const RunBuilderApp({
  required final DateTime? initialLastChange,
  required final List<PackageRunnerSnapshot> initialPackages,
  final bool isDark = true,
  super.key,
  required final String workspaceRoot,
}) extends StatefulComponent {
  @override
  State<RunBuilderApp> createState() => _RunBuilderAppState();
}

class _RunBuilderAppState() extends State<RunBuilderApp> {
  var _connected = false;
  DateTime? _lastChange;
  late List<PackageRunnerSnapshot> _packages;
  WebSocketRpcClient? _rpcClient;
  String? _selectedPackage;
  var _softQuitting = false;
  late String _workspaceRoot;

  static String _formatRoundedTenths(int elapsedMs) {
    final roundedTenths = (elapsedMs + 50) ~/ 100;
    final seconds = roundedTenths / 10.0;
    return '${seconds.toStringAsFixed(1)}s';
  }

  static String _formatTime(DateTime? dt) {
    if (dt == null) return '--:--:--';
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  @override
  Component build(BuildContext context) {
    final selectedPkg = _selectedPackage == null
        ? null
        : _packages.where((pkg) => pkg.name == _selectedPackage).firstOrNull;

    return div(
      classes: 'app-shell ${component.isDark ? 'theme-dark' : 'theme-light'}',
      [_buildSidebar(), _buildContentPane(selectedPkg)],
    );
  }

  @override
  void dispose() {
    _rpcClient?.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _packages = component.initialPackages;
    _lastChange = component.initialLastChange;
    _workspaceRoot = component.workspaceRoot;

    _rpcClient = WebSocketRpcClient(
      onConnectionChanged: (connected) {
        setState(() {
          _connected = connected;
        });
      },
      onStateUpdate: (packages, lastChange, softQuitting, workspaceRoot) {
        setState(() {
          _packages = packages;
          _lastChange = lastChange;
          _softQuitting = softQuitting;
          if (workspaceRoot.isNotEmpty) {
            _workspaceRoot = workspaceRoot;
          }
        });
      },
    )..connect();
  }

  Component _buildContentPane(PackageRunnerSnapshot? selectedPkg) {
    return main_(classes: 'content-pane', [
      header(classes: 'content-header', [
        div([
          h2([
            Component.text(
              selectedPkg == null ? 'Workspace Summary' : selectedPkg.name,
            ),
          ]),
          div(classes: 'subtitle', [Component.text(_workspaceRoot)]),
        ]),
        div(classes: 'header-meta', [
          if (_softQuitting)
            span(classes: 'soft-quit-banner', [
              Component.text('Soft quitting...'),
            ]),
          span(classes: 'last-change', [
            Component.text('Last change: ${_formatTime(_lastChange)}'),
          ]),
        ]),
      ]),
      if (selectedPkg == null)
        _buildSummaryView()
      else
        _buildPackageDetailView(selectedPkg),
    ]);
  }

  Component _buildPackageDetailView(PackageRunnerSnapshot pkg) {
    return div(classes: 'detail-view', [
      div(classes: 'detail-meta-bar', [
        span(classes: 'status-pill status-${pkg.status.label}', [
          Component.text(pkg.status.label),
        ]),
        if (pkg.status == RunnerStatus.running && pkg.elapsedMs != null)
          span(classes: 'timer', [
            Component.text(_formatRoundedTenths(pkg.elapsedMs!)),
          ]),
        span(classes: 'timestamp', [
          Component.text('Updated: ${_formatTime(pkg.lastStatusChange)}'),
        ]),
        span(classes: 'pkg-path', [Component.text(pkg.relativePath)]),
      ]),
      div(classes: 'output-card', [
        div(classes: 'output-card-header', [
          Component.text('Most Recent Output (complete / error)'),
        ]),
        pre(classes: 'output-pre', [
          Component.text(
            pkg.lastOutput.isEmpty
                ? 'Waiting for first build to complete...'
                : pkg.lastOutput,
          ),
        ]),
      ]),
    ]);
  }

  Component _buildSidebar() {
    return aside(classes: 'sidebar', [
      div(classes: 'sidebar-header', [
        h1([Component.text('run_builder')]),
        span(
          classes: 'conn-badge ${_connected ? 'connected' : 'disconnected'}',
          [Component.text(_connected ? 'Live' : 'Connecting...')],
        ),
      ]),
      div(classes: 'sidebar-actions', [
        button(
          classes: 'action-btn refresh-btn',
          onClick: () => _rpcClient?.sendRefresh(),
          [Component.text('Refresh')],
        ),
        button(
          classes: 'action-btn clean-btn',
          onClick: () => _rpcClient?.sendClean(),
          [Component.text('Clean & Restart')],
        ),
      ]),
      div(classes: 'sidebar-section-label', [Component.text('Views')]),
      button(
        classes: 'nav-item ${_selectedPackage == null ? 'active' : ''}',
        onClick: () {
          setState(() {
            _selectedPackage = null;
          });
        },
        [Component.text('Summary')],
      ),
      div(classes: 'sidebar-section-label', [Component.text('Packages')]),
      div(classes: 'package-nav-list', [
        for (final pkg in _packages)
          button(
            classes:
                'nav-item pkg-nav ${_selectedPackage == pkg.name ? 'active' : ''}',
            onClick: () {
              setState(() {
                _selectedPackage = _selectedPackage == pkg.name
                    ? null
                    : pkg.name;
              });
            },
            [
              span(classes: 'pkg-nav-name', [Component.text(pkg.name)]),
              span(classes: 'status-dot status-${pkg.status.label}', []),
            ],
          ),
      ]),
    ]);
  }

  Component _buildSummaryView() {
    return div(classes: 'summary-list', [
      for (final pkg in _packages)
        div(
          classes: 'summary-row',
          events: {
            'click': (_) {
              setState(() {
                _selectedPackage = pkg.name;
              });
            },
          },
          [
            div(classes: 'summary-left', [
              span(classes: 'pkg-title', [Component.text(pkg.name)]),
              span(classes: 'pkg-path', [Component.text(pkg.relativePath)]),
            ]),
            div(classes: 'summary-right', [
              span(classes: 'timestamp', [
                Component.text(_formatTime(pkg.lastStatusChange)),
              ]),
              if (pkg.status == RunnerStatus.running && pkg.elapsedMs != null)
                span(classes: 'timer', [
                  Component.text(_formatRoundedTenths(pkg.elapsedMs!)),
                ]),
              span(classes: 'status-pill status-${pkg.status.label}', [
                Component.text(pkg.status.label),
              ]),
            ]),
          ],
        ),
    ]);
  }
}
