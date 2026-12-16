import 'dart:async';

import 'package:interactive_console/interactive_console.dart';

import '../cli/cli_args.dart';
import '../runner/build_runner_manager.dart';
import '../runner/build_runner_state.dart';
import '../web/web_server.dart';
import '../workspace/workspace_scanner.dart';

/// Resolves a CLI [ThemePreference] to an [interactive_console] theme.
ConsoleThemeData resolveConsoleTheme(ThemePreference preference) {
  return switch (preference) {
    ThemePreference.light => ConsoleThemeData.light,
    ThemePreference.dark => ConsoleThemeData.dark,
    ThemePreference.auto => ConsoleThemeData.auto(),
  };
}

/// Top-level `run_builder` application widget that optionally prompts for
/// package selection before starting the runner dashboard and web server.
class const RunBuilderApp({
  super.key,
  final List<WorkspacePackage>? initialPackages,
  final int maxWidth = 120,
  final int port = 0,
  required final ConsoleThemeData theme,
  required final WorkspaceInfo workspace,
}) extends StatefulWidget {
  @override
  State<RunBuilderApp> createState() => _RunBuilderAppState();
}

class _RunBuilderAppState() extends State<RunBuilderApp> {
  BuildRunnerManager? _manager;
  RunBuilderWebServer? _webServer;
  var _starting = false;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialPackages;
    if (initial != null && initial.isNotEmpty) {
      unawaited(_startRunner(initial));
    }
  }

  @override
  void dispose() {
    final manager = _manager;
    final webServer = _webServer;
    _manager = null;
    _webServer = null;
    if (manager != null) {
      unawaited(manager.forceQuit().whenComplete(manager.dispose));
    }
    if (webServer != null) {
      unawaited(webServer.close());
    }
    super.dispose();
  }

  Future<void> _startRunner(List<WorkspacePackage> selected) async {
    if (_starting || !mounted) return;
    _starting = true;
    final manager = BuildRunnerManager(packages: selected);
    final webServer = RunBuilderWebServer(
      isDark: widget.theme.name == 'dark',
      manager: manager,
      workspaceRoot: widget.workspace.rootPath,
    );
    await webServer.start(preferredPort: widget.port);
    if (!mounted) {
      await webServer.close();
      manager.dispose();
      return;
    }
    setState(() {
      _manager = manager;
      _webServer = webServer;
    });
    unawaited(manager.startAll());
  }

  @override
  Widget build(BuildContext context) {
    final manager = _manager;
    final webServer = _webServer;
    if (manager != null && webServer != null) {
      return Navigator(
        home: RunnerDashboardScreen(
          manager: manager,
          maxWidth: widget.maxWidth,
          serverUrl: webServer.url,
          workspaceRoot: widget.workspace.rootPath,
        ),
      );
    }

    if (widget.initialPackages != null && widget.initialPackages!.isNotEmpty) {
      return const Screen(
        canPop: false,
        child: Center(child: Spinner(label: 'Starting build_runner...')),
      );
    }

    return Navigator(
      home: PackageSelectorScreen(
        onComplete: (selected) {
          if (selected == null || selected.isEmpty) {
            ConsoleApp.maybeOf(context)?.exit();
            return;
          }
          unawaited(_startRunner(selected));
        },
        packages: widget.workspace.packages,
        workspaceRoot: widget.workspace.rootPath,
      ),
    );
  }
}

/// Interactive package-selection screen backed by `interactive_console`.
class const PackageSelectorScreen({
  super.key,
  required final void Function(List<WorkspacePackage>? selected) onComplete,
  required final List<WorkspacePackage> packages,
  required final String workspaceRoot,
}) extends StatefulWidget {
  @override
  State<PackageSelectorScreen> createState() => _PackageSelectorScreenState();
}

class _PackageSelectorScreenState() extends State<PackageSelectorScreen> {
  final _controller = const ChoiceListController();
  late final Set<WorkspacePackage> _selected = {
    for (final pkg in widget.packages)
      if (pkg.usesBuildRunner) pkg,
  };

  void _cancel() {
    widget.onComplete(null);
  }

  void _confirm() {
    final chosen = [
      for (final pkg in widget.packages)
        if (_selected.contains(pkg)) pkg,
    ];
    widget.onComplete(chosen);
  }

  void _onChoiceChanged(WorkspacePackage pkg, bool isSelected) {
    setState(() {
      if (isSelected) {
        _selected.add(pkg);
      } else {
        _selected.remove(pkg);
      }
    });
  }

  void _toggleAll() {
    setState(() {
      _controller.toggleAll<WorkspacePackage>(
        choices: _buildChoices(),
        onChanged: _onChoiceChanged,
        selected: _selected,
      );
    });
  }

  List<Choice<WorkspacePackage>> _buildChoices() => [
    for (final pkg in widget.packages)
      Choice(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(pkg.name),
            const SizedBox(width: 1),
            Text('(${pkg.relativePath})', style: context.theme.muted),
          ],
        ),
        value: pkg,
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;

    return Screen(
      canPop: false,
      hotkeys: {
        Hotkey.char('a', label: 'Toggle All'): _toggleAll,
        const Hotkey(key: LogicalKey.enter, label: 'Start'): _confirm,
        Hotkey.char('q', label: 'Quit'): _cancel,
        Hotkey.char('Q', label: 'Quit'): _cancel,
        const Hotkey(key: LogicalKey.escape, label: 'Quit'): _cancel,
      },
      title: 'Select Packages',
      child: Scaffold(
        footer: const HotkeyBar(),
        header: ColoredBox(
          color: theme.header.background ?? theme.accent.foreground!,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 1),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                      'run_builder - Select Packages',
                      style: theme.header.copyWith(bold: true),
                    ),
                    const Spacer(),
                    Text(
                      '${_selected.length}/${widget.packages.length} selected',
                      style: theme.muted,
                    ),
                  ],
                ),
                Text('Workspace: ${widget.workspaceRoot}', style: theme.muted),
              ],
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(1),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ChoiceList<WorkspacePackage>(
                  autofocus: true,
                  choices: _buildChoices(),
                  onChanged: _onChoiceChanged,
                  selected: _selected,
                  toggleOnEnter: false,
                ),
              ),
              const SizedBox(height: 1),
              Row(
                children: [
                  Button(
                    onActivate: _toggleAll,
                    child: const Text('Toggle All'),
                  ),
                  const SizedBox(width: 2),
                  Button(onActivate: _confirm, child: const Text('Start')),
                  const SizedBox(width: 2),
                  Button(onActivate: _cancel, child: const Text('Quit')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Live build-runner status dashboard backed by `interactive_console`.
class const RunnerDashboardScreen({
  super.key,
  required final BuildRunnerManager manager,
  final int maxWidth = 120,
  final VoidCallback? onForceQuit,
  final VoidCallback? onSoftQuit,
  required final String serverUrl,
  required final String workspaceRoot,
}) extends StatefulWidget {
  @override
  State<RunnerDashboardScreen> createState() => _RunnerDashboardScreenState();
}

class _RunnerDashboardScreenState() extends State<RunnerDashboardScreen> {
  StreamSubscription<void>? _stateSub;

  @override
  void initState() {
    super.initState();
    _stateSub = widget.manager.onStateChanged.listen((_) {
      if (mounted) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    unawaited(_stateSub?.cancel());
    super.dispose();
  }

  void _handleForceQuit() {
    if (widget.onForceQuit != null) {
      widget.onForceQuit!();
      return;
    }
    unawaited(
      widget.manager.forceQuit().then((_) {
        if (mounted) {
          ConsoleApp.maybeOf(context)?.exit();
        }
      }),
    );
  }

  void _handleSoftQuit() {
    if (widget.onSoftQuit != null) {
      widget.onSoftQuit!();
      return;
    }
    unawaited(
      widget.manager.softQuit().then((_) {
        if (mounted) {
          ConsoleApp.maybeOf(context)?.exit();
        }
      }),
    );
  }

  Widget _buildPackageRow(PackageRunnerSnapshot pkg, ConsoleThemeData theme) {
    final level = switch (pkg.status) {
      RunnerStatus.running => StatusLevel.warning,
      RunnerStatus.complete => StatusLevel.success,
      RunnerStatus.error => StatusLevel.error,
    };

    return LeaderRow(
      left: Text(pkg.name, style: theme.text),
      right: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (pkg.status == RunnerStatus.running && pkg.elapsedMs != null) ...[
            ElapsedText(
              elapsed: Duration(milliseconds: pkg.elapsedMs!),
              style: theme.muted,
            ),
            const SizedBox(width: 1),
          ],
          StatusText(
            pkg.status.label,
            level: level,
            style: const TextStyle(bold: true),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final snapshots = widget.manager.snapshots;
    final lastChange = widget.manager.lastStatusChange;
    final softQuitting = widget.manager.isSoftQuitting;

    final packageList = ListView.builder(
      autofocus: true,
      itemCount: snapshots.length,
      itemBuilder: (_, index) => _buildPackageRow(snapshots[index], theme),
    );

    final constrainedBody = widget.maxWidth > 0
        ? Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: widget.maxWidth),
              child: packageList,
            ),
          )
        : packageList;

    final headerBg = theme.header.background ?? theme.accent.foreground!;
    final footerBg = theme.footer.background ?? headerBg;

    return Screen(
      canPop: false,
      hotkeys: {
        Hotkey.char('r', label: 'Refresh'): () =>
            unawaited(widget.manager.refreshAll()),
        Hotkey.char('c', label: 'Clean & Restart'): () =>
            unawaited(widget.manager.cleanAndRestartAll()),
        Hotkey.char('q', label: 'Soft Quit'): _handleSoftQuit,
        Hotkey.char('Q', label: 'Force Quit'): _handleForceQuit,
      },
      title: 'run_builder',
      child: Scaffold(
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const HotkeyBar(),
            ColoredBox(
              color: footerBg,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1),
                child: Row(
                  children: [
                    Text('Web UI: ${widget.serverUrl}', style: theme.footer),
                    const Spacer(),
                    Text('Last change: ', style: theme.footer),
                    if (lastChange != null)
                      ClockText(
                        live: false,
                        style: theme.footer,
                        time: lastChange,
                      )
                    else
                      Text('--:--:--', style: theme.footer),
                  ],
                ),
              ),
            ),
          ],
        ),
        header: ColoredBox(
          color: headerBg,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 1),
            child: Row(
              children: [
                Text('run_builder ', style: theme.header.copyWith(bold: true)),
                Text('(${widget.workspaceRoot})', style: theme.muted),
                if (softQuitting) ...[
                  const SizedBox(width: 1),
                  const StatusText(
                    '[SOFT QUITTING - waiting for idle]',
                    level: StatusLevel.warning,
                  ),
                ],
              ],
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 1),
          child: constrainedBody,
        ),
      ),
    );
  }
}
