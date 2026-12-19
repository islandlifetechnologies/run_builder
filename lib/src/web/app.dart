import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

import '../engine/run_history.dart';
import 'ws_client_stub.dart'
    if (dart.library.js_interop) 'ws_client_web.dart'
    if (dart.library.html) 'ws_client_web.dart';

class const RunBuilderApp({
  final bool initialAutorun = true,
  final int initialHistoryLimit = 5,
  final Map<String, List<Map<String, dynamic>>> initialHotkeys = const {},
  required final DateTime? initialLastChange,
  required final List<PackageSnapshot> initialPackages,
  final bool isDark = true,
  super.key,
  required final String workspaceRoot,
}) extends StatefulComponent {
  @override
  State<RunBuilderApp> createState() => _RunBuilderAppState();
}

class _RunBuilderAppState() extends State<RunBuilderApp> {
  final Map<String, bool> _packageExpanded = {};
  final Map<String, bool> _runExpanded = {};
  final Map<String, bool> _stepExpanded = {};
  late bool _autorun;
  var _connected = false;
  late int _historyLimit;
  late Map<String, List<Map<String, dynamic>>> _hotkeys;
  DateTime? _lastChange;
  late List<PackageSnapshot> _packages;
  WebSocketRpcClient? _rpcClient;
  String? _selectedPackage;
  var _softQuitting = false;
  late String _workspaceRoot;

  static String _formatDuration(DateTime? start, DateTime? end) {
    if (start == null || end == null) return '';
    return _formatRoundedTenths(end.difference(start).inMilliseconds);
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

  @override
  Component build(BuildContext context) {
    final visiblePackages = _selectedPackage == null
        ? _packages
        : _packages.where((pkg) => pkg.name == _selectedPackage).toList();

    return div(
      classes: 'app-shell ${component.isDark ? 'theme-dark' : 'theme-light'}',
      [_buildSidebar(), _buildContentPane(visiblePackages)],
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
    _autorun = component.initialAutorun;
    _historyLimit = component.initialHistoryLimit;
    _hotkeys = component.initialHotkeys;
    _packages = component.initialPackages;
    _lastChange = component.initialLastChange;
    _workspaceRoot = component.workspaceRoot;

    _rpcClient = WebSocketRpcClient(
      onConnectionChanged: (connected) {
        setState(() {
          _connected = connected;
        });
      },
      onStateUpdate:
          ({
            required autorun,
            required historyLimit,
            required hotkeys,
            required lastStatusChange,
            required packages,
            required softQuitting,
            required workspaceRoot,
          }) {
            setState(() {
              _autorun = autorun;
              _historyLimit = historyLimit;
              _hotkeys = hotkeys;
              _packages = packages;
              _lastChange = lastStatusChange;
              _softQuitting = softQuitting;
              if (workspaceRoot.isNotEmpty) {
                _workspaceRoot = workspaceRoot;
              }
            });
          },
    )..connect();
  }

  Component _buildContentPane(List<PackageSnapshot> visiblePackages) {
    return main_(classes: 'content-pane', [
      header(classes: 'content-header', [
        div([
          h2([
            Component.text(
              _selectedPackage == null
                  ? 'Packages (${visiblePackages.length})'
                  : _selectedPackage!,
            ),
          ]),
          div(classes: 'subtitle', [Component.text(_workspaceRoot)]),
        ]),
        div(classes: 'header-meta', [
          if (!_autorun)
            span(classes: 'status-pill status-idle', [
              Component.text('autorun: off'),
            ]),
          if (_softQuitting)
            span(classes: 'soft-quit-banner', [
              Component.text('Soft quitting...'),
            ]),
          button(
            classes: 'collapse-btn',
            onClick: () => _setAllExpanded(true),
            [Component.text('Expand All')],
          ),
          button(
            classes: 'collapse-btn',
            onClick: () => _setAllExpanded(false),
            [Component.text('Collapse All')],
          ),
          span(classes: 'last-change', [
            Component.text(
              'History: $_historyLimit · Last change: ${_formatTime(_lastChange)}',
            ),
          ]),
        ]),
      ]),
      div(classes: 'package-cards', [
        for (final pkg in visiblePackages) _buildPackageCard(pkg),
      ]),
    ]);
  }

  Component _buildPackageCard(PackageSnapshot pkg) {
    final currentRun = pkg.runs.isNotEmpty ? pkg.runs.first : null;
    final hasCurrentError =
        currentRun != null &&
        (currentRun.status == PackageStatus.error ||
            currentRun.status == PackageStatus.fatal);
    final isExpanded =
        _packageExpanded[pkg.name] ??
        (hasCurrentError || _packages.length == 1);

    return div(classes: 'package-card', [
      div(
        classes: 'package-card-header',
        events: {
          'click': (_) {
            setState(() {
              _packageExpanded[pkg.name] = !isExpanded;
            });
          },
        },
        [
          div(classes: 'summary-left', [
            span(classes: 'chevron', [Component.text(isExpanded ? '▼' : '▶')]),
            span(classes: 'pkg-title', [Component.text(pkg.name)]),
            span(classes: 'pkg-path', [Component.text(pkg.relativePath)]),
            if (pkg.status == PackageStatus.running &&
                pkg.currentRunnerId != null)
              span(classes: 'runner-badge', [
                Component.text(
                  pkg.inRecovery
                      ? '[recovery] running: ${pkg.currentRunnerId}'
                      : 'running: ${pkg.currentRunnerId}',
                ),
              ]),
          ]),
          div(classes: 'summary-right', [
            if (pkg.status == PackageStatus.running && pkg.elapsedMs != null)
              span(classes: 'timer', [
                Component.text(_formatRoundedTenths(pkg.elapsedMs!)),
              ]),
            span(classes: 'status-pill status-${pkg.status.label}', [
              Component.text(pkg.status.label),
            ]),
            button(
              classes: 'collapse-btn',
              events: {
                'click': (event) {
                  _rpcClient?.sendRerun(pkg.name);
                },
              },
              [Component.text('Rerun')],
            ),
          ]),
        ],
      ),
      if (isExpanded)
        div(classes: 'package-card-body', [
          if (pkg.runs.isEmpty)
            div(classes: 'empty-runs', [
              Component.text(
                _autorun ? 'Waiting for first run...' : 'Idle (autorun: off)',
              ),
            ])
          else
            for (var i = 0; i < pkg.runs.length; i++)
              _buildRunSection(pkg.name, pkg.runs[i], isCurrent: i == 0),
        ]),
    ]);
  }

  Component _buildRunSection(
    String pkgName,
    PackageRun run, {
    required bool isCurrent,
  }) {
    final runKey = '$pkgName#${run.id}';
    final isRunExpanded =
        _runExpanded[runKey] ??
        (isCurrent ||
            run.status == PackageStatus.error ||
            run.status == PackageStatus.fatal);

    return div(classes: 'run-section', [
      div(
        classes: 'run-header',
        events: {
          'click': (_) {
            setState(() {
              _runExpanded[runKey] = !isRunExpanded;
            });
          },
        },
        [
          span(classes: 'chevron', [Component.text(isRunExpanded ? '▼' : '▶')]),
          span(classes: 'run-title', [
            Component.text(
              'Run #${run.id} (${run.trigger.label}) · ${_formatTime(run.startedAt)}',
            ),
          ]),
          if (run.finishedAt != null)
            span(classes: 'timer', [
              Component.text(_formatDuration(run.startedAt, run.finishedAt)),
            ]),
          span(classes: 'status-pill status-${run.status.label}', [
            Component.text(run.status.label),
          ]),
        ],
      ),
      if (isRunExpanded)
        div(classes: 'run-steps', [
          for (final step in run.steps)
            _buildStepRow(
              isCurrentRun: isCurrent,
              pkgName: pkgName,
              runId: run.id,
              step: step,
            ),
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
        for (final entry in _hotkeys.entries)
          button(
            classes: 'action-btn clean-btn',
            onClick: () => _rpcClient?.sendHotkey(entry.key),
            [Component.text('[${entry.key}] ${_describeHotkey(entry.value)}')],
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
        [Component.text('All Packages')],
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
              span(classes: 'pkg-nav-name', [
                Component.text(
                  pkg.currentRunnerId != null
                      ? '${pkg.name} (${pkg.currentRunnerId})'
                      : pkg.name,
                ),
              ]),
              span(classes: 'status-dot status-${pkg.status.label}', []),
            ],
          ),
      ]),
    ]);
  }

  Component _buildStepRow({
    required bool isCurrentRun,
    required String pkgName,
    required int runId,
    required RunnerRun step,
  }) {
    final stepKey = '$pkgName#$runId#${step.runnerId}';
    final autoExpandError =
        isCurrentRun &&
        (step.status == StepStatus.error || step.status == StepStatus.fatal);
    final isExpanded = _stepExpanded[stepKey] ?? autoExpandError;

    return div(classes: 'step-row', [
      div(
        classes: 'step-header',
        events: {
          'click': (_) {
            setState(() {
              _stepExpanded[stepKey] = !isExpanded;
            });
          },
        },
        [
          span(classes: 'chevron', [Component.text(isExpanded ? '▼' : '▶')]),
          span(classes: 'step-name', [Component.text(step.runnerId)]),
          span(classes: 'step-type', [Component.text(step.runnerType.key)]),
          if (step.summary.isNotEmpty)
            span(classes: 'step-summary', [Component.text(step.summary)]),
          if (step.startedAt != null && step.finishedAt != null)
            span(classes: 'timer', [
              Component.text(_formatDuration(step.startedAt, step.finishedAt)),
            ]),
          span(classes: 'status-pill status-${step.status.label}', [
            Component.text(step.status.label),
          ]),
        ],
      ),
      if (isExpanded)
        pre(classes: 'output-pre', [
          if (step.lines.isEmpty)
            Component.text('(no output)')
          else
            for (final line in step.lines)
              div(classes: 'log-line-${line.stream.name}', [
                Component.text(line.text),
              ]),
        ]),
    ]);
  }

  String _describeHotkey(List<Map<String, dynamic>> bindings) {
    final seen = <String>[];
    for (final b in bindings) {
      final desc = b['description'] as String?;
      if (desc != null && !seen.contains(desc)) {
        seen.add(desc);
      }
    }
    return seen.join(', ');
  }

  void _setAllExpanded(bool expanded) {
    setState(() {
      for (final pkg in _packages) {
        _packageExpanded[pkg.name] = expanded;
        for (final run in pkg.runs) {
          _runExpanded['${pkg.name}#${run.id}'] = expanded;
          for (final step in run.steps) {
            _stepExpanded['${pkg.name}#${run.id}#${step.runnerId}'] = expanded;
          }
        }
      }
    });
  }
}
