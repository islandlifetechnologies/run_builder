import 'package:jaspr/jaspr.dart';

import '../runner/build_runner_state.dart';
import 'ws_client_stub.dart'
    if (dart.library.js_interop) 'ws_client_web.dart'
    if (dart.library.html) 'ws_client_web.dart';

class RunBuilderApp extends StatefulComponent {
  const RunBuilderApp({
    required this.initialPackages,
    required this.initialLastChange,
    required this.workspaceRoot,
    this.isDark = true,
    super.key,
  });

  final List<PackageRunnerSnapshot> initialPackages;
  final DateTime? initialLastChange;
  final String workspaceRoot;
  final bool isDark;

  @override
  State<RunBuilderApp> createState() => _RunBuilderAppState();
}

class _RunBuilderAppState extends State<RunBuilderApp> {
  late List<PackageRunnerSnapshot> _packages;
  DateTime? _lastChange;
  bool _softQuitting = false;
  late String _workspaceRoot;
  String? _selectedPackage;
  bool _connected = false;
  WebSocketRpcClient? _rpcClient;

  @override
  void initState() {
    super.initState();
    _packages = component.initialPackages;
    _lastChange = component.initialLastChange;
    _workspaceRoot = component.workspaceRoot;

    _rpcClient = WebSocketRpcClient(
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
      onConnectionChanged: (connected) {
        setState(() {
          _connected = connected;
        });
      },
    )..connect();
  }

  @override
  void dispose() {
    _rpcClient?.dispose();
    super.dispose();
  }

  @override
  Iterable<Component> build(BuildContext context) sync* {
    final selectedPkg = _selectedPackage == null
        ? null
        : _packages.where((p) => p.name == _selectedPackage).firstOrNull;

    yield div(
      classes: 'app-shell ${component.isDark ? 'theme-dark' : 'theme-light'}',
      [
        _buildSidebar(),
        _buildContentPane(selectedPkg),
      ],
    );
  }

  Component _buildSidebar() {
    return aside(classes: 'sidebar', [
      div(classes: 'sidebar-header', [
        h1([text('run_builder')]),
        span(
          classes: 'conn-badge ${_connected ? 'connected' : 'disconnected'}',
          [text(_connected ? 'Live' : 'Connecting...')],
        ),
      ]),
      div(classes: 'sidebar-actions', [
        button(
          classes: 'action-btn refresh-btn',
          onClick: () => _rpcClient?.sendRefresh(),
          [text('Refresh')],
        ),
        button(
          classes: 'action-btn clean-btn',
          onClick: () => _rpcClient?.sendClean(),
          [text('Clean & Restart')],
        ),
      ]),
      div(classes: 'sidebar-section-label', [text('Views')]),
      button(
        classes: 'nav-item ${_selectedPackage == null ? 'active' : ''}',
        onClick: () {
          setState(() {
            _selectedPackage = null;
          });
        },
        [text('Summary')],
      ),
      div(classes: 'sidebar-section-label', [text('Packages')]),
      div(classes: 'package-nav-list', [
        for (final pkg in _packages)
          button(
            classes:
                'nav-item pkg-nav ${_selectedPackage == pkg.name ? 'active' : ''}',
            onClick: () {
              setState(() {
                _selectedPackage =
                    _selectedPackage == pkg.name ? null : pkg.name;
              });
            },
            [
              span(classes: 'pkg-nav-name', [text(pkg.name)]),
              span(
                classes: 'status-dot status-${pkg.status.label}',
                [],
              ),
            ],
          ),
      ]),
    ]);
  }

  Component _buildContentPane(PackageRunnerSnapshot? selectedPkg) {
    return main_(classes: 'content-pane', [
      header(classes: 'content-header', [
        div([
          h2([
            text(selectedPkg == null ? 'Workspace Summary' : selectedPkg.name),
          ]),
          div(classes: 'subtitle', [text(_workspaceRoot)]),
        ]),
        div(classes: 'header-meta', [
          if (_softQuitting)
            span(classes: 'soft-quit-banner', [text('Soft quitting...')]),
          span(classes: 'last-change', [
            text('Last change: ${_formatTime(_lastChange)}'),
          ]),
        ]),
      ]),
      if (selectedPkg == null)
        _buildSummaryView()
      else
        _buildPackageDetailView(selectedPkg),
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
              span(classes: 'pkg-title', [text(pkg.name)]),
              span(classes: 'pkg-path', [text(pkg.relativePath)]),
            ]),
            div(classes: 'summary-right', [
              span(classes: 'timestamp', [
                text(_formatTime(pkg.lastStatusChange)),
              ]),
              if (pkg.status == RunnerStatus.running && pkg.elapsedMs != null)
                span(classes: 'timer', [
                  text(_formatRoundedTenths(pkg.elapsedMs!)),
                ]),
              span(classes: 'status-pill status-${pkg.status.label}', [
                text(pkg.status.label),
              ]),
            ]),
          ],
        ),
    ]);
  }

  Component _buildPackageDetailView(PackageRunnerSnapshot pkg) {
    return div(classes: 'detail-view', [
      div(classes: 'detail-meta-bar', [
        span(classes: 'status-pill status-${pkg.status.label}', [
          text(pkg.status.label),
        ]),
        if (pkg.status == RunnerStatus.running && pkg.elapsedMs != null)
          span(classes: 'timer', [text(_formatRoundedTenths(pkg.elapsedMs!))]),
        span(classes: 'timestamp', [
          text('Updated: ${_formatTime(pkg.lastStatusChange)}'),
        ]),
        span(classes: 'pkg-path', [text(pkg.relativePath)]),
      ]),
      div(classes: 'output-card', [
        div(classes: 'output-card-header', [
          text('Most Recent Output (complete / error)'),
        ]),
        pre(classes: 'output-pre', [
          text(
            pkg.lastOutput.isEmpty
                ? 'Waiting for first build to complete...'
                : pkg.lastOutput,
          ),
        ]),
      ]),
    ]);
  }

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
}
